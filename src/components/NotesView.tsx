import React, { useMemo, useState } from 'react';
import {
  Archive,
  FolderPlus,
  Link2,
  Pin,
  Plus,
  RotateCcw,
  Search,
  Trash2,
} from 'lucide-react';
import { useDaywell } from '../context/DaywellContext';

type FolderFilter = string | 'all' | 'archived' | 'trash';

export const NotesView: React.FC = () => {
  const { state, addNote, updateNote, deleteNoteForever, addFolder } = useDaywell();

  const [folderFilter, setFolderFilter] = useState<FolderFilter>('all');
  const [search, setSearch] = useState('');
  const [selectedNoteId, setSelectedNoteId] = useState<string | null>(
    state.notes[0]?.id ?? null
  );
  const [newFolderName, setNewFolderName] = useState('');
  const [showNewFolder, setShowNewFolder] = useState(false);

  const visibleNotes = useMemo(() => {
    const q = search.trim().toLowerCase();
    return state.notes
      .filter((n) => {
        if (folderFilter === 'trash') return n.trashed;
        if (n.trashed) return false;
        if (folderFilter === 'archived') return n.archived;
        if (n.archived) return false;
        if (folderFilter !== 'all' && n.folderId !== folderFilter) return false;
        if (q) {
          return (
            n.title.toLowerCase().includes(q) || n.content.toLowerCase().includes(q)
          );
        }
        return true;
      })
      .sort((a, b) => {
        if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
        return b.updatedAt.localeCompare(a.updatedAt);
      });
  }, [state.notes, folderFilter, search]);

  const activeNote =
    state.notes.find((n) => n.id === selectedNoteId) ?? visibleNotes[0] ?? null;

  const handleCreateNote = () => {
    const targetFolder =
      folderFilter !== 'all' && folderFilter !== 'archived' && folderFilter !== 'trash'
        ? folderFilter
        : state.noteFolders[0]?.id ?? 'folder-general';
    const created = addNote({
      title: 'Untitled note',
      content: '',
      folderId: targetFolder,
    });
    setSelectedNoteId(created.id);
    if (folderFilter === 'archived' || folderFilter === 'trash') {
      setFolderFilter('all');
    }
  };

  const handleCreateFolder = (e: React.FormEvent) => {
    e.preventDefault();
    if (!newFolderName.trim()) return;
    addFolder(newFolderName.trim());
    setNewFolderName('');
    setShowNewFolder(false);
  };

  return (
    <div className="space-y-5 pb-8">
      <div className="flex items-start justify-between">
        <div>
          <p className="text-[11px] font-semibold uppercase tracking-[0.08em] text-[var(--dw-text-muted)]">
            Structured Thinking
          </p>
          <h1 className="font-serif-display text-[28px] leading-9 font-bold tracking-tight text-[var(--dw-text-primary)] mt-0.5">
            Notes
          </h1>
        </div>
        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={() => setShowNewFolder((v) => !v)}
            title="New folder"
            className="h-10 w-10 rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)] flex items-center justify-center hover:bg-[var(--dw-subtle)]"
          >
            <FolderPlus className="w-4 h-4" />
          </button>
          <button
            type="button"
            onClick={handleCreateNote}
            className="inline-flex items-center gap-1.5 h-10 px-3.5 rounded-xl bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] text-xs font-semibold hover:opacity-90"
          >
            <Plus className="w-4 h-4" />
            New note
          </button>
        </div>
      </div>

      {showNewFolder && (
        <form onSubmit={handleCreateFolder} className="flex gap-2">
          <input
            type="text"
            value={newFolderName}
            onChange={(e) => setNewFolderName(e.target.value)}
            placeholder="New folder name..."
            className="flex-1 rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] px-3.5 py-2 text-sm focus:outline-none focus:border-[var(--dw-primary)]"
          />
          <button
            type="submit"
            className="px-4 py-2 rounded-xl bg-[var(--dw-primary)] dark:bg-[#1B4D3E] text-white text-xs font-semibold"
          >
            Create
          </button>
        </form>
      )}

      <div className="space-y-3">
        <div className="relative">
          <Search className="w-4 h-4 text-[var(--dw-text-muted)] absolute left-3.5 top-1/2 -translate-y-1/2" />
          <input
            type="text"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Search notes..."
            className="w-full rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] pl-10 pr-4 py-2.5 text-sm text-[var(--dw-text-primary)] placeholder:text-[var(--dw-text-muted)] focus:outline-none focus:border-[var(--dw-primary)]"
          />
        </div>

        <div className="flex items-center gap-2 overflow-x-auto pb-1">
          <button
            type="button"
            onClick={() => setFolderFilter('all')}
            className={`px-3 py-1.5 rounded-full text-xs font-semibold border shrink-0 transition-colors ${
              folderFilter === 'all'
                ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                : 'border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)]'
            }`}
          >
            All Notes
          </button>
          {state.noteFolders.map((folder) => (
            <button
              key={folder.id}
              type="button"
              onClick={() => setFolderFilter(folder.id)}
              className={`px-3 py-1.5 rounded-full text-xs font-semibold border shrink-0 transition-colors ${
                folderFilter === folder.id
                  ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                  : 'border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)]'
              }`}
            >
              {folder.name}
            </button>
          ))}
          <button
            type="button"
            onClick={() => setFolderFilter('archived')}
            className={`px-3 py-1.5 rounded-full text-xs font-semibold border shrink-0 transition-colors ${
              folderFilter === 'archived'
                ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                : 'border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)]'
            }`}
          >
            Archived
          </button>
          <button
            type="button"
            onClick={() => setFolderFilter('trash')}
            className={`px-3 py-1.5 rounded-full text-xs font-semibold border shrink-0 transition-colors ${
              folderFilter === 'trash'
                ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                : 'border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)]'
            }`}
          >
            Trash
          </button>
        </div>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-12 gap-4">
        <div className="md:col-span-5 space-y-2">
          {visibleNotes.map((note) => {
            const folderName =
              state.noteFolders.find((f) => f.id === note.folderId)?.name ?? 'General';
            const isSelected = activeNote?.id === note.id;
            return (
              <button
                key={note.id}
                type="button"
                onClick={() => setSelectedNoteId(note.id)}
                className={`w-full text-left rounded-2xl border p-3.5 transition-colors ${
                  isSelected
                    ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint-light)]'
                    : 'border-[var(--dw-border)] bg-[var(--dw-card)] hover:bg-[var(--dw-subtle)]/40'
                }`}
              >
                <div className="flex items-center justify-between gap-2">
                  <h3 className="text-sm font-semibold text-[var(--dw-text-primary)] truncate">
                    {note.title || 'Untitled note'}
                  </h3>
                  {note.pinned && (
                    <Pin className="w-3.5 h-3.5 text-[var(--dw-primary)] shrink-0" />
                  )}
                </div>
                <p className="text-xs text-[var(--dw-text-muted)] line-clamp-2 mt-1">
                  {note.content || 'Empty note...'}
                </p>
                <div className="flex items-center gap-2 mt-2 text-[11px] text-[var(--dw-text-muted)]">
                  <span>{folderName}</span>
                  {note.linkedLabel && (
                    <span className="inline-flex items-center gap-1 text-[var(--dw-primary)]">
                      · <Link2 className="w-3 h-3" /> {note.linkedLabel}
                    </span>
                  )}
                </div>
              </button>
            );
          })}

          {visibleNotes.length === 0 && (
            <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-6 text-center text-sm text-[var(--dw-text-muted)]">
              No notes match this view.
            </div>
          )}
        </div>

        <div className="md:col-span-7">
          {activeNote ? (
            <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-4 sm:p-5 space-y-4">
              <div className="flex items-center justify-between gap-2 flex-wrap border-b border-[var(--dw-divider)] pb-3">
                <select
                  value={activeNote.folderId}
                  onChange={(e) =>
                    updateNote(activeNote.id, { folderId: e.target.value })
                  }
                  className="rounded-lg border border-[var(--dw-border)] bg-[var(--dw-subtle)]/50 px-2.5 py-1 text-xs font-medium text-[var(--dw-text-secondary)]"
                >
                  {state.noteFolders.map((f) => (
                    <option key={f.id} value={f.id}>
                      {f.name}
                    </option>
                  ))}
                </select>

                <div className="flex items-center gap-1">
                  <button
                    type="button"
                    onClick={() =>
                      updateNote(activeNote.id, { pinned: !activeNote.pinned })
                    }
                    title={activeNote.pinned ? 'Unpin' : 'Pin note'}
                    className={`p-2 rounded-lg transition-colors ${
                      activeNote.pinned
                        ? 'bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                        : 'text-[var(--dw-text-muted)] hover:bg-[var(--dw-subtle)]'
                    }`}
                  >
                    <Pin className="w-4 h-4" />
                  </button>
                  <button
                    type="button"
                    onClick={() =>
                      updateNote(activeNote.id, { archived: !activeNote.archived })
                    }
                    title={activeNote.archived ? 'Unarchive' : 'Archive'}
                    className="p-2 rounded-lg text-[var(--dw-text-muted)] hover:bg-[var(--dw-subtle)]"
                  >
                    <Archive className="w-4 h-4" />
                  </button>
                  {activeNote.trashed ? (
                    <>
                      <button
                        type="button"
                        onClick={() => updateNote(activeNote.id, { trashed: false })}
                        title="Restore"
                        className="p-2 rounded-lg text-[var(--dw-primary)] hover:bg-[var(--dw-subtle)]"
                      >
                        <RotateCcw className="w-4 h-4" />
                      </button>
                      <button
                        type="button"
                        onClick={() => deleteNoteForever(activeNote.id)}
                        title="Delete permanently"
                        className="p-2 rounded-lg text-red-600 hover:bg-red-50 dark:hover:bg-red-950/40"
                      >
                        <Trash2 className="w-4 h-4" />
                      </button>
                    </>
                  ) : (
                    <button
                      type="button"
                      onClick={() => updateNote(activeNote.id, { trashed: true })}
                      title="Move to Trash"
                      className="p-2 rounded-lg text-[var(--dw-text-muted)] hover:text-red-600 hover:bg-[var(--dw-subtle)]"
                    >
                      <Trash2 className="w-4 h-4" />
                    </button>
                  )}
                </div>
              </div>

              <input
                type="text"
                value={activeNote.title}
                onChange={(e) => updateNote(activeNote.id, { title: e.target.value })}
                placeholder="Note title"
                className="w-full font-serif-display text-xl font-bold text-[var(--dw-text-primary)] bg-transparent focus:outline-none"
              />

              <textarea
                rows={12}
                value={activeNote.content}
                onChange={(e) => updateNote(activeNote.id, { content: e.target.value })}
                placeholder="Write clearly and freely..."
                className="w-full text-sm leading-relaxed text-[var(--dw-text-secondary)] bg-transparent resize-y focus:outline-none"
              />
            </div>
          ) : (
            <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-10 text-center text-sm text-[var(--dw-text-muted)]">
              Select a note or create a new one.
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
