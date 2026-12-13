import React, { useEffect, useMemo, useState } from 'react';
import {
  ChevronDown,
  ChevronRight,
  MessageSquareText,
  Plus,
  ReceiptText,
  SlidersHorizontal,
} from 'lucide-react';
import {
  Account,
  Debt,
  JournalEntry,
  normalizeCurrencyCode,
  Party,
  Posting,
  SettlementAllocation,
  SharedCommitment,
  SharedCommitmentSettlement,
  SimpleTransaction,
  TransactionCategory,
} from '../../domain/financeV7Engine';
import { CalendarDate } from '../../domain/date';
import {
  createEmptyDailyRhythmDay,
  DailyRhythmDayRecord,
} from '../../domain/dailyRhythm';
import { inspectDailyRhythmFinanceDay } from '../../domain/dailyRhythmWorkflows';
import { FinanceSmsDraft } from '../../domain/financeSms';
import {
  buildManualSplitPortionFeedItems,
  formatDraftSignedAmount,
  matchesManualSplitPortionQuery,
  presentSmsDrafts,
  presentUnifiedTransactions,
  UnifiedManualSplitPortionFeedItem,
  UnifiedSmsDraftViewModel,
  UnifiedTransactionViewModel,
} from '../../domain/unifiedTransactionPresenter';
import {
  ComposerKind,
  FinanceComposerPrefill,
  formatDualDateLabel,
} from './financeV7Types';
import { DailyFinanceCloseCard } from '../daily-rhythm';
import {
  DaywellButton,
  DaywellCard,
  DaywellEmptyState,
  DaywellSearchField,
  DaywellStatusBadge,
} from '../ui';
import {
  amountToneClass,
  FinanceTransactionDetailModal,
  formatVmCents,
  formatVmSignedAmount,
} from './FinanceTransactionDetailModal';

export interface FinanceTransactionsTabProps {
  entries: JournalEntry[];
  postings: Posting[];
  accounts: Account[];
  categories: TransactionCategory[];
  parties?: Party[];
  debts?: Debt[];
  allocations?: SettlementAllocation[];
  commitments?: SharedCommitment[];
  commitmentSettlements?: SharedCommitmentSettlement[];
  smsDrafts?: FinanceSmsDraft[];
  simpleTransactions?: SimpleTransaction[];
  onOpenComposer: (
    kind: ComposerKind,
    correctedFromEntryId?: string,
    prefill?: Omit<FinanceComposerPrefill, 'nonce' | 'kind' | 'correctedFromEntryId'>
  ) => void;
  onVoidEntry: (entryId: string, reason: string) => { ok: boolean; error?: string } | void;
  onRestoreEntry: (entryId: string) => { ok: boolean; error?: string } | void;
  onRefundExpense?: (payload: {
    originalEntryId: string;
    refundAccountId: string;
    refundCents: number;
    refundDateIso: string;
  }) => { ok: boolean; error?: string };
  onOpenPeopleBalances?: (focus?: { partyId?: string; debtId?: string }) => void;
  onAssignDebtParty?: (debtId: string, partyId: string) => { ok: boolean; error?: string };
  onCreateParty?: (name: string) => Party;
  onSettleDebt?: (payload: {
    debtId: string;
    accountId: string;
    principalCents: number;
    interestCents: number;
    feeCents: number;
    dateIso: string;
  }) => { ok: boolean; error?: string };
  onUpdateDebtMetadata?: (payload: {
    debtId: string;
    description: string;
    dueDate?: string;
  }) => { ok: boolean; error?: string };
  onRequestConfirm: (
    title: string,
    message: string,
    confirmLabel: string,
    tone: 'danger' | 'primary',
    onConfirm: () => void
  ) => void;
  dailyRhythmRecord?: DailyRhythmDayRecord;
  onConfirmFinanceClose?: () => void;
  pendingSmsDraftCount?: number;
  onOpenSmsDrafts?: () => void;
  onInspectSmsDraft?: (draftId: string) => void;
  requestedShowVoidedNonce?: number;
  initialInspectEntryId?: string;
  requestedInspectEntry?: { entryId: string; nonce: number } | null;
}

type EverydayFilter = 'all' | 'expense' | 'income' | 'transfer';

function matchesEverydayFilter(
  vm: UnifiedTransactionViewModel,
  filter: EverydayFilter
): boolean {
  if (filter === 'all') return true;
  if (filter === 'transfer') {
    return vm.transactionType === 'transfer' || vm.transactionType === 'sms_split_transfer';
  }
  if (filter === 'expense') {
    return (
      vm.transactionType === 'expense' ||
      vm.transactionType === 'manual_split_expense' ||
      vm.transactionType === 'sms_split_expense' ||
      vm.transactionType === 'commitment_payment' ||
      vm.transactionType === 'third_party_paid_expense' ||
      (vm.rawEntryType === 'adjustment' && vm.direction === 'outflow')
    );
  }
  return (
    vm.transactionType === 'income' ||
    vm.transactionType === 'expense_refund' ||
    vm.transactionType === 'commitment_receipt' ||
    (vm.rawEntryType === 'adjustment' && vm.direction === 'inflow')
  );
}

function matchesPortionEverydayFilter(
  item: UnifiedManualSplitPortionFeedItem,
  filter: EverydayFilter
): boolean {
  if (filter === 'all') return true;
  if (filter === 'expense') {
    return item.allocationKind === 'personal_expense';
  }
  return false;
}

