import React from 'react';
import { ArrowUpRight, Bell, CalendarDays } from 'lucide-react';
import { CalendarDate } from '../../domain/date';
import { SharedCalendarEvent } from '../../domain/calendarContracts';
import {
  buildDashboardTodayScheduleSummary,
  DEFAULT_DASHBOARD_CALENDAR_LIMIT,
  describeMultiDayEvent,
  formatCalendarCategoryLabel,
  formatCalendarTime12Hour,
} from '../../domain/calendarViewHelpers';
import {
  DaywellButton,
  DaywellCard,
  DaywellEmptyState,
  DaywellSectionHeader,
  DaywellStatusBadge,
} from '../ui';

export interface DashboardCalendarSectionProps {
  events: readonly SharedCalendarEvent[];
  today?: CalendarDate;
  onOpenCalendar: () => void;
  onOpenEvent?: (event: SharedCalendarEvent) => void;
  limit?: number;
}

export function DashboardCalendarSection({
  events,
  today = CalendarDate.today(),
  onOpenCalendar,
  onOpenEvent,
  limit = DEFAULT_DASHBOARD_CALENDAR_LIMIT,
}: DashboardCalendarSectionProps) {
  const summary = buildDashboardTodayScheduleSummary(events, today, limit);

  return (
    <div className="space-y-2 pt-1">
      <DaywellSectionHeader
        title="Today's Schedule"
        count={summary.todayEvents.length > 0 ? summary.todayEvents.length : undefined}
        actionLabel="Calendar"
        onActionPressed={onOpenCalendar}
      />

      {summary.totalStoredCount === 0 ? (
        <DaywellCard padding="md" radius="lg">
          <DaywellEmptyState
            icon={<CalendarDays className="w-7 h-7" />}
            message="No calendar events stored"
            subtitle="Scheduled calendar events for today will appear here offline."
            actionLabel="Open Calendar"
            onActionPressed={onOpenCalendar}
            className="py-4"
          />
        </DaywellCard>
      ) : summary.todayEvents.length === 0 ? (
        <DaywellCard
          padding="compact"
          radius="lg"
          onClick={onOpenCalendar}
          className="hover:border-[var(--dw-primary)]/40"
        >
          <p className="text-xs font-semibold text-[var(--dw-text-primary)]">
            No events scheduled for today.
          </p>
          <p className="text-[11px] text-[var(--dw-text-muted)] mt-1">
            {summary.totalStoredCount} synced calendar{' '}
            {summary.totalStoredCount === 1 ? 'event' : 'events'} stored on other dates.
          </p>
        </DaywellCard>
      ) : (
        <DaywellCard padding="compact" radius="lg" className="space-y-2">
          <div className="space-y-1.5">
            {summary.visibleEvents.map((event) => {
              const multiDay = describeMultiDayEvent(event, today);
              const startTimeDisplay = event.isAllDay
                ? 'All day'
                : formatCalendarTime12Hour(event.startTime) ?? 'Scheduled';
              const categoryLabel = formatCalendarCategoryLabel(event.category);

              return (
                <button
                  key={event.id}
                  type="button"
                  onClick={() => {
                    if (onOpenEvent) {
                      onOpenEvent(event);
                    } else {
                      onOpenCalendar();
                    }
                  }}
                  className="w-full text-left flex items-center justify-between gap-2.5 p-2.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] hover:border-[var(--dw-primary)]/40 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[var(--dw-primary)] transition-colors cursor-pointer group"
                >
                  <div className="flex items-start gap-2.5 min-w-0 flex-1">
                    <span
                      className="w-2 h-2 rounded-full mt-1.5 shrink-0 bg-[var(--dw-primary)]"
                      aria-hidden="true"
                    />
                    <div className="min-w-0 flex-1 space-y-0.5">
                      <div className="flex items-center flex-wrap gap-1.5">
                        <span className="text-xs font-bold text-[var(--dw-text-primary)] truncate">
                          {event.title}
                        </span>
                        {event.hasReminder && (
                          <Bell
                            className="w-3 h-3 text-[var(--dw-primary)] shrink-0"
                            aria-label="Reminder enabled"
                          />
                        )}
                      </div>
                      <div className="flex items-center flex-wrap gap-1.5 text-[11px] text-[var(--dw-text-muted)]">
                        <span>{startTimeDisplay}</span>
                        {multiDay.isMultiDay && multiDay.dayProgressLabel && (
                          <>
                            <span>·</span>
                            <span className="text-[var(--dw-primary)] font-medium">
                              {multiDay.dayProgressLabel}
                            </span>
                          </>
                        )}
                        {event.location && (
                          <>
                            <span>·</span>
                            <span className="truncate">{event.location}</span>
                          </>
                        )}
                      </div>
                    </div>
                  </div>
                  <div className="flex items-center gap-1.5 shrink-0">
                    <DaywellStatusBadge
                      label={categoryLabel.toUpperCase()}
                      tone="info"
                      showIcon={false}
                    />
                    <ArrowUpRight
                      className="w-3.5 h-3.5 text-[var(--dw-text-muted)] group-hover:text-[var(--dw-primary)] transition-colors"
                      aria-hidden="true"
                    />
                  </div>
                </button>
              );
            })}
          </div>

          {summary.remainingTodayCount > 0 && (
            <DaywellButton
              label={`+ ${summary.remainingTodayCount} more today`}
              variant="text"
              size="compact"
              onClick={onOpenCalendar}
            />
          )}
        </DaywellCard>
      )}
    </div>
  );
}
