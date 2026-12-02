import React, { useState, useEffect, useMemo, useRef } from 'react';
import {
  Calendar as CalendarIcon,
  ChevronLeft,
  ChevronRight,
  ChevronDown,
  Plus,
  Clock,
  MapPin,
  CheckCircle2,
  Circle,
  Search,
  X,
  Trash2,
  Repeat,
  CalendarDays,
  Loader2,
  AlertTriangle,
  NotebookPen,
  Bell,
} from 'lucide-react';
import {
  CalendarDate,
  CalendarSystem,
  SharedDateFormatter,
} from '../domain/date';
import {
  AGENDA_HORIZON_DAYS,
  buildAgendaWindowRange,
  buildCalendarCategoryFilterOptions,
  buildCalendarMonthGrid,
  buildMonthPickerOptions,
  buildWeekDates,
  describeMultiDayEvent,
  filterCalendarEventsForAgenda,
  filterCalendarEventsForMonthCell,
  formatCalendarCategoryLabel,
  formatCalendarTime12Hour,
  formatMonthHeaderPrimary,
  formatMonthHeaderSecondaryBadge,
  formatShortDateSpan,
  formatShortDateSpanForSystem,
  getMonthCoordinatesForSystem,
  groupEventsForDaySplit,
  normalizeCalendarCategoryKey,
  normalizeMonthAnchor,
  resolveDateForMonthJump,
  STANDARD_CALENDAR_CATEGORIES,
  stepMonthAnchor,
  stepWeekDate,
} from '../domain/calendarViewHelpers';
import {
  SHARED_DESIGN_TOKENS,
  SharedTaskRecurrenceConfig,
} from '../domain/sharedFoundation';
import {
  projectTasksForDateRange,
  TaskCalendarOccurrence,
} from '../domain/taskCalendar';
import { TaskStatus } from '../domain/taskOperations';
import { validateCalendarEventForm, isFormDirty } from '../domain/formValidationAndNavigation';
import {
  DailyRhythmDayRecord,
  evaluateDailyRhythmTimeline,
} from '../domain/dailyRhythm';
import {
  DailyRhythmCalendarDayInspection,
  describeDailyRhythmCalendarDay,
} from '../domain/dailyRhythmWorkflows';
import { DailyRhythmCalendarDetailCard } from './daily-rhythm';
import { UnsavedChangesDialog } from './UnsavedChangesDialog';
import { CalendarEventNotesSection } from './calendar/CalendarEventNotesSection';
import type { DaywellNote } from './DaywellNotesModule';
import {
  countNotesLinkedToCalendarEvent,
  createNoteForCalendarEvent,
  linkNoteToCalendarEvent,
  undoCalendarEventNoteLink,
  unlinkNoteFromCalendarEvent,
  unlinkNotesForDeletedCalendarEvent,
} from '../domain/calendarNotes';
import {
  SharedCalendarEvent,
  SharedCalendarRecurrence,
} from '../domain/calendarContracts';
import { calendarService } from '../services/calendarService';
import { notesService } from '../services/notesService';
import { SharedStateBridge } from '../services/sharedStateBridge';
import {
  DaywellButton,
  DaywellCard,
  DaywellEmptyState,
  DaywellIconButton,
  DaywellSearchField,
  DaywellStatusBadge,
} from './ui';

export type CalendarEvent = SharedCalendarEvent;

export interface CalendarTaskRef {
  id: string;
  title: string;
  dueDate?: string;
  scheduledDate?: string;
  scheduledTime?: string;
  estimatedDurationMinutes?: number;
  status?: TaskStatus;
  isArchived?: boolean;
  completed: boolean;
  priority?: 'urgent' | 'high' | 'medium' | 'low';
  isRecurring?: boolean;
  recurringRule?: 'daily' | 'weekly' | 'monthly';
  recurrenceRule?: string;
  recurrenceConfig?: SharedTaskRecurrenceConfig;
  recurrenceSummary?: string;
  projectId?: string;
  projectName?: string;
}

interface DaywellCalendarModuleProps {
  tasks?: CalendarTaskRef[];
  notes?: DaywellNote[];
  onUpdateNotes?: (
    updater: DaywellNote[] | ((prev: DaywellNote[]) => DaywellNote[])
  ) => void;
  onToggleTask?: (taskId: string) => void;
  onNavigateToTask?: (taskId: string) => void;
  onNavigateToNote?: (noteId: string) => void;
  onEventsChange?: (events: CalendarEvent[]) => void;
  requestedFocusDate?: { dateStr: string; eventId?: string; nonce: number } | null;
  dailyRhythmDays?: DailyRhythmDayRecord[];
  onRequestQuickCapture?: () => void;
  layoutMode?: 'auto' | 'compact';
}

const CATEGORY_COLORS: Record<string, { label: string; badgeClass: string }> = {
  work: {
    label: 'Work',
    badgeClass: 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] border-[var(--dw-primary)]/20',
  },
  personal: {
    label: 'Personal',
    badgeClass: 'bg-[var(--dw-info-container)] text-[var(--dw-on-info-container)] border-[var(--dw-info)]/25',
  },
  finance: {
    label: 'Finance',
    badgeClass: 'bg-[var(--dw-warning-container)] text-[var(--dw-on-warning-container)] border-[var(--dw-warning)]/25',
  },
  health: {
    label: 'Health',
    badgeClass: 'bg-[var(--dw-expense-container)] text-[var(--dw-on-expense-container)] border-[var(--dw-expense)]/25',
  },
  family: {
    label: 'Family',
    badgeClass: 'bg-[var(--dw-transfer-container)] text-[var(--dw-on-transfer-container)] border-[var(--dw-transfer)]/25',
  },
};

function getCategoryBadgeStyle(category: string): { label: string; badgeClass: string } {
  const normalized = normalizeCalendarCategoryKey(category);
  if (CATEGORY_COLORS[normalized]) {
    return CATEGORY_COLORS[normalized];
  }
  return {
    label: formatCalendarCategoryLabel(category),
    badgeClass: CATEGORY_COLORS.personal.badgeClass,
  };
}

function getRhythmCellIndicator(
  inspection: DailyRhythmCalendarDayInspection,
  isSelected: boolean
): { glyph: string; className: string; label: string } | null {
  switch (inspection.calendarStatus) {
    case 'complete':
      return {
        glyph: '✓',
        className: isSelected
          ? 'text-[var(--dw-on-primary)]'
          : 'text-[var(--dw-income)]',
        label: 'Complete',
      };
    case 'partial':
      return {
        glyph: '◐',
        className: isSelected
          ? 'text-[var(--dw-on-primary)]'
          : 'text-[var(--dw-warning)]',
        label: 'In progress',
      };
    case 'freeze_protected':
      return {
        glyph: inspection.isProvisionalFreeze ? '❄?' : '❄',
        className: isSelected
          ? 'text-[var(--dw-on-primary)]'
          : 'text-[var(--dw-info)]',
        label: inspection.isProvisionalFreeze
          ? 'Freeze provisional'
          : 'Freeze protected',
      };
    case 'missed':
      return {
        glyph: '✕',
        className: isSelected
          ? 'text-[var(--dw-on-primary)]'
          : 'text-[var(--dw-expense)]',
        label: 'Missed',
      };
    case 'untouched':
      if (inspection.isToday) return null;
      return {
        glyph: '✕',
        className: isSelected
          ? 'text-[var(--dw-on-primary)]'
          : 'text-[var(--dw-expense)]',
        label: 'Untouched',
      };
    case 'unrecorded':
    default:
      return null;
  }
}