function matchesTypeFilter(vm: UnifiedTransactionViewModel, typeFilter: string): boolean {
  if (typeFilter === 'all') return true;
  if (typeFilter === 'sms_split') return vm.isSplitPortion && vm.isSmsDerived;
  if (typeFilter === 'all_splits') {
    return (vm.isSplitPortion && vm.isSmsDerived) || vm.isManualSplit;
  }
  return vm.rawEntryType === typeFilter;
}

function matchesPortionTypeFilter(
  item: UnifiedManualSplitPortionFeedItem,
  typeFilter: string
): boolean {
  if (typeFilter === 'all') return true;
  if (typeFilter === 'split_expense' || typeFilter === 'all_splits') return true;
  if (typeFilter === 'debt_issuance') return item.allocationKind === 'receivable';
  return false;
}

type FeedRow =
  | { kind: 'ledger'; vm: UnifiedTransactionViewModel }
  | {
      kind: 'manual_portion';
      item: UnifiedManualSplitPortionFeedItem;
      parentVm: UnifiedTransactionViewModel;
    };

function buildRowFeeHint(vm: UnifiedTransactionViewModel): string | undefined {
  if (vm.feeCents <= 0 || vm.isMixedCurrency) return undefined;
  const feeFmt = formatVmCents(vm, vm.feeCents);
  const principalFmt = formatVmCents(vm, vm.principalCents);
  const totalFmt = formatVmCents(vm, vm.totalOutflowCents);

  if (vm.transactionType === 'transfer' || vm.transactionType === 'sms_split_transfer') {
    return `Source debited ${totalFmt} · Includes ${feeFmt} fee`;
  }
  if (vm.transactionType === 'lend' || vm.transactionType === 'sms_split_receivable') {
    return `Friend owes ${principalFmt} · Your bank fee ${feeFmt} · Bank debited ${totalFmt}`;
  }
  if (
    vm.transactionType === 'borrow' ||
    (vm.transactionType === 'cash_settlement' && vm.direction === 'inflow')
  ) {
    return `Principal ${principalFmt} · Personal bank fee ${feeFmt}`;
  }
  return `Includes ${feeFmt} fee (Principal ${principalFmt})`;
}

function buildPortionFeeHint(
  item: UnifiedManualSplitPortionFeedItem,
  parentVm: UnifiedTransactionViewModel
): string | undefined {
  if (item.parentFeeCents <= 0 || parentVm.isMixedCurrency) return undefined;
  const feeFmt = formatVmCents(parentVm, item.parentFeeCents);
  const totalFmt = formatVmCents(parentVm, item.parentTotalOutflowCents);
  return `Parent fee ${feeFmt} · Parent total ${totalFmt}`;
}

