import React from 'react';
import { ChevronRight } from 'lucide-react';
import { JournalEntry } from '../../domain/doubleEntryFinance';
import { DaywellStatusBadge } from '../ui';

export interface DashboardRecentFinanceActivityItem {
  entry: JournalEntry;
  formattedAmount: string;
}

export interface DashboardRecentFinanceActivityListProps {
  items: DashboardRecentFinanceActivityItem[];
  onSelectEntry: (entryId: string) => void;
}

export function DashboardRecentFinanceActivityList({
  items,
  onSelectEntry,
}: DashboardRecentFinanceActivityListProps) {
  if (items.length === 0) return null;

  return (
    <div className="pt-2 space-y-1 border-t border-[var(--dw-divider)]">
      <div className="text-[10px] font-bold uppercase tracking-wider text-[var(--dw-text-muted)]">
        Recent activity
      </div>
      <div className="space-y-1">
        {items.map(({ entry, formattedAmount }) => (
          <button
            key={entry.id}
            type="button"
            onClick={() => onSelectEntry(entry.id)}
            aria-label={`Inspect transaction ${entry.description}`}
            className={`w-full min-h-[44px] px-2 py-2 rounded-[var(--dw-radius-sm)] flex items-center justify-between gap-2 text-left text-[11px] hover:bg-[var(--dw-surface-subtle)] transition-colors cursor-pointer ${
              entry.isVoided ? 'opacity-55' : ''
            }`}
          >
            <div className="min-w-0 flex items-center gap-1.5">
              <span
                className={`truncate font-medium text-[var(--dw-text-primary)] ${
                  entry.isVoided ? 'line-through' : ''
                }`}
              >
                {entry.description}
              </span>
              {entry.isVoided && (
                <DaywellStatusBadge tone="neutral" showIcon={false} label="Voided" />
              )}
            </div>
            <div className="flex items-center gap-1 shrink-0">
              <span className="dw-type-mono font-semibold text-[var(--dw-text-secondary)]">
                {formattedAmount}
              </span>
              <ChevronRight className="w-3.5 h-3.5 text-[var(--dw-text-muted)]" />
            </div>
          </button>
        ))}
      </div>
    </div>
  );
}
