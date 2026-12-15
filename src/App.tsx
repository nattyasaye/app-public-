import React, { useState } from 'react';
import {
  BookOpen,
  CalendarDays,
  CheckCircle2,
  HardDrive,
  Home,
  Layers,
  Moon,
  Plus,
  Sun,
  Wallet,
} from 'lucide-react';
import { BackupModal } from './components/BackupModal';
import { CalendarView } from './components/CalendarView';
import { FinanceView } from './components/FinanceView';
import { NotesView } from './components/NotesView';
import { ProjectsView } from './components/ProjectsView';
import { QuickCaptureModal } from './components/QuickCaptureModal';
import { TasksView } from './components/TasksView';
import { TodayView } from './components/TodayView';
import { DaywellProvider, useDaywell } from './context/DaywellContext';
import { getDualDateInfo } from './lib/calendarEngine';

type TabId = 'today' | 'tasks' | 'calendar' | 'notes' | 'finance' | 'projects';

const PRIMARY_NAV: Array<{
  id: TabId;
  label: string;
  icon: React.ComponentType<{ className?: string }>;
}> = [
  { id: 'today', label: 'Today', icon: Home },
  { id: 'tasks', label: 'Tasks', icon: CheckCircle2 },
  { id: 'calendar', label: 'Calendar', icon: CalendarDays },
  { id: 'notes', label: 'Notes', icon: BookOpen },
  { id: 'finance', label: 'Finance', icon: Wallet },
];

