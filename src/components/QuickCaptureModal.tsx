import React, { useState } from 'react';
import { Bell, Calendar, CheckCircle2, FileText, Inbox, X } from 'lucide-react';
import { useDaywell } from '../context/DaywellContext';
import { TaskPriority } from '../types/daywell';

interface QuickCaptureModalProps {
  isOpen: boolean;
  onClose: () => void;
}

type CaptureMode = 'task' | 'note' | 'reminder';

export const QuickCaptureModal: React.FC<QuickCaptureModalProps> = ({ isOpen, onClose }) => {
  const { state, todayIso, addTask, addNote } = useDaywell();
  const [mode, setMode] = useState<CaptureMode>('task');
  const [title, setTitle] = useState('');
  const [details, setDetails] = useState('');
  const [dueToday, setDueToday] = useState(false);
  const [hasReminder, setHasReminder] = useState(false);
  const [priority, setPriority] = useState<TaskPriority>('medium');
  const [folderId, setFolderId] = useState(state.noteFolders[0]?.id ?? 'folder-general');

  if (!isOpen) return null;

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!title.trim()) return;

    if (mode === 'note') {
      addNote({
        title: title.trim(),
        content: details.trim(),
        folderId,
      });
    } else {
      addTask({
        title: title.trim(),
        description: details.trim() || undefined,
        status: dueToday ? 'not_started' : 'inbox',
        priority,
        dueDate: dueToday ? todayIso : undefined,
        isMyDay: dueToday,
      });
    }

    setTitle('');
    setDetails('');
    setDueToday(false);
    setHasReminder(false);
    onClose();
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-end sm:items-center justify-center bg-black/45 backdrop-blur-[1px] p-0 sm:p-4"
      onClick={onClose}
    >
      <div
        className="w-full max-w-lg rounded-t-3xl sm:rounded-3xl bg-[var(--dw-card)] border border-[var(--dw-border)] shadow-xl p-6 transition-all"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="mx-auto mb-4 h-1 w-10 rounded-full bg-[var(--dw-border)] sm:hidden" />

        <div className="flex items-center justify-between mb-4">
          <h2 className="font-serif-display text-2xl font-bold tracking-tight text-[var(--dw-text-primary)]">
            Quick capture
          </h2>
          <button
            type="button"
            onClick={onClose}
            aria-label="Close quick capture"
            className="h-9 w-9 rounded-full flex items-center justify-center text-[var(--dw-text-muted)] hover:bg-[var(--dw-subtle)] transition-colors"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        <div className="flex items-center gap-2 mb-5">
          <button
            type="button"
            onClick={() => setMode('task')}
            className={`inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-full text-xs font-semibold border transition-colors ${
              mode === 'task'
                ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                : 'border-[var(--dw-border)] text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]'
            }`}
          >
            <CheckCircle2 className="w-3.5 h-3.5" />
            Task
          </button>
          <button
            type="button"
            onClick={() => setMode('note')}
            className={`inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-full text-xs font-semibold border transition-colors ${
              mode === 'note'
                ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                : 'border-[var(--dw-border)] text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]'
            }`}
          >
            <FileText className="w-3.5 h-3.5" />
            Note
          </button>
          <button
            type="button"
            onClick={() => {
              setMode('reminder');
              setHasReminder(true);
              setDueToday(true);
            }}
            className={`inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-full text-xs font-semibold border transition-colors ${
              mode === 'reminder'
                ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                : 'border-[var(--dw-border)] text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]'
            }`}
          >
            <Bell className="w-3.5 h-3.5" />
            Reminder
          </button>
        </div>

        <form onSubmit={handleSubmit} className="space-y-4">
          <div>
            <label className="block text-[11px] font-semibold uppercase tracking-wider text-[var(--dw-text-muted)] mb-1.5">
              What&apos;s on your mind?
            </label>
            <input
              type="text"
              autoFocus
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              placeholder={
                mode === 'note'
                  ? 'Note title or thought...'
                  : 'e.g. Ask landlord about move-in time'
              }
              className="w-full rounded-xl border-2 border-[var(--dw-primary)] bg-[var(--dw-card)] px-3.5 py-3 text-base text-[var(--dw-text-primary)] placeholder:text-[var(--dw-text-muted)] focus:outline-none"
            />
          </div>

          <div>
            <textarea
              rows={2}
              value={details}
              onChange={(e) => setDetails(e.target.value)}
              placeholder="+ Add details (optional)"
              className="w-full rounded-xl border border-[var(--dw-border)] bg-[var(--dw-subtle)]/50 px-3.5 py-2.5 text-sm text-[var(--dw-text-primary)] placeholder:text-[var(--dw-text-muted)] focus:outline-none focus:border-[var(--dw-primary)]"
            />
          </div>

          {mode !== 'note' ? (
            <div className="flex flex-wrap items-center gap-2">
              <button
                type="button"
                onClick={() => setDueToday((v) => !v)}
                className={`inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full text-xs font-medium border transition-colors ${
                  dueToday
                    ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint-light)] text-[var(--dw-primary)]'
                    : 'border-[var(--dw-border)] text-[var(--dw-text-secondary)]'
                }`}
              >
                <Calendar className="w-3.5 h-3.5" />
                {dueToday ? 'Due Today' : 'No due date'}
              </button>
              <button
                type="button"
                onClick={() => setHasReminder((v) => !v)}
                className={`inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full text-xs font-medium border transition-colors ${
                  hasReminder
                    ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint-light)] text-[var(--dw-primary)]'
                    : 'border-[var(--dw-border)] text-[var(--dw-text-secondary)]'
                }`}
              >
                <Bell className="w-3.5 h-3.5" />
                {hasReminder ? 'Reminder On' : 'No reminder'}
              </button>
              <select
                value={priority}
                onChange={(e) => setPriority(e.target.value as TaskPriority)}
                className="px-3 py-1.5 rounded-full text-xs font-medium border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)] focus:outline-none"
              >
                <option value="low">Low priority</option>
                <option value="medium">Medium priority</option>
                <option value="high">High priority</option>
                <option value="urgent">Urgent</option>
              </select>
            </div>
          ) : (
            <div className="flex items-center gap-2">
              <span className="text-xs text-[var(--dw-text-muted)]">Folder:</span>
              <select
                value={folderId}
                onChange={(e) => setFolderId(e.target.value)}
                className="px-3 py-1.5 rounded-full text-xs font-medium border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)] focus:outline-none"
              >
                {state.noteFolders.map((f) => (
                  <option key={f.id} value={f.id}>
                    {f.name}
                  </option>
                ))}
              </select>
            </div>
          )}

          <button
            type="submit"
            disabled={!title.trim()}
            className="w-full inline-flex items-center justify-center gap-2 rounded-xl bg-[var(--dw-primary)] dark:bg-[#1B4D3E] px-4 py-3 text-sm font-semibold text-white hover:opacity-95 disabled:opacity-45 transition-opacity"
          >
            <Inbox className="w-4 h-4" />
            {mode === 'note'
              ? 'Save Note'
              : dueToday
              ? 'Add to Today'
              : 'Save to Inbox'}
          </button>

          <p className="text-center text-xs text-[var(--dw-text-muted)]">
            Capture now. Organize in Inbox later.
          </p>
        </form>
      </div>
    </div>
  );
};
