import React, { createContext, useContext, useEffect, useMemo, useState } from 'react';
import { createInitialSeedState } from '../data/seedState';
import { getTodayEthiopiaIso } from '../lib/calendarEngine';
import { buildDoubleEntryPostings } from '../lib/financeEngine';
import {
  CalendarEventItem,
  CalendarSystem,
  DailyRhythmRecord,
  DaywellAppState,
  FinanceAccount,
  FinanceTransaction,
  NoteItem,
  ProjectItem,
  TaskItem,
  TaskPriority,
  TaskStatus,
  ThemeMode,
  TransactionKind,
} from '../types/daywell';

const STORAGE_KEY = 'daywell_web_state_v1';

interface DaywellContextValue {
  state: DaywellAppState;
  todayIso: string;
  toggleTheme: () => void;
  setPrimaryCalendar: (system: CalendarSystem) => void;
  setUserName: (name: string) => void;
  addTask: (input: {
    title: string;
    description?: string;
    status?: TaskStatus;
    priority?: TaskPriority;
    dueDate?: string;
    dueTime?: string;
    projectId?: string;
    isMyDay?: boolean;
  }) => void;
  toggleTaskComplete: (taskId: string) => void;
  promoteInboxTask: (taskId: string, dueDate?: string) => void;
  deleteTask: (taskId: string) => void;
  toggleSubtask: (taskId: string, subtaskId: string) => void;
  addProject: (input: {
    title: string;
    category: string;
    description: string;
    dueDate?: string;
  }) => void;
  toggleMilestone: (projectId: string, milestoneId: string) => void;
  addCalendarEvent: (event: Omit<CalendarEventItem, 'id'>) => void;
  deleteCalendarEvent: (eventId: string) => void;
  addNote: (input: { title: string; content: string; folderId: string }) => NoteItem;
  updateNote: (noteId: string, patch: Partial<NoteItem>) => void;
  deleteNoteForever: (noteId: string) => void;
  addFolder: (name: string) => void;
  addTransaction: (input: {
    kind: TransactionKind;
    title: string;
    amountCents: number;
    date: string;
    accountId: string;
    toAccountId?: string;
    categoryId?: string;
  }) => void;
  voidTransaction: (txId: string) => void;
  addAccount: (input: {
    name: string;
    type: FinanceAccount['type'];
    openingBalanceCents: number;
  }) => void;
  updateMonthlyBudget: (budgetCents: number) => void;
  toggleDailyRhythmField: (
    date: string,
    field: 'resp0' | 'resp1' | 'resp2' | 'faithMorning' | 'faithEvening' | 'financeReviewed'
  ) => void;
  exportBackupJson: () => string;
  importBackupJson: (raw: string) => { ok: boolean; error?: string };
  resetDemoData: () => void;
}

const DaywellContext = createContext<DaywellContextValue | null>(null);

function loadPersistedState(): DaywellAppState {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return createInitialSeedState();
    const parsed = JSON.parse(raw) as DaywellAppState;
    if (!parsed || typeof parsed !== 'object' || !Array.isArray(parsed.tasks)) {
      return createInitialSeedState();
    }
    return parsed;
  } catch {
    return createInitialSeedState();
  }
}

function makeId(prefix: string): string {
  return `${prefix}-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 7)}`;
}