export function DaywellCalendarModule({
  tasks = [],
  notes: controlledNotes,
  onUpdateNotes,
  onToggleTask,
  onNavigateToTask,
  onNavigateToNote,
  onEventsChange,
  requestedFocusDate,
  dailyRhythmDays = [],
  layoutMode = 'auto',
}: DaywellCalendarModuleProps) {
  const moduleContainerRef = useRef<HTMLDivElement | null>(null);
  const [containerWidth, setContainerWidth] = useState<number>(() =>
    typeof window !== 'undefined' ? window.innerWidth : 0
  );

  useEffect(() => {
    if (layoutMode === 'compact') {
      return;
    }
    const element = moduleContainerRef.current;
    const measure = () => {
      if (!element) {
        if (typeof window !== 'undefined') {
          setContainerWidth(window.innerWidth);
        }
        return;
      }
      const nextWidth = Math.round(
        element.getBoundingClientRect().width || element.clientWidth || 0
      );
      if (nextWidth > 0) {
        setContainerWidth((prev) => (prev === nextWidth ? prev : nextWidth));
      }
    };

    measure();

    let resizeObserver: ResizeObserver | null = null;
    if (element && typeof ResizeObserver !== 'undefined') {
      resizeObserver = new ResizeObserver(() => measure());
      resizeObserver.observe(element);
    }

    if (typeof window !== 'undefined') {
      window.addEventListener('resize', measure);
    }

    return () => {
      resizeObserver?.disconnect();
      if (typeof window !== 'undefined') {
        window.removeEventListener('resize', measure);
      }
    };
  }, [layoutMode]);

  const isWideWeekLayout =
    layoutMode !== 'compact' &&
    containerWidth >= SHARED_DESIGN_TOKENS.breakpoints.expanded;

  const [viewMode, setViewMode] = useState<'month' | 'week' | 'day' | 'agenda'>('month');
  const [primarySystem, setPrimarySystem] = useState<CalendarSystem>('gregorian');
  const primarySystemRef = useRef<CalendarSystem>(primarySystem);
  primarySystemRef.current = primarySystem;
  const [currentDate, setCurrentDate] = useState<CalendarDate>(() =>
    normalizeMonthAnchor(CalendarDate.today(), 'gregorian')
  );
  const [selectedDateStr, setSelectedDateStr] = useState<string>(() => CalendarDate.today().toIsoString());
  const [highlightedEventId, setHighlightedEventId] = useState<string | null>(null);
  const [isJumpPickerOpen, setIsJumpPickerOpen] = useState(false);
  const [jumpYear, setJumpYear] = useState<number>(() =>
    getMonthCoordinatesForSystem(CalendarDate.today(), 'gregorian').year
  );

  useEffect(() => {
    if (!requestedFocusDate?.dateStr) return;
    const parsed = CalendarDate.tryParse(requestedFocusDate.dateStr);
    if (!parsed) return;
    setCurrentDate(normalizeMonthAnchor(parsed, primarySystemRef.current));
    setSelectedDateStr(parsed.toIsoString());
    setHighlightedEventId(requestedFocusDate.eventId ?? null);
    setViewMode((prev) => (prev === 'agenda' ? 'month' : prev));
  }, [requestedFocusDate?.nonce, requestedFocusDate?.dateStr, requestedFocusDate?.eventId]);

  const [internalNotes, setInternalNotes] = useState<DaywellNote[]>(() =>
    notesService.loadNotes()
  );

  useEffect(() => {
    if (typeof window === 'undefined' || controlledNotes !== undefined) return;
    const handleNotesSync = () => {
      setInternalNotes(notesService.loadNotes());
    };
    window.addEventListener(SharedStateBridge.SYNC_EVENT_NAME, handleNotesSync);
    return () =>
      window.removeEventListener(
        SharedStateBridge.SYNC_EVENT_NAME,
        handleNotesSync
      );
  }, [controlledNotes]);

  const effectiveNotes = controlledNotes ?? internalNotes;
  const notesRef = useRef<DaywellNote[]>(effectiveNotes);
  notesRef.current = effectiveNotes;

  const applyNotesUpdate = (
    updater: DaywellNote[] | ((prev: DaywellNote[]) => DaywellNote[])
  ) => {
    if (onUpdateNotes) {
      onUpdateNotes(updater);
    } else {
      setInternalNotes((prev) => {
        const nextRaw = typeof updater === 'function' ? updater(prev) : updater;
        return notesService.saveNotes(nextRaw, { emitSync: true });
      });
    }
  };

  const [events, setEvents] = useState<CalendarEvent[]>(() =>
    calendarService.loadEvents()
  );
  const eventsRef = useRef<CalendarEvent[]>(events);
  eventsRef.current = events;
  const tasksRef = useRef(tasks);
  tasksRef.current = tasks;

  useEffect(() => {
    if (typeof window === 'undefined') return;
    const handleCalendarSync = (event: Event) => {
      const detail =
        event instanceof CustomEvent &&
        event.detail &&
        typeof event.detail === 'object'
          ? (event.detail as Record<string, unknown>)
          : null;
      if (detail?.source === 'calendar_module') return;
      setEvents(calendarService.loadEvents());
    };
    window.addEventListener(SharedStateBridge.SYNC_EVENT_NAME, handleCalendarSync);
    return () =>
      window.removeEventListener(
        SharedStateBridge.SYNC_EVENT_NAME,
        handleCalendarSync
      );
  }, []);

  const commitEvents = (nextEvents: CalendarEvent[]) => {
    const persisted = calendarService.saveEvents(nextEvents, {
      source: 'calendar_module',
    });
    setEvents(persisted);
    onEventsChange?.(persisted);
  };

  const [searchQuery, setSearchQuery] = useState('');
  const [categoryFilter, setCategoryFilter] = useState<string>('all');
  const [agendaAnchorDate, setAgendaAnchorDate] = useState<CalendarDate>(() =>
    CalendarDate.today()
  );

  const categoryFilterOptions = useMemo(
    () => buildCalendarCategoryFilterOptions(events),
    [events]
  );

  const effectiveCategoryFilter = useMemo(() => {
    if (categoryFilter === 'all') return 'all';
    const normalized = normalizeCalendarCategoryKey(categoryFilter);
    return categoryFilterOptions.some((opt) => opt.key === normalized)
      ? normalized
      : 'all';
  }, [categoryFilter, categoryFilterOptions]);

  const [isModalOpen, setIsModalOpen] = useState(false);
  const [editingEventId, setEditingEventId] = useState<string | null>(null);
  const [formTitle, setFormTitle] = useState('');
  const [formNotes, setFormNotes] = useState('');
  const [formDate, setFormDate] = useState(selectedDateStr);
  const [formEndDate, setFormEndDate] = useState('');
  const [formStartTime, setFormStartTime] = useState('10:00');
  const [formEndTime, setFormEndTime] = useState('11:00');
  const [formIsAllDay, setFormIsAllDay] = useState(false);
  const [formCategory, setFormCategory] = useState<string>('personal');
  const [formLocation, setFormLocation] = useState('');
  const [formRecurrence, setFormRecurrence] = useState<SharedCalendarRecurrence>('none');
  const [formHasReminder, setFormHasReminder] = useState(true);

  const [formErrors, setFormErrors] = useState<Record<string, string>>({});
  const [showEventMoreDetails, setShowEventMoreDetails] = useState(false);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [showUnsavedPrompt, setShowUnsavedPrompt] = useState(false);
  const [initialEventValues, setInitialEventValues] = useState<Record<string, unknown> | null>(null);
  const pendingPostDiscardActionRef = useRef<(() => void) | null>(null);
  const titleInputRef = useRef<HTMLInputElement>(null);

  const [undoToast, setUndoToast] = useState<{ message: string; undoAction: () => void } | null>(null);

  const triggerUndo = (message: string, undoAction: () => void) => {
    setUndoToast({ message, undoAction });
    setTimeout(() => {
      setUndoToast((cur) => (cur?.message === message ? null : cur));
    }, 5000);
  };

  const selectedCalendarDate = useMemo(
    () => CalendarDate.tryParse(selectedDateStr) ?? CalendarDate.today(),
    [selectedDateStr]
  );

  const dailyRhythmSummary = useMemo(
    () => evaluateDailyRhythmTimeline(dailyRhythmDays),
    [dailyRhythmDays]
  );
  const selectedDailyRhythm = useMemo(
    () =>
      describeDailyRhythmCalendarDay({
        dateIso: selectedCalendarDate.toIsoString(),
        timelineSummary: dailyRhythmSummary,
      }),
    [selectedCalendarDate, dailyRhythmSummary]
  );

  const handleChangePrimarySystem = (nextSystem: CalendarSystem) => {
    if (nextSystem === primarySystem) return;
    setPrimarySystem(nextSystem);
    setCurrentDate(normalizeMonthAnchor(selectedCalendarDate, nextSystem));
    setJumpYear(getMonthCoordinatesForSystem(selectedCalendarDate, nextSystem).year);
    setIsJumpPickerOpen(false);
  };

  const navigateMonth = (direction: number) => {
    setCurrentDate((prev) => stepMonthAnchor(prev, primarySystem, direction));
  };

  const stepWeek = (deltaWeeks: number) => {
    const next = stepWeekDate(selectedCalendarDate, deltaWeeks);
    setSelectedDateStr(next.toIsoString());
    setCurrentDate(normalizeMonthAnchor(next, primarySystem));
  };

  const stepDay = (deltaDays: number) => {
    const next = selectedCalendarDate.addDays(deltaDays);
    setSelectedDateStr(next.toIsoString());
    setCurrentDate(normalizeMonthAnchor(next, primarySystem));
  };

  const jumpToToday = () => {
    const today = CalendarDate.today();
    setCurrentDate(normalizeMonthAnchor(today, primarySystem));
    setSelectedDateStr(today.toIsoString());
    setAgendaAnchorDate(today);
    setIsJumpPickerOpen(false);
  };

  const openJumpPicker = () => {
    const coords = getMonthCoordinatesForSystem(currentDate, primarySystem);
    setJumpYear(coords.year);
    setIsJumpPickerOpen((prev) => !prev);
  };

  const handleSelectJumpMonth = (targetMonth: number) => {
    const resolved = resolveDateForMonthJump({
      currentSelectedDate: selectedCalendarDate,
      system: primarySystem,
      targetYear: jumpYear,
      targetMonth,
    });
    setSelectedDateStr(resolved.toIsoString());
    setCurrentDate(normalizeMonthAnchor(resolved, primarySystem));
    setIsJumpPickerOpen(false);
  };

  const monthGrid = useMemo(
    () => buildCalendarMonthGrid(currentDate, primarySystem),
    [currentDate, primarySystem]
  );

  const monthPickerOptions = useMemo(
    () => buildMonthPickerOptions(primarySystem, jumpYear),
    [primarySystem, jumpYear]
  );

  const weekDates = useMemo(
    () => buildWeekDates(selectedCalendarDate),
    [selectedCalendarDate]
  );

  const monthTaskOccurrences = useMemo(() => {
    if (monthGrid.cells.length === 0) return [];
    const first = monthGrid.cells[0].date;
    const last = monthGrid.cells[monthGrid.cells.length - 1].date;
    const minDate = selectedCalendarDate.isBefore(first) ? selectedCalendarDate : first;
    const maxDate = selectedCalendarDate.isAfter(last) ? selectedCalendarDate : last;
    return projectTasksForDateRange(tasks, minDate.toIsoString(), maxDate.toIsoString());
  }, [tasks, monthGrid, selectedCalendarDate]);

  const weekTaskOccurrences = useMemo(() => {
    if (weekDates.length === 0) return [];
    return projectTasksForDateRange(
      tasks,
      weekDates[0].toIsoString(),
      weekDates[weekDates.length - 1].toIsoString()
    );
  }, [tasks, weekDates]);

  const monthDays = useMemo(() => {
    return monthGrid.cells.map((cell) => {
      const dateStr = cell.date.toIsoString();
      const indicators = filterCalendarEventsForMonthCell(
        events,
        cell.date,
        effectiveCategoryFilter
      );
      const dayTasks = monthTaskOccurrences.filter((t) => t.occurrenceDate === dateStr);
      const hasStoredTasks = dayTasks.some((t) => !t.isProjectedOccurrence);
      const hasProjectedTasks = dayTasks.some((t) => t.isProjectedOccurrence);
      const rhythm = describeDailyRhythmCalendarDay({
        dateIso: dateStr,
        timelineSummary: dailyRhythmSummary,
      });
      return {
        dateStr,
        systemDay: cell.systemDay,
        secondaryLabel:
          cell.secondaryDay === 1
            ? `${cell.secondaryShortMonth} ${cell.secondaryDay}`
            : `${cell.secondaryDay}`,
        isCurrentMonth: cell.isCurrentMonth,
        ethiopian: cell.ethiopian,
        hasEvents: indicators.hasEvents,
        hasSingleDayEvents: indicators.hasSingleDayEvents,
        hasMultiDayEvents: indicators.hasMultiDayEvents,
        multiDayContinuesFromPrev: indicators.multiDayContinuesFromPrev,
        multiDayContinuesToNext: indicators.multiDayContinuesToNext,
        hasTasks: dayTasks.length > 0,
        hasStoredTasks,
        hasProjectedTasks,
        eventCount: indicators.events.length + dayTasks.length,
        rhythm,
      };
    });
  }, [monthGrid, events, effectiveCategoryFilter, monthTaskOccurrences, dailyRhythmSummary]);

  const effectiveSearchQuery = viewMode === 'agenda' ? searchQuery : '';

  const selectedDayItems = useMemo(() => {
    const split = groupEventsForDaySplit(
      events,
      selectedCalendarDate,
      effectiveCategoryFilter,
      effectiveSearchQuery
    );
    const dayEvents = [...split.allDayEvents, ...split.timedEvents];
    const occSource = viewMode === 'week' ? weekTaskOccurrences : monthTaskOccurrences;
    let dayTasks = occSource.filter(
      (t) => t.occurrenceDate === selectedDateStr
    );

    if (effectiveSearchQuery.trim()) {
      const q = effectiveSearchQuery.toLowerCase();
      dayTasks = dayTasks.filter(
        (t) =>
          t.task.title.toLowerCase().includes(q) ||
          (t.task.projectName && t.task.projectName.toLowerCase().includes(q)) ||
          (t.recurrenceSummary && t.recurrenceSummary.toLowerCase().includes(q))
      );
    }

    return {
      events: dayEvents,
      allDayEvents: split.allDayEvents,
      timedEvents: split.timedEvents,
      tasks: dayTasks,
    };
  }, [
    events,
    viewMode,
    weekTaskOccurrences,
    monthTaskOccurrences,
    selectedCalendarDate,
    selectedDateStr,
    effectiveSearchQuery,
    effectiveCategoryFilter,
  ]);

  const agendaRange = useMemo(
    () => buildAgendaWindowRange(agendaAnchorDate, AGENDA_HORIZON_DAYS),
    [agendaAnchorDate]
  );

  const agendaTimeline = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    const eventResult = filterCalendarEventsForAgenda({
      events,
      range: agendaRange,
      categoryFilter: effectiveCategoryFilter,
      searchQuery,
    });

    let agendaTasks = projectTasksForDateRange(
      tasks,
      agendaRange.start.toIsoString(),
      agendaRange.end.toIsoString()
    );
    if (q) {
      agendaTasks = agendaTasks.filter(
        (t) =>
          t.task.title.toLowerCase().includes(q) ||
          (t.task.projectName && t.task.projectName.toLowerCase().includes(q)) ||
          (t.recurrenceSummary && t.recurrenceSummary.toLowerCase().includes(q))
      );
    }

    type AgendaEntry =
      | {
          kind: 'event';
          sortDate: string;
          sortTime: string;
          event: CalendarEvent;
          continuesFromBeforeWindow: boolean;
        }
      | {
          kind: 'task';
          sortDate: string;
          sortTime: string;
          occurrence: TaskCalendarOccurrence<CalendarTaskRef>;
        };

    const combined: AgendaEntry[] = [
      ...eventResult.inRange.map((entry) => ({
        kind: 'event' as const,
        sortDate: entry.effectiveSortDate,
        sortTime: entry.event.isAllDay ? '00:00' : entry.event.startTime || '00:00',
        event: entry.event,
        continuesFromBeforeWindow: entry.continuesFromBeforeWindow,
      })),
      ...agendaTasks.map((occ) => ({
        kind: 'task' as const,
        sortDate: occ.occurrenceDate,
        sortTime: occ.scheduledTime || '23:59',
        occurrence: occ,
      })),
    ];

    combined.sort((a, b) => {
      const dateCmp = a.sortDate.localeCompare(b.sortDate);
      if (dateCmp !== 0) return dateCmp;
      if (a.kind !== b.kind) return a.kind === 'event' ? -1 : 1;
      return a.sortTime.localeCompare(b.sortTime);
    });

    return {
      entries: combined,
      earlierCount: eventResult.earlierCount,
      laterCount: eventResult.laterCount,
      latestEarlierDate: eventResult.latestEarlierDate,
      earliestLaterDate: eventResult.earliestLaterDate,
    };
  }, [events, tasks, agendaRange, searchQuery, effectiveCategoryFilter]);

  const getCurrentEventValues = () => ({
    title: formTitle,
    notes: formNotes,
    date: formDate,
    endDate: formEndDate,
    startTime: formStartTime,
    endTime: formEndTime,
    isAllDay: formIsAllDay,
    category: formCategory,
    location: formLocation,
    recurrence: formRecurrence,
    hasReminder: formHasReminder,
  });

  const handleAttemptClose = () => {
    if (initialEventValues && isFormDirty(initialEventValues, getCurrentEventValues())) {
      pendingPostDiscardActionRef.current = null;
      setShowUnsavedPrompt(true);
    } else {
      pendingPostDiscardActionRef.current = null;
      setIsModalOpen(false);
      setFormErrors({});
    }
  };

  const runAfterUnsavedCheck = (action: () => void) => {
    if (initialEventValues && isFormDirty(initialEventValues, getCurrentEventValues())) {
      pendingPostDiscardActionRef.current = action;
      setShowUnsavedPrompt(true);
    } else {
      pendingPostDiscardActionRef.current = null;
      setIsModalOpen(false);
      setFormErrors({});
      action();
    }
  };

  const handleOpenCreate = (dateOverride?: string) => {
    const targetDateStr =
      typeof dateOverride === 'string' && dateOverride.trim()
        ? dateOverride
        : selectedDateStr;
    setEditingEventId(null);
    setFormTitle('');
    setFormNotes('');
    setFormDate(targetDateStr);
    setFormEndDate('');
    setFormStartTime('10:00');
    setFormEndTime('11:00');
    setFormIsAllDay(false);
    setFormCategory('personal');
    setFormLocation('');
    setFormRecurrence('none');
    setFormHasReminder(true);
    setFormErrors({});
    setShowEventMoreDetails(false);
    setIsSubmitting(false);

    setInitialEventValues({
      title: '',
      notes: '',
      date: targetDateStr,
      endDate: '',
      startTime: '10:00',
      endTime: '11:00',
      isAllDay: false,
      category: 'personal',
      location: '',
      recurrence: 'none',
      hasReminder: true,
    });

    setIsModalOpen(true);
    setTimeout(() => {
      titleInputRef.current?.focus();
    }, 60);
  };

  const handleOpenEdit = (event: CalendarEvent) => {
    setEditingEventId(event.id);
    setFormTitle(event.title);
    setFormNotes(event.notes || '');
    setFormDate(event.date);
    setFormEndDate(event.endDate || '');
    setFormStartTime(event.startTime || '10:00');
    setFormEndTime(event.endTime || '11:00');
    setFormIsAllDay(event.isAllDay);
    setFormCategory(event.category);
    setFormLocation(event.location || '');
    setFormRecurrence(event.recurrence || 'none');
    setFormHasReminder(event.hasReminder);
    setFormErrors({});
    setShowEventMoreDetails(
      Boolean(
        (event.notes && event.notes.trim()) ||
          (event.endDate && event.endDate.trim()) ||
          (event.location && event.location.trim()) ||
          (event.recurrence && event.recurrence !== 'none')
      )
    );
    setIsSubmitting(false);

    setInitialEventValues({
      title: event.title,
      notes: event.notes || '',
      date: event.date,
      endDate: event.endDate || '',
      startTime: event.startTime || '10:00',
      endTime: event.endTime || '11:00',
      isAllDay: event.isAllDay,
      category: event.category,
      location: event.location || '',
      recurrence: event.recurrence || 'none',
      hasReminder: event.hasReminder,
    });

    setIsModalOpen(true);
    setTimeout(() => {
      titleInputRef.current?.focus();
    }, 60);
  };

  const handleSaveEvent = (e: React.FormEvent) => {
    e.preventDefault();

    const normalizedEndDate = formEndDate.trim() && formEndDate.trim() !== formDate ? formEndDate.trim() : undefined;
    const validation = validateCalendarEventForm({
      title: formTitle,
      date: formDate,
      endDate: normalizedEndDate,
      isAllDay: formIsAllDay,
      startTime: formStartTime,
      endTime: formEndTime,
      location: formLocation,
    });

    if (!validation.isValid) {
      setFormErrors(validation.errors);
      if (validation.errors.endDate) {
        setShowEventMoreDetails(true);
      }
      if (validation.errors.title) {
        titleInputRef.current?.focus();
      }
      return;
    }

    if (isSubmitting) return;
    setIsSubmitting(true);

    const previousEvents = [...events];

    if (editingEventId) {
      const existing = events.find((ev) => ev.id === editingEventId);
      const updated = calendarService.updateEvent(
        {
          id: editingEventId,
          title: formTitle.trim(),
          notes: formNotes.trim() || undefined,
          date: formDate,
          endDate: normalizedEndDate,
          startTime: formIsAllDay ? undefined : formStartTime,
          endTime: formIsAllDay ? undefined : formEndTime,
          isAllDay: formIsAllDay,
          category: formCategory,
          colorHex:
            existing?.colorHex ?? SHARED_DESIGN_TOKENS.colors.primary.emerald,
          location: formLocation.trim() || undefined,
          recurrence: formRecurrence,
          hasReminder: formHasReminder,
          createdAt: existing?.createdAt,
        },
        { source: 'calendar_module' }
      );
      const nextEvents = calendarService.loadEvents();
      setEvents(nextEvents);
      onEventsChange?.(nextEvents);
      setIsSubmitting(false);
      setIsModalOpen(false);
      setFormErrors({});
      if (updated) {
        triggerUndo('Event updated', () => commitEvents(previousEvents));
      }
    } else {
      const created = calendarService.createEvent(
        {
          title: formTitle.trim(),
          notes: formNotes.trim() || undefined,
          date: formDate,
          endDate: normalizedEndDate,
          startTime: formIsAllDay ? undefined : formStartTime,
          endTime: formIsAllDay ? undefined : formEndTime,
          isAllDay: formIsAllDay,
          category: formCategory,
          colorHex:
            formCategory === 'work'
              ? SHARED_DESIGN_TOKENS.colors.primary.emerald
              : formCategory === 'finance'
              ? SHARED_DESIGN_TOKENS.colors.semantic.warning
              : SHARED_DESIGN_TOKENS.colors.semantic.info,
          location: formLocation.trim() || undefined,
          recurrence: formRecurrence,
          hasReminder: formHasReminder,
        },
        { source: 'calendar_module' }
      );
      const nextEvents = calendarService.loadEvents();
      setEvents(nextEvents);
      onEventsChange?.(nextEvents);
      setSelectedDateStr(formDate);
      const createdDate = CalendarDate.tryParse(formDate);
      if (createdDate) {
        setCurrentDate(normalizeMonthAnchor(createdDate, primarySystem));
      }
      setIsSubmitting(false);
      setIsModalOpen(false);
      setFormErrors({});
      triggerUndo(`Added "${created.title}"`, () => commitEvents(previousEvents));
    }
  };

  const handleDeleteEvent = (id: string) => {
    const previous = [...events];
    const previousNotes = [...notesRef.current];
    const target = events.find((e) => e.id === id);
    const unlinkRes = unlinkNotesForDeletedCalendarEvent(previousNotes, id);
    if (unlinkRes.unlinkedCount > 0) {
      applyNotesUpdate(unlinkRes.notes);
    }
    const remaining = calendarService.deleteEvent(id, {
      source: 'calendar_module',
    });
    setEvents(remaining);
    onEventsChange?.(remaining);
    if (highlightedEventId === id) {
      setHighlightedEventId(null);
    }
    setIsModalOpen(false);
    triggerUndo(`Deleted "${target?.title || 'event'}"`, () => {
      commitEvents(previous);
      if (unlinkRes.unlinkedCount > 0) {
        applyNotesUpdate((cur) => {
          let next = cur;
          for (const nid of unlinkRes.unlinkedNoteIds) {
            const relinked = linkNoteToCalendarEvent(
              next,
              nid,
              id,
              undefined,
              { allowReassign: false }
            );
            if (relinked.ok) {
              next = relinked.notes;
            }
          }
          return next;
        });
      }
    });
  };

  const todayIsoStr = CalendarDate.today().toIsoString();
  const isToday = (dateStr: string) => dateStr === todayIsoStr;
  const isSelected = (dateStr: string) => dateStr === selectedDateStr;

  const secondarySystem: CalendarSystem =
    primarySystem === 'gregorian' ? 'ethiopian' : 'gregorian';

  const renderEventCard = (ev: CalendarEvent, forDate: CalendarDate) => {
    const color = getCategoryBadgeStyle(ev.category);
    const multiDay = describeMultiDayEvent(ev, forDate);
    const linkedNotesCount = countNotesLinkedToCalendarEvent(
      effectiveNotes,
      ev.id
    );
    const isHighlighted = highlightedEventId === ev.id;
    return (
      <DaywellCard
        key={ev.id}
        radius="lg"
        padding="sm"
        onClick={() => handleOpenEdit(ev)}
        className={`hover:border-[var(--dw-primary)]/40 flex items-start justify-between gap-3 group ${
          multiDay.isMultiDay
            ? 'border-l-4 border-l-[var(--dw-primary)]'
            : ''
        } ${
          isHighlighted
            ? 'border-[var(--dw-primary)] ring-2 ring-[var(--dw-primary)]/20'
            : ''
        }`}
      >
        <div className="flex items-start gap-3">
          <div className="w-2.5 h-2.5 rounded-full mt-1.5 shrink-0" style={{ backgroundColor: ev.colorHex }} />
          <div className="space-y-1">
            <div className="flex items-center flex-wrap gap-2">
              <h4 className="text-xs font-bold text-[var(--dw-text-primary)] group-hover:text-[var(--dw-primary)] transition-colors">
                {ev.title}
              </h4>
              <span className={`text-[10px] font-bold px-2 py-0.5 rounded-[var(--dw-radius-sm)] border ${color.badgeClass}`}>
                {color.label}
              </span>
              {multiDay.isMultiDay && (
                <DaywellStatusBadge
                  tone="info"
                  showIcon={false}
                  label={
                    multiDay.dayProgressLabel ??
                    `${multiDay.spanDays}-day span`
                  }
                />
              )}
            </div>
            {ev.notes && (
              <p className="text-[11px] text-[var(--dw-text-secondary)] leading-snug">
                {ev.notes}
              </p>
            )}
            <div className="flex items-center flex-wrap gap-3 text-[10px] text-[var(--dw-text-muted)] pt-0.5">
              <span className="flex items-center gap-1 font-semibold text-[var(--dw-text-secondary)]">
                <Clock className="w-3 h-3 text-[var(--dw-text-muted)]" />
                {multiDay.contextTimeLabel}
              </span>
              {multiDay.isMultiDay && (
                <span className="flex items-center gap-1 font-medium text-[var(--dw-primary)]">
                  <CalendarDays className="w-3 h-3" />
                  {multiDay.dateSpanLabel}
                </span>
              )}
              {ev.location && (
                <span className="flex items-center gap-1">
                  <MapPin className="w-3 h-3" />
                  {ev.location}
                </span>
              )}
              {ev.recurrence && ev.recurrence !== 'none' && (
                <span className="flex items-center gap-1 text-[var(--dw-success)]">
                  <Repeat className="w-3 h-3" />
                  {ev.recurrence}
                </span>
              )}
              {ev.hasReminder && (
                <span className="inline-flex items-center gap-1 font-medium text-[var(--dw-primary)]">
                  <Bell className="w-3 h-3" />
                  Reminder
                </span>
              )}
              {linkedNotesCount > 0 && (
                <span className="inline-flex items-center gap-1 font-medium text-[var(--dw-primary)]">
                  <NotebookPen className="w-3 h-3" />
                  {linkedNotesCount}{' '}
                  {linkedNotesCount === 1 ? 'note' : 'notes'}
                </span>
              )}
            </div>
          </div>
        </div>
        <DaywellIconButton
          label={`Delete ${ev.title}`}
          size="compact"
          tone="danger"
          onClick={(e) => {
            e.stopPropagation();
            handleDeleteEvent(ev.id);
          }}
          icon={<Trash2 className="w-3.5 h-3.5" />}
        />
      </DaywellCard>
    );
  };

  const renderSelectedDayTaskCard = (
    occ: TaskCalendarOccurrence<CalendarTaskRef>
  ) => {
    const badgeLabel =
      occ.kind === 'due_and_scheduled'
        ? 'Scheduled & Due'
        : occ.kind === 'scheduled'
        ? 'Scheduled Task'
        : occ.kind === 'recurring_preview'
        ? 'Upcoming Recurrence'
        : 'Task Deadline';
    const badgeTone =
      occ.kind === 'scheduled'
        ? 'transfer'
        : occ.kind === 'due'
        ? 'warning'
        : occ.kind === 'recurring_preview'
        ? 'neutral'
        : 'info';

    return (
      <div
        key={occ.id}
        onClick={() => {
          if (onNavigateToTask) {
            onNavigateToTask(occ.sourceTaskId);
          } else if (!occ.isProjectedOccurrence && onToggleTask) {
            onToggleTask(occ.sourceTaskId);
          }
        }}
        className={`p-2.5 rounded-[var(--dw-radius-lg)] flex items-center justify-between gap-3 cursor-pointer transition-all border ${
          occ.isProjectedOccurrence
            ? 'bg-[var(--dw-surface-subtle)] border-dashed border-[var(--dw-border)] hover:border-[var(--dw-primary)]/40'
            : 'bg-[var(--dw-info-container)] border-[var(--dw-info)]/25 hover:border-[var(--dw-primary)]/45'
        }`}
      >
        <div className="flex items-start gap-2.5 min-w-0 flex-1">
          {occ.isProjectedOccurrence ? (
            <span
              aria-label={`Projected recurring occurrence for ${occ.task.title}`}
              className="mt-0.5 text-[var(--dw-transfer)] shrink-0"
            >
              <Repeat className="w-4 h-4" />
            </span>
          ) : (
            <button
              type="button"
              aria-label={
                occ.completed
                  ? `Reopen ${occ.task.title}`
                  : `Complete ${occ.task.title}`
              }
              onClick={(e) => {
                e.stopPropagation();
                onToggleTask && onToggleTask(occ.sourceTaskId);
              }}
              className="mt-0.5 text-[var(--dw-info)] cursor-pointer shrink-0"
            >
              {occ.completed ? (
                <CheckCircle2 className="w-4 h-4" />
              ) : (
                <Circle className="w-4 h-4" />
              )}
            </button>
          )}
          <div className="min-w-0 space-y-0.5">
            <span
              className={`text-xs font-semibold block truncate ${
                occ.completed
                  ? 'line-through text-[var(--dw-text-disabled)]'
                  : occ.isProjectedOccurrence
                  ? 'text-[var(--dw-text-primary)]'
                  : 'text-[var(--dw-on-info-container)]'
              }`}
            >
              {occ.task.title}
            </span>
            <div className="flex items-center flex-wrap gap-2 text-[10px] text-[var(--dw-text-secondary)]">
              {occ.scheduledTime && (
                <span className="inline-flex items-center gap-1 font-semibold">
                  <Clock className="w-2.5 h-2.5" />
                  {occ.scheduledTime}
                  {occ.estimatedDurationMinutes
                    ? ` · ${occ.estimatedDurationMinutes}m`
                    : ''}
                </span>
              )}
              {occ.companionDueDate && (
                <span>Due {occ.companionDueDate}</span>
              )}
              {occ.companionScheduledDate && (
                <span>Scheduled {occ.companionScheduledDate}</span>
              )}
              {occ.task.projectName && (
                <span className="text-[var(--dw-text-muted)]">
                  {occ.task.projectName}
                </span>
              )}
              {occ.recurrenceSummary && (
                <span className="inline-flex items-center gap-1">
                  <Repeat className="w-2.5 h-2.5 text-[var(--dw-info)]" />
                  {occ.recurrenceSummary}
                  {occ.isProjectedOccurrence &&
                  occ.isCompletionBasedRecurrence
                    ? ' (est.)'
                    : ''}
                </span>
              )}
            </div>
          </div>
        </div>
        <DaywellStatusBadge
          tone={badgeTone}
          showIcon={false}
          label={badgeLabel}
        />
      </div>
    );
  };

  return (
    <div ref={moduleContainerRef} className="space-y-4">
      {/* Undo Toast */}
      {undoToast && (
        <div
          role="status"
          aria-live="polite"
          className="fixed bottom-20 left-1/2 -translate-x-1/2 z-50 flex items-center gap-3 px-4 py-2.5 bg-[var(--dw-elevated)] text-[var(--dw-text-primary)] border border-[var(--dw-border)] text-xs rounded-[var(--dw-radius-lg)] shadow-xl"
        >
          <span>{undoToast.message}</span>
          <DaywellButton
            label="Undo"
            variant="text"
            size="compact"
            onClick={() => {
              undoToast.undoAction();
              setUndoToast(null);
            }}
            className="uppercase tracking-wider"
          />
        </div>
      )}

      {/* Compact Calendar Header */}
      <div className="space-y-2.5 pt-1">
        <div className="flex items-start justify-between gap-2">
          <div className="min-w-0">
            <div className="flex items-center flex-wrap gap-1.5">
              <button
                type="button"
                onClick={openJumpPicker}
                aria-expanded={isJumpPickerOpen}
                aria-label="Jump to month and year"
                className="dw-type-display text-[var(--dw-text-primary)] inline-flex items-center gap-1 rounded-[var(--dw-radius-md)] hover:text-[var(--dw-primary)] transition-colors cursor-pointer text-left"
              >
                <span>{formatMonthHeaderPrimary(monthGrid)}</span>
                <ChevronDown
                  className={`w-4 h-4 text-[var(--dw-primary)] transition-transform ${
                    isJumpPickerOpen ? 'rotate-180' : ''
                  }`}
                />
              </button>
              <DaywellStatusBadge
                tone="info"
                showIcon={false}
                label={formatMonthHeaderSecondaryBadge(monthGrid)}
                className="!bg-[var(--dw-primary-container)] !text-[var(--dw-on-primary-container)] !border-[var(--dw-primary)]/20"
              />
              {primarySystem === 'ethiopian' && (
                <DaywellStatusBadge
                  tone="success"
                  showIcon={false}
                  label={`${monthGrid.amharicMonthName} ${monthGrid.year} ዓ.ም`}
                />
              )}
            </div>
            <div className="mt-0.5 flex items-center gap-1.5 text-xs text-[var(--dw-text-muted)] truncate">
              <CalendarIcon className="w-3.5 h-3.5 text-[var(--dw-primary)] shrink-0" />
              <span className="truncate">
                Selected:{' '}
                <strong className="font-semibold text-[var(--dw-text-secondary)]">
                  {SharedDateFormatter.formatDual(selectedCalendarDate)}
                </strong>
              </span>
            </div>
          </div>

          <div className="flex items-center gap-1 shrink-0">
            <DaywellIconButton
              label="Previous Month"
              size="compact"
              tone="muted"
              onClick={() => navigateMonth(-1)}
              icon={<ChevronLeft className="w-4 h-4" />}
            />
            <DaywellButton
              label="Today"
              variant="tonal"
              size="compact"
              onClick={jumpToToday}
            />
            <DaywellIconButton
              label="Next Month"
              size="compact"
              tone="muted"
              onClick={() => navigateMonth(1)}
              icon={<ChevronRight className="w-4 h-4" />}
            />
            <DaywellIconButton
              label="Create Event"
              tone="primary"
              onClick={() => handleOpenCreate()}
              icon={<Plus className="w-5 h-5 stroke-[2.5]" />}
              className="ml-0.5 bg-[var(--dw-primary)] text-[var(--dw-on-primary)] hover:opacity-90"
            />
          </div>
        </div>

        {/* View Mode, Calendar System & Category Filter */}
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div
            className="flex items-center gap-1 bg-[var(--dw-surface-subtle)] p-1 rounded-[var(--dw-radius-lg)] border border-[var(--dw-border)]"
            role="tablist"
            aria-label="Calendar view mode"
          >
            {(['month', 'week', 'day', 'agenda'] as const).map((mode) => (
              <button
                key={mode}
                type="button"
                role="tab"
                aria-selected={viewMode === mode}
                onClick={() => setViewMode(mode)}
                className={`min-h-[32px] px-2.5 py-1 text-xs font-bold rounded-[var(--dw-radius-md)] transition-all capitalize cursor-pointer ${
                  viewMode === mode
                    ? 'bg-[var(--dw-card)] text-[var(--dw-text-primary)] shadow-xs'
                    : 'text-[var(--dw-text-muted)] hover:text-[var(--dw-text-primary)]'
                }`}
              >
                {mode}
              </button>
            ))}
          </div>

          <div className="flex flex-wrap items-center gap-1.5">
            <div
              role="group"
              aria-label="Primary calendar system"
              className="inline-flex items-center gap-0.5 bg-[var(--dw-surface-subtle)] p-0.5 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)]"
            >
              {(['gregorian', 'ethiopian'] as const).map((sys) => (
                <button
                  key={sys}
                  type="button"
                  aria-pressed={primarySystem === sys}
                  onClick={() => handleChangePrimarySystem(sys)}
                  className={`min-h-[30px] px-2.5 py-1 text-[11px] font-bold rounded-[var(--dw-radius-sm)] transition-colors cursor-pointer ${
                    primarySystem === sys
                      ? 'bg-[var(--dw-primary)] text-[var(--dw-on-primary)]'
                      : 'text-[var(--dw-text-secondary)] hover:text-[var(--dw-text-primary)]'
                  }`}
                >
                  {sys === 'gregorian' ? 'Gregorian' : 'Ethiopian'}
                </button>
              ))}
            </div>

            <select
              aria-label="Filter calendar by category"
              value={effectiveCategoryFilter}
              onChange={(e) => setCategoryFilter(e.target.value)}
              className="min-h-[34px] text-xs bg-[var(--dw-card)] border border-[var(--dw-border)] rounded-[var(--dw-radius-md)] px-2.5 py-1 text-[var(--dw-text-secondary)] outline-none focus:border-[var(--dw-primary)]"
            >
              <option value="all">All Categories</option>
              {categoryFilterOptions.map((opt) => (
                <option key={opt.key} value={opt.key}>
                  {opt.label}
                </option>
              ))}
            </select>
          </div>
        </div>
      </div>

      {/* MONTH & YEAR JUMP PICKER */}
      {isJumpPickerOpen && (
        <DaywellCard
          radius="xl"
          padding="md"
          className="space-y-3 border-[var(--dw-primary)]/35 bg-[var(--dw-elevated)] shadow-md"
        >
          <div className="flex items-center justify-between gap-2">
            <div>
              <h2 className="dw-type-title text-[var(--dw-text-primary)]">
                {primarySystem === 'ethiopian'
                  ? 'Ethiopian Month & Year'
                  : 'Gregorian Month & Year'}
              </h2>
              <p className="text-[11px] text-[var(--dw-text-muted)]">
                Jump directly to any year or month without leaving your view.
              </p>
            </div>
            <div className="flex items-center gap-1.5">
              <DaywellButton
                label="Today"
                variant="tonal"
                size="compact"
                onClick={jumpToToday}
              />
              <DaywellIconButton
                label="Close month jump"
                size="compact"
                tone="muted"
                onClick={() => setIsJumpPickerOpen(false)}
                icon={<X className="w-4 h-4" />}
              />
            </div>
          </div>

          <div className="flex items-center justify-between px-2 py-1.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)]">
            <DaywellIconButton
              label="Previous Year"
              size="compact"
              tone="muted"
              onClick={() => setJumpYear((y) => y - 1)}
              icon={<ChevronLeft className="w-4 h-4" />}
            />
            <div className="text-center">
              <div className="text-sm font-bold text-[var(--dw-text-primary)]">
                {primarySystem === 'ethiopian' ? `${jumpYear} E.C.` : jumpYear}
              </div>
              {primarySystem === 'ethiopian' && (
                <div className="text-[10px] text-[var(--dw-text-muted)]">
                  {CalendarDate.isLeapYearFor('ethiopian', jumpYear)
                    ? 'Leap year (Pagume 6d)'
                    : 'Ordinary year (Pagume 5d)'}
                </div>
              )}
            </div>
            <DaywellIconButton
              label="Next Year"
              size="compact"
              tone="muted"
              onClick={() => setJumpYear((y) => y + 1)}
              icon={<ChevronRight className="w-4 h-4" />}
            />
          </div>

          <div className="grid grid-cols-3 sm:grid-cols-4 gap-1.5">
            {monthPickerOptions.map((opt) => {
              const isCurrentDisplayed =
                jumpYear === monthGrid.year && opt.month === monthGrid.month;
              return (
                <button
                  key={opt.month}
                  type="button"
                  onClick={() => handleSelectJumpMonth(opt.month)}
                  className={`min-h-[44px] px-2 py-1.5 rounded-[var(--dw-radius-sm)] border text-center flex flex-col items-center justify-center transition-colors cursor-pointer ${
                    isCurrentDisplayed
                      ? 'bg-[var(--dw-primary)] text-[var(--dw-on-primary)] border-[var(--dw-primary)]'
                      : opt.isPagume
                      ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] border-[var(--dw-primary)]/30 hover:opacity-90'
                      : 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-primary)] border-[var(--dw-border)] hover:border-[var(--dw-primary)]/40'
                  }`}
                >
                  <span className="text-xs font-bold leading-tight truncate max-w-full">
                    {opt.name}
                  </span>
                  {opt.isPagume ? (
                    <span
                      className={`text-[10px] font-semibold ${
                        isCurrentDisplayed ? 'opacity-90' : 'text-[var(--dw-primary)]'
                      }`}
                    >
                      13th · {opt.daysInMonth}d
                    </span>
                  ) : (
                    opt.amharicName && (
                      <span
                        className={`text-[10px] truncate max-w-full ${
                          isCurrentDisplayed ? 'opacity-90' : 'text-[var(--dw-text-muted)]'
                        }`}
                      >
                        {opt.amharicName}
                      </span>
                    )
                  )}
                </button>
              );
            })}
          </div>
        </DaywellCard>
      )}



      {/* MONTH VIEW */}
      {viewMode === 'month' && (
        <DaywellCard radius="xl" padding="sm" className="space-y-2">
          {primarySystem === 'ethiopian' && monthGrid.month === 13 && (
            <div className="px-3 py-1.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] text-xs font-bold text-center">
              Pagume {monthGrid.year} E.C. · 13th month ({monthGrid.daysInMonth} days
              {monthGrid.isLeapYear ? ', Ethiopian leap year' : ''})
            </div>
          )}

          <div className="grid grid-cols-7 text-center dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)] pb-1.5 border-b border-[var(--dw-divider)]">
            <span>Mon</span>
            <span>Tue</span>
            <span>Wed</span>
            <span>Thu</span>
            <span>Fri</span>
            <span>Sat</span>
            <span>Sun</span>
          </div>

          <div className="grid grid-cols-7 gap-1">
            {monthDays.map((d) => {
              const currentSelected = isSelected(d.dateStr);
              const todayCell = isToday(d.dateStr);
              const rhythmMarker = getRhythmCellIndicator(
                d.rhythm,
                currentSelected
              );

              return (
                <button
                  key={d.dateStr}
                  type="button"
                  aria-label={`${d.dateStr} (${d.ethiopian.toEnglishString(false)}), Daily Rhythm: ${d.rhythm.statusLabel}`}
                  onClick={() => setSelectedDateStr(d.dateStr)}
                  className={`min-h-[56px] p-1 rounded-[var(--dw-radius-md)] flex flex-col items-center justify-between transition-all relative cursor-pointer ${
                    currentSelected
                      ? 'bg-[var(--dw-primary)] text-[var(--dw-on-primary)] shadow-sm ring-2 ring-[var(--dw-primary)]/30'
                      : todayCell
                      ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] font-bold'
                      : d.isCurrentMonth
                      ? 'hover:bg-[var(--dw-surface-subtle)] text-[var(--dw-text-primary)]'
                      : 'text-[var(--dw-text-disabled)]'
                  }`}
                >
                  <div className="w-full flex items-center justify-between px-0.5">
                    <span className="text-xs font-bold leading-none">
                      {d.systemDay}
                    </span>
                    {rhythmMarker && (
                      <span
                        title={`Daily Rhythm: ${rhythmMarker.label}`}
                        className={`text-[9px] font-extrabold leading-none ${rhythmMarker.className}`}
                      >
                        {rhythmMarker.glyph}
                      </span>
                    )}
                  </div>

                  <span
                    className={`text-[9px] font-medium leading-none truncate max-w-full ${
                      currentSelected ? 'opacity-90' : 'text-[var(--dw-text-muted)]'
                    }`}
                  >
                    {d.secondaryLabel}
                  </span>

                  <div className="w-full flex flex-col items-center gap-0.5 mt-0.5">
                    {d.hasMultiDayEvents && (
                      <span
                        aria-label="Multi-day event span"
                        className={`w-full h-1 ${
                          currentSelected ? 'bg-[var(--dw-warning)]' : 'bg-[var(--dw-primary)]'
                        } ${d.multiDayContinuesFromPrev ? '' : 'rounded-l-full'} ${
                          d.multiDayContinuesToNext ? '' : 'rounded-r-full'
                        }`}
                      />
                    )}
                    <div className="flex items-center gap-0.5">
                      {d.hasSingleDayEvents && (
                        <span
                          className={`w-1.5 h-1.5 rounded-full ${
                            currentSelected ? 'bg-[var(--dw-warning)]' : 'bg-[var(--dw-primary)]'
                          }`}
                        />
                      )}
                      {d.hasStoredTasks && (
                        <span
                          className={`w-1.5 h-1.5 rounded-full ${
                            currentSelected ? 'bg-current' : 'bg-[var(--dw-info)]'
                          }`}
                        />
                      )}
                      {!d.hasStoredTasks && d.hasProjectedTasks && (
                        <span
                          className={`w-1.5 h-1.5 rounded-full opacity-75 ${
                            currentSelected ? 'bg-current' : 'bg-[var(--dw-transfer)]'
                          }`}
                        />
                      )}
                    </div>
                  </div>
                </button>
              );
            })}
          </div>

          <div
            aria-label="Daily Rhythm calendar legend"
            className="pt-2 border-t border-[var(--dw-divider)] flex flex-wrap items-center gap-x-3 gap-y-1 text-[10px] text-[var(--dw-text-muted)]"
          >
            <span className="font-semibold text-[var(--dw-text-secondary)]">
              Rhythm:
            </span>
            <span className="inline-flex items-center gap-1">
              <strong className="text-[var(--dw-income)]">✓</strong> Complete
            </span>
            <span className="inline-flex items-center gap-1">
              <strong className="text-[var(--dw-warning)]">◐</strong> In progress
            </span>
            <span className="inline-flex items-center gap-1">
              <strong className="text-[var(--dw-info)]">❄?</strong> Provisional freeze
            </span>
            <span className="inline-flex items-center gap-1">
              <strong className="text-[var(--dw-info)]">❄</strong> Freeze protected
            </span>
            <span className="inline-flex items-center gap-1">
              <strong className="text-[var(--dw-expense)]">✕</strong> Missed
            </span>
          </div>
        </DaywellCard>
      )}

      {/* WEEK VIEW */}
      {viewMode === 'week' && (
        <div className="space-y-3">
          <DaywellCard
            radius="lg"
            padding="sm"
            className="!bg-[var(--dw-surface-subtle)] flex items-center justify-between gap-2"
          >
            <div className="flex items-center gap-2 min-w-0">
              <CalendarDays className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
              <div className="min-w-0">
                <div className="text-xs font-bold text-[var(--dw-text-primary)] truncate">
                  Week of{' '}
                  {formatShortDateSpanForSystem(
                    weekDates[0],
                    weekDates[6],
                    primarySystem
                  )}
                </div>
                <div className="text-[10px] text-[var(--dw-text-muted)] truncate">
                  {formatShortDateSpanForSystem(
                    weekDates[0],
                    weekDates[6],
                    secondarySystem
                  )}
                </div>
              </div>
            </div>
            <div className="flex items-center gap-1 shrink-0">
              <DaywellIconButton
                label="Previous Week"
                size="compact"
                tone="muted"
                onClick={() => stepWeek(-1)}
                icon={<ChevronLeft className="w-4 h-4" />}
              />
              <DaywellIconButton
                label="Next Week"
                size="compact"
                tone="muted"
                onClick={() => stepWeek(1)}
                icon={<ChevronRight className="w-4 h-4" />}
              />
            </div>
          </DaywellCard>

          {isWideWeekLayout ? (
            <DaywellCard radius="xl" padding="sm">
              <div className="grid grid-cols-7 gap-1.5">
                {weekDates.map((day) => {
                  const dateStr = day.toIsoString();
                  const selectedCell = isSelected(dateStr);
                  const todayCell = isToday(dateStr);
                  const eth = day.toEthiopian();
                  const primaryDay =
                    primarySystem === 'ethiopian' ? eth.day : day.day;
                  const secondaryCue =
                    primarySystem === 'ethiopian'
                      ? `${day.gregorianShortMonthName} ${day.day}`
                      : `${eth.englishMonthName.slice(0, 3)} ${eth.day}`;
                  const split = groupEventsForDaySplit(
                    events,
                    day,
                    effectiveCategoryFilter,
                    effectiveSearchQuery
                  );
                  const dayTasks = weekTaskOccurrences.filter(
                    (t) => t.occurrenceDate === dateStr
                  );
                  const rhythm = describeDailyRhythmCalendarDay({
                    dateIso: dateStr,
                    timelineSummary: dailyRhythmSummary,
                  });
                  const rhythmMarker = getRhythmCellIndicator(rhythm, false);

                  return (
                    <div
                      key={dateStr}
                      className={`min-h-[170px] p-1.5 rounded-[var(--dw-radius-md)] border flex flex-col justify-between gap-1.5 ${
                        selectedCell
                          ? 'bg-[var(--dw-primary-container-subtle)] border-[var(--dw-primary)]'
                          : todayCell
                          ? 'bg-[var(--dw-surface-subtle)] border-[var(--dw-primary)]/40'
                          : 'bg-[var(--dw-card)] border-[var(--dw-border)]'
                      }`}
                    >
                      <div className="space-y-1">
                        <button
                          type="button"
                          onClick={() => setSelectedDateStr(dateStr)}
                          className="w-full text-center pb-1 border-b border-[var(--dw-divider)] cursor-pointer hover:opacity-85"
                        >
                          <div className="flex items-center justify-between px-0.5">
                            <span
                              className={`text-[10px] font-bold uppercase ${
                                selectedCell
                                  ? 'text-[var(--dw-primary)]'
                                  : 'text-[var(--dw-text-muted)]'
                              }`}
                            >
                              {day.shortEnglishWeekdayName}
                            </span>
                            {rhythmMarker && (
                              <span
                                title={`Daily Rhythm: ${rhythmMarker.label}`}
                                className={`text-[9px] font-extrabold ${rhythmMarker.className}`}
                              >
                                {rhythmMarker.glyph}
                              </span>
                            )}
                          </div>
                          <div className="text-sm font-extrabold text-[var(--dw-text-primary)] leading-tight">
                            {primaryDay}
                          </div>
                          <div className="text-[10px] text-[var(--dw-text-muted)] truncate">
                            {secondaryCue}
                          </div>
                        </button>

                        <div className="space-y-1">
                          {split.allDayEvents.map((ev) => {
                            const multiDay = describeMultiDayEvent(ev, day);
                            return (
                              <button
                                key={ev.id}
                                type="button"
                                onClick={() => handleOpenEdit(ev)}
                                className="w-full text-left px-1.5 py-1 rounded-[var(--dw-radius-sm)] bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] border-l-2 border-l-[var(--dw-primary)] cursor-pointer hover:opacity-90"
                              >
                                <div className="flex items-center justify-between gap-1">
                                  <span className="text-[10px] font-bold truncate">
                                    {ev.title}
                                  </span>
                                  {ev.hasReminder && (
                                    <Bell className="w-2.5 h-2.5 text-[var(--dw-primary)] shrink-0" />
                                  )}
                                </div>
                                <div className="text-[9px] opacity-80 truncate">
                                  {multiDay.isMultiDay
                                    ? multiDay.dayProgressLabel ?? multiDay.contextTimeLabel
                                    : 'All Day'}
                                </div>
                              </button>
                            );
                          })}
                          {split.timedEvents.map((ev) => (
                            <button
                              key={ev.id}
                              type="button"
                              onClick={() => handleOpenEdit(ev)}
                              className="w-full text-left px-1.5 py-1 rounded-[var(--dw-radius-sm)] bg-[var(--dw-surface-subtle)] text-[var(--dw-text-primary)] border-l-2 border-l-[var(--dw-info)] cursor-pointer hover:border-[var(--dw-primary)]"
                            >
                              <div className="flex items-center justify-between gap-1">
                                <span className="text-[10px] font-bold truncate">
                                  {ev.title}
                                </span>
                                {ev.hasReminder && (
                                  <Bell className="w-2.5 h-2.5 text-[var(--dw-primary)] shrink-0" />
                                )}
                              </div>
                              <div className="text-[9px] text-[var(--dw-text-muted)] truncate">
                                {ev.startTime ?? 'Timed'}
                              </div>
                            </button>
                          ))}
                          {dayTasks.map((occ) => (
                            <button
                              key={occ.id}
                              type="button"
                              onClick={() => {
                                if (onNavigateToTask) {
                                  onNavigateToTask(occ.sourceTaskId);
                                } else if (!occ.isProjectedOccurrence && onToggleTask) {
                                  onToggleTask(occ.sourceTaskId);
                                }
                              }}
                              className={`w-full text-left px-1.5 py-0.5 rounded-[var(--dw-radius-sm)] text-[10px] truncate cursor-pointer ${
                                occ.isProjectedOccurrence
                                  ? 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)]'
                                  : 'bg-[var(--dw-info-container)] text-[var(--dw-on-info-container)]'
                              } ${occ.completed ? 'line-through opacity-60' : ''}`}
                            >
                              {occ.task.title}
                            </button>
                          ))}
                          {split.allDayEvents.length === 0 &&
                            split.timedEvents.length === 0 &&
                            dayTasks.length === 0 && (
                              <div className="text-[10px] text-[var(--dw-text-disabled)] text-center py-2">
                                Free
                              </div>
                            )}
                        </div>
                      </div>

                      <div className="flex justify-center pt-1">
                        <DaywellIconButton
                          label={`Add event on ${dateStr}`}
                          size="compact"
                          tone="muted"
                          onClick={() => handleOpenCreate(dateStr)}
                          icon={<Plus className="w-3.5 h-3.5" />}
                        />
                      </div>
                    </div>
                  );
                })}
              </div>
            </DaywellCard>
          ) : (
            <DaywellCard radius="xl" padding="sm">
              <div className="grid grid-cols-7 gap-1">
                {weekDates.map((day) => {
                  const dateStr = day.toIsoString();
                  const selectedCell = isSelected(dateStr);
                  const todayCell = isToday(dateStr);
                  const eth = day.toEthiopian();
                  const primaryDay =
                    primarySystem === 'ethiopian' ? eth.day : day.day;
                  const secondaryDay =
                    primarySystem === 'ethiopian' ? day.day : eth.day;
                  const indicators = filterCalendarEventsForMonthCell(
                    events,
                    day,
                    effectiveCategoryFilter
                  );
                  const dayTasks = weekTaskOccurrences.filter(
                    (t) => t.occurrenceDate === dateStr
                  );
                  const hasStoredTasks = dayTasks.some((t) => !t.isProjectedOccurrence);
                  const hasProjectedTasks = dayTasks.some((t) => t.isProjectedOccurrence);
                  const rhythm = describeDailyRhythmCalendarDay({
                    dateIso: dateStr,
                    timelineSummary: dailyRhythmSummary,
                  });
                  const rhythmMarker = getRhythmCellIndicator(rhythm, selectedCell);

                  return (
                    <button
                      key={dateStr}
                      type="button"
                      aria-label={`${day.englishWeekdayName} ${dateStr}`}
                      onClick={() => setSelectedDateStr(dateStr)}
                      className={`min-h-[60px] p-1 rounded-[var(--dw-radius-md)] flex flex-col items-center justify-between cursor-pointer transition-colors ${
                        selectedCell
                          ? 'bg-[var(--dw-primary)] text-[var(--dw-on-primary)]'
                          : todayCell
                          ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)]'
                          : 'hover:bg-[var(--dw-surface-subtle)] text-[var(--dw-text-primary)]'
                      }`}
                    >
                      <span
                        className={`text-[9px] font-bold uppercase ${
                          selectedCell ? 'opacity-90' : 'text-[var(--dw-text-muted)]'
                        }`}
                      >
                        {day.shortEnglishWeekdayName}
                      </span>
                      <span className="text-xs font-extrabold leading-none">
                        {primaryDay}
                      </span>
                      <span
                        className={`text-[9px] leading-none ${
                          selectedCell ? 'opacity-85' : 'text-[var(--dw-text-muted)]'
                        }`}
                      >
                        {secondaryDay}
                      </span>
                      <div className="flex items-center gap-0.5 h-2">
                        {rhythmMarker && (
                          <span className={`text-[8px] font-extrabold leading-none ${rhythmMarker.className}`}>
                            {rhythmMarker.glyph}
                          </span>
                        )}
                        {indicators.hasEvents && (
                          <span
                            className={`w-1.5 h-1.5 rounded-full ${
                              selectedCell ? 'bg-[var(--dw-warning)]' : 'bg-[var(--dw-primary)]'
                            }`}
                          />
                        )}
                        {hasStoredTasks && (
                          <span
                            className={`w-1.5 h-1.5 rounded-full ${
                              selectedCell ? 'bg-current' : 'bg-[var(--dw-info)]'
                            }`}
                          />
                        )}
                        {!hasStoredTasks && hasProjectedTasks && (
                          <span
                            className={`w-1.5 h-1.5 rounded-full opacity-75 ${
                              selectedCell ? 'bg-current' : 'bg-[var(--dw-transfer)]'
                            }`}
                          />
                        )}
                      </div>
                    </button>
                  );
                })}
              </div>
            </DaywellCard>
          )}

          <div className="flex items-center justify-between gap-2">
            <h3 className="dw-type-label text-[var(--dw-text-primary)] uppercase tracking-wider flex items-center gap-1.5">
              <CalendarDays className="w-3.5 h-3.5 text-[var(--dw-primary)]" />
              <span>Selected Day · {SharedDateFormatter.formatDual(selectedCalendarDate)}</span>
            </h3>
            <DaywellButton
              label="Add Event"
              variant="text"
              size="compact"
              onClick={() => handleOpenCreate(selectedDateStr)}
            />
          </div>

          {selectedDayItems.allDayEvents.length === 0 &&
          selectedDayItems.timedEvents.length === 0 &&
          selectedDayItems.tasks.length === 0 ? (
            <DaywellEmptyState
              icon={<CalendarIcon className="w-8 h-8" />}
              message="No events or tasks scheduled"
              subtitle="Add a meeting, reminder, or commitment for this day."
              actionLabel="Add Event"
              onActionPressed={() => handleOpenCreate(selectedDateStr)}
            />
          ) : (
            <div className="space-y-2.5">
              {selectedDayItems.allDayEvents.length > 0 && (
                <div className="space-y-1.5">
                  <div className="dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)] font-bold">
                    ALL-DAY & MULTI-DAY
                  </div>
                  {selectedDayItems.allDayEvents.map((ev) =>
                    renderEventCard(ev, selectedCalendarDate)
                  )}
                </div>
              )}
              {selectedDayItems.timedEvents.length > 0 && (
                <div className="space-y-1.5">
                  <div className="dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)] font-bold">
                    TIMED SCHEDULE
                  </div>
                  {selectedDayItems.timedEvents.map((ev) =>
                    renderEventCard(ev, selectedCalendarDate)
                  )}
                </div>
              )}
              {selectedDayItems.tasks.length > 0 && (
                <div className="space-y-1.5">
                  <div className="dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)] font-bold">
                    TASKS ({selectedDayItems.tasks.length})
                  </div>
                  {selectedDayItems.tasks.map(renderSelectedDayTaskCard)}
                </div>
              )}
            </div>
          )}

          <DailyRhythmCalendarDetailCard inspection={selectedDailyRhythm} />

          {!isWideWeekLayout && (
            <div className="space-y-2 pt-1">
              <div className="dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)] font-bold">
                THIS WEEK (MON–SUN)
              </div>
              {weekDates.map((day) => {
                const dateStr = day.toIsoString();
                const eth = day.toEthiopian();
                const selectedRow = isSelected(dateStr);
                const todayRow = isToday(dateStr);
                const split = groupEventsForDaySplit(
                  events,
                  day,
                  effectiveCategoryFilter,
                  effectiveSearchQuery
                );
                const dayTasks = weekTaskOccurrences.filter(
                  (t) => t.occurrenceDate === dateStr
                );
                const primaryHeading =
                  primarySystem === 'ethiopian'
                    ? `${day.shortEnglishWeekdayName}, ${eth.englishMonthName} ${eth.day}`
                    : `${day.shortEnglishWeekdayName}, ${day.gregorianShortMonthName} ${day.day}`;
                const secondaryHeading =
                  primarySystem === 'ethiopian'
                    ? `${day.gregorianShortMonthName} ${day.day}`
                    : `${eth.englishMonthName.slice(0, 3)} ${eth.day}`;

                const hasItems =
                  split.allDayEvents.length > 0 ||
                  split.timedEvents.length > 0 ||
                  dayTasks.length > 0;

                if (!hasItems && !selectedRow) {
                  return (
                    <div
                      key={dateStr}
                      onClick={() => setSelectedDateStr(dateStr)}
                      className="flex items-center justify-between gap-2 px-2 py-1.5 border-b border-[var(--dw-divider)] rounded-[var(--dw-radius-sm)] hover:bg-[var(--dw-surface-subtle)] cursor-pointer transition-colors"
                    >
                      <div className="flex items-center flex-wrap gap-1.5 min-w-0">
                        <span className="text-xs font-semibold text-[var(--dw-text-primary)]">
                          {primaryHeading}
                        </span>
                        <span className="text-[11px] text-[var(--dw-text-muted)]">
                          {secondaryHeading}
                        </span>
                        {todayRow && (
                          <DaywellStatusBadge
                            tone="info"
                            showIcon={false}
                            label="Today"
                          />
                        )}
                      </div>
                      <div className="flex items-center gap-2 shrink-0">
                        <span className="text-[11px] text-[var(--dw-text-muted)]">
                          Free
                        </span>
                        <DaywellIconButton
                          label={`Add event on ${dateStr}`}
                          size="compact"
                          tone="muted"
                          onClick={(e) => {
                            e.stopPropagation();
                            handleOpenCreate(dateStr);
                          }}
                          icon={<Plus className="w-3.5 h-3.5" />}
                        />
                      </div>
                    </div>
                  );
                }

                return (
                  <DaywellCard
                    key={dateStr}
                    radius="lg"
                    padding="sm"
                    onClick={() => setSelectedDateStr(dateStr)}
                    className={`space-y-1.5 ${
                      selectedRow
                        ? 'border-[var(--dw-primary)] bg-[var(--dw-surface-subtle)]'
                        : ''
                    }`}
                  >
                    <div className="flex items-center justify-between gap-2">
                      <div className="flex items-center flex-wrap gap-1.5 min-w-0">
                        <span
                          className={`text-xs font-bold ${
                            selectedRow
                              ? 'text-[var(--dw-primary)]'
                              : 'text-[var(--dw-text-primary)]'
                          }`}
                        >
                          {primaryHeading}
                        </span>
                        <span className="text-[11px] text-[var(--dw-text-muted)]">
                          {secondaryHeading}
                        </span>
                        {todayRow && (
                          <DaywellStatusBadge
                            tone="info"
                            showIcon={false}
                            label="Today"
                          />
                        )}
                      </div>
                      <DaywellIconButton
                        label={`Add event on ${dateStr}`}
                        size="compact"
                        tone="muted"
                        onClick={(e) => {
                          e.stopPropagation();
                          handleOpenCreate(dateStr);
                        }}
                        icon={<Plus className="w-3.5 h-3.5" />}
                      />
                    </div>
                    {!hasItems ? (
                      <div className="text-[11px] text-[var(--dw-text-muted)]">
                        No events or tasks
                      </div>
                    ) : (
                      <div className="space-y-1">
                        {[...split.allDayEvents, ...split.timedEvents].map((ev) => {
                          const multiDay = describeMultiDayEvent(ev, day);
                          return (
                            <button
                              key={ev.id}
                              type="button"
                              onClick={(e) => {
                                e.stopPropagation();
                                handleOpenEdit(ev);
                              }}
                              className="w-full flex items-center justify-between gap-2 text-left py-0.5 text-xs hover:text-[var(--dw-primary)] cursor-pointer"
                            >
                              <div className="flex items-center gap-2 min-w-0">
                                <span
                                  className="w-2 h-2 rounded-full shrink-0"
                                  style={{ backgroundColor: ev.colorHex }}
                                />
                                <span className="text-[10px] font-semibold text-[var(--dw-text-muted)] shrink-0">
                                  {multiDay.contextTimeLabel}
                                </span>
                                <span className="font-semibold text-[var(--dw-text-primary)] truncate">
                                  {ev.title}
                                </span>
                              </div>
                              {ev.hasReminder && (
                                <Bell className="w-3 h-3 text-[var(--dw-primary)] shrink-0" />
                              )}
                            </button>
                          );
                        })}
                        {dayTasks.map((occ) => {
                          const canInteract =
                            Boolean(onNavigateToTask) ||
                            (!occ.isProjectedOccurrence && Boolean(onToggleTask));
                          return (
                            <button
                              key={occ.id}
                              type="button"
                              disabled={!canInteract}
                              onClick={(e) => {
                                e.stopPropagation();
                                if (onNavigateToTask) {
                                  onNavigateToTask(occ.sourceTaskId);
                                } else if (!occ.isProjectedOccurrence && onToggleTask) {
                                  onToggleTask(occ.sourceTaskId);
                                }
                              }}
                              className={`w-full flex items-center gap-2 text-left text-[11px] text-[var(--dw-text-secondary)] py-0.5 ${
                                canInteract
                                  ? 'hover:text-[var(--dw-primary)] cursor-pointer'
                                  : 'cursor-default'
                              }`}
                            >
                              {occ.isProjectedOccurrence ? (
                                <Repeat className="w-3 h-3 text-[var(--dw-transfer)] shrink-0" />
                              ) : occ.completed ? (
                                <CheckCircle2 className="w-3 h-3 text-[var(--dw-info)] shrink-0" />
                              ) : (
                                <Circle className="w-3 h-3 text-[var(--dw-info)] shrink-0" />
                              )}
                              <span
                                className={`truncate ${
                                  occ.completed ? 'line-through text-[var(--dw-text-disabled)]' : ''
                                }`}
                              >
                                {occ.task.title}
                              </span>
                            </button>
                          );
                        })}
                      </div>
                    )}
                  </DaywellCard>
                );
              })}
            </div>
          )}
        </div>
      )}

      {/* DAY VIEW & SELECTED AGENDA DETAILS */}
      {(viewMode === 'month' || viewMode === 'day') && (
        <div className="space-y-3 pt-1">
          {viewMode === 'day' && (() => {
            const eth = selectedCalendarDate.toEthiopian();
            const dayIsToday = isToday(selectedDateStr);
            const primaryDayTitle =
              primarySystem === 'ethiopian'
                ? `${selectedCalendarDate.englishWeekdayName}, ${eth.englishMonthName} ${eth.day}, ${eth.year} E.C.`
                : `${selectedCalendarDate.englishWeekdayName}, ${selectedCalendarDate.gregorianShortMonthName} ${selectedCalendarDate.day}, ${selectedCalendarDate.year}`;
            const secondaryDaySubtitle =
              primarySystem === 'ethiopian'
                ? `${selectedCalendarDate.gregorianShortMonthName} ${selectedCalendarDate.day}, ${selectedCalendarDate.year}`
                : `${eth.englishMonthName} ${eth.day}, ${eth.year} E.C.`;
            return (
              <DaywellCard
                radius="lg"
                padding="sm"
                className="!bg-[var(--dw-surface-subtle)] flex items-center justify-between gap-2"
              >
                <div className="flex items-center gap-2 min-w-0">
                  <CalendarIcon className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
                  <div className="min-w-0">
                    <div className="flex items-center flex-wrap gap-1.5">
                      <span className="text-xs font-bold text-[var(--dw-text-primary)] truncate">
                        {primaryDayTitle}
                      </span>
                      {dayIsToday && (
                        <DaywellStatusBadge
                          tone="info"
                          showIcon={false}
                          label="Today"
                        />
                      )}
                    </div>
                    <div className="text-[10px] text-[var(--dw-text-muted)] truncate">
                      {secondaryDaySubtitle}
                    </div>
                  </div>
                </div>
                <div className="flex items-center gap-1 shrink-0">
                  <DaywellIconButton
                    label="Previous Day"
                    size="compact"
                    tone="muted"
                    onClick={() => stepDay(-1)}
                    icon={<ChevronLeft className="w-4 h-4" />}
                  />
                  <DaywellIconButton
                    label="Next Day"
                    size="compact"
                    tone="muted"
                    onClick={() => stepDay(1)}
                    icon={<ChevronRight className="w-4 h-4" />}
                  />
                </div>
              </DaywellCard>
            );
          })()}

          <div className="flex items-center justify-between gap-2">
            <h3 className="dw-type-label text-[var(--dw-text-primary)] uppercase tracking-wider flex items-center gap-1.5">
              <CalendarDays className="w-3.5 h-3.5 text-[var(--dw-primary)]" />
              <span>Schedule for {SharedDateFormatter.formatDual(selectedCalendarDate)}</span>
            </h3>
            <span className="dw-type-caption text-[var(--dw-text-muted)] shrink-0">
              {selectedDayItems.events.length} events · {selectedDayItems.tasks.length} tasks
            </span>
          </div>

          {selectedDayItems.events.length === 0 && selectedDayItems.tasks.length === 0 ? (
            <DaywellEmptyState
              icon={<CalendarIcon className="w-8 h-8" />}
              message="No events or tasks scheduled"
              subtitle="Enjoy your free time, or add a meeting, reminder, or personal commitment."
              actionLabel="Add Event"
              onActionPressed={() => handleOpenCreate()}
            />
          ) : (
            <div className="space-y-2">
              {selectedDayItems.events.map((ev) =>
                renderEventCard(ev, selectedCalendarDate)
              )}

              {selectedDayItems.tasks.map(renderSelectedDayTaskCard)}
            </div>
          )}

          <DailyRhythmCalendarDetailCard inspection={selectedDailyRhythm} />
        </div>
      )}

      {/* AGENDA VIEW */}
      {viewMode === 'agenda' && (
        <div className="space-y-3">
          <DaywellSearchField
            value={searchQuery}
            onChange={setSearchQuery}
            placeholder="Search events & tasks in window..."
            ariaLabel="Search events and tasks in agenda window"
          />

          <div className="flex flex-wrap items-center justify-between gap-2 pb-2 border-b border-[var(--dw-divider)]">
            <div className="flex items-center gap-2 min-w-0">
              <CalendarDays className="w-3.5 h-3.5 text-[var(--dw-primary)] shrink-0" />
              <div className="text-xs min-w-0">
                <span className="font-bold text-[var(--dw-text-primary)]">
                  {formatShortDateSpan(agendaRange.start, agendaRange.end)}
                </span>
                <span className="text-[var(--dw-text-muted)] ml-1.5">
                  ({AGENDA_HORIZON_DAYS}-day window)
                </span>
              </div>
            </div>
            <div className="flex items-center flex-wrap gap-1">
              {agendaTimeline.earlierCount > 0 && agendaTimeline.latestEarlierDate && (
                <DaywellButton
                  label={`${agendaTimeline.earlierCount} earlier`}
                  variant="text"
                  size="compact"
                  onClick={() =>
                    setAgendaAnchorDate(agendaTimeline.latestEarlierDate!)
                  }
                />
              )}
              {agendaTimeline.laterCount > 0 && agendaTimeline.earliestLaterDate && (
                <DaywellButton
                  label={`${agendaTimeline.laterCount} later`}
                  variant="text"
                  size="compact"
                  onClick={() =>
                    setAgendaAnchorDate(agendaTimeline.earliestLaterDate!)
                  }
                />
              )}
              {!agendaRange.contains(selectedCalendarDate) && (
                <DaywellButton
                  label="From Selected"
                  variant="tonal"
                  size="compact"
                  onClick={() => setAgendaAnchorDate(selectedCalendarDate)}
                />
              )}
              {!agendaAnchorDate.isSameDay(CalendarDate.today()) && (
                <DaywellButton
                  label="Today"
                  variant="tonal"
                  size="compact"
                  onClick={() => setAgendaAnchorDate(CalendarDate.today())}
                />
              )}
              <DaywellIconButton
                label="Previous 30 days"
                size="compact"
                tone="muted"
                onClick={() =>
                  setAgendaAnchorDate((prev) =>
                    prev.subtractDays(AGENDA_HORIZON_DAYS)
                  )
                }
                icon={<ChevronLeft className="w-4 h-4" />}
              />
              <DaywellIconButton
                label="Next 30 days"
                size="compact"
                tone="muted"
                onClick={() =>
                  setAgendaAnchorDate((prev) =>
                    prev.addDays(AGENDA_HORIZON_DAYS)
                  )
                }
                icon={<ChevronRight className="w-4 h-4" />}
              />
            </div>
          </div>

          {agendaTimeline.entries.length === 0 ? (
            <DaywellEmptyState
              icon={<CalendarIcon className="w-8 h-8" />}
              message="No events or scheduled tasks in this 30-day window"
              subtitle={
                agendaTimeline.earlierCount > 0 || agendaTimeline.laterCount > 0
                  ? 'Use the earlier/later window controls above to view other dates, or add a new event.'
                  : 'Create an event or assign due/scheduled dates to tasks to populate your 30-day agenda.'
              }
              actionLabel="Add Event"
              onActionPressed={() => handleOpenCreate()}
            />
          ) : (
            <div className="space-y-2">
              {agendaTimeline.entries.map((entry) => {
                if (entry.kind === 'event') {
                  const ev = entry.event;
                  const color = getCategoryBadgeStyle(ev.category);
                  const multiDay = describeMultiDayEvent(ev);
                  const parsedEvDate =
                    CalendarDate.tryParse(ev.date) ?? selectedCalendarDate;
                  const linkedNotesCount = countNotesLinkedToCalendarEvent(
                    effectiveNotes,
                    ev.id
                  );
                  return (
                    <DaywellCard
                      key={ev.id}
                      radius="lg"
                      padding="sm"
                      onClick={() => handleOpenEdit(ev)}
                      className={`hover:border-[var(--dw-primary)]/40 flex items-center justify-between gap-3 ${
                        multiDay.isMultiDay
                          ? 'border-l-4 border-l-[var(--dw-primary)]'
                          : ''
                      }`}
                    >
                      <div className="flex items-center gap-3 min-w-0">
                        <div className="text-center w-14 py-1 px-1 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] shrink-0">
                          <span className="block text-[9px] font-bold text-[var(--dw-text-muted)] uppercase">
                            {parsedEvDate.gregorianShortMonthName}
                          </span>
                          <span className="block text-sm font-extrabold text-[var(--dw-text-primary)] leading-tight">
                            {parsedEvDate.day}
                          </span>
                          {multiDay.isMultiDay && multiDay.endDate && (
                            <span className="block text-[9px] font-semibold text-[var(--dw-primary)] leading-tight truncate">
                              →{' '}
                              {parsedEvDate.month === multiDay.endDate.month &&
                              parsedEvDate.year === multiDay.endDate.year
                                ? multiDay.endDate.day
                                : `${multiDay.endDate.gregorianShortMonthName} ${multiDay.endDate.day}`}
                            </span>
                          )}
                        </div>
                        <div className="min-w-0 space-y-0.5">
                          <div className="flex items-center flex-wrap gap-1.5">
                            <h4 className="text-xs font-bold text-[var(--dw-text-primary)] truncate">
                              {ev.title}
                            </h4>
                            {multiDay.isMultiDay && (
                              <DaywellStatusBadge
                                tone="info"
                                showIcon={false}
                                label={
                                  entry.continuesFromBeforeWindow
                                    ? `Ongoing · ${multiDay.spanDays}d`
                                    : `${multiDay.spanDays}-day span`
                                }
                              />
                            )}
                          </div>
                          <p className="text-[11px] text-[var(--dw-text-muted)] flex items-center gap-2 min-w-0">
                            <span className="truncate min-w-0">
                              {multiDay.isMultiDay
                                ? `${multiDay.dateSpanLabel} · ${multiDay.contextTimeLabel}`
                                : multiDay.contextTimeLabel}
                              {ev.location ? ` · ${ev.location}` : ''}
                            </span>
                            {ev.hasReminder && (
                              <span className="inline-flex items-center gap-1 font-medium text-[var(--dw-primary)] shrink-0">
                                <Bell className="w-3 h-3" />
                                Reminder
                              </span>
                            )}
                            {linkedNotesCount > 0 && (
                              <span className="inline-flex items-center gap-1 font-medium text-[var(--dw-primary)] shrink-0">
                                <NotebookPen className="w-3 h-3" />
                                {linkedNotesCount}{' '}
                                {linkedNotesCount === 1 ? 'note' : 'notes'}
                              </span>
                            )}
                          </p>
                        </div>
                      </div>
                      <span
                        className={`text-[10px] font-bold px-2 py-0.5 rounded-[var(--dw-radius-sm)] border shrink-0 ${color.badgeClass}`}
                      >
                        {color.label}
                      </span>
                    </DaywellCard>
                  );
                }

                const occ = entry.occurrence;
                const parsedTaskDate =
                  CalendarDate.tryParse(occ.occurrenceDate) ??
                  selectedCalendarDate;
                const agendaTaskBadge =
                  occ.kind === 'scheduled'
                    ? 'Scheduled Task'
                    : occ.kind === 'due_and_scheduled'
                    ? 'Scheduled & Due'
                    : occ.kind === 'recurring_preview'
                    ? 'Upcoming Recurrence'
                    : 'Task Deadline';

                return (
                  <DaywellCard
                    key={occ.id}
                    radius="lg"
                    padding="sm"
                    onClick={() => {
                      if (onNavigateToTask) {
                        onNavigateToTask(occ.sourceTaskId);
                      } else if (!occ.isProjectedOccurrence && onToggleTask) {
                        onToggleTask(occ.sourceTaskId);
                      }
                    }}
                    className={`flex items-center justify-between gap-3 ${
                      occ.isProjectedOccurrence
                        ? '!bg-[var(--dw-surface-subtle)] border-dashed'
                        : '!bg-[var(--dw-info-container)]/50'
                    }`}
                  >
                    <div className="flex items-center gap-3 min-w-0">
                      <div className="text-center w-12 py-1 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] shrink-0">
                        <span className="block text-[9px] font-bold text-[var(--dw-text-muted)] uppercase">
                          {parsedTaskDate.gregorianShortMonthName}
                        </span>
                        <span className="block text-sm font-extrabold text-[var(--dw-info)]">
                          {parsedTaskDate.day}
                        </span>
                      </div>
                      <div className="min-w-0">
                        <h4
                          className={`text-xs font-bold truncate ${
                            occ.completed
                              ? 'line-through text-[var(--dw-text-disabled)]'
                              : 'text-[var(--dw-text-primary)]'
                          }`}
                        >
                          {occ.task.title}
                        </h4>
                        <p className="text-[11px] text-[var(--dw-text-muted)] truncate">
                          {occ.scheduledTime ? `${occ.scheduledTime} · ` : ''}
                          {occ.recurrenceSummary
                            ? `${occ.recurrenceSummary} · `
                            : ''}
                          {occ.task.projectName || 'Task'}
                        </p>
                      </div>
                    </div>
                    <DaywellStatusBadge
                      tone={
                        occ.kind === 'recurring_preview'
                          ? 'neutral'
                          : occ.kind === 'scheduled'
                          ? 'transfer'
                          : 'info'
                      }
                      showIcon={false}
                      label={agendaTaskBadge}
                    />
                  </DaywellCard>
                );
              })}
            </div>
          )}
        </div>
      )}

      {/* CREATE / EDIT EVENT MODAL */}
      {isModalOpen && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label={editingEventId ? 'Edit Event' : 'Add New Event'}
          className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/60 backdrop-blur-xs"
          onClick={(e) => {
            if (e.target === e.currentTarget) handleAttemptClose();
          }}
        >
          <div className="w-full max-w-md bg-[var(--dw-elevated)] rounded-[var(--dw-radius-xl)] p-5 shadow-2xl border border-[var(--dw-border)] space-y-4 max-h-[90vh] overflow-y-auto">
            <div className="flex items-center justify-between">
              <h2 className="dw-type-title text-[var(--dw-text-primary)]">
                {editingEventId ? 'Edit Event' : 'Add New Event'}
              </h2>
              <DaywellIconButton
                label="Close event dialog"
                size="compact"
                tone="muted"
                onClick={handleAttemptClose}
                icon={<X className="w-4 h-4" />}
              />
            </div>

            <form onSubmit={handleSaveEvent} className="space-y-3.5">
              <div>
                <label className="block dw-type-caption uppercase tracking-wider text-[var(--dw-text-secondary)] mb-1">
                  Title <span className="text-[var(--dw-error)]">*</span>
                </label>
                <input
                  ref={titleInputRef}
                  type="text"
                  placeholder="e.g. CBE Loan Repayment Review"
                  value={formTitle}
                  onChange={(e) => {
                    setFormTitle(e.target.value);
                    if (formErrors.title) {
                      setFormErrors((prev) => ({ ...prev, title: '' }));
                    }
                  }}
                  className={`w-full min-h-[42px] px-3.5 py-2 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border text-xs text-[var(--dw-text-primary)] outline-none focus:border-[var(--dw-primary)] transition-colors ${
                    formErrors.title ? 'border-[var(--dw-error)]' : 'border-[var(--dw-border)]'
                  }`}
                />
                {formErrors.title && (
                  <p className="text-[11px] text-[var(--dw-error)] font-medium mt-1 flex items-center gap-1">
                    <AlertTriangle className="w-3 h-3 shrink-0" />
                    <span>{formErrors.title}</span>
                  </p>
                )}
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                <div>
                  <label className="block dw-type-caption uppercase tracking-wider text-[var(--dw-text-secondary)] mb-1">
                    Start Date <span className="text-[var(--dw-error)]">*</span>
                  </label>
                  <input
                    type="date"
                    value={formDate}
                    onChange={(e) => {
                      setFormDate(e.target.value);
                      if (formErrors.date) {
                        setFormErrors((prev) => ({ ...prev, date: '' }));
                      }
                    }}
                    className={`w-full min-h-[40px] px-3 py-2 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border text-xs text-[var(--dw-text-primary)] outline-none ${
                      formErrors.date ? 'border-[var(--dw-error)]' : 'border-[var(--dw-border)]'
                    }`}
                  />
                  {formErrors.date && (
                    <p className="text-[11px] text-[var(--dw-error)] font-medium mt-1">{formErrors.date}</p>
                  )}
                </div>

                <div>
                  <label className="block dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)] mb-1">
                    Category
                  </label>
                  <select
                    value={formCategory}
                    onChange={(e) => setFormCategory(e.target.value)}
                    className="w-full min-h-[40px] px-3 py-2 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] text-xs text-[var(--dw-text-primary)] outline-none focus:border-[var(--dw-primary)]"
                  >
                    {STANDARD_CALENDAR_CATEGORIES.map((opt) => (
                      <option key={opt.key} value={opt.key}>
                        {opt.label}
                      </option>
                    ))}
                    {!STANDARD_CALENDAR_CATEGORIES.some(
                      (opt) => opt.key === normalizeCalendarCategoryKey(formCategory)
                    ) && (
                      <option value={formCategory}>
                        {formatCalendarCategoryLabel(formCategory)}
                      </option>
                    )}
                  </select>
                </div>
              </div>

              {/* All-Day Switch */}
              <label className="flex items-center justify-between p-2.5 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] cursor-pointer">
                <span className="text-xs font-semibold text-[var(--dw-text-secondary)]">All-Day Event</span>
                <input
                  type="checkbox"
                  checked={formIsAllDay}
                  onChange={(e) => {
                    setFormIsAllDay(e.target.checked);
                    if (formErrors.endTime || formErrors.startTime) {
                      setFormErrors((prev) => {
                        const copy = { ...prev };
                        delete copy.startTime;
                        delete copy.endTime;
                        return copy;
                      });
                    }
                  }}
                  className="w-4 h-4 accent-[var(--dw-primary)]"
                />
              </label>

              {!formIsAllDay && (
                <div className="grid grid-cols-2 gap-2.5">
                  <div>
                    <label className="block dw-type-caption uppercase text-[var(--dw-text-muted)] mb-1">
                      Start Time
                    </label>
                    <input
                      type="time"
                      value={formStartTime}
                      onChange={(e) => {
                        setFormStartTime(e.target.value);
                        if (formErrors.startTime) {
                          setFormErrors((prev) => ({ ...prev, startTime: '' }));
                        }
                      }}
                      className="w-full min-h-[40px] px-3 py-2 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] text-xs text-[var(--dw-text-primary)] outline-none"
                    />
                    {formErrors.startTime && (
                      <p className="text-[10px] text-[var(--dw-error)] mt-0.5">{formErrors.startTime}</p>
                    )}
                  </div>
                  <div>
                    <label className="block dw-type-caption uppercase text-[var(--dw-text-muted)] mb-1">
                      End Time
                    </label>
                    <input
                      type="time"
                      value={formEndTime}
                      onChange={(e) => {
                        setFormEndTime(e.target.value);
                        if (formErrors.endTime) {
                          setFormErrors((prev) => ({ ...prev, endTime: '' }));
                        }
                      }}
                      className={`w-full min-h-[40px] px-3 py-2 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border text-xs text-[var(--dw-text-primary)] outline-none ${
                        formErrors.endTime ? 'border-[var(--dw-error)]' : 'border-[var(--dw-border)]'
                      }`}
                    />
                    {formErrors.endTime && (
                      <p className="text-[10px] text-[var(--dw-error)] mt-0.5">{formErrors.endTime}</p>
                    )}
                  </div>
                </div>
              )}

              {/* Reminder Preference Switch */}
              <label className="flex items-start justify-between gap-3 p-2.5 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] cursor-pointer">
                <div className="space-y-0.5 min-w-0">
                  <div className="flex items-center gap-1.5">
                    <Bell className="w-3.5 h-3.5 text-[var(--dw-primary)] shrink-0" />
                    <span className="text-xs font-semibold text-[var(--dw-text-secondary)]">
                      Reminder
                    </span>
                  </div>
                  <p className="text-[11px] text-[var(--dw-text-muted)] leading-snug">
                    {!formHasReminder
                      ? 'No reminder alert will be scheduled for this event.'
                      : formIsAllDay
                      ? 'Saved for 9:00 AM EAT on the start date (delivered locally on Android; preference saved in Web Preview).'
                      : `Saved for ${formatCalendarTime12Hour(formStartTime) ?? formStartTime} EAT on the start date (delivered locally on Android; preference saved in Web Preview).`}
                  </p>
                </div>
                <input
                  type="checkbox"
                  checked={formHasReminder}
                  onChange={(e) => setFormHasReminder(e.target.checked)}
                  className="w-4 h-4 mt-0.5 accent-[var(--dw-primary)] shrink-0"
                />
              </label>

              {/* Secondary Optional Details Toggle */}
              <div className="pt-0.5">
                <button
                  type="button"
                  aria-expanded={showEventMoreDetails}
                  onClick={() => setShowEventMoreDetails((prev) => !prev)}
                  className="w-full flex items-center justify-between px-3 py-2 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] text-xs font-semibold text-[var(--dw-text-secondary)] hover:text-[var(--dw-primary)] cursor-pointer transition-colors"
                >
                  <span>
                    {showEventMoreDetails
                      ? 'Fewer details'
                      : 'More details (End date, Location, Repeat, Notes)'}
                  </span>
                  <ChevronDown
                    className={`w-4 h-4 transition-transform ${
                      showEventMoreDetails ? 'rotate-180' : ''
                    }`}
                  />
                </button>
              </div>

              {showEventMoreDetails && (
                <div className="space-y-3 pt-1">
                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                    <div>
                      <label className="block dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)] mb-1">
                        End Date (Optional)
                      </label>
                      <input
                        type="date"
                        value={formEndDate}
                        onChange={(e) => {
                          setFormEndDate(e.target.value);
                          if (formErrors.endDate) {
                            setFormErrors((prev) => ({ ...prev, endDate: '' }));
                          }
                        }}
                        className={`w-full min-h-[40px] px-3 py-2 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border text-xs text-[var(--dw-text-primary)] outline-none ${
                          formErrors.endDate ? 'border-[var(--dw-error)]' : 'border-[var(--dw-border)]'
                        }`}
                      />
                      {formErrors.endDate && (
                        <p className="text-[11px] text-[var(--dw-error)] font-medium mt-1">{formErrors.endDate}</p>
                      )}
                    </div>
                    <div>
                      <label className="block dw-type-caption uppercase text-[var(--dw-text-muted)] mb-1">
                        Repeat
                      </label>
                      <select
                        value={formRecurrence}
                        onChange={(e) => setFormRecurrence(e.target.value as SharedCalendarRecurrence)}
                        className="w-full min-h-[40px] px-3 py-2 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] text-xs text-[var(--dw-text-primary)] outline-none"
                      >
                        <option value="none">Does not repeat</option>
                        <option value="daily">Daily</option>
                        <option value="weekly">Weekly</option>
                        <option value="monthly">Monthly</option>
                        <option value="yearly">Yearly</option>
                      </select>
                    </div>
                  </div>

                  <div>
                    <label className="block dw-type-caption uppercase text-[var(--dw-text-muted)] mb-1">
                      Location / Link (Optional)
                    </label>
                    <input
                      type="text"
                      placeholder="e.g. Bole Medhanialem / Zoom"
                      value={formLocation}
                      onChange={(e) => setFormLocation(e.target.value)}
                      className="w-full min-h-[40px] px-3 py-2 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] text-xs text-[var(--dw-text-primary)] outline-none"
                    />
                  </div>

                  <div>
                    <label className="block dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)] mb-1">
                      Notes / Agenda (Optional)
                    </label>
                    <textarea
                      rows={2}
                      placeholder="Notes, link, or meeting details..."
                      value={formNotes}
                      onChange={(e) => setFormNotes(e.target.value)}
                      className="w-full px-3.5 py-2 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] text-xs text-[var(--dw-text-primary)] outline-none focus:border-[var(--dw-primary)]"
                    />
                  </div>
                </div>
              )}

              {/* Actions */}
              <div className="flex items-center justify-between pt-2">
                {editingEventId ? (
                  <DaywellButton
                    label="Delete Event"
                    variant="text"
                    size="compact"
                    onClick={() => handleDeleteEvent(editingEventId)}
                    className="!text-[var(--dw-error)]"
                  />
                ) : (
                  <div />
                )}
                <div className="flex items-center gap-2">
                  <DaywellButton
                    label="Cancel"
                    variant="outlined"
                    size="compact"
                    onClick={handleAttemptClose}
                  />
                  <DaywellButton
                    type="submit"
                    variant="primary"
                    size="compact"
                    disabled={isSubmitting || !formTitle.trim()}
                    leadingIcon={isSubmitting ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : undefined}
                    label={editingEventId ? 'Save Changes' : 'Create Event'}
                  />
                </div>
              </div>
            </form>

            {editingEventId && (() => {
              const editingEvent =
                events.find((ev) => ev.id === editingEventId) ?? null;
              if (!editingEvent) return null;
              return (
                <div className="pt-2 border-t border-[var(--dw-divider)]">
                  <CalendarEventNotesSection
                    event={editingEvent}
                    notes={effectiveNotes}
                    tasks={tasks}
                    allEvents={events}
                    onOpenNote={
                      onNavigateToNote
                        ? (noteId) =>
                            runAfterUnsavedCheck(() => onNavigateToNote(noteId))
                        : undefined
                    }
                    onCreateNote={() => {
                      const performCreate = () => {
                        const res = createNoteForCalendarEvent<DaywellNote>({
                          notes: notesRef.current,
                          event: editingEvent,
                        });
                        if (!res.ok || !res.note) return;
                        applyNotesUpdate(res.notes);
                        if (onNavigateToNote) {
                          onNavigateToNote(res.note.id);
                        } else {
                          triggerUndo(
                            `Created note "${res.note.title}"`,
                            () =>
                              applyNotesUpdate((prev) =>
                                prev.filter((n) => n.id !== res.note?.id)
                              )
                          );
                        }
                      };
                      if (onNavigateToNote) {
                        runAfterUnsavedCheck(performCreate);
                      } else {
                        performCreate();
                      }
                    }}
                    onLinkExistingNote={(noteId, options) => {
                      const eventId = editingEvent.id;
                      const res = linkNoteToCalendarEvent(
                        notesRef.current,
                        noteId,
                        eventId,
                        undefined,
                        options
                      );
                      if (!res.ok) {
                        return { ok: false, error: res.error };
                      }
                      const prevMod = res.previousLinkedModule;
                      const prevId = res.previousLinkedId;
                      applyNotesUpdate((cur) => {
                        const next = linkNoteToCalendarEvent(
                          cur,
                          noteId,
                          eventId,
                          undefined,
                          options
                        );
                        return next.ok ? next.notes : cur;
                      });
                      triggerUndo('Linked note to event', () => {
                        applyNotesUpdate((cur) => {
                          const previousTargetExists =
                            prevMod === 'tasks' && prevId
                              ? tasksRef.current.some((t) => t.id === prevId)
                              : prevMod === 'calendar' && prevId
                                ? eventsRef.current.some(
                                    (ev) => ev.id === prevId
                                  )
                                : undefined;
                          const undoRes = undoCalendarEventNoteLink({
                            notes: cur,
                            noteId,
                            appliedEventId: eventId,
                            previousLinkedModule: prevMod,
                            previousLinkedId: prevId,
                            previousTargetExists,
                          });
                          return undoRes.ok ? undoRes.notes : cur;
                        });
                      });
                      return { ok: true };
                    }}
                    onUnlinkNote={(noteId) => {
                      const eventId = editingEvent.id;
                      const res = unlinkNoteFromCalendarEvent(
                        notesRef.current,
                        noteId,
                        eventId
                      );
                      if (!res.ok) return;
                      applyNotesUpdate((cur) => {
                        const next = unlinkNoteFromCalendarEvent(
                          cur,
                          noteId,
                          eventId
                        );
                        return next.ok ? next.notes : cur;
                      });
                      triggerUndo('Unlinked note from event', () => {
                        applyNotesUpdate((cur) => {
                          if (!eventsRef.current.some((ev) => ev.id === eventId)) {
                            return cur;
                          }
                          const restored = linkNoteToCalendarEvent(
                            cur,
                            noteId,
                            eventId,
                            undefined,
                            { allowReassign: false }
                          );
                          return restored.ok ? restored.notes : cur;
                        });
                      });
                    }}
                  />
                </div>
              );
            })()}
          </div>
        </div>
      )}

      {/* Unsaved Changes Dialog */}
      <UnsavedChangesDialog
        isOpen={showUnsavedPrompt}
        onContinueEditing={() => {
          pendingPostDiscardActionRef.current = null;
          setShowUnsavedPrompt(false);
        }}
        onDiscardChanges={() => {
          const pending = pendingPostDiscardActionRef.current;
          pendingPostDiscardActionRef.current = null;
          setShowUnsavedPrompt(false);
          setIsModalOpen(false);
          setFormErrors({});
          pending?.();
        }}
      />
    </div>
  );
}
