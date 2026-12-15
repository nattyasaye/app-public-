import React, { useState } from 'react';
import {
  ArrowLeft,
  Check,
  ChevronRight,
  CircleDashed,
  Home,
  Languages,
  Layers,
  Plus,
  Target,
} from 'lucide-react';
import { useDaywell } from '../context/DaywellContext';
import { getDualDateInfo } from '../lib/calendarEngine';
import { ProjectItem, ProjectStatus } from '../types/daywell';

export const ProjectsView: React.FC = () => {
  const { state, addProject, toggleMilestone, toggleTaskComplete } = useDaywell();
  const [filter, setFilter] = useState<ProjectStatus>('active');
  const [selectedProjectId, setSelectedProjectId] = useState<string | null>(null);
  const [showNewForm, setShowNewForm] = useState(false);
  const [title, setTitle] = useState('');
  const [category, setCategory] = useState('Career');
  const [description, setDescription] = useState('');

  const filteredProjects = state.projects.filter((p) => p.status === filter);
  const selectedProject = state.projects.find((p) => p.id === selectedProjectId) ?? null;

  const getProjectIcon = (key: ProjectItem['iconKey']) => {
    switch (key) {
      case 'layout':
        return <Layers className="w-5 h-5" />;
      case 'home':
        return <Home className="w-5 h-5" />;
      case 'languages':
        return <Languages className="w-5 h-5" />;
      default:
        return <Target className="w-5 h-5" />;
    }
  };

  const getStats = (project: ProjectItem) => {
    const linkedTasks = state.tasks.filter((t) => t.projectId === project.id);
    const total = linkedTasks.length + project.milestones.length;
    const done =
      linkedTasks.filter((t) => t.status === 'completed').length +
      project.milestones.filter((m) => m.completed).length;
    const pct = total > 0 ? Math.round((done / total) * 100) : 0;
    return { linkedTasks, total, done, pct };
  };

  const handleCreate = (e: React.FormEvent) => {
    e.preventDefault();
    if (!title.trim()) return;
    addProject({ title, category, description });
    setTitle('');
    setDescription('');
    setShowNewForm(false);
  };

  if (selectedProject) {
    const stats = getStats(selectedProject);
    return (
      <div className="space-y-6 pb-8">
        <div className="flex items-center gap-3">
          <button
            type="button"
            onClick={() => setSelectedProjectId(null)}
            className="h-9 w-9 rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] flex items-center justify-center text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]"
          >
            <ArrowLeft className="w-4 h-4" />
          </button>
          <div>
            <p className="text-[11px] font-semibold uppercase tracking-[0.08em] text-[var(--dw-text-muted)]">
              Project / {selectedProject.category}
            </p>
            <h1 className="font-serif-display text-2xl font-bold text-[var(--dw-text-primary)]">
              {selectedProject.title}
            </h1>
          </div>
        </div>

        <div className="rounded-2xl bg-[var(--dw-secondary-mint)]/75 border border-[var(--dw-primary)]/15 p-5">
          <div className="flex items-baseline justify-between mb-3">
            <span className="font-serif-display text-4xl font-bold tabular-nums text-[var(--dw-text-primary)]">
              {stats.pct}%
            </span>
            {selectedProject.dueDate && (
              <span className="text-xs font-medium text-[var(--dw-text-secondary)]">
                Due {getDualDateInfo(selectedProject.dueDate).gregorian.formatted}
              </span>
            )}
          </div>
          <div className="h-2 w-full rounded-full bg-[var(--dw-card)]/80 overflow-hidden">
            <div
              className="h-full rounded-full bg-[var(--dw-primary)] transition-all"
              style={{ width: `${stats.pct}%` }}
            />
          </div>
          <p className="text-xs text-[var(--dw-text-secondary)] mt-2.5">
            {stats.done} of {stats.total} milestones &amp; tasks complete
          </p>
        </div>

        <p className="text-sm text-[var(--dw-text-secondary)] leading-relaxed">
          {selectedProject.description}
        </p>

        <section>
          <h2 className="font-serif-display text-lg font-bold text-[var(--dw-text-primary)] mb-2.5">
            Milestones
          </h2>
          <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] divide-y divide-[var(--dw-divider)]">
            {selectedProject.milestones.length > 0 ? (
              selectedProject.milestones.map((m) => (
                <button
                  key={m.id}
                  type="button"
                  onClick={() => toggleMilestone(selectedProject.id, m.id)}
                  className="w-full flex items-center gap-3.5 px-4 py-3.5 text-left hover:bg-[var(--dw-subtle)]/40 transition-colors"
                >
                  {m.completed ? (
                    <span className="h-5 w-5 rounded-full bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] flex items-center justify-center">
                      <Check className="w-3.5 h-3.5" />
                    </span>
                  ) : (
                    <CircleDashed className="w-5 h-5 text-[var(--dw-text-muted)]" />
                  )}
                  <div className="flex-1 min-w-0">
                    <p className="text-sm font-medium text-[var(--dw-text-primary)]">
                      {m.title}
                    </p>
                    <p className="text-xs text-[var(--dw-text-muted)]">
                      {m.completed ? 'Complete' : 'In progress'}
                      {m.dueDate ? ` · ${getDualDateInfo(m.dueDate).gregorian.formatted}` : ''}
                    </p>
                  </div>
                </button>
              ))
            ) : (
              <div className="p-4 text-sm text-[var(--dw-text-muted)]">
                No milestones yet.
              </div>
            )}
          </div>
        </section>

        <section>
          <h2 className="font-serif-display text-lg font-bold text-[var(--dw-text-primary)] mb-2.5">
            Linked Tasks ({stats.linkedTasks.length})
          </h2>
          <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] divide-y divide-[var(--dw-divider)]">
            {stats.linkedTasks.length > 0 ? (
              stats.linkedTasks.map((t) => (
                <button
                  key={t.id}
                  type="button"
                  onClick={() => toggleTaskComplete(t.id)}
                  className="w-full flex items-center gap-3 px-4 py-3 text-left hover:bg-[var(--dw-subtle)]/40"
                >
                  <span
                    className={`h-5 w-5 rounded-md border-2 flex items-center justify-center ${
                      t.status === 'completed'
                        ? 'bg-[var(--dw-primary)] border-[var(--dw-primary)] text-white'
                        : 'border-[var(--dw-border)]'
                    }`}
                  >
                    {t.status === 'completed' && <Check className="w-3.5 h-3.5" />}
                  </span>
                  <span
                    className={`text-sm ${
                      t.status === 'completed'
                        ? 'line-through text-[var(--dw-text-muted)]'
                        : 'text-[var(--dw-text-primary)]'
                    }`}
                  >
                    {t.title}
                  </span>
                </button>
              ))
            ) : (
              <div className="p-4 text-sm text-[var(--dw-text-muted)]">
                No linked tasks yet.
              </div>
            )}
          </div>
        </section>
      </div>
    );
  }

  return (
    <div className="space-y-5 pb-8">
      <div className="flex items-start justify-between">
        <div>
          <p className="text-[11px] font-semibold uppercase tracking-[0.08em] text-[var(--dw-text-muted)]">
            Make room for the meaningful
          </p>
          <h1 className="font-serif-display text-[28px] leading-9 font-bold tracking-tight text-[var(--dw-text-primary)] mt-0.5">
            Projects
          </h1>
        </div>
        <button
          type="button"
          onClick={() => setShowNewForm((v) => !v)}
          className="h-10 w-10 rounded-xl bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] flex items-center justify-center hover:opacity-90"
          aria-label="New project"
        >
          <Plus className="w-5 h-5" />
        </button>
      </div>

      {showNewForm && (
        <form
          onSubmit={handleCreate}
          className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-4 space-y-3"
        >
          <input
            type="text"
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            placeholder="Project title..."
            className="w-full rounded-xl border border-[var(--dw-border)] bg-[var(--dw-subtle)]/40 px-3 py-2 text-sm text-[var(--dw-text-primary)] focus:outline-none focus:border-[var(--dw-primary)]"
          />
          <div className="flex gap-2">
            <input
              type="text"
              value={category}
              onChange={(e) => setCategory(e.target.value)}
              placeholder="Category"
              className="w-36 rounded-xl border border-[var(--dw-border)] bg-[var(--dw-subtle)]/40 px-3 py-2 text-sm text-[var(--dw-text-primary)] focus:outline-none"
            />
            <input
              type="text"
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              placeholder="Short guiding sentence..."
              className="flex-1 rounded-xl border border-[var(--dw-border)] bg-[var(--dw-subtle)]/40 px-3 py-2 text-sm text-[var(--dw-text-primary)] focus:outline-none"
            />
          </div>
          <div className="flex justify-end gap-2">
            <button
              type="button"
              onClick={() => setShowNewForm(false)}
              className="px-3 py-1.5 rounded-lg text-xs text-[var(--dw-text-muted)]"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={!title.trim()}
              className="px-4 py-1.5 rounded-lg bg-[var(--dw-primary)] dark:bg-[#1B4D3E] text-white text-xs font-semibold disabled:opacity-40"
            >
              Create project
            </button>
          </div>
        </form>
      )}

      <div className="flex items-center gap-2">
        {(
          [
            { id: 'active', label: 'Active' },
            { id: 'completed', label: 'Completed' },
            { id: 'archived', label: 'Archived' },
          ] as const
        ).map((tab) => {
          const count = state.projects.filter((p) => p.status === tab.id).length;
          return (
            <button
              key={tab.id}
              type="button"
              onClick={() => setFilter(tab.id)}
              className={`inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-full text-xs font-semibold border transition-colors ${
                filter === tab.id
                  ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                  : 'border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)]'
              }`}
            >
              <span>{tab.label}</span>
              <span className="font-mono-tabular opacity-80">{count}</span>
            </button>
          );
        })}
      </div>

      <div className="space-y-3.5">
        {filteredProjects.map((project) => {
          const stats = getStats(project);
          return (
            <button
              key={project.id}
              type="button"
              onClick={() => setSelectedProjectId(project.id)}
              className="w-full text-left rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-4 hover:border-[var(--dw-primary)]/40 transition-colors"
            >
              <div className="flex items-start justify-between gap-3">
                <div className="flex items-start gap-3">
                  <div className="h-11 w-11 rounded-xl bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] flex items-center justify-center shrink-0">
                    {getProjectIcon(project.iconKey)}
                  </div>
                  <div>
                    <h3 className="text-base font-semibold text-[var(--dw-text-primary)]">
                      {project.title}
                    </h3>
                    <p className="text-xs text-[var(--dw-text-muted)] mt-0.5">
                      {project.dueDate
                        ? `Due ${getDualDateInfo(project.dueDate).gregorian.formatted}`
                        : 'No deadline'}{' '}
                      · {project.category}
                    </p>
                  </div>
                </div>
                <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)] mt-1 shrink-0" />
              </div>

              <p className="text-sm text-[var(--dw-text-secondary)] mt-3">
                {project.description}
              </p>

              <div className="h-2 w-full rounded-full bg-[var(--dw-subtle)] overflow-hidden mt-3.5">
                <div
                  className="h-full rounded-full bg-[var(--dw-primary)] transition-all"
                  style={{ width: `${stats.pct}%` }}
                />
              </div>

              <div className="flex items-center justify-between text-xs text-[var(--dw-text-muted)] mt-2">
                <span>
                  {stats.done} of {stats.total} items complete
                </span>
                <span className="font-mono-tabular font-semibold text-[var(--dw-text-primary)]">
                  {stats.pct}%
                </span>
              </div>
            </button>
          );
        })}

        {filteredProjects.length === 0 && (
          <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-8 text-center text-sm text-[var(--dw-text-muted)]">
            No {filter} projects yet.
          </div>
        )}
      </div>
    </div>
  );
};