export function FinanceTransactionsTab({
  entries,
  postings,
  accounts,
  categories,
  parties = [],
  debts = [],
  allocations = [],
  commitments = [],
  commitmentSettlements = [],
  smsDrafts = [],
  simpleTransactions = [],
  onOpenComposer,
  onVoidEntry,
  onRestoreEntry,
  onRefundExpense,
  onOpenPeopleBalances,
  onAssignDebtParty,
  onCreateParty,
  onSettleDebt,
  onUpdateDebtMetadata,
  onRequestConfirm,
  dailyRhythmRecord,
  onConfirmFinanceClose,
  pendingSmsDraftCount = 0,
  onOpenSmsDrafts,
  onInspectSmsDraft,
  requestedShowVoidedNonce,
  initialInspectEntryId,
  requestedInspectEntry,
}: FinanceTransactionsTabProps) {
  const [query, setQuery] = useState('');
  const [everydayFilter, setEverydayFilter] = useState<EverydayFilter>('all');
  const [showMoreFilters, setShowMoreFilters] = useState(false);
  const [typeFilter, setTypeFilter] = useState<string>('all');
  const [accountFilter, setAccountFilter] = useState<string>('all');
  const [datePreset, setDatePreset] = useState<'all' | 'today' | 'week' | 'month' | 'custom'>('all');
  const [customStart, setCustomStart] = useState('');
  const [customEnd, setCustomEnd] = useState('');
  const [showVoided, setShowVoided] = useState(false);

  useEffect(() => {
    if (requestedShowVoidedNonce) {
      setShowVoided(true);
      setShowMoreFilters(true);
    }
  }, [requestedShowVoidedNonce]);

  const [showLegacyEntries, setShowLegacyEntries] = useState(false);
  const [showPendingSmsReview, setShowPendingSmsReview] = useState(false);
  const [inspectEntryId, setInspectEntryId] = useState<string | null>(
    requestedInspectEntry?.entryId ?? initialInspectEntryId ?? null
  );
  const [inspectPortionIndex, setInspectPortionIndex] = useState<number | null>(null);

  useEffect(() => {
    if (initialInspectEntryId) {
      setInspectEntryId(initialInspectEntryId);
      setInspectPortionIndex(null);
    }
  }, [initialInspectEntryId]);

  useEffect(() => {
    if (requestedInspectEntry?.entryId) {
      setInspectEntryId(requestedInspectEntry.entryId);
      setInspectPortionIndex(null);
    }
  }, [requestedInspectEntry?.nonce, requestedInspectEntry?.entryId]);

  const userEtbAccounts = useMemo(
    () => accounts.filter((a) => !a.isSystem && normalizeCurrencyCode(a.currencyCode) === 'ETB'),
    [accounts]
  );

  const postingsByEntry = useMemo(() => {
    const map = new Map<string, Posting[]>();
    for (const p of postings) {
      const list = map.get(p.entryId) || [];
      list.push(p);
      map.set(p.entryId, list);
    }
    return map;
  }, [postings]);

  const viewModels = useMemo(
    () =>
      presentUnifiedTransactions({
        accounts,
        entries,
        postings,
        categories,
        parties,
        debts,
        allocations,
        commitments,
        commitmentSettlements,
        smsDrafts,
      }),
    [
      accounts,
      entries,
      postings,
      categories,
      parties,
      debts,
      allocations,
      commitments,
      commitmentSettlements,
      smsDrafts,
    ]
  );



  const pendingSmsDraftVms = useMemo(() => {
    const pending = smsDrafts.filter(
      (d) => d.status === 'needs_review' && !d.isNonLedgerNotice
    );
    if (pending.length === 0) return [];
    return presentSmsDrafts({
      drafts: pending,
      accounts,
      categories,
      entries,
      postings,
      parties,
      debts,
      allocations,
      commitments,
      commitmentSettlements,
      smsDrafts,
    });
  }, [
    smsDrafts,
    accounts,
    categories,
    entries,
    postings,
    parties,
    debts,
    allocations,
    commitments,
    commitmentSettlements,
  ]);

  const financeDaySummary = useMemo(
    () => inspectDailyRhythmFinanceDay({ entries }),
    [entries]
  );

  const feedRows = useMemo<FeedRow[]>(() => {
    const rows: FeedRow[] = [];
    for (const vm of viewModels) {
      if (vm.transactionType === 'manual_split_expense') {
        const portionItems = buildManualSplitPortionFeedItems(vm);
        if (portionItems.length > 0) {
          for (const item of portionItems) {
            rows.push({ kind: 'manual_portion', item, parentVm: vm });
          }
          continue;
        }
      }
      rows.push({ kind: 'ledger', vm });
    }
    return rows;
  }, [viewModels]);

  const filteredFeedRows = useMemo(() => {
    const today = CalendarDate.today();
    const todayIso = today.toIsoString();
    const weekStartIso = today.subtractDays(today.weekday - 1).toIsoString();
    const weekEndIso = today.addDays(7 - today.weekday).toIsoString();
    const monthStartIso = today.startOfGregorianMonth.toIsoString();
    const monthEndIso = today.endOfGregorianMonth.toIsoString();
    const q = query.trim().toLowerCase();

    const matchesDate = (occurrenceDate: string) => {
      if (datePreset === 'today' && occurrenceDate !== todayIso) return false;
      if (
        datePreset === 'week' &&
        (occurrenceDate < weekStartIso || occurrenceDate > weekEndIso)
      ) {
        return false;
      }
      if (
        datePreset === 'month' &&
        (occurrenceDate < monthStartIso || occurrenceDate > monthEndIso)
      ) {
        return false;
      }
      if (datePreset === 'custom') {
        if (customStart && occurrenceDate < customStart) return false;
        if (customEnd && occurrenceDate > customEnd) return false;
      }
      return true;
    };

    const matchesAccount = (
      entryId: string,
      involvedAccounts: UnifiedTransactionViewModel['involvedAccounts'],
      primaryAccountId?: string
    ) => {
      if (accountFilter === 'all') return true;
      if (primaryAccountId === accountFilter) return true;
      const entryPostings = postingsByEntry.get(entryId) || [];
      return (
        involvedAccounts.some((a) => a.id === accountFilter) ||
        entryPostings.some((p) => p.accountId === accountFilter)
      );
    };

    return [...feedRows]
      .sort((a, b) => {
        const aOcc = a.kind === 'ledger' ? a.vm.occurrenceDate : a.item.occurrenceDate;
        const bOcc = b.kind === 'ledger' ? b.vm.occurrenceDate : b.item.occurrenceDate;
        if (aOcc !== bOcc) {
          return bOcc.localeCompare(aOcc);
        }
        const aCreated = (a.kind === 'ledger' ? a.vm.createdAt : a.item.createdAt) || '';
        const bCreated = (b.kind === 'ledger' ? b.vm.createdAt : b.item.createdAt) || '';
        if (aCreated !== bCreated) {
          return bCreated.localeCompare(aCreated);
        }
        const aPortion = a.kind === 'manual_portion' ? a.item.portionIndex : -1;
        const bPortion = b.kind === 'manual_portion' ? b.item.portionIndex : -1;
        return aPortion - bPortion;
      })
      .filter((row) => {
        if (row.kind === 'manual_portion') {
          const { item, parentVm } = row;
          if (!showVoided && item.isVoided) return false;
          if (!matchesPortionTypeFilter(item, typeFilter)) return false;
          if (!matchesPortionEverydayFilter(item, everydayFilter)) return false;
          if (!matchesDate(item.occurrenceDate)) return false;
          if (!matchesAccount(item.parentEntryId, parentVm.involvedAccounts, item.primaryAccountId)) {
            return false;
          }
          if (q && !matchesManualSplitPortionQuery(item, q)) {
            const parentAccountMatch = parentVm.involvedAccounts
              .filter((a) => !a.isSystem)
              .some((a) => a.name.toLowerCase().includes(q));
            if (!parentAccountMatch) return false;
          }
          return true;
        }

        const { vm } = row;
        if (!showVoided && vm.isVoided) return false;
        if (!matchesTypeFilter(vm, typeFilter)) return false;
        if (!matchesEverydayFilter(vm, everydayFilter)) return false;
        if (!matchesDate(vm.occurrenceDate)) return false;
        if (!matchesAccount(vm.entryId, vm.involvedAccounts)) return false;

        if (q) {
          const haystack = [
            vm.title,
            vm.description,
            vm.legacyNote,
            vm.typeLabel,
            vm.accountsDisplayLabel,
            ...vm.involvedAccounts.filter((a) => !a.isSystem).map((a) => a.name),
            vm.categoryName,
            vm.counterpartyName,
            vm.commitmentTitle,
            vm.smsContext?.providerDisplayName,
            vm.smsContext?.transactionReference,
          ]
            .filter((part): part is string => Boolean(part && part.trim().length > 0))
            .join(' ')
            .toLowerCase();
          if (!haystack.includes(q)) return false;
        }
        return true;
      });
  }, [
    feedRows,
    showVoided,
    typeFilter,
    everydayFilter,
    datePreset,
    customStart,
    customEnd,
    accountFilter,
    query,
    postingsByEntry,
  ]);

  const etbFilteredRows = useMemo(
    () =>
      filteredFeedRows.filter((row) =>
        row.kind === 'ledger' ? row.vm.isEtb : row.item.isEtb
      ),
    [filteredFeedRows]
  );

  const legacyFilteredRows = useMemo(
    () =>
      filteredFeedRows.filter((row) =>
        row.kind === 'ledger' ? !row.vm.isEtb : !row.item.isEtb
      ),
    [filteredFeedRows]
  );

  const activeAdvancedFilterCount =
    (typeFilter !== 'all' ? 1 : 0) +
    (accountFilter !== 'all' ? 1 : 0) +
    (datePreset !== 'all' ? 1 : 0) +
    (showVoided ? 1 : 0);

  const openInspectModal = (entryId: string, portionIndex?: number) => {
    setInspectEntryId(entryId);
    setInspectPortionIndex(portionIndex ?? null);
  };

  return (
    <div className="space-y-4">
      {onConfirmFinanceClose && (
        <DailyFinanceCloseCard
          summary={financeDaySummary}
          record={
            dailyRhythmRecord ??
            createEmptyDailyRhythmDay(financeDaySummary.targetDateIso)
          }
          isShowingTodayFilter={datePreset === 'today'}
          onConfirmClose={onConfirmFinanceClose}
          onFilterToday={() => setDatePreset('today')}
        />
      )}

      {/* Search, Everyday Quick Filters & Action Bar */}
      <DaywellCard padding="md" radius="lg" className="space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <DaywellSearchField
            value={query}
            onChange={setQuery}
            placeholder="Search description, person, account, category..."
            ariaLabel="Search transactions"
            className="flex-1 min-w-[200px]"
          />
          <div className="flex flex-wrap items-center gap-2">
            {onOpenSmsDrafts && (
              <DaywellButton
                label={
                  pendingSmsDraftCount > 0
                    ? `SMS Drafts (${pendingSmsDraftCount})`
                    : 'SMS Drafts'
                }
                variant={pendingSmsDraftCount > 0 ? 'secondary' : 'outlined'}
                size="compact"
                leadingIcon={<MessageSquareText className="w-3.5 h-3.5" />}
                onClick={onOpenSmsDrafts}
              />
            )}
            <DaywellButton
              label="Record"
              variant="primary"
              size="compact"
              leadingIcon={<Plus className="w-3.5 h-3.5" />}
              onClick={() => onOpenComposer('expense')}
            />
          </div>
        </div>

        {/* 1-Tap Everyday Filter Strip + Expandable More Filters */}
        <div className="flex flex-wrap items-center justify-between gap-2 text-xs">
          <div className="flex flex-wrap items-center gap-1.5">
            {(
              [
                ['all', 'All'],
                ['expense', 'Expenses'],
                ['income', 'Income'],
                ['transfer', 'Transfers'],
              ] as const
            ).map(([id, label]) => (
              <button
                key={id}
                type="button"
                onClick={() => setEverydayFilter(id)}
                className={`min-h-[44px] sm:min-h-[36px] px-3 py-1.5 rounded-[var(--dw-radius-sm)] font-semibold whitespace-nowrap cursor-pointer transition-colors ${
                  everydayFilter === id
                    ? 'bg-[var(--dw-primary)] text-[var(--dw-on-primary)]'
                    : 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] hover:text-[var(--dw-text-primary)]'
                }`}
              >
                {label}
              </button>
            ))}
          </div>

          <button
            type="button"
            onClick={() => setShowMoreFilters((v) => !v)}
            className="min-h-[44px] sm:min-h-[36px] inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-secondary)] hover:text-[var(--dw-text-primary)] font-semibold cursor-pointer"
          >
            <SlidersHorizontal className="w-3.5 h-3.5" />
            <span>
              Filters{activeAdvancedFilterCount > 0 ? ` (${activeAdvancedFilterCount})` : ''}
            </span>
          </button>
        </div>

        {showMoreFilters && (
          <div className="pt-2 border-t border-[var(--dw-divider)] space-y-2">
            <div className="flex flex-wrap items-center gap-2 text-xs">
              <select
                value={typeFilter}
                onChange={(e) => setTypeFilter(e.target.value)}
                aria-label="Filter by entry type"
                className="min-h-[44px] sm:min-h-[36px] px-2.5 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
              >
                <option value="all">All Entry Types</option>
                <option value="standard">Standard</option>
                <option value="transfer">Transfer</option>
                <option value="all_splits">All Split Portions</option>
                <option value="split_expense">Manual Split Portions</option>
                <option value="sms_split">SMS Split Portions</option>
                <option value="debt_issuance">Loan / Debt</option>
                <option value="settlement">Repayment / Settlement</option>
                <option value="write_off">Write-Off</option>
                <option value="adjustment">Adjustment</option>
              </select>

              <select
                value={accountFilter}
                onChange={(e) => setAccountFilter(e.target.value)}
                aria-label="Filter by account"
                className="min-h-[44px] sm:min-h-[36px] px-2.5 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
              >
                <option value="all">All Accounts</option>
                {userEtbAccounts.map((a) => (
                  <option key={a.id} value={a.id}>
                    {a.name}
                  </option>
                ))}
              </select>

              <select
                value={datePreset}
                onChange={(e) =>
                  setDatePreset(
                    e.target.value as 'all' | 'today' | 'week' | 'month' | 'custom'
                  )
                }
                aria-label="Filter by date range"
                className="min-h-[44px] sm:min-h-[36px] px-2.5 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
              >
                <option value="all">All Dates</option>
                <option value="today">Today</option>
                <option value="week">This Week</option>
                <option value="month">This Month</option>
                <option value="custom">Custom Range</option>
              </select>

              <label className="min-h-[44px] sm:min-h-[36px] flex items-center gap-1.5 text-[var(--dw-text-secondary)] cursor-pointer ml-auto">
                <input
                  type="checkbox"
                  checked={showVoided}
                  onChange={(e) => setShowVoided(e.target.checked)}
                  className="rounded accent-[var(--dw-primary)]"
                />
                <span>Show Voided</span>
              </label>
            </div>

            {datePreset === 'custom' && (
              <div className="flex flex-wrap items-center gap-2 text-xs">
                <input
                  type="date"
                  value={customStart}
                  onChange={(e) => setCustomStart(e.target.value)}
                  className="min-h-[44px] sm:min-h-[36px] px-2.5 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
                />
                <span className="text-[var(--dw-text-muted)]">to</span>
                <input
                  type="date"
                  value={customEnd}
                  onChange={(e) => setCustomEnd(e.target.value)}
                  className="min-h-[44px] sm:min-h-[36px] px-2.5 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
                />
              </div>
            )}
          </div>
        )}
      </DaywellCard>

      {/* Collapsible Pending SMS Review (Separate from Posted ETB Ledger) */}
      {pendingSmsDraftVms.length > 0 && (
        <DaywellCard
          padding="md"
          radius="lg"
          className="space-y-3 border-l-4 border-l-[var(--dw-info)]"
        >
          <div className="flex items-center justify-between gap-2">
            <button
              type="button"
              onClick={() => setShowPendingSmsReview((v) => !v)}
              aria-expanded={showPendingSmsReview}
              className="min-h-[44px] flex-1 flex items-center justify-between gap-2 text-left cursor-pointer"
            >
              <div>
                <h3 className="text-sm font-semibold text-[var(--dw-text-primary)]">
                  Pending SMS Review ({pendingSmsDraftVms.length})
                </h3>
                <p className="text-xs text-[var(--dw-text-muted)]">
                  Not in ledger balances · Review before posting
                </p>
              </div>
              <span className="shrink-0 text-[var(--dw-text-muted)]">
                {showPendingSmsReview ? (
                  <ChevronDown className="w-4 h-4" />
                ) : (
                  <ChevronRight className="w-4 h-4" />
                )}
              </span>
            </button>
          </div>

          {showPendingSmsReview && (
            <div className="divide-y divide-[var(--dw-divider)] border-t border-[var(--dw-divider)]">
              {pendingSmsDraftVms.map((vm: UnifiedSmsDraftViewModel) => {
                const amtTone =
                  vm.direction === 'inflow'
                    ? 'text-[var(--dw-on-income-container)]'
                    : vm.direction === 'outflow'
                      ? 'text-[var(--dw-on-expense-container)]'
                      : vm.direction === 'internal_transfer'
                        ? 'text-[var(--dw-on-transfer-container)]'
                        : 'text-[var(--dw-text-secondary)]';
                const openDraft = () => {
                  if (onInspectSmsDraft) {
                    onInspectSmsDraft(vm.draftId);
                  } else {
                    onOpenSmsDrafts?.();
                  }
                };
                return (
                  <div
                    key={vm.draftId}
                    onClick={openDraft}
                    role="button"
                    tabIndex={0}
                    aria-label={`Inspect pending draft ${vm.title}`}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter' || e.key === ' ') {
                        e.preventDefault();
                        openDraft();
                      }
                    }}
                    className="min-h-[44px] py-3 px-2 flex items-center justify-between gap-3 cursor-pointer hover:bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-sm)] transition-colors"
                  >
                    <div className="min-w-0">
                      <div className="text-sm font-semibold text-[var(--dw-text-primary)] truncate">
                        {vm.title}
                      </div>
                      <div className="text-xs text-[var(--dw-text-muted)] flex flex-wrap items-center gap-1.5 mt-0.5">
                        <span>{formatDualDateLabel(vm.occurrenceDate)}</span>
                        {vm.accountsDisplayLabel && (
                          <>
                            <span aria-hidden="true">·</span>
                            <span>{vm.accountsDisplayLabel}</span>
                          </>
                        )}
                        {vm.categoryName && (
                          <>
                            <span aria-hidden="true">·</span>
                            <span>{vm.categoryName}</span>
                          </>
                        )}
                        <DaywellStatusBadge
                          tone="warning"
                          showIcon={false}
                          label={vm.lifecycleLabel}
                        />
                      </div>
                    </div>
                    <div className="shrink-0 text-right">
                      <div className={`text-sm font-bold font-mono tabular-nums ${amtTone}`}>
                        {formatDraftSignedAmount(vm)}
                      </div>
                      <div className="text-[11px] text-[var(--dw-text-muted)]">
                        {vm.providerDisplayName} · {vm.typeLabel}
                      </div>
                    </div>
                  </div>
                );
              })}

              {onOpenSmsDrafts && (
                <div className="pt-2.5 flex justify-end">
                  <DaywellButton
                    label="Open SMS Drafts"
                    variant="outlined"
                    size="compact"
                    leadingIcon={<MessageSquareText className="w-3.5 h-3.5" />}
                    onClick={onOpenSmsDrafts}
                  />
                </div>
              )}
            </div>
          )}
        </DaywellCard>
      )}

      {/* Transactions List (ETB) */}
      <DaywellCard
        padding="none"
        radius="lg"
        className="divide-y divide-[var(--dw-divider)] overflow-hidden"
      >
        {etbFilteredRows.length === 0 ? (
          <DaywellEmptyState
            icon={<ReceiptText className="w-8 h-8" />}
            message="No matching transactions"
            subtitle="Record an expense, income, or transfer to see it here."
          />
        ) : (
          etbFilteredRows.map((row) => {
            if (row.kind === 'manual_portion') {
              const { item, parentVm } = row;
              const feeHint = buildPortionFeeHint(item, parentVm);
              const signedAmount = `-${formatVmCents(parentVm, item.amountCents)}`;
              const portionAmtTone =
                item.isVoided || item.isSuperseded
                  ? 'text-[var(--dw-text-disabled)] line-through'
                  : 'text-[var(--dw-on-expense-container)]';

              return (
                <div
                  key={item.key}
                  onClick={() => openInspectModal(item.parentEntryId, item.portionIndex)}
                  role="button"
                  tabIndex={0}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter' || e.key === ' ') {
                      e.preventDefault();
                      openInspectModal(item.parentEntryId, item.portionIndex);
                    }
                  }}
                  className={`min-h-[44px] p-3.5 flex items-center justify-between gap-3 cursor-pointer hover:bg-[var(--dw-surface-subtle)] transition-colors ${
                    item.isVoided || item.isSuperseded ? 'opacity-60' : ''
                  }`}
                >
                  <div className="min-w-0">
                    <div
                      className={`text-sm font-semibold text-[var(--dw-text-primary)] truncate ${
                        item.isVoided ? 'line-through' : ''
                      }`}
                    >
                      {item.title}
                    </div>
                    <div className="text-xs text-[var(--dw-text-muted)] flex flex-wrap items-center gap-1.5 mt-0.5">
                      <span>{formatDualDateLabel(item.occurrenceDate)}</span>
                      {item.primaryAccountName && (
                        <>
                          <span aria-hidden="true">·</span>
                          <span>{item.primaryAccountName}</span>
                        </>
                      )}
                      {item.categoryName && (
                        <>
                          <span aria-hidden="true">·</span>
                          <span>{item.categoryName}</span>
                        </>
                      )}
                      {item.counterpartyName && (
                        <>
                          <span aria-hidden="true">·</span>
                          <span>{item.counterpartyName}</span>
                        </>
                      )}
                      {feeHint && (
                        <>
                          <span aria-hidden="true">·</span>
                          <span>{feeHint}</span>
                        </>
                      )}
                      <span aria-hidden="true">·</span>
                      <span className="text-[var(--dw-text-secondary)]">
                        {item.splitBadgeLabel} · From &ldquo;{item.parentTitle}&rdquo;
                      </span>
                      {item.isSuperseded && (
                        <DaywellStatusBadge tone="neutral" showIcon={false} label="Superseded" />
                      )}
                      {!item.isSuperseded && item.isVoided && (
                        <DaywellStatusBadge tone="error" showIcon={false} label="Voided" />
                      )}
                      {item.isCorrected && !item.isSuperseded && (
                        <>
                          <span aria-hidden="true">·</span>
                          <span>Edited</span>
                        </>
                      )}
                    </div>
                  </div>
                  <div className="shrink-0 text-right">
                    <div className={`text-sm font-bold font-mono tabular-nums ${portionAmtTone}`}>
                      {signedAmount}
                    </div>
                    <div className="text-[11px] text-[var(--dw-text-muted)]">
                      {item.typeLabel} · {item.splitBadgeLabel}
                    </div>
                  </div>
                </div>
              );
            }

            const { vm } = row;
            const feeHint = buildRowFeeHint(vm);
            const originTag = vm.splitGroup
              ? `${vm.splitGroup.kind === 'sms_split' ? 'SMS Split' : 'Manual Split'} (${vm.splitGroup.portionIndex + 1}/${vm.splitGroup.totalPortions})`
              : vm.isSmsDerived && vm.smsContext
                ? `SMS · ${vm.smsContext.providerDisplayName}`
                : undefined;

            return (
              <div
                key={vm.entryId}
                onClick={() => openInspectModal(vm.entryId)}
                role="button"
                tabIndex={0}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    openInspectModal(vm.entryId);
                  }
                }}
                className={`min-h-[44px] p-3.5 flex items-center justify-between gap-3 cursor-pointer hover:bg-[var(--dw-surface-subtle)] transition-colors ${
                  vm.isVoided || vm.isSuperseded ? 'opacity-60' : ''
                }`}
              >
                <div className="min-w-0">
                  <div
                    className={`text-sm font-semibold text-[var(--dw-text-primary)] truncate ${
                      vm.isVoided ? 'line-through' : ''
                    }`}
                  >
                    {vm.title}
                  </div>
                  <div className="text-xs text-[var(--dw-text-muted)] flex flex-wrap items-center gap-1.5 mt-0.5">
                    <span>{formatDualDateLabel(vm.occurrenceDate)}</span>
                    {vm.accountsDisplayLabel && (
                      <>
                        <span aria-hidden="true">·</span>
                        <span>{vm.accountsDisplayLabel}</span>
                      </>
                    )}
                    {vm.categoryName && (
                      <>
                        <span aria-hidden="true">·</span>
                        <span>{vm.categoryName}</span>
                      </>
                    )}
                    {vm.counterpartyName ? (
                      <>
                        <span aria-hidden="true">·</span>
                        <span>{vm.counterpartyName}</span>
                      </>
                    ) : vm.isUnassignedReceivable ? (
                      <>
                        <span aria-hidden="true">·</span>
                        <span>Unassigned person</span>
                      </>
                    ) : null}
                    {feeHint && (
                      <>
                        <span aria-hidden="true">·</span>
                        <span>{feeHint}</span>
                      </>
                    )}
                    {originTag && (
                      <>
                        <span aria-hidden="true">·</span>
                        <span className="text-[var(--dw-text-secondary)]">{originTag}</span>
                      </>
                    )}
                    {vm.isRefundEntry && (
                      <DaywellStatusBadge tone="income" showIcon={false} label="Refund" />
                    )}
                    {!vm.isRefundEntry && vm.isFullyRefunded && (
                      <DaywellStatusBadge tone="income" showIcon={false} label="Refunded" />
                    )}
                    {!vm.isRefundEntry && vm.isPartiallyRefunded && (
                      <DaywellStatusBadge tone="info" showIcon={false} label="Partial Refund" />
                    )}
                    {vm.isSuperseded && (
                      <DaywellStatusBadge tone="neutral" showIcon={false} label="Superseded" />
                    )}
                    {!vm.isSuperseded && vm.isVoided && (
                      <DaywellStatusBadge tone="error" showIcon={false} label="Voided" />
                    )}
                    {vm.isCorrected && !vm.isSuperseded && (
                      <>
                        <span aria-hidden="true">·</span>
                        <span>Edited</span>
                      </>
                    )}
                  </div>
                </div>
                <div className="shrink-0 text-right">
                  <div
                    className={`text-sm font-bold font-mono tabular-nums ${amountToneClass(vm)}`}
                  >
                    {formatVmSignedAmount(vm)}
                  </div>
                  {vm.feeCents > 0 && !vm.isMixedCurrency ? (
                    <div className="text-[11px] text-[var(--dw-text-muted)] font-mono tabular-nums">
                      {vm.transactionType === 'lend' || vm.transactionType === 'sms_split_receivable'
                        ? `Excludes ${formatVmCents(vm, vm.feeCents)} fee`
                        : `Includes ${formatVmCents(vm, vm.feeCents)} fee`}
                    </div>
                  ) : (
                    <div className="text-[11px] text-[var(--dw-text-muted)]">
                      {vm.typeLabel}
                    </div>
                  )}
                </div>
              </div>
            );
          })
        )}
      </DaywellCard>

      {/* Legacy / Read-Only Entries (Non-ETB or Mixed/Unclassified) */}
      {legacyFilteredRows.length > 0 && (
        <DaywellCard padding="lg" radius="lg" className="space-y-3">
          <button
            type="button"
            onClick={() => setShowLegacyEntries((v) => !v)}
            aria-expanded={showLegacyEntries}
            className="min-h-[44px] w-full flex items-center justify-between gap-2 text-left cursor-pointer"
          >
            <div>
              <h3 className="text-sm font-semibold text-[var(--dw-text-primary)]">
                Legacy Non-ETB Entries ({legacyFilteredRows.length}) · Read-Only
              </h3>
              <p className="text-xs text-[var(--dw-text-muted)]">
                Historical non-ETB or unclassified entries preserved separately and excluded from ETB totals
              </p>
            </div>
            <div className="flex items-center gap-2 shrink-0 text-[var(--dw-text-muted)]">
              {showLegacyEntries ? (
                <ChevronDown className="w-4 h-4" />
              ) : (
                <ChevronRight className="w-4 h-4" />
              )}
            </div>
          </button>

          {showLegacyEntries && (
            <div className="divide-y divide-[var(--dw-divider)] border-t border-[var(--dw-divider)]">
              {legacyFilteredRows.map((row) => {
                if (row.kind === 'manual_portion') {
                  const { item, parentVm } = row;
                  const legacyCode =
                    parentVm.currencyCode &&
                    parentVm.currencyCode !== 'ETB' &&
                    parentVm.currencyCode !== 'UNVERIFIED'
                      ? parentVm.currencyCode
                      : parentVm.touchedCurrencies.find(
                          (c) => c !== 'UNVERIFIED' && c !== 'ETB'
                        ) ?? '';
                  const badgeLabel =
                    parentVm.status === 'needs_currency_review'
                      ? 'Legacy · Mixed Currency'
                      : legacyCode
                        ? `Legacy (${legacyCode})`
                        : 'Legacy · Unclassified';
                  return (
                    <div
                      key={item.key}
                      onClick={() => openInspectModal(item.parentEntryId, item.portionIndex)}
                      role="button"
                      tabIndex={0}
                      onKeyDown={(e) => {
                        if (e.key === 'Enter' || e.key === ' ') {
                          e.preventDefault();
                          openInspectModal(item.parentEntryId, item.portionIndex);
                        }
                      }}
                      className={`min-h-[44px] py-3 flex items-center justify-between gap-3 cursor-pointer hover:bg-[var(--dw-surface-subtle)] px-2 rounded-[var(--dw-radius-sm)] transition-colors ${
                        item.isVoided ? 'opacity-55' : ''
                      }`}
                    >
                      <div className="min-w-0">
                        <div
                          className={`text-sm font-semibold text-[var(--dw-text-primary)] truncate ${
                            item.isVoided ? 'line-through' : ''
                          }`}
                        >
                          {item.title}
                        </div>
                        <div className="text-xs text-[var(--dw-text-muted)] flex flex-wrap items-center gap-1.5 mt-0.5">
                          <span>{formatDualDateLabel(item.occurrenceDate)}</span>
                          {item.primaryAccountName && (
                            <>
                              <span aria-hidden="true">·</span>
                              <span>{item.primaryAccountName}</span>
                            </>
                          )}
                          <span>· {item.splitBadgeLabel}</span>
                          <DaywellStatusBadge tone="warning" showIcon={false} label={badgeLabel} />
                          {item.isVoided && (
                            <DaywellStatusBadge tone="error" showIcon={false} label="Voided" />
                          )}
                        </div>
                      </div>
                      <div className="shrink-0 text-right font-mono tabular-nums text-sm font-semibold text-[var(--dw-text-secondary)]">
                        -{formatVmCents(parentVm, item.amountCents)}
                      </div>
                    </div>
                  );
                }

                const { vm } = row;
                const legacyCode =
                  vm.currencyCode && vm.currencyCode !== 'ETB' && vm.currencyCode !== 'UNVERIFIED'
                    ? vm.currencyCode
                    : vm.touchedCurrencies.find((c) => c !== 'UNVERIFIED' && c !== 'ETB') ?? '';
                const badgeLabel =
                  vm.status === 'needs_currency_review'
                    ? 'Legacy · Mixed Currency'
                    : legacyCode
                      ? `Legacy (${legacyCode})`
                      : 'Legacy · Unclassified';

                return (
                  <div
                    key={vm.entryId}
                    onClick={() => openInspectModal(vm.entryId)}
                    role="button"
                    tabIndex={0}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter' || e.key === ' ') {
                        e.preventDefault();
                        openInspectModal(vm.entryId);
                      }
                    }}
                    className={`min-h-[44px] py-3 flex items-center justify-between gap-3 cursor-pointer hover:bg-[var(--dw-surface-subtle)] px-2 rounded-[var(--dw-radius-sm)] transition-colors ${
                      vm.isVoided ? 'opacity-55' : ''
                    }`}
                  >
                    <div className="min-w-0">
                      <div
                        className={`text-sm font-semibold text-[var(--dw-text-primary)] truncate ${
                          vm.isVoided ? 'line-through' : ''
                        }`}
                      >
                        {vm.title}
                      </div>
                      <div className="text-xs text-[var(--dw-text-muted)] flex flex-wrap items-center gap-1.5 mt-0.5">
                        <span>{formatDualDateLabel(vm.occurrenceDate)}</span>
                        {vm.accountsDisplayLabel && (
                          <>
                            <span aria-hidden="true">·</span>
                            <span>{vm.accountsDisplayLabel}</span>
                          </>
                        )}
                        <DaywellStatusBadge tone="warning" showIcon={false} label={badgeLabel} />
                        {vm.isVoided && (
                          <DaywellStatusBadge tone="error" showIcon={false} label="Voided" />
                        )}
                      </div>
                    </div>
                    <div className="shrink-0 text-right font-mono tabular-nums text-sm font-semibold text-[var(--dw-text-secondary)]">
                      {formatVmSignedAmount(vm)}
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </DaywellCard>
      )}

      {/* Reusable Stage 2C Unified Transaction Detail Modal */}
      <FinanceTransactionDetailModal
        isOpen={Boolean(inspectEntryId)}
        entryId={inspectEntryId}
        initialInspectManualPortionIndex={inspectPortionIndex ?? undefined}
        onClose={() => {
          setInspectEntryId(null);
          setInspectPortionIndex(null);
        }}
        accounts={accounts}
        entries={entries}
        postings={postings}
        categories={categories}
        parties={parties}
        debts={debts}
        allocations={allocations}
        commitments={commitments}
        commitmentSettlements={commitmentSettlements}
        smsDrafts={smsDrafts}
        simpleTransactions={simpleTransactions}
        onOpenComposer={onOpenComposer}
        onVoidEntry={onVoidEntry}
        onRestoreEntry={onRestoreEntry}
        onRefundExpense={onRefundExpense}
        onOpenSmsDrafts={onOpenSmsDrafts}
        onInspectSmsDraft={onInspectSmsDraft}
        onOpenPeopleBalances={onOpenPeopleBalances}
        onAssignDebtParty={onAssignDebtParty}
        onCreateParty={onCreateParty}
        onSettleDebt={onSettleDebt}
        onUpdateDebtMetadata={onUpdateDebtMetadata}
        onRequestConfirm={onRequestConfirm}
      />
    </div>
  );
}
