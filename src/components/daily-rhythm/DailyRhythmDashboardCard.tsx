import React, { useState } from 'react';
import {
  ArrowRight,
  BookOpen,
  CalendarDays,
  CheckCircle2,
  ChevronDown,
  ChevronUp,
  Circle,
  Flame,
  ListChecks,
  ShieldCheck,
  Snowflake,
  Wallet,
} from 'lucide-react';
import {
  DailyRhythmDashboardOverview,
  DailyRhythmFaithStep,
} from '../../domain/dailyRhythmWorkflows';
import {
  DaywellButton,
  DaywellCard,
  DaywellLoadingIndicator,
  DaywellProgressBar,
  DaywellStatusBadge,
  DaywellStatusBanner,
} from '../ui';

export interface DailyRhythmDashboardCardProps {
  overview: DailyRhythmDashboardOverview | null;
  isLoading?: boolean;
  errorMessage?: string | null;
  onRetry?: () => void;
  onCompleteFaithStep?: (step: DailyRhythmFaithStep) => void;
  onOpenFaith: () => void;
  onOpenTasksReview: () => void;
  onOpenFinanceReview: () => void;
  onOpenCalendarHistory: () => void;
}

export function DailyRhythmDashboardCard({
  overview,
  isLoading = false,
  errorMessage = null,
  onRetry,
  onCompleteFaithStep,
  onOpenFaith,
  onOpenTasksReview,
  onOpenFinanceReview,
  onOpenCalendarHistory,
}: DailyRhythmDashboardCardProps) {
  const [showStreakDetails, setShowStreakDetails] = useState(false);
  const [showFreezeRules, setShowFreezeRules] = useState(false);

  if (isLoading && !overview) {
    return (
      <DaywellCard padding="md" radius="xl">
        <DaywellLoadingIndicator label="Loading Daily Rhythm..." />
      </DaywellCard>
    );
  }

  if (errorMessage && !overview) {
    return (
      <DaywellCard padding="md" radius="xl">
        <DaywellStatusBanner
          tone="error"
          title="Unable to load Daily Rhythm"
          message={errorMessage}
          actionLabel={onRetry ? 'Retry' : undefined}
          onActionPressed={onRetry}
        />
      </DaywellCard>
    );
  }

  if (!overview) return null;

  const overallBadgeTone = overview.isDayQualified
    ? 'success'
    : overview.financeNeedsReconfirmation
    ? 'warning'
    : overview.completedResponsibilities > 0 ||
      overview.bibleStudyDone ||
      overview.prayerDone
    ? 'info'
    : 'neutral';

  const handleNextAction = () => {
    switch (overview.nextIncompleteResponsibility) {
      case 'faith':
        if (overview.nextFaithStep && onCompleteFaithStep) {
          onCompleteFaithStep(overview.nextFaithStep);
        } else {
          onOpenFaith();
        }
        break;
      case 'tasks':
        onOpenTasksReview();
        break;
      case 'finance':
        onOpenFinanceReview();
        break;
      case null:
      default:
        onOpenCalendarHistory();
        break;
    }
  };

  return (
    <DaywellCard
      padding="md"
      radius="xl"
      className="space-y-3.5 border border-[var(--dw-border)]"
    >
      {/* Top Progress Header */}
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 flex-1 space-y-1">
          <div className="flex flex-wrap items-center gap-2">
            <span className="dw-type-caption uppercase tracking-wider text-[var(--dw-primary)] font-bold">
              Daily Rhythm
            </span>
            <DaywellStatusBadge
              tone={overallBadgeTone}
              label={overview.overallStatusLabel}
            />
          </div>
          <h3 className="dw-type-title text-[var(--dw-text-primary)]">
            {overview.isDayQualified
              ? 'Today is steady and qualified'
              : `${overview.completedResponsibilities} of ${overview.totalResponsibilities} responsibilities complete`}
          </h3>
          <p className="text-xs text-[var(--dw-text-muted)] leading-relaxed">
            {overview.overallStatusDescription}
          </p>
        </div>

        <DaywellButton
          label="History"
          variant="text"
          size="compact"
          leadingIcon={<CalendarDays className="w-3.5 h-3.5" />}
          onClick={onOpenCalendarHistory}
        />
      </div>

      {errorMessage && (
        <DaywellStatusBanner
          tone="error"
          title="Daily Rhythm sync notice"
          message={errorMessage}
          actionLabel={onRetry ? 'Retry' : undefined}
          onActionPressed={onRetry}
        />
      )}

      {/* Overall 0-3 Progress Bar */}
      <DaywellProgressBar
        value={overview.progressPercent}
        tone={overview.isDayQualified ? 'income' : 'primary'}
        label="Daily Rhythm responsibility completion"
      />

      {/* Highlighted Next Incomplete Responsibility or Calm Completion Strip */}
      <div
        className={`rounded-[var(--dw-radius-lg)] border px-3 py-2.5 flex flex-wrap items-center justify-between gap-2.5 ${
          overview.isDayQualified
            ? 'bg-[var(--dw-success-container)]/55 border-[var(--dw-success)]/30'
            : overview.financeNeedsReconfirmation
            ? 'bg-[var(--dw-warning-container)]/60 border-[var(--dw-warning)]/35'
            : 'bg-[var(--dw-primary-container-subtle)] border-[var(--dw-primary)]/25'
        }`}
      >
        <div className="min-w-0 flex-1 space-y-0.5">
          <div className="flex items-center gap-1.5 text-xs font-bold text-[var(--dw-text-primary)]">
            {overview.isDayQualified ? (
              <ShieldCheck className="w-4 h-4 text-[var(--dw-success)] shrink-0" />
            ) : (
              <ArrowRight className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
            )}
            <span>{overview.nextActionTitle}</span>
          </div>
          <p className="text-[11px] text-[var(--dw-text-secondary)] leading-snug">
            {overview.nextActionDescription}
          </p>
        </div>
        <DaywellButton
          label={overview.nextActionButtonLabel}
          variant={overview.isDayQualified ? 'outlined' : 'primary'}
          size="compact"
          onClick={handleNextAction}
        />
      </div>

      {/* Unified Three-Responsibility Check-In List */}
      <div className="rounded-[var(--dw-radius-lg)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] divide-y divide-[var(--dw-divider)]">
        {/* 1. Faith */}
        <div className="p-3 flex flex-wrap items-center justify-between gap-2.5">
          <div className="min-w-0 flex-1 space-y-1">
            <div className="flex flex-wrap items-center gap-2">
              <BookOpen className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
              <span className="text-xs font-bold text-[var(--dw-text-primary)]">
                Faith
              </span>
              <DaywellStatusBadge
                tone={
                  overview.faithComplete
                    ? 'success'
                    : overview.faithCompletedCount === 1
                    ? 'warning'
                    : 'neutral'
                }
                label={overview.faithProgressLabel}
              />
            </div>
            <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-[11px] text-[var(--dw-text-secondary)]">
              <span className="inline-flex items-center gap-1">
                {overview.bibleStudyDone ? (
                  <CheckCircle2 className="w-3.5 h-3.5 text-[var(--dw-success)] shrink-0" />
                ) : (
                  <Circle className="w-3.5 h-3.5 text-[var(--dw-text-disabled)] shrink-0" />
                )}
                <span>
                  Bible study:{' '}
                  <strong className="text-[var(--dw-text-primary)]">
                    {overview.bibleStudyDone ? 'Done' : 'Pending'}
                  </strong>
                </span>
              </span>
              <span className="inline-flex items-center gap-1">
                {overview.prayerDone ? (
                  <CheckCircle2 className="w-3.5 h-3.5 text-[var(--dw-success)] shrink-0" />
                ) : (
                  <Circle className="w-3.5 h-3.5 text-[var(--dw-text-disabled)] shrink-0" />
                )}
                <span>
                  Prayer:{' '}
                  <strong className="text-[var(--dw-text-primary)]">
                    {overview.prayerDone ? 'Done' : 'Pending'}
                  </strong>
                </span>
              </span>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-1.5 shrink-0">
            {overview.nextFaithStep && onCompleteFaithStep ? (
              <DaywellButton
                label={overview.faithActionLabel}
                variant="tonal"
                size="compact"
                onClick={() => onCompleteFaithStep(overview.nextFaithStep!)}
              />
            ) : null}
            <DaywellButton
              label={overview.nextFaithStep && onCompleteFaithStep ? 'Edit' : overview.faithActionLabel}
              variant="text"
              size="compact"
              onClick={onOpenFaith}
            />
          </div>
        </div>

        {/* 2. Tasks */}
        <div className="p-3 flex flex-wrap items-center justify-between gap-2.5">
          <div className="min-w-0 flex-1 space-y-1">
            <div className="flex flex-wrap items-center gap-2">
              <ListChecks className="w-4 h-4 text-[var(--dw-info)] shrink-0" />
              <span className="text-xs font-bold text-[var(--dw-text-primary)]">
                Tasks
              </span>
              <DaywellStatusBadge
                tone={overview.tasksComplete ? 'success' : 'neutral'}
                label={overview.tasksComplete ? 'Reviewed' : 'Open'}
              />
            </div>
            <p className="text-[11px] text-[var(--dw-text-secondary)] leading-snug">
              <strong className="text-[var(--dw-text-primary)]">{overview.tasksStatusLabel}</strong>
              {' · '}
              {overview.tasksContextLabel}
            </p>
          </div>

          <DaywellButton
            label={overview.tasksActionLabel}
            variant={overview.tasksComplete ? 'text' : 'tonal'}
            size="compact"
            onClick={onOpenTasksReview}
            className="shrink-0"
          />
        </div>

        {/* 3. Finance */}
        <div
          className={`p-3 flex flex-wrap items-center justify-between gap-2.5 ${
            overview.financeNeedsReconfirmation ? 'bg-[var(--dw-warning-container)]/35' : ''
          }`}
        >
          <div className="min-w-0 flex-1 space-y-1">
            <div className="flex flex-wrap items-center gap-2">
              <Wallet className="w-4 h-4 text-[var(--dw-warning)] shrink-0" />
              <span className="text-xs font-bold text-[var(--dw-text-primary)]">
                Finance
              </span>
              <DaywellStatusBadge
                tone={
                  overview.financeComplete
                    ? 'success'
                    : overview.financeNeedsReconfirmation
                    ? 'warning'
                    : 'neutral'
                }
                label={overview.financeStatusLabel}
              />
            </div>
            <p className="text-[11px] text-[var(--dw-text-secondary)] leading-snug">
              {overview.financeContextLabel}
            </p>
            {overview.financeNeedsReconfirmation && (
              <p className="text-[11px] font-medium text-[var(--dw-on-warning-container)] leading-snug">
                Ledger changed after closing — reconfirm today&apos;s review.
              </p>
            )}
          </div>

          <DaywellButton
            label={overview.financeActionLabel}
            variant={
              overview.financeNeedsReconfirmation
                ? 'primary'
                : overview.financeComplete
                ? 'text'
                : 'tonal'
            }
            size="compact"
            onClick={onOpenFinanceReview}
            className="shrink-0"
          />
        </div>
      </div>

      {/* Compact Streak & Freeze Strip */}
      <div className="pt-1 space-y-2 border-t border-[var(--dw-divider)]">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex flex-wrap items-center gap-3 text-xs dw-type-numeric-body">
            <span className="inline-flex items-center gap-1 font-bold text-[var(--dw-text-primary)]">
              <Flame className="w-3.5 h-3.5 text-[var(--dw-warning)]" />
              Streak: {overview.currentStreak}d
            </span>
            <span className="inline-flex items-center gap-1 font-semibold text-[var(--dw-text-secondary)]">
              <Snowflake className="w-3.5 h-3.5 text-[var(--dw-info)]" />
              Freezes: {overview.availableFreezes} / {overview.maxFreezes}
            </span>
          </div>

          <div className="flex flex-wrap items-center gap-3">
            <button
              type="button"
              onClick={() => setShowStreakDetails((prev) => !prev)}
              className="inline-flex items-center gap-1 text-[11px] font-semibold text-[var(--dw-text-secondary)] hover:text-[var(--dw-text-primary)] cursor-pointer min-h-[32px]"
            >
              <span>{showStreakDetails ? 'Hide streak details' : 'Streak details'}</span>
              {showStreakDetails ? (
                <ChevronUp className="w-3.5 h-3.5" />
              ) : (
                <ChevronDown className="w-3.5 h-3.5" />
              )}
            </button>

            <button
              type="button"
              onClick={() => setShowFreezeRules((prev) => !prev)}
              className="inline-flex items-center gap-1 text-[11px] font-semibold text-[var(--dw-primary)] hover:underline cursor-pointer min-h-[32px]"
            >
              <span>How streak freezes work</span>
              {showFreezeRules ? (
                <ChevronUp className="w-3.5 h-3.5" />
              ) : (
                <ChevronDown className="w-3.5 h-3.5" />
              )}
            </button>
          </div>
        </div>

        {overview.provisionalFreezeActive && (
          <DaywellStatusBanner
            tone="warning"
            icon={<Snowflake className="w-4 h-4" />}
            title={`Provisional freeze protecting ${overview.provisionalFreezeDateIso ?? 'yesterday'}`}
            message="Yesterday missed, so 1 freeze is provisionally holding your streak while today is in progress. Qualify all 3 responsibilities today to finalize that spent freeze, or yesterday becomes missed tomorrow."
          />
        )}

        {showStreakDetails && (
          <div className="rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] p-3 space-y-2">
            <div className="flex flex-wrap items-center justify-between gap-2 text-xs">
              <span className="text-[var(--dw-text-secondary)]">Best streak</span>
              <span className="font-bold text-[var(--dw-text-primary)] dw-type-numeric-body">
                {overview.bestStreak}d
              </span>
            </div>
            <div className="space-y-1">
              <div className="flex items-center justify-between gap-2 text-[11px] text-[var(--dw-text-secondary)] dw-type-numeric-body">
                <span>Next freeze progress</span>
                <span className="font-semibold text-[var(--dw-text-primary)]">
                  {overview.daysTowardNextFreeze} / {overview.qualifyingDaysPerFreeze} qualifying days ({overview.daysUntilNextFreeze} to go)
                </span>
              </div>
              <DaywellProgressBar
                value={overview.nextFreezeProgressPercent}
                tone="primary"
                label="Progress toward next streak freeze"
              />
            </div>
            <p className="text-[11px] text-[var(--dw-text-muted)] leading-relaxed">
              {overview.freezeStatusSummary}
            </p>
          </div>
        )}

        {showFreezeRules && (
          <ul className="space-y-1 pl-4 list-disc text-[11px] text-[var(--dw-text-secondary)] leading-snug">
            {overview.freezeRules.map((rule) => (
              <li key={rule}>{rule}</li>
            ))}
          </ul>
        )}
      </div>
    </DaywellCard>
  );
}
