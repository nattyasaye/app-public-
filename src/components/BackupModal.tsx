import React, { useRef, useState } from 'react';
import { Download, Moon, RotateCcw, Sun, Upload, X } from 'lucide-react';
import { useDaywell } from '../context/DaywellContext';

interface BackupModalProps {
  isOpen: boolean;
  onClose: () => void;
}

export const BackupModal: React.FC<BackupModalProps> = ({ isOpen, onClose }) => {
  const {
    state,
    toggleTheme,
    setUserName,
    exportBackupJson,
    importBackupJson,
    resetDemoData,
  } = useDaywell();

  const [nameDraft, setNameDraft] = useState(state.userName);
  const [statusMsg, setStatusMsg] = useState<string | null>(null);
  const fileInputRef = useRef<HTMLInputElement | null>(null);

  if (!isOpen) return null;

  const handleDownload = () => {
    const json = exportBackupJson();
    const blob = new Blob([json], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `daywell-backup-${new Date().toISOString().slice(0, 10)}.daywell.json`;
    a.click();
    URL.revokeObjectURL(url);
    setStatusMsg('Backup exported.');
  };

  const handleImportFile = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    const text = await file.text();
    const res = importBackupJson(text);
    setStatusMsg(res.ok ? 'Backup restored successfully.' : res.error ?? 'Restore failed.');
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-end sm:items-center justify-center bg-black/45 p-0 sm:p-4"
      onClick={onClose}
    >
      <div
        className="w-full max-w-md rounded-t-3xl sm:rounded-3xl bg-[var(--dw-card)] border border-[var(--dw-border)] p-6 shadow-xl space-y-5"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-center justify-between">
          <h2 className="font-serif-display text-xl font-bold text-[var(--dw-text-primary)]">
            Preferences &amp; Backup
          </h2>
          <button
            type="button"
            onClick={onClose}
            className="p-1.5 rounded-full text-[var(--dw-text-muted)] hover:bg-[var(--dw-subtle)]"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        <div className="space-y-1.5">
          <label className="text-xs font-semibold text-[var(--dw-text-muted)]">
            Greeting Name
          </label>
          <div className="flex gap-2">
            <input
              type="text"
              value={nameDraft}
              onChange={(e) => setNameDraft(e.target.value)}
              className="flex-1 rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] px-3 py-2 text-sm"
            />
            <button
              type="button"
              onClick={() => {
                setUserName(nameDraft);
                setStatusMsg('Name updated.');
              }}
              className="px-3.5 py-2 rounded-xl bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] text-xs font-semibold"
            >
              Save
            </button>
          </div>
        </div>

        <div className="flex items-center justify-between rounded-xl border border-[var(--dw-border)] px-4 py-3">
          <div>
            <p className="text-sm font-medium text-[var(--dw-text-primary)]">Theme</p>
            <p className="text-xs text-[var(--dw-text-muted)]">
              {state.theme === 'light' ? 'Warm Parchment Light' : 'Deep Forest Dark'}
            </p>
          </div>
          <button
            type="button"
            onClick={toggleTheme}
            className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] text-xs font-semibold"
          >
            {state.theme === 'light' ? (
              <>
                <Moon className="w-3.5 h-3.5" /> Dark
              </>
            ) : (
              <>
                <Sun className="w-3.5 h-3.5" /> Light
              </>
            )}
          </button>
        </div>

        <div className="space-y-2">
          <p className="text-xs font-semibold text-[var(--dw-text-muted)]">
            Local Snapshot (.daywell.json)
          </p>
          <div className="grid grid-cols-2 gap-2">
            <button
              type="button"
              onClick={handleDownload}
              className="inline-flex items-center justify-center gap-1.5 rounded-xl border border-[var(--dw-border)] py-2.5 text-xs font-semibold text-[var(--dw-text-primary)] hover:bg-[var(--dw-subtle)]"
            >
              <Download className="w-3.5 h-3.5" />
              Export Backup
            </button>
            <button
              type="button"
              onClick={() => fileInputRef.current?.click()}
              className="inline-flex items-center justify-center gap-1.5 rounded-xl border border-[var(--dw-border)] py-2.5 text-xs font-semibold text-[var(--dw-text-primary)] hover:bg-[var(--dw-subtle)]"
            >
              <Upload className="w-3.5 h-3.5" />
              Restore File
            </button>
            <input
              ref={fileInputRef}
              type="file"
              accept="application/json,.json"
              onChange={handleImportFile}
              className="hidden"
            />
          </div>
        </div>

        <button
          type="button"
          onClick={() => {
            resetDemoData();
            setStatusMsg('Demo workspace restored.');
          }}
          className="w-full inline-flex items-center justify-center gap-1.5 rounded-xl border border-[var(--dw-border)] py-2.5 text-xs font-medium text-[var(--dw-text-muted)] hover:text-red-600"
        >
          <RotateCcw className="w-3.5 h-3.5" />
          Reset Sample Data
        </button>

        {statusMsg && (
          <p className="text-center text-xs font-medium text-[var(--dw-primary)]">
            {statusMsg}
          </p>
        )}
      </div>
    </div>
  );
};