export const DaywellProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [state, setState] = useState<DaywellAppState>(() => loadPersistedState());
  const todayIso = useMemo(() => getTodayEthiopiaIso(), []);

  useEffect(() => {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
    } catch {
      // Ignore quota errors in restricted preview modes
    }
  }, [state]);

  useEffect(() => {
    const root = document.documentElement;
    if (state.theme === 'dark') {
      root.classList.add('dark');
    } else {
      root.classList.remove('dark');
    }
  }, [state.theme]);

  const value = useMemo<DaywellContextValue>(() => {
    return {
      state,
      todayIso,
      toggleTheme: () => {
        setState((prev) => ({
          ...prev,
          theme: (prev.theme === 'light' ? 'dark' : 'light') as ThemeMode,
        }));
      },
      setPrimaryCalendar: (system) => {
        setState((prev) => ({ ...prev, primaryCalendar: system }));
      },
      setUserName: (name) => {
        const trimmed = name.trim();
        if (!trimmed) return;
        setState((prev) => ({ ...prev, userName: trimmed }));
      },
      addTask: (input) => {
        const newTask: TaskItem = {
          id: makeId('task'),
          title: input.title.trim(),
          description: input.description?.trim() || undefined,
          status: input.status ?? 'not_started',
          priority: input.priority ?? 'medium',
          dueDate: input.dueDate || undefined,
          dueTime: input.dueTime || undefined,
          projectId: input.projectId || undefined,
          isMyDay: input.isMyDay ?? input.dueDate === todayIso,
          subtasks: [],
          createdAt: new Date().toISOString(),
        };
        setState((prev) => ({ ...prev, tasks: [newTask, ...prev.tasks] }));
      },
      toggleTaskComplete: (taskId) => {
        setState((prev) => ({
          ...prev,
          tasks: prev.tasks.map((t) => {
            if (t.id !== taskId) return t;
            const isCompleted = t.status === 'completed';
            return {
              ...t,
              status: isCompleted ? 'not_started' : 'completed',
              completedAt: isCompleted ? undefined : new Date().toISOString(),
            };
          }),
        }));
      },
      promoteInboxTask: (taskId, dueDate) => {
        setState((prev) => ({
          ...prev,
          tasks: prev.tasks.map((t) =>
            t.id === taskId
              ? {
                  ...t,
                  status: 'not_started',
                  dueDate: dueDate ?? todayIso,
                  isMyDay: (dueDate ?? todayIso) === todayIso,
                }
              : t
          ),
        }));
      },
      deleteTask: (taskId) => {
        setState((prev) => ({
          ...prev,
          tasks: prev.tasks.filter((t) => t.id !== taskId),
        }));
      },
      toggleSubtask: (taskId, subtaskId) => {
        setState((prev) => ({
          ...prev,
          tasks: prev.tasks.map((t) =>
            t.id !== taskId
              ? t
              : {
                  ...t,
                  subtasks: t.subtasks.map((st) =>
                    st.id === subtaskId ? { ...st, done: !st.done } : st
                  ),
                }
          ),
        }));
      },
      addProject: (input) => {
        const project: ProjectItem = {
          id: makeId('proj'),
          title: input.title.trim(),
          category: input.category.trim() || 'Personal',
          description: input.description.trim(),
          status: 'active',
          dueDate: input.dueDate || undefined,
          iconKey: 'target',
          milestones: [],
        };
        setState((prev) => ({ ...prev, projects: [project, ...prev.projects] }));
      },
      toggleMilestone: (projectId, milestoneId) => {
        setState((prev) => ({
          ...prev,
          projects: prev.projects.map((p) =>
            p.id !== projectId
              ? p
              : {
                  ...p,
                  milestones: p.milestones.map((m) =>
                    m.id === milestoneId ? { ...m, completed: !m.completed } : m
                  ),
                }
          ),
        }));
      },
      addCalendarEvent: (event) => {
        const created: CalendarEventItem = {
          ...event,
          id: makeId('evt'),
        };
        setState((prev) => ({
          ...prev,
          calendarEvents: [...prev.calendarEvents, created],
        }));
      },
      deleteCalendarEvent: (eventId) => {
        setState((prev) => ({
          ...prev,
          calendarEvents: prev.calendarEvents.filter((e) => e.id !== eventId),
        }));
      },
      addNote: (input) => {
        const now = new Date().toISOString();
        const note: NoteItem = {
          id: makeId('note'),
          title: input.title.trim() || 'Untitled note',
          content: input.content,
          folderId: input.folderId || 'folder-general',
          pinned: false,
          archived: false,
          trashed: false,
          updatedAt: now,
          createdAt: now,
        };
        setState((prev) => ({ ...prev, notes: [note, ...prev.notes] }));
        return note;
      },
      updateNote: (noteId, patch) => {
        setState((prev) => ({
          ...prev,
          notes: prev.notes.map((n) =>
            n.id === noteId ? { ...n, ...patch, updatedAt: new Date().toISOString() } : n
          ),
        }));
      },
      deleteNoteForever: (noteId) => {
        setState((prev) => ({
          ...prev,
          notes: prev.notes.filter((n) => n.id !== noteId),
        }));
      },
      addFolder: (name) => {
        const trimmed = name.trim();
        if (!trimmed) return;
        setState((prev) => ({
          ...prev,
          noteFolders: [
            ...prev.noteFolders,
            { id: makeId('folder'), name: trimmed, parentId: null, pinned: false },
          ],
        }));
      },
      addTransaction: (input) => {
        const postings = buildDoubleEntryPostings({
          kind: input.kind,
          amountCents: input.amountCents,
          accountId: input.accountId,
          toAccountId: input.toAccountId,
        });
        const tx: FinanceTransaction = {
          id: makeId('tx'),
          kind: input.kind,
          title: input.title.trim(),
          amountCents: input.amountCents,
          date: input.date,
          accountId: input.accountId,
          toAccountId: input.kind === 'transfer' ? input.toAccountId : undefined,
          categoryId: input.kind === 'transfer' ? undefined : input.categoryId,
          postings,
          createdAt: new Date().toISOString(),
        };
        setState((prev) => ({
          ...prev,
          transactions: [tx, ...prev.transactions],
        }));
      },
      voidTransaction: (txId) => {
        setState((prev) => ({
          ...prev,
          transactions: prev.transactions.map((tx) =>
            tx.id === txId ? { ...tx, voided: !tx.voided } : tx
          ),
        }));
      },
      addAccount: (input) => {
        const account: FinanceAccount = {
          id: makeId('acc'),
          name: input.name.trim(),
          type: input.type,
          openingBalanceCents: input.openingBalanceCents,
          isArchived: false,
        };
        setState((prev) => ({ ...prev, accounts: [...prev.accounts, account] }));
      },
      updateMonthlyBudget: (budgetCents) => {
        if (!Number.isInteger(budgetCents) || budgetCents < 0) return;
        setState((prev) => ({ ...prev, monthlyBudgetCents: budgetCents }));
      },
      toggleDailyRhythmField: (date, field) => {
        setState((prev) => {
          const existing: DailyRhythmRecord = prev.dailyRhythmByDate[date] ?? {
            date,
            responsibilities: [false, false, false],
            faithMorning: false,
            faithEvening: false,
            financeReviewed: false,
          };
          const updated: DailyRhythmRecord = {
            ...existing,
            responsibilities: [...existing.responsibilities] as [boolean, boolean, boolean],
          };
          if (field === 'resp0') updated.responsibilities[0] = !updated.responsibilities[0];
          if (field === 'resp1') updated.responsibilities[1] = !updated.responsibilities[1];
          if (field === 'resp2') updated.responsibilities[2] = !updated.responsibilities[2];
          if (field === 'faithMorning') updated.faithMorning = !updated.faithMorning;
          if (field === 'faithEvening') updated.faithEvening = !updated.faithEvening;
          if (field === 'financeReviewed') updated.financeReviewed = !updated.financeReviewed;

          return {
            ...prev,
            dailyRhythmByDate: {
              ...prev.dailyRhythmByDate,
              [date]: updated,
            },
          };
        });
      },
      exportBackupJson: () => {
        return JSON.stringify(
          {
            format: 'daywell_web_backup',
            formatVersion: 2,
            exportedAt: new Date().toISOString(),
            payload: state,
          },
          null,
          2
        );
      },
      importBackupJson: (raw) => {
        try {
          const parsed = JSON.parse(raw);
          const candidate = parsed?.payload ?? parsed;
          if (
            !candidate ||
            typeof candidate !== 'object' ||
            !Array.isArray(candidate.tasks) ||
            !Array.isArray(candidate.accounts) ||
            !Array.isArray(candidate.transactions)
          ) {
            return { ok: false, error: 'Invalid Daywell backup file structure.' };
          }
          setState(candidate as DaywellAppState);
          return { ok: true };
        } catch {
          return { ok: false, error: 'Could not parse JSON backup file.' };
        }
      },
      resetDemoData: () => {
        setState(createInitialSeedState());
      },
    };
  }, [state, todayIso]);

  return <DaywellContext.Provider value={value}>{children}</DaywellContext.Provider>;
};

export function useDaywell(): DaywellContextValue {
  const ctx = useContext(DaywellContext);
  if (!ctx) {
    throw new Error('useDaywell must be used inside DaywellProvider');
  }
  return ctx;
}
