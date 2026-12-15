import React from 'react';
import {
  ArrowRight,
  ArrowUpRight,
  Bell,
  Check,
  Clock,
  Flag,
  HardDrive,
  Landmark,
  Plus,
  Repeat2,
  SlidersHorizontal,
  Sparkles,
} from 'lucide-react';
import { useDaywell } from '../context/DaywellContext';
import { getDualDateInfo } from '../lib/calendarEngine';
import { computeMonthlySummary, formatEtbCents } from '../lib/financeEngine';

interface TodayViewProps {
  onOpenQuickCapture: () => void;
  onNavigate: (tab: 'today' | 'tasks' | 'calendar' | 'notes' | 'finance' | 'projects') => void;
  onOpenBackupModal: () => void;
}

export const TodayView: React.FC<TodayViewProps> = ({
  onOpenQuickCapture,
  onNavigate,
  onOpenBackupModal,
}) => {
  const {
    state,
    todayIso,
    toggleTaskComplete,
    toggleDailyRhythmField,
  } = useDaywell();

  const dateInfo = getDualDateInfo(todayIso);
  const hour = new Date().getHours();
  const greeting =
    hour < 12 ? 'Good morning' : hour < 18 ? 'Good afternoon' : 'Good evening';

  const todayTasks = state.tasks.filter(
    (t) => t.status !== 'inbox' && (t.dueDate === todayIso || t.isMyDay)
  );
  const openTodayTasks = todayTasks.filter((t) => t.status !== 'completed');
  const nextRightThing = openTodayTasks[0];
  const priorityTasks = openTodayTasks.slice(1, 3);
  const eveningTask = openTodayTasks.find((t) => t.recurrenceLabel) ?? openTodayTasks[3];

  const activeProjects = state.projects.filter((p) => p.status === 'active');
  const primaryProject = activeProjects[0];

  const getProjectCompletion = (projectId: string) => {
    const projectTasks = state.tasks.filter((t) => t.projectId === projectId);
    if (projectTasks.length === 0) return { done: 0, total: 0, pct: 0 };
    const done = projectTasks.filter((t) => t.status === 'completed').length;
    return {
      done,
      total: projectTasks.length,
      pct: Math.round((done / projectTasks.length) * 100),
    };
  };

  const monthSummary = computeMonthlySummary(
    state.transactions,
    state.categories,
    todayIso.slice(0, 7)
  );
  const budgetLeftCents = state.monthlyBudgetCents - monthSummary.expenseCents;

  const rhythm = state.dailyRhythmByDate[todayIso] ?? {
    date: todayIso,
    responsibilities: [false, false, false] as [boolean, boolean, boolean],
    faithMorning: false,
    faithEvening: false,
    financeReviewed: false,
  };
  const rhythmDoneCount =
    rhythm.responsibilities.filter(Boolean).length +
    (rhythm.faithMorning ? 1 : 0) +
    (rhythm.faithEvening ? 1 : 0) +
    (rhythm.financeReviewed ? 1 : 0);

  return (
    <div className="space-y-6 pb-8">
      <div className="flex items-start justify-between gap-4">
        <div>
          <p className="text-[11px] font-semibold uppercase tracking-[0.08em] text-[var(--dw-text-muted)]">
            {dateInfo.weekdayEnglish}, {dateInfo.gregorian.formatted} ·{' '}
            <span className="text-[var(--dw-primary)]">
              {dateInfo.ethiopian.formattedEnglish}
            </span>
          </p>
          <h1 className="font-serif-display text-[28px] leading-9 font-bold tracking-tight text-[var(--dw-text-primary)] mt-0.5">
            Today
          </h1>
        </div>
        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={onOpenBackupModal}
            title="Settings & Backup"
            className="h-10 w-10 rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] flex items-center justify-center text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)] transition-colors"
          >
            <SlidersHorizontal className="w-4 h-4" />
          </button>
          <button
            type="button"
            onClick={onOpenQuickCapture}
            title="Quick capture"
            className="h-10 w-10 rounded-xl bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] flex items-center justify-center hover:opacity-90 transition-opacity"
          >
            <Plus className="w-5 h-5" />
          </button>
        </div>
      </div>

      <div>
        <h2 className="font-serif-display text-2xl sm:text-[26px] font-bold tracking-tight text-[var(--dw-text-primary)]">
          {greeting}, {state.userName}
        </h2>
        <p className="text-sm text-[var(--dw-text-muted)] mt-0.5">
          A little focus. A little more room. · {dateInfo.ethiopian.formattedAmharic}
        </p>
      </div>

      <div className="rounded-2xl bg-[#1B4D3E] text-white p-5 shadow-sm relative overflow-hidden">
        <div className="flex items-center justify-between mb-3">
          <span className="text-[11px] font-semibold uppercase tracking-[0.1em] text-white/80">
            Your next right thing
          </span>
          <button
            type="button"
            onClick={() => onNavigate('tasks')}
            aria-label="Open tasks"
            className="text-white/80 hover:text-white transition-colors"
          >
            <ArrowUpRight className="w-4 h-4" />
          </button>
        </div>

        {nextRightThing ? (
          <div>
            <button
              type="button"
              onClick={() => toggleTaskComplete(nextRightThing.id)}
              className="text-left group w-full"
            >
              <h3 className="font-serif-display text-xl sm:text-2xl font-bold leading-snug group-hover:underline">
                {nextRightThing.title}
              </h3>
            </button>
            <div className="flex flex-wrap items-center gap-3 mt-3 text-xs text-white/85">
              <span className="inline-flex items-center gap-1.5">
                <Clock className="w-3.5 h-3.5" />
                {nextRightThing.dueTime ? `${nextRightThing.dueTime} today` : 'Due today'}
                {nextRightThing.projectId
                  ? ` · ${
                      state.projects.find((p) => p.id === nextRightThing.projectId)?.title ?? ''
                    }`
                  : ''}
              </span>
            </div>
          </div>
        ) : (
          <div className="py-1">
            <h3 className="font-serif-display text-xl font-bold">
              Everything for today is complete.
            </h3>
            <p className="text-xs text-white/80 mt-1">
              Use Quick Capture or check your Inbox when ready.
            </p>
          </div>
        )}
      </div>

      <section>
        <div className="flex items-center justify-between mb-3">
          <h3 className="font-serif-display text-lg font-bold text-[var(--dw-text-primary)]">
            Today&apos;s priorities
          </h3>
          <button
            type="button"
            onClick={() => onNavigate('tasks')}
            className="text-xs font-semibold text-[var(--dw-primary)] hover:underline"
          >
            View all {todayTasks.length}
          </button>
        </div>

        <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] divide-y divide-[var(--dw-divider)]">
          {priorityTasks.length > 0 ? (
            priorityTasks.map((task) => (
              <div
                key={task.id}
                className="flex items-center gap-3.5 px-4 py-3.5 hover:bg-[var(--dw-subtle)]/40 transition-colors"
              >
                <button
                  type="button"
                  onClick={() => toggleTaskComplete(task.id)}
                  aria-label={`Mark ${task.title} complete`}
                  className="h-5 w-5 rounded-md border-2 border-[var(--dw-border)] flex items-center justify-center shrink-0 hover:border-[var(--dw-primary)] transition-colors"
                >
                  {task.status === 'completed' && (
                    <Check className="w-3.5 h-3.5 text-[var(--dw-primary)]" />
                  )}
                </button>
                <div className="min-w-0 flex-1">
                  <p className="text-sm font-medium text-[var(--dw-text-primary)] truncate">
                    {task.title}
                  </p>
                  <div className="flex items-center gap-2 mt-0.5 text-xs text-[var(--dw-text-muted)]">
                    {task.priority === 'high' || task.priority === 'urgent' ? (
                      <span className="inline-flex items-center gap-1 text-amber-700 dark:text-amber-400">
                        <Flag className="w-3 h-3" />
                        {task.priority === 'urgent' ? 'Urgent' : 'High priority'} · Today
                      </span>
                    ) : (
                      <span>Make time to connect · {task.dueTime ?? 'Today'}</span>
                    )}
                  </div>
                </div>
                {task.hasReminder && (
                  <Bell className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
                )}
              </div>
            ))
          ) : (
            <div className="px-4 py-4 text-sm text-[var(--dw-text-muted)]">
              No remaining priorities for today.
            </div>
          )}
        </div>
      </section>

      <section className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-4">
        <div className="flex items-center justify-between mb-3">
          <div className="flex items-center gap-2">
            <Sparkles className="w-4 h-4 text-[var(--dw-primary)]" />
            <h3 className="text-sm font-semibold text-[var(--dw-text-primary)]">
              Daily Rhythm
            </h3>
          </div>
          <span className="text-xs font-mono-tabular text-[var(--dw-text-muted)]">
            {rhythmDoneCount}/6 anchored
          </span>
        </div>
        <div className="grid grid-cols-2 sm:grid-cols-3 gap-2">
          {[
            { key: 'resp0' as const, label: 'Core Work' },
            { key: 'resp1' as const, label: 'Health & Rest' },
            { key: 'resp2' as const, label: 'Relationships' },
            { key: 'faithMorning' as const, label: 'Morning Reflection' },
            { key: 'faithEvening' as const, label: 'Evening Stillness' },
            { key: 'financeReviewed' as const, label: 'Finance Close' },
          ].map((item) => {
            const checked =
              item.key === 'resp0'
                ? rhythm.responsibilities[0]
                : item.key === 'resp1'
                ? rhythm.responsibilities[1]
                : item.key === 'resp2'
                ? rhythm.responsibilities[2]
                : rhythm[item.key];
            return (
              <button
                key={item.key}
                type="button"
                onClick={() => toggleDailyRhythmField(todayIso, item.key)}
                className={`flex items-center gap-2 px-3 py-2 rounded-xl border text-xs font-medium text-left transition-colors ${
                  checked
                    ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint-light)] text-[var(--dw-primary)]'
                    : 'border-[var(--dw-border)] text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]'
                }`}
              >
                <span
                  className={`h-4 w-4 rounded flex items-center justify-center shrink-0 ${
                    checked
                      ? 'bg-[var(--dw-primary)] text-white dark:text-[#0E241C]'
                      : 'border border-[var(--dw-border)]'
                  }`}
                >
                  {checked && <Check className="w-3 h-3" />}
                </span>
                <span className="truncate">{item.label}</span>
              </button>
            );
          })}
        </div>
      </section>

      {eveningTask && (
        <section>
          <div className="flex items-center justify-between mb-2">
            <h3 className="font-serif-display text-lg font-bold text-[var(--dw-text-primary)]">
              A little later
            </h3>
            <button
              type="button"
              onClick={() => onNavigate('tasks')}
              className="text-xs font-semibold text-[var(--dw-primary)] hover:underline"
            >
              Open tasks
            </button>
          </div>
          <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] px-4 py-3.5 flex items-center gap-3.5">
            <span className="font-mono-tabular text-xs text-[var(--dw-text-muted)] w-11 shrink-0">
              {eveningTask.dueTime ?? 'Evening'}
            </span>
            <div className="min-w-0 flex-1">
              <p className="text-sm font-medium text-[var(--dw-text-primary)] truncate">
                {eveningTask.title}
              </p>
              <p className="text-xs text-[var(--dw-text-muted)]">
                {eveningTask.recurrenceLabel ?? 'Scheduled for today'}
              </p>
            </div>
            <Repeat2 className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
          </div>
        </section>
      )}

      {primaryProject && (
        <section
          onClick={() => onNavigate('projects')}
          className="cursor-pointer rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-4 hover:border-[var(--dw-primary)]/40 transition-colors"
        >
          {(() => {
            const stats = getProjectCompletion(primaryProject.id);
            const pct = stats.total > 0 ? stats.pct : 60;
            return (
              <>
                <div className="flex items-center justify-between mb-2.5">
                  <h3 className="text-sm font-semibold text-[var(--dw-text-primary)]">
                    {primaryProject.title}
                  </h3>
                  <span className="text-xs font-mono-tabular font-semibold text-[var(--dw-text-secondary)]">
                    {pct}%
                  </span>
                </div>
                <div className="h-2 w-full rounded-full bg-[var(--dw-subtle)] overflow-hidden">
                  <div
                    className="h-full rounded-full bg-[var(--dw-primary)] transition-all"
                    style={{ width: `${pct}%` }}
                  />
                </div>
                <p className="text-xs text-[var(--dw-text-muted)] mt-2.5">
                  {stats.total > 0
                    ? `${stats.done} of ${stats.total} tasks`
                    : `${primaryProject.milestones.filter((m) => m.completed).length} of ${
                        primaryProject.milestones.length
                      } milestones`}
                  {primaryProject.dueDate
                    ? ` · Due ${getDualDateInfo(primaryProject.dueDate).gregorian.formatted}`
                    : ''}
                </p>
                {primaryProject.linkedGoalSummary && (
                  <div className="flex items-center gap-2 mt-2.5 pt-2.5 border-t border-[var(--dw-divider)] text-xs text-[var(--dw-text-secondary)]">
                    <Landmark className="w-3.5 h-3.5 text-[var(--dw-primary)]" />
                    <span>{primaryProject.linkedGoalSummary}</span>
                  </div>
                )}
              </>
            );
          })()}
        </section>
      )}

      <section className="flex items-center justify-between rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-4">
        <div>
          <p className="text-[11px] font-semibold uppercase tracking-[0.08em] text-[var(--dw-text-muted)]">
            {dateInfo.gregorian.monthFull} budget left
          </p>
          <p className="text-2xl font-bold font-mono-tabular tracking-tight text-[var(--dw-text-primary)] mt-0.5">
            {formatEtbCents(budgetLeftCents, { compact: true })}
          </p>
        </div>
        <button
          type="button"
          onClick={() => onNavigate('finance')}
          className="inline-flex items-center gap-1.5 text-sm font-semibold text-[var(--dw-primary)] hover:underline"
        >
          View finance
          <ArrowRight className="w-4 h-4" />
        </button>
      </section>

      <button
        type="button"
        onClick={onOpenBackupModal}
        className="w-full flex items-center justify-between px-4 py-3 rounded-xl bg-[var(--dw-subtle)]/70 text-xs text-[var(--dw-text-muted)] hover:text-[var(--dw-text-primary)] transition-colors"
      >
        <span className="inline-flex items-center gap-2">
          <HardDrive className="w-3.5 h-3.5" />
          Saved locally on this device · Export or restore backup
        </span>
        <ArrowRight className="w-3.5 h-3.5" />
      </button>
    </div>
  );
};