const DaywellShell: React.FC = () => {
  const { state, todayIso, toggleTheme } = useDaywell();
  const [activeTab, setActiveTab] = useState<TabId>('today');
  const [quickCaptureOpen, setQuickCaptureOpen] = useState(false);
  const [backupOpen, setBackupOpen] = useState(false);

  const dateInfo = getDualDateInfo(todayIso);
  const inboxCount = state.tasks.filter((t) => t.status === 'inbox').length;

  return (
    <div className="min-h-screen bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] flex">
      <aside className="hidden md:flex md:w-64 md:flex-col md:fixed md:inset-y-0 border-r border-[var(--dw-border)] bg-[var(--dw-card)] px-4 py-6 justify-between">
        <div className="space-y-6">
          <div className="px-2">
            <div className="flex items-center gap-2.5">
              <div className="h-9 w-9 rounded-xl bg-[#1B4D3E] text-white flex items-center justify-center font-serif-display font-bold text-lg">
                D
              </div>
              <div>
                <p className="font-serif-display text-lg font-bold leading-none text-[var(--dw-text-primary)]">
                  Daywell
                </p>
                <p className="text-[11px] text-[var(--dw-text-muted)] mt-1">
                  {dateInfo.ethiopian.monthEnglish} {dateInfo.ethiopian.day},{' '}
                  {dateInfo.ethiopian.year} E.C.
                </p>
              </div>
            </div>
          </div>

          <button
            type="button"
            onClick={() => setQuickCaptureOpen(true)}
            className="w-full inline-flex items-center justify-center gap-2 rounded-xl bg-[#1B4D3E] text-white px-4 py-2.5 text-sm font-semibold hover:opacity-95 transition-opacity"
          >
            <Plus className="w-4 h-4" />
            Quick Capture
          </button>

          <nav className="space-y-1">
            {PRIMARY_NAV.map((item) => {
              const Icon = item.icon;
              const active = activeTab === item.id;
              return (
                <button
                  key={item.id}
                  type="button"
                  onClick={() => setActiveTab(item.id)}
                  className={`w-full flex items-center justify-between px-3 py-2.5 rounded-xl text-sm font-medium transition-colors ${
                    active
                      ? 'bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] font-semibold'
                      : 'text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]'
                  }`}
                >
                  <span className="flex items-center gap-3">
                    <Icon className="w-4 h-4" />
                    {item.label}
                  </span>
                  {item.id === 'tasks' && inboxCount > 0 && (
                    <span className="text-[11px] font-mono-tabular px-2 py-0.5 rounded-full bg-[var(--dw-card)] text-[var(--dw-text-secondary)]">
                      {inboxCount}
                    </span>
                  )}
                </button>
              );
            })}

            <div className="pt-3 mt-3 border-t border-[var(--dw-divider)]">
              <p className="px-3 mb-1.5 text-[10px] font-semibold uppercase tracking-wider text-[var(--dw-text-muted)]">
                Workspaces
              </p>
              <button
                type="button"
                onClick={() => setActiveTab('projects')}
                className={`w-full flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-medium transition-colors ${
                  activeTab === 'projects'
                    ? 'bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] font-semibold'
                    : 'text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]'
                }`}
              >
                <Layers className="w-4 h-4" />
                Projects
              </button>
            </div>
          </nav>
        </div>

        <div className="space-y-1.5 pt-4 border-t border-[var(--dw-divider)]">
          <button
            type="button"
            onClick={toggleTheme}
            className="w-full flex items-center gap-3 px-3 py-2 rounded-xl text-xs font-medium text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]"
          >
            {state.theme === 'light' ? (
              <>
                <Moon className="w-4 h-4" /> Dark Mode
              </>
            ) : (
              <>
                <Sun className="w-4 h-4" /> Light Mode
              </>
            )}
          </button>
          <button
            type="button"
            onClick={() => setBackupOpen(true)}
            className="w-full flex items-center gap-3 px-3 py-2 rounded-xl text-xs font-medium text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]"
          >
            <HardDrive className="w-4 h-4" />
            Backup &amp; Settings
          </button>
        </div>
      </aside>

      <main className="flex-1 md:pl-64 pb-24 md:pb-8">
        <div
          className={`mx-auto px-4 sm:px-6 pt-5 sm:pt-8 ${
            activeTab === 'notes' ? 'max-w-4xl' : 'max-w-[720px]'
          }`}
        >
          <div className="flex md:hidden items-center justify-between mb-3">
            <button
              type="button"
              onClick={() => setActiveTab(activeTab === 'projects' ? 'today' : 'projects')}
              className={`inline-flex items-center gap-1.5 px-3 py-1 rounded-full text-xs font-semibold border ${
                activeTab === 'projects'
                  ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                  : 'border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)]'
              }`}
            >
              <Layers className="w-3.5 h-3.5" />
              Projects
            </button>
            <button
              type="button"
              onClick={toggleTheme}
              aria-label="Toggle theme"
              className="p-2 rounded-full border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)]"
            >
              {state.theme === 'light' ? (
                <Moon className="w-3.5 h-3.5" />
              ) : (
                <Sun className="w-3.5 h-3.5" />
              )}
            </button>
          </div>

          {activeTab === 'today' && (
            <TodayView
              onOpenQuickCapture={() => setQuickCaptureOpen(true)}
              onNavigate={setActiveTab}
              onOpenBackupModal={() => setBackupOpen(true)}
            />
          )}
          {activeTab === 'tasks' && (
            <TasksView onOpenQuickCapture={() => setQuickCaptureOpen(true)} />
          )}
          {activeTab === 'calendar' && <CalendarView />}
          {activeTab === 'notes' && <NotesView />}
          {activeTab === 'finance' && <FinanceView />}
          {activeTab === 'projects' && <ProjectsView />}
        </div>
      </main>

      <nav className="md:hidden fixed bottom-0 inset-x-0 z-40 border-t border-[var(--dw-border)] bg-[var(--dw-card)]/95 backdrop-blur-md px-2 py-1.5">
        <div className="grid grid-cols-5 gap-1 max-w-md mx-auto">
          {PRIMARY_NAV.map((item) => {
            const Icon = item.icon;
            const active = activeTab === item.id;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => setActiveTab(item.id)}
                className="flex flex-col items-center justify-center py-1 rounded-xl"
              >
                <span
                  className={`px-3.5 py-1 rounded-full transition-colors ${
                    active
                      ? 'bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                      : 'text-[var(--dw-text-muted)]'
                  }`}
                >
                  <Icon className="w-5 h-5" />
                </span>
                <span
                  className={`text-[11px] mt-0.5 ${
                    active
                      ? 'font-semibold text-[var(--dw-primary)]'
                      : 'font-medium text-[var(--dw-text-muted)]'
                  }`}
                >
                  {item.label}
                </span>
              </button>
            );
          })}
        </div>
      </nav>

      <QuickCaptureModal
        isOpen={quickCaptureOpen}
        onClose={() => setQuickCaptureOpen(false)}
      />
      <BackupModal isOpen={backupOpen} onClose={() => setBackupOpen(false)} />
    </div>
  );
};

export function App() {
  return (
    <DaywellProvider>
      <DaywellShell />
    </DaywellProvider>
  );
}

export default App;
