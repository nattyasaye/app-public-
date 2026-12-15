import React, { useMemo, useState } from 'react';
import {
  ArrowRight,
  Bell,
  Calendar,
  Check,
  Flag,
  Inbox,
  Plus,
  Repeat2,
  Search,
  Trash2,
} from 'lucide-react';
import { useDaywell } from '../context/DaywellContext';
import { getDualDateInfo } from '../lib/calendarEngine';
import { TaskItem, TaskPriority } from '../types/daywell';

interface TasksViewProps {
  onOpenQuickCapture: () => void;
}

type TasksSubTab = 'inbox' | 'today' | 'upcoming';

const PRIORITY_WEIGHT: Record<TaskPriority, number> = {
  urgent: 4,
  high: 3,
  medium: 2,
  low: 1,
};

export const TasksView: React.FC<TasksViewProps> = ({ onOpenQuickCapture }) => {
  const {
    state,
    todayIso,
    addTask,
    toggleTaskComplete,
    promoteInboxTask,
    deleteTask,
    toggleSubtask,
  } = useDaywell();

  const [subTab, setSubTab] = useState<TasksSubTab>('today');
  const [search, setSearch] = useState('');
  const [sortBy, setSortBy] = useState<'time' | 'priority'>('time');
  const [inlineTitle, setInlineTitle] = useState('');

  const dateInfo = getDualDateInfo(todayIso);

  const inboxTasks = useMemo(
    () => state.tasks.filter((t) => t.status === 'inbox'),
    [state.tasks]
  );

  const todayTasks = useMemo(
    () =>
      state.tasks.filter(
        (t) => t.status !== 'inbox' && (t.dueDate === todayIso || t.isMyDay)
      ),
    [state.tasks, todayIso]
  );

  const upcomingTasks = useMemo(
    () =>
      state.tasks.filter(
        (t) => t.status !== 'inbox' && t.dueDate && t.dueDate > todayIso
      ),
    [state.tasks, todayIso]
  );

  const visibleTasks = useMemo(() => {
    const base =
      subTab === 'inbox'
        ? inboxTasks
        : subTab === 'today'
        ? todayTasks
        : upcomingTasks;

    const q = search.trim().toLowerCase();
    const filtered = q
      ? base.filter(
          (t) =>
            t.title.toLowerCase().includes(q) ||
            (t.description?.toLowerCase().includes(q) ?? false)
        )
      : base;

    return [...filtered].sort((a, b) => {
      if (a.status === 'completed' && b.status !== 'completed') return 1;
      if (a.status !== 'completed' && b.status === 'completed') return -1;
      if (sortBy === 'priority') {
        return PRIORITY_WEIGHT[b.priority] - PRIORITY_WEIGHT[a.priority];
      }
      return (a.dueTime ?? '99:99').localeCompare(b.dueTime ?? '99:99');
    });
  }, [subTab, inboxTasks, todayTasks, upcomingTasks, search, sortBy]);

  const completedTodayCount = todayTasks.filter((t) => t.status === 'completed').length;

  const handleInlineAdd = (e: React.FormEvent) => {
    e.preventDefault();
    if (!inlineTitle.trim()) return;
    addTask({
      title: inlineTitle.trim(),
      status: subTab === 'inbox' ? 'inbox' : 'not_started',
      dueDate: subTab === 'today' ? todayIso : undefined,
      isMyDay: subTab === 'today',
    });
    setInlineTitle('');
  };

  const renderTaskRow = (task: TaskItem) => {
    const isCompleted = task.status === 'completed';
    const project = task.projectId
      ? state.projects.find((p) => p.id === task.projectId)
      : undefined;

    return (
      <div
        key={task.id}
        className="px-4 py-3.5 hover:bg-[var(--dw-subtle)]/35 transition-colors"
      >
        <div className="flex items-start gap-3.5">
          <button
            type="button"
            onClick={() => toggleTaskComplete(task.id)}
            aria-label={`Toggle ${task.title}`}
            className={`mt-0.5 h-5 w-5 rounded-md border-2 flex items-center justify-center shrink-0 transition-colors ${
              isCompleted
                ? 'bg-[var(--dw-primary)] border-[var(--dw-primary)] text-white dark:text-[#0E241C]'
                : 'border-[var(--dw-border)] hover:border-[var(--dw-primary)]'
            }`}
          >
            {isCompleted && <Check className="w-3.5 h-3.5" />}
          </button>

          <div className="min-w-0 flex-1">
            <p
              className={`text-sm font-medium ${
                isCompleted
                  ? 'line-through text-[var(--dw-text-muted)]'
                  : 'text-[var(--dw-text-primary)]'
              }`}
            >
              {task.title}
            </p>
            <div className="flex flex-wrap items-center gap-2 mt-1 text-xs text-[var(--dw-text-muted)]">
              {(task.priority === 'high' || task.priority === 'urgent') && !isCompleted && (
                <span className="inline-flex items-center gap-1 text-amber-700 dark:text-amber-400">
                  <Flag className="w-3 h-3" />
                  {task.priority === 'urgent' ? 'Urgent' : 'High'}
                </span>
              )}
              {task.dueTime && <span>{task.dueTime}</span>}
              {task.dueDate && task.dueDate !== todayIso && (
                <span className="inline-flex items-center gap-1">
                  <Calendar className="w-3 h-3" />
                  {getDualDateInfo(task.dueDate).gregorian.formatted}
                </span>
              )}
              {project && <span>· {project.title}</span>}
              {task.recurrenceLabel && <span>· {task.recurrenceLabel}</span>}
            </div>

            {task.subtasks.length > 0 && (
              <div className="mt-2.5 space-y-1.5 pl-1 border-l-2 border-[var(--dw-divider)]">
                {task.subtasks.map((st) => (
                  <button
                    key={st.id}
                    type="button"
                    onClick={() => toggleSubtask(task.id, st.id)}
                    className="flex items-center gap-2 text-xs text-left text-[var(--dw-text-secondary)] hover:text-[var(--dw-text-primary)]"
                  >
                    <span
                      className={`h-3.5 w-3.5 rounded flex items-center justify-center border ${
                        st.done
                          ? 'bg-[var(--dw-primary)] border-[var(--dw-primary)] text-white'
                          : 'border-[var(--dw-border)]'
                      }`}
                    >
                      {st.done && <Check className="w-2.5 h-2.5" />}
                    </span>
                    <span className={st.done ? 'line-through opacity-60' : ''}>
                      {st.title}
                    </span>
                  </button>
                ))}
              </div>
            )}
          </div>

          <div className="flex items-center gap-1.5 shrink-0">
            {task.status === 'inbox' && (
              <button
                type="button"
                onClick={() => promoteInboxTask(task.id, todayIso)}
                title="Move to Today"
                className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-[11px] font-semibold bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] hover:opacity-90"
              >
                Today
                <ArrowRight className="w-3 h-3" />
              </button>
            )}
            {task.hasReminder && <Bell className="w-3.5 h-3.5 text-[var(--dw-text-muted)]" />}
            {task.recurrenceLabel && (
              <Repeat2 className="w-3.5 h-3.5 text-[var(--dw-text-muted)]" />
            )}
            <button
              type="button"
              onClick={() => deleteTask(task.id)}
              aria-label={`Delete ${task.title}`}
              className="p-1.5 rounded-lg text-[var(--dw-text-muted)] hover:text-red-600 hover:bg-red-50 dark:hover:bg-red-950/40 transition-colors"
            >
              <Trash2 className="w-3.5 h-3.5" />
            </button>
          </div>
        </div>
      </div>
    );
  };

  return (
    <div className="space-y-5 pb-8">
      <div className="flex items-start justify-between">
        <div>
          <p className="text-[11px] font-semibold uppercase tracking-[0.08em] text-[var(--dw-text-muted)]">
            A clear next step
          </p>
          <h1 className="font-serif-display text-[28px] leading-9 font-bold tracking-tight text-[var(--dw-text-primary)] mt-0.5">
            Tasks
          </h1>
        </div>
        <button
          type="button"
          onClick={onOpenQuickCapture}
          className="h-10 w-10 rounded-xl bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] flex items-center justify-center hover:opacity-90"
          aria-label="New task"
        >
          <Plus className="w-5 h-5" />
        </button>
      </div>

      <div className="relative">
        <Search className="w-4 h-4 text-[var(--dw-text-muted)] absolute left-3.5 top-1/2 -translate-y-1/2" />
        <input
          type="text"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          placeholder="Search your tasks"
          className="w-full rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] pl-10 pr-4 py-2.5 text-sm text-[var(--dw-text-primary)] placeholder:text-[var(--dw-text-muted)] focus:outline-none focus:border-[var(--dw-primary)]"
        />
      </div>

      <div className="flex items-center justify-between gap-2 flex-wrap">
        <div className="flex items-center gap-2">
          {(
            [
              { id: 'inbox', label: 'Inbox', count: inboxTasks.length },
              { id: 'today', label: 'Today', count: todayTasks.length },
              { id: 'upcoming', label: 'Upcoming', count: upcomingTasks.length },
            ] as const
          ).map((tab) => (
            <button
              key={tab.id}
              type="button"
              onClick={() => setSubTab(tab.id)}
              className={`inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-full text-xs font-semibold border transition-colors ${
                subTab === tab.id
                  ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                  : 'border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]'
              }`}
            >
              <span>{tab.label}</span>
              <span className="font-mono-tabular opacity-80">{tab.count}</span>
            </button>
          ))}
        </div>

        <button
          type="button"
          onClick={() => setSortBy((s) => (s === 'time' ? 'priority' : 'time'))}
          className="px-3 py-1.5 rounded-full border border-[var(--dw-border)] bg-[var(--dw-card)] text-xs font-medium text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]"
        >
          Sort: {sortBy === 'time' ? 'By time' : 'By priority'}
        </button>
      </div>

      {subTab === 'today' && (
        <div className="flex items-baseline gap-2">
          <span className="font-serif-display text-3xl font-bold text-[var(--dw-text-primary)] tabular-nums">
            {completedTodayCount} of {todayTasks.length}
          </span>
          <span className="text-xs text-[var(--dw-text-muted)]">completed today</span>
        </div>
      )}

      <form onSubmit={handleInlineAdd} className="flex gap-2">
        <input
          type="text"
          value={inlineTitle}
          onChange={(e) => setInlineTitle(e.target.value)}
          placeholder={
            subTab === 'inbox'
              ? 'Capture an unorganized task to Inbox...'
              : 'Add a task for today...'
          }
          className="flex-1 rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] px-3.5 py-2.5 text-sm text-[var(--dw-text-primary)] placeholder:text-[var(--dw-text-muted)] focus:outline-none focus:border-[var(--dw-primary)]"
        />
        <button
          type="submit"
          disabled={!inlineTitle.trim()}
          className="px-4 py-2.5 rounded-xl bg-[var(--dw-primary)] dark:bg-[#1B4D3E] text-white text-sm font-semibold disabled:opacity-40"
        >
          Add
        </button>
      </form>

      <section>
        {subTab === 'today' && (
          <h3 className="font-serif-display text-base font-bold text-[var(--dw-text-primary)] mb-2">
            {dateInfo.weekdayEnglish}, {dateInfo.gregorian.monthFull} {dateInfo.gregorian.day}
          </h3>
        )}
        <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] divide-y divide-[var(--dw-divider)]">
          {visibleTasks.length > 0 ? (
            visibleTasks.map(renderTaskRow)
          ) : (
            <div className="p-6 text-center text-sm text-[var(--dw-text-muted)]">
              No tasks in {subTab}.
            </div>
          )}
        </div>
      </section>

      {inboxTasks.length > 0 && subTab !== 'inbox' && (
        <button
          type="button"
          onClick={() => setSubTab('inbox')}
          className="w-full text-left rounded-2xl bg-[var(--dw-secondary-mint)]/70 border border-[var(--dw-primary)]/15 p-4 hover:bg-[var(--dw-secondary-mint)] transition-colors"
        >
          <div className="flex items-center gap-2 text-sm font-semibold text-[var(--dw-text-primary)]">
            <Inbox className="w-4 h-4 text-[var(--dw-primary)]" />
            Capture first. Organize later.
          </div>
          <p className="text-xs text-[var(--dw-text-secondary)] mt-1">
            Your Inbox has {inboxTasks.length} unorganized item
            {inboxTasks.length === 1 ? '' : 's'}. Add a project or schedule for today when ready.
          </p>
        </button>
      )}
    </div>
  );
};
