import React, { useMemo, useState } from 'react';
import {
  Calendar as CalendarIcon,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  MapPin,
  Plus,
  Trash2,
} from 'lucide-react';
import { useDaywell } from '../context/DaywellContext';
import {
  daysInEthiopianMonth,
  daysInGregorianMonth,
  ETHIOPIAN_AMHARIC_MONTHS,
  ETHIOPIAN_ENGLISH_MONTHS,
  ethiopianToJdn,
  getDualDateInfo,
  GREGORIAN_FULL_MONTHS,
  GREGORIAN_SHORT_MONTHS,
  gregorianToJdn,
  isoToJdn,
  jdnToEthiopian,
  jdnToGregorian,
  jdnToIso,
  WEEKDAY_SHORT_NAMES,
  weekdayFromJdn,
} from '../lib/calendarEngine';
import { CalendarEventCategory } from '../types/daywell';

export const CalendarView: React.FC = () => {
  const {
    state,
    todayIso,
    setPrimaryCalendar,
    addCalendarEvent,
    deleteCalendarEvent,
    toggleTaskComplete,
  } = useDaywell();

  const [selectedIso, setSelectedIso] = useState(todayIso);
  const [cursorIso, setCursorIso] = useState(todayIso);
  const [showAddEvent, setShowAddEvent] = useState(false);
  const [evtTitle, setEvtTitle] = useState('');
  const [evtStart, setEvtStart] = useState('10:00');
  const [evtCategory, setEvtCategory] = useState<CalendarEventCategory>('personal');
  const [evtLocation, setEvtLocation] = useState('');

  const primarySystem = state.primaryCalendar;

  const monthGrid = useMemo(() => {
    const cursorJdn = isoToJdn(cursorIso);
    if (primarySystem === 'ethiopian') {
      const eth = jdnToEthiopian(cursorJdn);
      const daysCount = daysInEthiopianMonth(eth.year, eth.month);
      const firstJdn = ethiopianToJdn(eth.year, eth.month, 1);
      const leadingBlanks = weekdayFromJdn(firstJdn) - 1;
      const cells: Array<{
        iso: string;
        primaryDay: number;
        secondaryLabel: string;
      } | null> = [];

      for (let i = 0; i < leadingBlanks; i++) cells.push(null);
      for (let day = 1; day <= daysCount; day++) {
        const jdn = ethiopianToJdn(eth.year, eth.month, day);
        const greg = jdnToGregorian(jdn);
        const iso = jdnToIso(jdn);
        cells.push({
          iso,
          primaryDay: day,
          secondaryLabel:
            greg.day === 1
              ? `${GREGORIAN_SHORT_MONTHS[greg.month - 1]} 1`
              : String(greg.day),
        });
      }

      const firstGreg = jdnToGregorian(firstJdn);
      const lastGreg = jdnToGregorian(ethiopianToJdn(eth.year, eth.month, daysCount));
      const secondaryRange =
        firstGreg.month === lastGreg.month
          ? `${GREGORIAN_FULL_MONTHS[firstGreg.month - 1]} ${firstGreg.year}`
          : `${GREGORIAN_SHORT_MONTHS[firstGreg.month - 1]} – ${
              GREGORIAN_SHORT_MONTHS[lastGreg.month - 1]
            } ${lastGreg.year}`;

      return {
        title: `${ETHIOPIAN_ENGLISH_MONTHS[eth.month - 1]} ${eth.year} E.C.`,
        subtitle: `${ETHIOPIAN_AMHARIC_MONTHS[eth.month - 1]} · ${secondaryRange}`,
        cells,
      };
    } else {
      const greg = jdnToGregorian(cursorJdn);
      const daysCount = daysInGregorianMonth(greg.year, greg.month);
      const firstJdn = gregorianToJdn(greg.year, greg.month, 1);
      const leadingBlanks = weekdayFromJdn(firstJdn) - 1;
      const cells: Array<{
        iso: string;
        primaryDay: number;
        secondaryLabel: string;
      } | null> = [];

      for (let i = 0; i < leadingBlanks; i++) cells.push(null);
      for (let day = 1; day <= daysCount; day++) {
        const jdn = gregorianToJdn(greg.year, greg.month, day);
        const eth = jdnToEthiopian(jdn);
        const iso = jdnToIso(jdn);
        cells.push({
          iso,
          primaryDay: day,
          secondaryLabel:
            eth.day === 1
              ? `${ETHIOPIAN_ENGLISH_MONTHS[eth.month - 1].slice(0, 3)} 1`
              : String(eth.day),
        });
      }

      const firstEth = jdnToEthiopian(firstJdn);
      const lastEth = jdnToEthiopian(gregorianToJdn(greg.year, greg.month, daysCount));
      const secondaryRange =
        firstEth.month === lastEth.month
          ? `${ETHIOPIAN_ENGLISH_MONTHS[firstEth.month - 1]} ${firstEth.year} E.C.`
          : `${ETHIOPIAN_ENGLISH_MONTHS[firstEth.month - 1]} – ${
              ETHIOPIAN_ENGLISH_MONTHS[lastEth.month - 1]
            } ${lastEth.year} E.C.`;

      return {
        title: `${GREGORIAN_FULL_MONTHS[greg.month - 1]} ${greg.year}`,
        subtitle: secondaryRange,
        cells,
      };
    }
  }, [cursorIso, primarySystem]);

  const shiftMonth = (delta: number) => {
    const jdn = isoToJdn(cursorIso);
    if (primarySystem === 'ethiopian') {
      const eth = jdnToEthiopian(jdn);
      let m = eth.month + delta;
      let y = eth.year;
      if (m > 13) {
        m = 1;
        y += 1;
      } else if (m < 1) {
        m = 13;
        y -= 1;
      }
      setCursorIso(jdnToIso(ethiopianToJdn(y, m, 1)));
    } else {
      const greg = jdnToGregorian(jdn);
      let m = greg.month + delta;
      let y = greg.year;
      if (m > 12) {
        m = 1;
        y += 1;
      } else if (m < 1) {
        m = 12;
        y -= 1;
      }
      setCursorIso(jdnToIso(gregorianToJdn(y, m, 1)));
    }
  };

  const selectedInfo = getDualDateInfo(selectedIso);
  const eventsForSelected = state.calendarEvents.filter((e) => e.date === selectedIso);
  const tasksForSelected = state.tasks.filter(
    (t) => t.status !== 'inbox' && t.dueDate === selectedIso
  );

  const eventCountByIso = useMemo(() => {
    const map = new Map<string, number>();
    for (const evt of state.calendarEvents) {
      map.set(evt.date, (map.get(evt.date) ?? 0) + 1);
    }
    for (const task of state.tasks) {
      if (task.status !== 'inbox' && task.dueDate) {
        map.set(task.dueDate, (map.get(task.dueDate) ?? 0) + 1);
      }
    }
    return map;
  }, [state.calendarEvents, state.tasks]);

  const handleAddEvent = (e: React.FormEvent) => {
    e.preventDefault();
    if (!evtTitle.trim()) return;
    addCalendarEvent({
      title: evtTitle.trim(),
      date: selectedIso,
      startTime: evtStart || undefined,
      category: evtCategory,
      location: evtLocation.trim() || undefined,
    });
    setEvtTitle('');
    setEvtLocation('');
    setShowAddEvent(false);
  };

  return (
    <div className="space-y-5 pb-8">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <p className="text-[11px] font-semibold uppercase tracking-[0.08em] text-[var(--dw-text-muted)]">
            Dual Ethiopian &amp; Gregorian
          </p>
          <h1 className="font-serif-display text-[28px] leading-9 font-bold tracking-tight text-[var(--dw-text-primary)] mt-0.5">
            Calendar
          </h1>
        </div>

        <div className="flex items-center gap-1 rounded-full border border-[var(--dw-border)] bg-[var(--dw-card)] p-1">
          <button
            type="button"
            onClick={() => setPrimaryCalendar('ethiopian')}
            className={`px-3 py-1 rounded-full text-xs font-semibold transition-colors ${
              primarySystem === 'ethiopian'
                ? 'bg-[var(--dw-primary)] text-white dark:text-[#0E241C]'
                : 'text-[var(--dw-text-secondary)]'
            }`}
          >
            Ethiopian (13m)
          </button>
          <button
            type="button"
            onClick={() => setPrimaryCalendar('gregorian')}
            className={`px-3 py-1 rounded-full text-xs font-semibold transition-colors ${
              primarySystem === 'gregorian'
                ? 'bg-[var(--dw-primary)] text-white dark:text-[#0E241C]'
                : 'text-[var(--dw-text-secondary)]'
            }`}
          >
            Gregorian
          </button>
        </div>
      </div>

      <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-4">
        <div className="flex items-center justify-between mb-4">
          <button
            type="button"
            onClick={() => shiftMonth(-1)}
            aria-label="Previous month"
            className="h-9 w-9 rounded-xl border border-[var(--dw-border)] flex items-center justify-center text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]"
          >
            <ChevronLeft className="w-4 h-4" />
          </button>

          <div className="text-center">
            <h2 className="font-serif-display text-lg font-bold text-[var(--dw-text-primary)]">
              {monthGrid.title}
            </h2>
            <p className="text-xs text-[var(--dw-text-muted)]">{monthGrid.subtitle}</p>
          </div>

          <div className="flex items-center gap-1.5">
            <button
              type="button"
              onClick={() => {
                setCursorIso(todayIso);
                setSelectedIso(todayIso);
              }}
              className="px-2.5 py-1.5 rounded-lg text-xs font-semibold bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]"
            >
              Today
            </button>
            <button
              type="button"
              onClick={() => shiftMonth(1)}
              aria-label="Next month"
              className="h-9 w-9 rounded-xl border border-[var(--dw-border)] flex items-center justify-center text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]"
            >
              <ChevronRight className="w-4 h-4" />
            </button>
          </div>
        </div>

        <div className="grid grid-cols-7 gap-1 text-center mb-1.5">
          {WEEKDAY_SHORT_NAMES.map((day) => (
            <div
              key={day}
              className="text-[11px] font-semibold uppercase tracking-wider text-[var(--dw-text-muted)] py-1"
            >
              {day}
            </div>
          ))}
        </div>

        <div className="grid grid-cols-7 gap-1">
          {monthGrid.cells.map((cell, idx) => {
            if (!cell) {
              return <div key={`blank-${idx}`} className="h-14 sm:h-16" />;
            }
            const isSelected = cell.iso === selectedIso;
            const isToday = cell.iso === todayIso;
            const itemCount = eventCountByIso.get(cell.iso) ?? 0;

            return (
              <button
                key={cell.iso}
                type="button"
                onClick={() => setSelectedIso(cell.iso)}
                className={`h-14 sm:h-16 rounded-xl p-1.5 flex flex-col items-center justify-between border transition-colors ${
                  isSelected
                    ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                    : isToday
                    ? 'border-[var(--dw-primary)]/40 bg-[var(--dw-subtle)]/70 text-[var(--dw-text-primary)]'
                    : 'border-transparent hover:bg-[var(--dw-subtle)]/50 text-[var(--dw-text-primary)]'
                }`}
              >
                <span className="text-sm font-semibold tabular-nums leading-none mt-0.5">
                  {cell.primaryDay}
                </span>
                <span className="text-[10px] text-[var(--dw-text-muted)] leading-none tabular-nums">
                  {cell.secondaryLabel}
                </span>
                <div className="h-1.5 flex items-center gap-0.5">
                  {itemCount > 0 && (
                    <span className="h-1.5 w-1.5 rounded-full bg-[var(--dw-primary)]" />
                  )}
                  {itemCount > 1 && (
                    <span className="h-1.5 w-1.5 rounded-full bg-[var(--dw-primary)]/50" />
                  )}
                </div>
              </button>
            );
          })}
        </div>
      </div>

      <section className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-4 space-y-4">
        <div className="flex items-start justify-between gap-3">
          <div>
            <p className="text-xs font-semibold text-[var(--dw-primary)]">
              {selectedInfo.ethiopian.formattedAmharic} · {selectedInfo.ethiopian.formattedEnglish}
            </p>
            <h3 className="font-serif-display text-lg font-bold text-[var(--dw-text-primary)] mt-0.5">
              {selectedInfo.weekdayEnglish}, {selectedInfo.gregorian.formattedLong}
            </h3>
          </div>
          <button
            type="button"
            onClick={() => setShowAddEvent((v) => !v)}
            className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] text-xs font-semibold"
          >
            <Plus className="w-3.5 h-3.5" />
            Event
          </button>
        </div>

        {showAddEvent && (
          <form
            onSubmit={handleAddEvent}
            className="rounded-xl border border-[var(--dw-border)] bg-[var(--dw-subtle)]/40 p-3 space-y-2.5"
          >
            <input
              type="text"
              value={evtTitle}
              onChange={(e) => setEvtTitle(e.target.value)}
              placeholder="Event title..."
              className="w-full rounded-lg border border-[var(--dw-border)] bg-[var(--dw-card)] px-3 py-2 text-sm focus:outline-none focus:border-[var(--dw-primary)]"
            />
            <div className="flex flex-wrap gap-2">
              <input
                type="time"
                value={evtStart}
                onChange={(e) => setEvtStart(e.target.value)}
                className="rounded-lg border border-[var(--dw-border)] bg-[var(--dw-card)] px-2.5 py-1.5 text-xs"
              />
              <select
                value={evtCategory}
                onChange={(e) => setEvtCategory(e.target.value as CalendarEventCategory)}
                className="rounded-lg border border-[var(--dw-border)] bg-[var(--dw-card)] px-2.5 py-1.5 text-xs"
              >
                <option value="personal">Personal</option>
                <option value="work">Work</option>
                <option value="community">Community</option>
                <option value="health">Health</option>
                <option value="finance">Finance</option>
              </select>
              <input
                type="text"
                value={evtLocation}
                onChange={(e) => setEvtLocation(e.target.value)}
                placeholder="Location (optional)"
                className="flex-1 min-w-[140px] rounded-lg border border-[var(--dw-border)] bg-[var(--dw-card)] px-2.5 py-1.5 text-xs"
              />
              <button
                type="submit"
                disabled={!evtTitle.trim()}
                className="px-3.5 py-1.5 rounded-lg bg-[var(--dw-primary)] dark:bg-[#1B4D3E] text-white text-xs font-semibold disabled:opacity-40"
              >
                Save
              </button>
            </div>
          </form>
        )}

        <div className="space-y-2">
          {eventsForSelected.map((evt) => (
            <div
              key={evt.id}
              className="flex items-start justify-between gap-3 rounded-xl border border-[var(--dw-divider)] bg-[var(--dw-subtle)]/35 px-3.5 py-2.5"
            >
              <div className="flex items-start gap-2.5">
                <CalendarIcon className="w-4 h-4 text-[var(--dw-primary)] mt-0.5 shrink-0" />
                <div>
                  <p className="text-sm font-medium text-[var(--dw-text-primary)]">{evt.title}</p>
                  <div className="flex flex-wrap items-center gap-2 text-xs text-[var(--dw-text-muted)] mt-0.5">
                    {evt.startTime && (
                      <span className="font-mono-tabular">
                        {evt.startTime}
                        {evt.endTime ? ` – ${evt.endTime}` : ''}
                      </span>
                    )}
                    <span className="capitalize">· {evt.category}</span>
                    {evt.location && (
                      <span className="inline-flex items-center gap-1">
                        · <MapPin className="w-3 h-3" /> {evt.location}
                      </span>
                    )}
                  </div>
                </div>
              </div>
              <button
                type="button"
                onClick={() => deleteCalendarEvent(evt.id)}
                className="p-1 text-[var(--dw-text-muted)] hover:text-red-600"
                aria-label={`Delete ${evt.title}`}
              >
                <Trash2 className="w-3.5 h-3.5" />
              </button>
            </div>
          ))}

          {tasksForSelected.map((task) => (
            <button
              key={task.id}
              type="button"
              onClick={() => toggleTaskComplete(task.id)}
              className="w-full flex items-center gap-2.5 rounded-xl border border-[var(--dw-divider)] px-3.5 py-2.5 text-left hover:bg-[var(--dw-subtle)]/35"
            >
              <CheckCircle2
                className={`w-4 h-4 shrink-0 ${
                  task.status === 'completed'
                    ? 'text-[var(--dw-primary)]'
                    : 'text-[var(--dw-text-muted)]'
                }`}
              />
              <span
                className={`text-sm flex-1 ${
                  task.status === 'completed'
                    ? 'line-through text-[var(--dw-text-muted)]'
                    : 'text-[var(--dw-text-primary)]'
                }`}
              >
                {task.title}
              </span>
              {task.dueTime && (
                <span className="text-xs font-mono-tabular text-[var(--dw-text-muted)]">
                  {task.dueTime}
                </span>
              )}
            </button>
          ))}

          {eventsForSelected.length === 0 && tasksForSelected.length === 0 && (
            <p className="text-sm text-[var(--dw-text-muted)] py-2">
              Nothing scheduled for this day.
            </p>
          )}
        </div>
      </section>
    </div>
  );
};
