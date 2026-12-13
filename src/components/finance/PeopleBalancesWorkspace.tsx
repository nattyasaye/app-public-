import React, { useEffect, useMemo, useState } from 'react';
import {
  Archive,
  ArrowLeft,
  Ban,
  ChevronRight,
  Edit3,
  Plus,
  RotateCcw,
  UserCheck,
  UserPlus,
  Users,
} from 'lucide-react';
import {
  Account,
  computePeopleBalances,
  Debt,
  DebtTimelineItem,
  formatCurrencyCents,
  JournalEntry,
  Party,
  PersonBalanceSummary,
  Posting,
  SettlementAllocation,
  SharedCommitment,
  SharedCommitmentSettlement,
  TransactionCategory,
} from '../../domain/financeV7Engine';
import { formatBirr } from '../../domain/financialEngine';
import { CalendarDate } from '../../domain/date';
import { FinanceSmsDraft } from '../../domain/financeSms';
import {
  resolveDebtHistories,
  UnifiedDebtHistoryResolution,
} from '../../domain/unifiedTransactionPresenter';
import {
  CashSettleDebtPayload,
  ComposerKind,
  CreatePartyOptions,
  FinanceComposerPrefill,
  NonCashSettleDebtPayload,
  OpeningDebtPayload,
  PeopleBalancesFocusRequest,
  UpdateDebtMetadataPayload,
  UpdatePartyPayload,
} from './financeV7Types';
import {
  AddBalanceModal,
  CashSettlementModal,
  EditDebtInfoModal,
  NonCashSettlementModal,
  PersonFormModal,
} from './PeopleBalancesModals';
import {
  DaywellButton,
  DaywellCard,
  DaywellContentState,
  DaywellEmptyState,
  DaywellProgressBar,
  DaywellSearchField,
  DaywellStatusBadge,
  DaywellStatusBanner,
} from '../ui';

export type PeopleBalancesSection =
  | 'overview'
  | 'people'
  | 'all_records'
  | 'unassigned'
  | 'archived_people'
  | 'historical';

export type PersonDirectoryFilter =
  | 'all'
  | 'open'
  | 'owe_me'
  | 'i_owe'
  | 'overdue';

export type AllRecordsFilter =
  | 'all'
  | 'active'
  | 'closed'
  | 'receivables'
  | 'payables'
  | 'overdue'
  | 'opening'
  | 'sms_split';

export interface PeopleBalancesResolvedFocus {
  hasRequest: boolean;
  matchedDebtId?: string;
  matchedPartyId?: string;
  isUnassignedSection: boolean;
  isMissingRecord: boolean;
  noticeMessage?: string;
}

export interface PeopleBalancesWorkspaceProps {
  accounts: Account[];
  categories: TransactionCategory[];
  parties: Party[];
  entries: JournalEntry[];
  postings: Posting[];
  debts: Debt[];
  allocations: SettlementAllocation[];
  commitments: SharedCommitment[];
  commitmentSettlements: SharedCommitmentSettlement[];
  smsDrafts?: FinanceSmsDraft[];
  requestedPeopleFocus?: PeopleBalancesFocusRequest | null;
  activeFocus?: PeopleBalancesResolvedFocus | null;
  onDismissFocus?: () => void;
  debtsSectionRef?: React.RefObject<HTMLDivElement | null>;
  unassignedSectionRef?: React.RefObject<HTMLDivElement | null>;
  debtRowRefs?: React.MutableRefObject<Record<string, HTMLDivElement | null>>;
  onInspectEntry: (entryId: string, splitPortionIndex?: number) => void;
  onOpenComposer: (
    kind: ComposerKind,
    correctedFromEntryId?: string,
    prefill?: Omit<FinanceComposerPrefill, 'nonce' | 'kind' | 'correctedFromEntryId'>
  ) => void;
  onSettleDebt: (payload: CashSettleDebtPayload) => { ok: boolean; error?: string };
  onNonCashSettleDebt?: (payload: NonCashSettleDebtPayload) => { ok: boolean; error?: string };
  onRecordOpeningDebt?: (payload: OpeningDebtPayload) => { ok: boolean; error?: string };
  onWriteOffDebt: (debtId: string, reason: string) => void;
  onVoidDebtWriteOff: (debtId: string) => { ok: boolean; error?: string } | void;
  onVoidDebtOrigin: (debtId: string) => { ok: boolean; error?: string };
  onVoidEntry?: (entryId: string, reason: string) => { ok: boolean; error?: string } | void;
  onAssignDebtParty?: (debtId: string, partyId: string) => { ok: boolean; error?: string };
  onCreateParty?: (name: string, options?: CreatePartyOptions) => Party;
  onUpdateParty?: (
    payload: UpdatePartyPayload
  ) => { ok: boolean; error?: string; party?: Party };
  onArchiveParty?: (partyId: string) => { ok: boolean; error?: string };
  onUnarchiveParty?: (partyId: string) => { ok: boolean; error?: string };
  onUpdateDebtMetadata?: (
    payload: UpdateDebtMetadataPayload
  ) => { ok: boolean; error?: string };
  onRequestConfirm: (
    title: string,
    message: string,
    confirmLabel: string,
    tone: 'danger' | 'primary',
    onConfirm: () => void
  ) => void;
  isLoading?: boolean;
  errorMessage?: string | null;
}

const SOURCE_TYPE_LABELS: Record<string, string> = {
  opening_balance: 'Opening Balance',
  sms_split: 'SMS Split',
  manual_split: 'Manual Split',
  direct_lend: 'Direct Lend',
  direct_borrow: 'Direct Borrow',
  lend: 'Lend',
  borrow: 'Borrow',
};

function formatSignedNetEtb(netCents: number): string {
  if (netCents > 0) return `+${formatBirr(netCents)}`;
  if (netCents < 0) return `-${formatBirr(Math.abs(netCents))}`;
  return formatBirr(0);
}

function partyTypeLabel(partyType?: string): string {
  const clean = (partyType || 'person').trim();
  if (!clean) return 'Person';
  return clean.charAt(0).toUpperCase() + clean.slice(1);
}

function sourceTypeLabel(sourceType?: string): string | null {
  if (!sourceType) return null;
  return SOURCE_TYPE_LABELS[sourceType] || sourceType.replace(/_/g, ' ');
}

export function PeopleBalancesWorkspace({
  accounts,
  categories,
  parties,
  entries,
  postings,
  debts,
  allocations,
  commitments,
  commitmentSettlements,
  smsDrafts = [],
  requestedPeopleFocus,
  activeFocus,
  onDismissFocus,
  debtsSectionRef,
  unassignedSectionRef,
  debtRowRefs,
  onInspectEntry,
  onOpenComposer,
  onSettleDebt,
  onNonCashSettleDebt,
  onRecordOpeningDebt,
  onWriteOffDebt,
  onVoidDebtWriteOff,
  onVoidDebtOrigin,
  onVoidEntry,
  onAssignDebtParty,
  onCreateParty,
  onUpdateParty,
  onArchiveParty,
  onUnarchiveParty,
  onUpdateDebtMetadata,
  onRequestConfirm,
  isLoading = false,
  errorMessage = null,
}: PeopleBalancesWorkspaceProps) {
  const todayIso = useMemo(() => CalendarDate.today().toIsoString(), []);

  const [section, setSection] = useState<PeopleBalancesSection>('overview');
  const [selectedPartyId, setSelectedPartyId] = useState<string | null>(null);
  const [searchQuery, setSearchQuery] = useState('');
  const [personFilter, setPersonFilter] = useState<PersonDirectoryFilter>('all');
  const [recordFilter, setRecordFilter] = useState<AllRecordsFilter>('all');
  const [banner, setBanner] = useState<{ tone: 'info' | 'warning' | 'error' | 'success'; message: string } | null>(null);

  useEffect(() => {
    if (!requestedPeopleFocus) return;
    setSelectedPartyId(null);
    setSection('overview');
  }, [requestedPeopleFocus?.nonce]);

  // Modal states
  const [personModalOpen, setPersonModalOpen] = useState(false);
  const [editingParty, setEditingParty] = useState<Party | null>(null);
  const [addBalanceOpen, setAddBalanceOpen] = useState(false);
  const [addBalanceDefaultPartyId, setAddBalanceDefaultPartyId] = useState<string | undefined>(undefined);
  const [cashSettleTarget, setCashSettleTarget] = useState<Debt | null>(null);
  const [nonCashSettleTarget, setNonCashSettleTarget] = useState<Debt | null>(null);
  const [editDebtTarget, setEditDebtTarget] = useState<Debt | null>(null);

  // Inline assign person state
  const [assigningDebtId, setAssigningDebtId] = useState<string | null>(null);
  const [assignPartyId, setAssignPartyId] = useState('');
  const [newAssignPartyName, setNewAssignPartyName] = useState('');

  // Authoritative domain projection
  const summary = useMemo(
    () =>
      computePeopleBalances({
        parties,
        debts,
        entries,
        postings,
        allocations,
        accounts,
        asOfDateIso: todayIso,
      }),
    [parties, debts, entries, postings, allocations, accounts, todayIso]
  );

  const debtHistoryByDebtId = useMemo(
    () =>
      resolveDebtHistories({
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

  const partyById = useMemo(() => new Map(parties.map((p) => [p.id, p])), [parties]);
  const activeParties = useMemo(() => parties.filter((p) => !p.isArchived), [parties]);

  const activePeopleSummaries = useMemo(
    () => summary.people.filter((p) => !p.party.isArchived),
    [summary.people]
  );
  const archivedPeopleSummaries = useMemo(
    () => summary.people.filter((p) => p.party.isArchived),
    [summary.people]
  );

  // Collect all timeline items across assigned, unassigned, closed, and excluded records
  const allTimelineItems = useMemo(() => {
    const seen = new Map<string, DebtTimelineItem>();
    for (const person of summary.people) {
      for (const item of [
        ...person.activeEtbDebts,
        ...person.settledOrClosedDebts,
        ...person.excludedHistoricalOrNonEtbDebts,
      ]) {
        seen.set(item.debt.id, item);
      }
    }
    for (const item of summary.unassignedReceivables) {
      seen.set(item.debt.id, item);
    }
    for (const item of summary.excludedHistoricalOrNonEtbDebts) {
      seen.set(item.debt.id, item);
    }
    // Include any closed/voided unassigned receivables not in summary.unassignedReceivables (which tracks active)
    const entryById = new Map(entries.map((e) => [e.id, e]));
    for (const d of debts) {
      if (!seen.has(d.id)) {
        const originEntry = entryById.get(d.originEntryId);
        const party = d.partyId ? partyById.get(d.partyId) : undefined;
        seen.set(d.id, {
          debt: d,
          ...(originEntry ? { originEntry } : {}),
          ...(party ? { party } : {}),
          settlements: [],
          isEligibleEtb: true,
          isExcludedHistoricalOrNonEtb: false,
          isOverdue: false,
          activeSettledCents: Math.max(0, d.principalCents - d.outstandingCents),
        });
      }
    }
    return Array.from(seen.values());
  }, [summary, debts, entries, partyById]);

  const allUnassignedItems = useMemo(
    () =>
      allTimelineItems.filter(
        (item) => item.debt.debtType === 'receivable' && !item.debt.partyId?.trim()
      ),
    [allTimelineItems]
  );

  const normalizedQuery = searchQuery.trim().toLowerCase();

  const filterPersonSummary = (list: PersonBalanceSummary[]): PersonBalanceSummary[] => {
    return list.filter((p) => {
      if (personFilter === 'open' && p.grossReceivablesCents === 0 && p.grossPayablesCents === 0) {
        return false;
      }
      if (personFilter === 'owe_me' && p.grossReceivablesCents === 0) return false;
      if (personFilter === 'i_owe' && p.grossPayablesCents === 0) return false;
      if (
        personFilter === 'overdue' &&
        p.overdueReceivableCount === 0 &&
        p.overduePayableCount === 0
      ) {
        return false;
      }
      if (!normalizedQuery) return true;
      const haystack = [
        p.party.name,
        p.party.partyType,
        p.party.phone,
        p.party.notes,
      ]
        .filter(Boolean)
        .join(' ')
        .toLowerCase();
      return haystack.includes(normalizedQuery);
    });
  };

  const filteredActivePeople = useMemo(
    () => filterPersonSummary(activePeopleSummaries),
    [activePeopleSummaries, personFilter, normalizedQuery]
  );

  const filteredArchivedPeople = useMemo(() => {
    if (!normalizedQuery) return archivedPeopleSummaries;
    return archivedPeopleSummaries.filter((p) => {
      const haystack = [p.party.name, p.party.partyType, p.party.phone, p.party.notes]
        .filter(Boolean)
        .join(' ')
        .toLowerCase();
      return haystack.includes(normalizedQuery);
    });
  }, [archivedPeopleSummaries, normalizedQuery]);

  const filteredRecordItems = useMemo(() => {
    return allTimelineItems.filter((item) => {
      const d = item.debt;
      if (recordFilter === 'active' && (d.status !== 'active' || item.isExcludedHistoricalOrNonEtb)) {
        return false;
      }
      if (recordFilter === 'closed' && d.status === 'active') return false;
      if (recordFilter === 'receivables' && d.debtType !== 'receivable') return false;
      if (recordFilter === 'payables' && d.debtType !== 'payable') return false;
      if (recordFilter === 'overdue' && !item.isOverdue) return false;
      if (recordFilter === 'opening' && d.sourceType !== 'opening_balance') return false;
      if (recordFilter === 'sms_split' && d.sourceType !== 'sms_split') return false;

      if (!normalizedQuery) return true;
      const partyName = item.party?.name || (d.debtType === 'receivable' && !d.partyId ? 'Unassigned' : '');
      const haystack = [
        partyName,
        d.description,
        d.notes,
        d.sourceType,
        d.sourceRef,
        item.originEntry?.description,
      ]
        .filter(Boolean)
        .join(' ')
        .toLowerCase();
      return haystack.includes(normalizedQuery);
    });
  }, [allTimelineItems, recordFilter, normalizedQuery]);

  const selectedPersonSummary = useMemo(
    () =>
      selectedPartyId
        ? summary.people.find((p) => p.party.id === selectedPartyId) || null
        : null,
    [selectedPartyId, summary.people]
  );

  const handleConfirmArchivePerson = (person: PersonBalanceSummary) => {
    if (!onArchiveParty) {
      setBanner({ tone: 'warning', message: 'Archiving people is unavailable here.' });
      return;
    }
    if (person.grossReceivablesCents > 0 || person.grossPayablesCents > 0) {
      setBanner({
        tone: 'error',
        message: `${person.party.name} still has active ETB balances. Settle or write off open balances before archiving.`,
      });
      return;
    }
    onRequestConfirm(
      `Archive ${person.party.name}?`,
      'Archived people stay hidden from active lists without deleting any debt or transaction history. You can restore them anytime.',
      'Archive',
      'primary',
      () => {
        const res = onArchiveParty(person.party.id);
        if (!res.ok) {
          setBanner({
            tone: 'error',
            message: res.error || `Could not archive ${person.party.name}.`,
          });
        } else {
          setBanner({
            tone: 'success',
            message: `${person.party.name} moved to Archived People.`,
          });
        }
      }
    );
  };

  const handleUnarchive = (party: Party) => {
    if (!onUnarchiveParty) {
      setBanner({ tone: 'warning', message: 'Restoring archived people is unavailable here.' });
      return;
    }
    const res = onUnarchiveParty(party.id);
    if (!res.ok) {
      setBanner({ tone: 'error', message: res.error || `Could not restore ${party.name}.` });
      return;
    }
    setBanner({ tone: 'success', message: `Restored ${party.name} to active people.` });
  };

  const renderDebtCard = (item: DebtTimelineItem) => {
    const d = item.debt;
    const isUnassigned = d.debtType === 'receivable' && !d.partyId?.trim();
    const partyName = isUnassigned
      ? 'Unassigned'
      : item.party?.name || (d.partyId ? partyById.get(d.partyId)?.name : undefined) || d.partyId || 'Unassigned';
    const originCls = item.currencyClassification;
    const isForeign = originCls?.status === 'excluded_non_etb';
    const debtCurrency =
      originCls?.nativeCurrencyCode ||
      (originCls &&
      originCls.touchedCurrencies.length === 1 &&
      originCls.touchedCurrencies[0] !== 'UNVERIFIED'
        ? originCls.touchedCurrencies[0]
        : d.currencyCode && d.currencyCode !== 'ETB'
          ? d.currencyCode
          : item.isEligibleEtb
            ? 'ETB'
            : '');
    const eligible = item.isEligibleEtb && !item.isExcludedHistoricalOrNonEtb;

    const history: UnifiedDebtHistoryResolution | undefined = debtHistoryByDebtId.get(d.id);
    const resolvedOrigin = history?.origin;
    const resolvedSettlements = history?.settlements ?? [];
    const resolvedWriteOff = history?.writeOff;

    const isAssigning = assigningDebtId === d.id;
    const isHighlighted = Boolean(
      activeFocus &&
        (activeFocus.matchedDebtId
          ? activeFocus.matchedDebtId === d.id
          : activeFocus.matchedPartyId && d.partyId?.trim() === activeFocus.matchedPartyId)
    );

    const settledPct =
      d.principalCents > 0
        ? Math.min(100, Math.round(((d.principalCents - d.outstandingCents) / d.principalCents) * 100))
        : 0;
    const sourceBadge = sourceTypeLabel(d.sourceType);

    return (
      <div
        key={d.id}
        ref={(el) => {
          if (debtRowRefs) debtRowRefs.current[d.id] = el;
        }}
        data-debt-id={d.id}
        data-party-id={d.partyId || undefined}
        data-highlighted={isHighlighted ? 'true' : undefined}
        className={`p-3.5 rounded-[var(--dw-radius-md)] border transition-colors space-y-2.5 text-xs ${
          isHighlighted
            ? 'border-[var(--dw-primary)] bg-[var(--dw-primary-container)]/30 ring-1 ring-[var(--dw-primary)]'
            : 'border-[var(--dw-border)] bg-[var(--dw-card)]'
        }`}
      >
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="space-y-1 min-w-0 flex-1">
            <div className="flex flex-wrap items-center gap-1.5">
              <span className="text-sm font-semibold text-[var(--dw-text-primary)]">
                {partyName} · {d.debtType === 'receivable' ? 'Owes Me' : 'I Owe'}
              </span>
              <DaywellStatusBadge
                tone={d.debtType === 'receivable' ? 'income' : 'expense'}
                showIcon={false}
                label={d.debtType === 'receivable' ? 'Owed to Me' : 'I Owe'}
              />
              {isUnassigned && (
                <DaywellStatusBadge tone="info" showIcon={false} label="To Identify" />
              )}
              {item.isOverdue && (
                <DaywellStatusBadge tone="error" showIcon={false} label="Overdue" />
              )}
              {d.status !== 'active' && (
                <DaywellStatusBadge
                  tone={d.status === 'settled' ? 'success' : d.status === 'voided' ? 'neutral' : 'warning'}
                  showIcon={false}
                  label={d.status === 'written_off' ? 'Written Off' : d.status.charAt(0).toUpperCase() + d.status.slice(1)}
                />
              )}
              {sourceBadge && (
                <DaywellStatusBadge tone="neutral" showIcon={false} label={sourceBadge} />
              )}
              {isForeign && (
                <DaywellStatusBadge
                  tone="warning"
                  showIcon={false}
                  label={`Legacy (${debtCurrency || 'Non-ETB'}) · Read-only`}
                />
              )}
              {!eligible && !isForeign && d.status !== 'voided' && (
                <DaywellStatusBadge tone="warning" showIcon={false} label="Legacy · Read-only" />
              )}
            </div>

            {(d.description || item.originEntry?.description) && (
              <div className="text-[var(--dw-text-secondary)]">
                {d.description || item.originEntry?.description}
                {d.description &&
                item.originEntry?.description &&
                d.description !== item.originEntry.description
                  ? ` · From: ${item.originEntry.description}`
                  : ''}
              </div>
            )}

            {d.notes && (
              <div className="text-[11px] text-[var(--dw-text-muted)]">Note: {d.notes}</div>
            )}

            <div className="flex flex-wrap items-center gap-x-2.5 gap-y-0.5 text-[var(--dw-text-muted)]">
              <span>
                Principal{' '}
                <span className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                  {formatCurrencyCents(d.principalCents, debtCurrency)}
                </span>
              </span>
              <span>·</span>
              <span>
                Outstanding{' '}
                <span className="font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                  {formatCurrencyCents(d.outstandingCents, debtCurrency)}
                </span>
              </span>
              {d.dueDate && (
                <>
                  <span>·</span>
                  <span className={item.isOverdue ? 'text-[var(--dw-error)] font-semibold' : ''}>
                    Due {d.dueDate}
                  </span>
                </>
              )}
            </div>

            {d.principalCents > 0 && d.status === 'active' && d.outstandingCents < d.principalCents && (
              <DaywellProgressBar
                value={settledPct}
                tone={d.debtType === 'receivable' ? 'income' : 'primary'}
                label={`${partyName} repayment progress`}
                className="mt-1"
              />
            )}
          </div>

          <div className="flex flex-wrap items-center gap-1.5 shrink-0">
            {!eligible ? (
              <span className="text-[11px] text-[var(--dw-on-warning-container)] font-medium">
                Read-only
              </span>
            ) : (
              <>
                {isUnassigned && onAssignDebtParty && d.status !== 'voided' && (
                  <DaywellButton
                    label={isAssigning ? 'Close' : 'Assign person'}
                    variant="secondary"
                    size="compact"
                    onClick={() => {
                      if (isAssigning) {
                        setAssigningDebtId(null);
                        setAssignPartyId('');
                        setNewAssignPartyName('');
                      } else {
                        setAssigningDebtId(d.id);
                        setAssignPartyId(activeParties[0]?.id || '');
                        setNewAssignPartyName('');
                      }
                    }}
                  />
                )}
                {d.status === 'active' && (
                  <>
                    <DaywellButton
                      label="Cash Settle"
                      variant="primary"
                      size="compact"
                      onClick={() => setCashSettleTarget(d)}
                    />
                    {onNonCashSettleDebt && (
                      <DaywellButton
                        label="Non-Cash"
                        variant="outlined"
                        size="compact"
                        onClick={() => setNonCashSettleTarget(d)}
                      />
                    )}
                    {onUpdateDebtMetadata && (
                      <DaywellButton
                        label="Edit Info"
                        variant="outlined"
                        size="compact"
                        onClick={() => setEditDebtTarget(d)}
                      />
                    )}
                    <DaywellButton
                      label="Write Off"
                      variant="outlined"
                      size="compact"
                      onClick={() =>
                        onRequestConfirm(
                          'Write Off Debt?',
                          `Write off remaining ${formatBirr(d.outstandingCents)} for ${partyName}? This records a balanced adjustment entry rather than cash movement.`,
                          'Write Off',
                          'danger',
                          () => onWriteOffDebt(d.id, 'Forgiven / written off')
                        )
                      }
                    />
                    <DaywellButton
                      label="Void & Re-issue"
                      variant="outlined"
                      size="compact"
                      leadingIcon={<Ban className="w-3 h-3" />}
                      onClick={() => {
                        const res = onVoidDebtOrigin(d.id);
                        if (!res.ok) {
                          setBanner({ tone: 'error', message: res.error || 'Cannot void debt.' });
                        }
                      }}
                      className="!text-[var(--dw-error)] !border-[var(--dw-error)]/30"
                    />
                  </>
                )}
                {d.status === 'settled' && onUpdateDebtMetadata && (
                  <DaywellButton
                    label="Edit Info"
                    variant="outlined"
                    size="compact"
                    onClick={() => setEditDebtTarget(d)}
                  />
                )}
                {d.status === 'written_off' && d.writeOffEntryId && (
                  <DaywellButton
                    label="Void Write-Off"
                    variant="outlined"
                    size="compact"
                    leadingIcon={<RotateCcw className="w-3 h-3" />}
                    onClick={() => {
                      const res = onVoidDebtWriteOff(d.id);
                      if (res && !res.ok && res.error) {
                        setBanner({ tone: 'error', message: res.error });
                      }
                    }}
                  />
                )}
              </>
            )}
          </div>
        </div>

        {/* Inline Assign Person Picker */}
        {isAssigning && onAssignDebtParty && (
          <div className="p-2.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-surface-muted)] flex flex-wrap items-end gap-2">
            <div className="min-w-[160px] flex-1">
              <label className="block text-[11px] font-medium text-[var(--dw-text-muted)] mb-1">
                Existing person
              </label>
              <select
                value={assignPartyId}
                onChange={(e) => setAssignPartyId(e.target.value)}
                className="w-full min-h-[38px] px-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
              >
                <option value="">— Create new below —</option>
                {activeParties.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.name}
                  </option>
                ))}
              </select>
            </div>
            {onCreateParty && (
              <div className="min-w-[160px] flex-1">
                <label className="block text-[11px] font-medium text-[var(--dw-text-muted)] mb-1">
                  Or new person name
                </label>
                <input
                  type="text"
                  value={newAssignPartyName}
                  onChange={(e) => setNewAssignPartyName(e.target.value)}
                  placeholder="e.g. Abebe"
                  className="w-full min-h-[38px] px-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
                />
              </div>
            )}
            <DaywellButton
              label="Save person"
              variant="primary"
              size="compact"
              onClick={() => {
                let targetPartyId = assignPartyId;
                if (!targetPartyId && newAssignPartyName.trim() && onCreateParty) {
                  const created = onCreateParty(newAssignPartyName.trim());
                  targetPartyId = created.id;
                }
                if (!targetPartyId) {
                  setBanner({
                    tone: 'warning',
                    message: 'Select an existing person or enter a new name.',
                  });
                  return;
                }
                const res = onAssignDebtParty(d.id, targetPartyId);
                if (!res.ok) {
                  setBanner({
                    tone: 'error',
                    message: res.error || 'Could not assign person.',
                  });
                  return;
                }
                setAssigningDebtId(null);
                setAssignPartyId('');
                setNewAssignPartyName('');
              }}
            />
          </div>
        )}

        {/* Linked Unified Transaction History */}
        <div data-debt-history={d.id} className="pt-1 space-y-1.5">
          {resolvedOrigin?.available && resolvedOrigin.resolvedEntryId && resolvedOrigin.vm ? (() => {
            const originVm = resolvedOrigin.vm;
            const originPortion =
              originVm.isManualSplit &&
              resolvedOrigin.splitPortionIndex !== undefined
                ? originVm.splitGroup?.portions.find(
                    (p) =>
                      p.available &&
                      p.portionIndex === resolvedOrigin.splitPortionIndex
                  )
                : undefined;
            const targetPortionIndex = originVm.isManualSplit
              ? (originPortion?.portionIndex ?? resolvedOrigin.splitPortionIndex)
              : undefined;
            const originTitle = originPortion ? originPortion.title : originVm.title;
            const originAmountCents = originPortion
              ? originPortion.principalCents
              : originVm.amountCents;
            const originSubtitle = [
              originPortion
                ? `Split ${originPortion.portionIndex + 1}/${originVm.splitGroup?.portions.length ?? 1}`
                : undefined,
              originPortion ? originPortion.typeLabel : originVm.typeLabel,
              originVm.occurrenceDate,
              resolvedOrigin.isVoided
                ? 'Voided'
                : resolvedOrigin.wasCorrected
                  ? 'Edited'
                  : undefined,
            ]
              .filter(Boolean)
              .join(' · ');

            return (
              <button
                type="button"
                data-inspect-kind="origin"
                data-entry-id={resolvedOrigin.resolvedEntryId}
                data-portion-index={
                  targetPortionIndex !== undefined ? targetPortionIndex : undefined
                }
                onClick={() =>
                  onInspectEntry(resolvedOrigin.resolvedEntryId!, targetPortionIndex)
                }
                aria-label={`Inspect Original transaction for ${partyName}: ${originTitle}`}
                className="min-h-[44px] w-full text-left px-2.5 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] hover:bg-[var(--dw-surface-muted)] flex items-center justify-between gap-2 cursor-pointer transition-colors"
              >
                <div className="min-w-0">
                  <div className="text-[11px] font-semibold text-[var(--dw-text-primary)] truncate">
                    Original transaction · {originTitle}
                  </div>
                  <div className="text-[11px] text-[var(--dw-text-muted)] truncate">
                    {originSubtitle}
                  </div>
                </div>
                <div className="flex items-center gap-1 shrink-0 font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                  <span>
                    {formatCurrencyCents(
                      originAmountCents,
                      originVm.currencyCode || debtCurrency
                    )}
                  </span>
                  <ChevronRight className="w-3.5 h-3.5 text-[var(--dw-text-muted)]" />
                </div>
              </button>
            );
          })() : (
            <div data-unavailable-kind="origin" className="text-[11px] text-[var(--dw-text-muted)]">
              {resolvedOrigin?.originalEntryId
                ? 'Original transaction: Linked ledger entry unavailable'
                : 'Original transaction: Debt-only historical record'}
            </div>
          )}

          {resolvedSettlements.length > 0 && (
            <div className="pl-2.5 border-l border-[var(--dw-border)] space-y-1">
              {resolvedSettlements.map((sRes, sIdx) => {
                const sLabel = sRes.isNonCash ? 'Settlement (Non-Cash)' : 'Repayment';
                const sAmount = formatCurrencyCents(
                  sRes.allocatedCents ?? sRes.vm?.amountCents ?? 0,
                  sRes.vm?.currencyCode || debtCurrency
                );
                const sDate = sRes.vm?.occurrenceDate || sRes.settlementDate || '';
                if (sRes.available && sRes.resolvedEntryId && sRes.vm) {
                  return (
                    <div
                      key={sRes.allocationId || `${d.id}-s-${sIdx}`}
                      className="flex items-center gap-1.5"
                    >
                      <button
                        type="button"
                        data-inspect-kind={sRes.kind}
                        data-entry-id={sRes.resolvedEntryId}
                        onClick={() => onInspectEntry(sRes.resolvedEntryId!)}
                        aria-label={`Inspect ${sLabel} on ${sDate} for ${sAmount}`}
                        className="min-h-[44px] flex-1 min-w-0 text-left px-2.5 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] hover:bg-[var(--dw-surface-muted)] flex items-center justify-between gap-2 cursor-pointer transition-colors"
                      >
                        <div className="min-w-0">
                          <div className="text-[11px] font-semibold text-[var(--dw-text-primary)] truncate">
                            {sLabel} · {sDate}
                          </div>
                          <div className="text-[11px] text-[var(--dw-text-muted)] truncate">
                            {sRes.vm.title}
                            {sRes.isVoided
                              ? ' · Voided'
                              : sRes.wasCorrected
                                ? ' · Edited'
                                : ''}
                          </div>
                        </div>
                        <div className="flex items-center gap-1 shrink-0 font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                          <span className={sRes.isVoided ? 'line-through text-[var(--dw-text-muted)]' : ''}>
                            {sAmount}
                          </span>
                          <ChevronRight className="w-3.5 h-3.5 text-[var(--dw-text-muted)]" />
                        </div>
                      </button>
                      {eligible && !sRes.isVoided && onVoidEntry && (
                        <DaywellButton
                          label="Void"
                          variant="text"
                          size="compact"
                          onClick={() =>
                            onRequestConfirm(
                              'Void Settlement?',
                              `Void ${sLabel.toLowerCase()} of ${sAmount} on ${sDate}? The outstanding debt balance will be restored.`,
                              'Void Settlement',
                              'danger',
                              () => {
                                const res = onVoidEntry(
                                  sRes.resolvedEntryId!,
                                  'Settlement voided from People & Balances'
                                );
                                if (res && !res.ok && res.error) {
                                  setBanner({ tone: 'error', message: res.error });
                                }
                              }
                            )
                          }
                          className="!text-[var(--dw-error)] shrink-0"
                        />
                      )}
                    </div>
                  );
                }
                return (
                  <div
                    key={sRes.allocationId || `${d.id}-s-unavail-${sIdx}`}
                    data-unavailable-kind={sRes.kind}
                    className="py-1 text-[11px] text-[var(--dw-text-muted)]"
                  >
                    {sLabel} · {sDate} ·{' '}
                    <span className="font-mono tabular-nums">{sAmount}</span> · Linked transaction unavailable
                  </div>
                );
              })}
            </div>
          )}

          {resolvedWriteOff &&
            (resolvedWriteOff.available && resolvedWriteOff.resolvedEntryId && resolvedWriteOff.vm ? (
              <button
                type="button"
                data-inspect-kind="write_off"
                data-entry-id={resolvedWriteOff.resolvedEntryId}
                onClick={() => onInspectEntry(resolvedWriteOff.resolvedEntryId!)}
                aria-label={`Inspect Write-off for ${partyName}: ${resolvedWriteOff.vm.title}`}
                className="min-h-[44px] w-full text-left px-2.5 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] hover:bg-[var(--dw-surface-muted)] flex items-center justify-between gap-2 cursor-pointer transition-colors"
              >
                <div className="min-w-0">
                  <div className="text-[11px] font-semibold text-[var(--dw-text-primary)] truncate">
                    Write-off · {resolvedWriteOff.vm.title}
                  </div>
                  <div className="text-[11px] text-[var(--dw-text-muted)] truncate">
                    {resolvedWriteOff.vm.occurrenceDate}
                    {resolvedWriteOff.isVoided
                      ? ' · Voided'
                      : resolvedWriteOff.wasCorrected
                        ? ' · Edited'
                        : ''}
                  </div>
                </div>
                <div className="flex items-center gap-1 shrink-0 font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                  <span>
                    {formatCurrencyCents(
                      resolvedWriteOff.vm.amountCents,
                      resolvedWriteOff.vm.currencyCode || debtCurrency
                    )}
                  </span>
                  <ChevronRight className="w-3.5 h-3.5 text-[var(--dw-text-muted)]" />
                </div>
              </button>
            ) : (
              <div data-unavailable-kind="write_off" className="text-[11px] text-[var(--dw-text-muted)]">
                {resolvedWriteOff.originalEntryId
                  ? 'Write-off: Linked ledger entry unavailable'
                  : 'Write-off recorded without a linked ledger entry'}
              </div>
            ))}
        </div>
      </div>
    );
  };

  const renderPersonSummaryCard = (p: PersonBalanceSummary) => {
    const isSelected = selectedPartyId === p.party.id;
    const isHighlighted = Boolean(
      activeFocus && activeFocus.matchedPartyId === p.party.id
    );
    const hasOverdue = p.overdueReceivableCount > 0 || p.overduePayableCount > 0;
    const activeCount = p.activeReceivableCount + p.activePayableCount;

    return (
      <div
        key={p.party.id}
        data-person-id={p.party.id}
        data-highlighted={isHighlighted ? 'true' : undefined}
        className={`p-3 rounded-[var(--dw-radius-md)] border transition-colors space-y-2 ${
          isSelected || isHighlighted
            ? 'border-[var(--dw-primary)] bg-[var(--dw-primary-container)]/25 ring-1 ring-[var(--dw-primary)]'
            : 'border-[var(--dw-border)] bg-[var(--dw-card)] hover:bg-[var(--dw-surface-subtle)]/70'
        }`}
      >
        <div className="flex items-start justify-between gap-2">
          <button
            type="button"
            onClick={() => setSelectedPartyId(p.party.id)}
            className="text-left min-w-0 flex-1 cursor-pointer space-y-0.5"
          >
            <div className="flex flex-wrap items-center gap-1.5">
              <span className="text-sm font-semibold text-[var(--dw-text-primary)] truncate">
                {p.party.name}
              </span>
              <DaywellStatusBadge
                tone="neutral"
                showIcon={false}
                label={partyTypeLabel(p.party.partyType)}
              />
              {p.party.isArchived && (
                <DaywellStatusBadge tone="warning" showIcon={false} label="Archived" />
              )}
              {hasOverdue && (
                <DaywellStatusBadge tone="error" showIcon={false} label="Overdue" />
              )}
            </div>
            <div className="text-[11px] text-[var(--dw-text-muted)] truncate">
              {activeCount > 0
                ? `${activeCount} open balance(s)`
                : `${p.settledOrClosedCount} closed record(s)`}
              {p.party.phone ? ` · ${p.party.phone}` : ''}
              {p.excludedHistoricalOrNonEtbCount > 0
                ? ` · ${p.excludedHistoricalOrNonEtbCount} legacy`
                : ''}
            </div>
          </button>

          <div className="flex items-center gap-1 shrink-0">
            <DaywellButton
              label="Details"
              variant="text"
              size="compact"
              trailingIcon={<ChevronRight className="w-3.5 h-3.5" />}
              onClick={() => setSelectedPartyId(p.party.id)}
            />
          </div>
        </div>

        <div className="grid grid-cols-3 gap-2 pt-1.5 border-t border-[var(--dw-divider)] text-[11px]">
          <div>
            <span className="text-[var(--dw-text-muted)] block">Owed to Me</span>
            <span className="font-mono font-semibold tabular-nums text-[var(--dw-on-income-container)]">
              {formatBirr(p.grossReceivablesCents)}
            </span>
          </div>
          <div>
            <span className="text-[var(--dw-text-muted)] block">I Owe</span>
            <span className="font-mono font-semibold tabular-nums text-[var(--dw-on-expense-container)]">
              {formatBirr(p.grossPayablesCents)}
            </span>
          </div>
          <div>
            <span className="text-[var(--dw-text-muted)] block">Net (Display)</span>
            <span className="font-mono font-semibold tabular-nums text-[var(--dw-text-primary)]">
              {formatSignedNetEtb(p.netPositionCents)}
            </span>
          </div>
        </div>
      </div>
    );
  };

  const renderPersonDetail = (person: PersonBalanceSummary, showBackButton: boolean) => {
    const activeReceivables = person.activeEtbDebts.filter(
      (i) => i.debt.debtType === 'receivable'
    );
    const activePayables = person.activeEtbDebts.filter(
      (i) => i.debt.debtType === 'payable'
    );
    const hasOpenEtb = person.grossReceivablesCents > 0 || person.grossPayablesCents > 0;

    return (
      <div className="space-y-4" data-person-detail={person.party.id}>
        <DaywellCard padding="md" radius="lg" className="space-y-3">
          <div className="flex flex-wrap items-start justify-between gap-3">
            <div className="space-y-1 min-w-0 flex-1">
              {showBackButton && (
                <button
                  type="button"
                  onClick={() => setSelectedPartyId(null)}
                  className="inline-flex items-center gap-1 text-xs font-semibold text-[var(--dw-primary)] hover:underline cursor-pointer mb-1"
                >
                  <ArrowLeft className="w-3.5 h-3.5" />
                  <span>Back to People &amp; Balances</span>
                </button>
              )}
              <div className="flex flex-wrap items-center gap-2">
                <h4 className="text-base font-bold text-[var(--dw-text-primary)]">
                  {person.party.name}
                </h4>
                <DaywellStatusBadge
                  tone="neutral"
                  showIcon={false}
                  label={partyTypeLabel(person.party.partyType)}
                />
                {person.party.isArchived && (
                  <DaywellStatusBadge tone="warning" showIcon={false} label="Archived" />
                )}
              </div>
              {(person.party.phone || person.party.notes) && (
                <p className="text-xs text-[var(--dw-text-muted)]">
                  {[person.party.phone, person.party.notes].filter(Boolean).join(' · ')}
                </p>
              )}
            </div>

            <div className="flex flex-wrap items-center gap-1.5 shrink-0">
              {!person.party.isArchived && (
                <DaywellButton
                  label="Add Balance"
                  variant="primary"
                  size="compact"
                  leadingIcon={<Plus className="w-3.5 h-3.5" />}
                  onClick={() => {
                    setAddBalanceDefaultPartyId(person.party.id);
                    setAddBalanceOpen(true);
                  }}
                />
              )}
              {onUpdateParty && (
                <DaywellButton
                  label="Edit Person"
                  variant="outlined"
                  size="compact"
                  leadingIcon={<Edit3 className="w-3.5 h-3.5" />}
                  onClick={() => {
                    setEditingParty(person.party);
                    setPersonModalOpen(true);
                  }}
                />
              )}
              {person.party.isArchived ? (
                <DaywellButton
                  label="Unarchive"
                  variant="secondary"
                  size="compact"
                  leadingIcon={<RotateCcw className="w-3.5 h-3.5" />}
                  onClick={() => handleUnarchive(person.party)}
                />
              ) : (
                <DaywellButton
                  label="Archive"
                  variant="outlined"
                  size="compact"
                  leadingIcon={<Archive className="w-3.5 h-3.5" />}
                  onClick={() => handleConfirmArchivePerson(person)}
                />
              )}
            </div>
          </div>

          {person.party.isArchived && (
            <DaywellStatusBanner
              tone="info"
              message="This person is archived. Records remain preserved and read-only for new entries until you unarchive them. People are never permanently deleted."
            />
          )}

          {hasOpenEtb && !person.party.isArchived && (
            <p className="text-[11px] text-[var(--dw-text-muted)]">
              Archiving is blocked while active ETB balances remain open.
            </p>
          )}

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5 pt-2 border-t border-[var(--dw-divider)]">
            <div className="p-2.5 rounded-[var(--dw-radius-sm)] bg-[var(--dw-income-container)]/50 border border-[var(--dw-income)]/20">
              <span className="text-[11px] text-[var(--dw-on-income-container)] block">
                Owed to Me
              </span>
              <span className="font-mono text-sm font-bold tabular-nums text-[var(--dw-on-income-container)]">
                {formatBirr(person.grossReceivablesCents)}
              </span>
              <span className="text-[11px] text-[var(--dw-text-muted)] block">
                {person.activeReceivableCount} open
              </span>
            </div>
            <div className="p-2.5 rounded-[var(--dw-radius-sm)] bg-[var(--dw-expense-container)]/50 border border-[var(--dw-expense)]/20">
              <span className="text-[11px] text-[var(--dw-on-expense-container)] block">
                I Owe
              </span>
              <span className="font-mono text-sm font-bold tabular-nums text-[var(--dw-on-expense-container)]">
                {formatBirr(person.grossPayablesCents)}
              </span>
              <span className="text-[11px] text-[var(--dw-text-muted)] block">
                {person.activePayableCount} open
              </span>
            </div>
            <div className="p-2.5 rounded-[var(--dw-radius-sm)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)]">
              <span className="text-[11px] text-[var(--dw-text-muted)] block">
                Net Position (Display only)
              </span>
              <span className="font-mono text-sm font-bold tabular-nums text-[var(--dw-text-primary)]">
                {formatSignedNetEtb(person.netPositionCents)}
              </span>
              <span className="text-[11px] text-[var(--dw-text-muted)] block">
                Never auto-offset
              </span>
            </div>
          </div>
        </DaywellCard>

        {person.activeEtbDebts.length === 0 &&
        person.settledOrClosedDebts.length === 0 &&
        person.excludedHistoricalOrNonEtbDebts.length === 0 ? (
          <DaywellEmptyState
            icon={<Users className="w-7 h-7" />}
            message={`No debt records for ${person.party.name} yet`}
            subtitle="Record lending, borrowing, or a prior opening balance whenever needed."
            actionLabel={person.party.isArchived ? undefined : 'Add Balance'}
            onActionPressed={
              person.party.isArchived
                ? undefined
                : () => {
                    setAddBalanceDefaultPartyId(person.party.id);
                    setAddBalanceOpen(true);
                  }
            }
          />
        ) : (
          <div className="space-y-4">
            <div className="space-y-2">
              <h5 className="text-xs font-bold uppercase tracking-wider text-[var(--dw-on-income-container)]">
                They owe me ({activeReceivables.length})
              </h5>
              {activeReceivables.length === 0 ? (
                <p className="text-xs text-[var(--dw-text-muted)]">
                  No open receivables for {person.party.name}.
                </p>
              ) : (
                <div className="space-y-2.5">{activeReceivables.map(renderDebtCard)}</div>
              )}
            </div>

            <div className="space-y-2">
              <h5 className="text-xs font-bold uppercase tracking-wider text-[var(--dw-on-expense-container)]">
                I owe them ({activePayables.length})
              </h5>
              {activePayables.length === 0 ? (
                <p className="text-xs text-[var(--dw-text-muted)]">
                  No open payables to {person.party.name}.
                </p>
              ) : (
                <div className="space-y-2.5">{activePayables.map(renderDebtCard)}</div>
              )}
            </div>

            {person.settledOrClosedDebts.length > 0 && (
              <div className="space-y-2">
                <h5 className="text-xs font-bold uppercase tracking-wider text-[var(--dw-text-muted)]">
                  Closed records ({person.settledOrClosedDebts.length})
                </h5>
                <div className="space-y-2.5">
                  {person.settledOrClosedDebts.map(renderDebtCard)}
                </div>
              </div>
            )}

            {person.excludedHistoricalOrNonEtbDebts.length > 0 && (
              <div className="space-y-2">
                <h5 className="text-xs font-bold uppercase tracking-wider text-[var(--dw-on-warning-container)]">
                  Historical &amp; Non-ETB (Read-only) ({person.excludedHistoricalOrNonEtbDebts.length})
                </h5>
                <div className="space-y-2.5">
                  {person.excludedHistoricalOrNonEtbDebts.map(renderDebtCard)}
                </div>
              </div>
            )}
          </div>
        )}
      </div>
    );
  };

  const renderPersonFilters = () => (
    <div className="flex flex-wrap items-center gap-1.5">
      {(
        [
          ['all', 'All'],
          ['open', 'Open'],
          ['owe_me', 'Owed to Me'],
          ['i_owe', 'I Owe'],
          ['overdue', 'Overdue'],
        ] as Array<[PersonDirectoryFilter, string]>
      ).map(([id, label]) => (
        <button
          key={id}
          type="button"
          onClick={() => setPersonFilter(id)}
          className={`min-h-[34px] px-2.5 py-1 rounded-[var(--dw-radius-sm)] text-xs font-medium border cursor-pointer ${
            personFilter === id
              ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] border-[var(--dw-primary)]'
              : 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] border-[var(--dw-border)]'
          }`}
        >
          {label}
        </button>
      ))}
    </div>
  );

  const renderRecordFilters = () => (
    <div className="flex flex-wrap items-center gap-1.5">
      {(
        [
          ['all', 'All'],
          ['active', 'Active'],
          ['closed', 'Closed'],
          ['receivables', 'Owed to Me'],
          ['payables', 'I Owe'],
          ['overdue', 'Overdue'],
          ['opening', 'Opening'],
          ['sms_split', 'SMS Split'],
        ] as Array<[AllRecordsFilter, string]>
      ).map(([id, label]) => (
        <button
          key={id}
          type="button"
          onClick={() => setRecordFilter(id)}
          className={`min-h-[34px] px-2.5 py-1 rounded-[var(--dw-radius-sm)] text-xs font-medium border cursor-pointer ${
            recordFilter === id
              ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] border-[var(--dw-primary)]'
              : 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] border-[var(--dw-border)]'
          }`}
        >
          {label}
        </button>
      ))}
    </div>
  );

  const overviewReceivableItems = useMemo(
    () =>
      filteredRecordItems.filter(
        (item) =>
          item.debt.status === 'active' &&
          !item.isExcludedHistoricalOrNonEtb &&
          item.debt.debtType === 'receivable' &&
          Boolean(item.debt.partyId?.trim())
      ),
    [filteredRecordItems]
  );

  const overviewPayableItems = useMemo(
    () =>
      filteredRecordItems.filter(
        (item) =>
          item.debt.status === 'active' &&
          !item.isExcludedHistoricalOrNonEtb &&
          item.debt.debtType === 'payable'
      ),
    [filteredRecordItems]
  );

  const overviewClosedItems = useMemo(
    () =>
      filteredRecordItems.filter(
        (item) =>
          item.debt.status !== 'active' &&
          !item.isExcludedHistoricalOrNonEtb &&
          !(item.debt.debtType === 'receivable' && !item.debt.partyId?.trim())
      ),
    [filteredRecordItems]
  );

  const overviewHistoricalItems = useMemo(
    () => filteredRecordItems.filter((item) => item.isExcludedHistoricalOrNonEtb),
    [filteredRecordItems]
  );

  const sectionTabs: Array<{ id: PeopleBalancesSection; label: string; count?: number }> = [
    { id: 'overview', label: 'Overview' },
    { id: 'people', label: 'People', count: activePeopleSummaries.length },
    { id: 'all_records', label: 'All Records', count: allTimelineItems.length },
    { id: 'unassigned', label: 'Unassigned', count: summary.unassignedReceivableCount },
    { id: 'archived_people', label: 'Archived People', count: archivedPeopleSummaries.length },
    ...(summary.excludedHistoricalOrNonEtbCount > 0
      ? [
          {
            id: 'historical' as const,
            label: 'Historical & Non-ETB',
            count: summary.excludedHistoricalOrNonEtbCount,
          },
        ]
      : []),
  ];

  return (
    <div ref={debtsSectionRef}>
      <DaywellCard padding="lg" radius="lg" className="space-y-4">
        {/* Header & Primary Actions */}
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h3 className="text-base font-bold text-[var(--dw-text-primary)]">
              People &amp; Balances
            </h3>
            <p className="text-xs text-[var(--dw-text-muted)]">
              Debts (Receivables &amp; Payables) · Principal stays immutable (use Void &amp; Re-issue to adjust) · Interest &amp; fees separated on settlement
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <DaywellButton
              label="Add Balance"
              variant="primary"
              size="compact"
              leadingIcon={<Plus className="w-3.5 h-3.5" />}
              onClick={() => {
                setAddBalanceDefaultPartyId(selectedPartyId || undefined);
                setAddBalanceOpen(true);
              }}
            />
            {onCreateParty && (
              <DaywellButton
                label="New Person"
                variant="secondary"
                size="compact"
                leadingIcon={<UserPlus className="w-3.5 h-3.5" />}
                onClick={() => {
                  setEditingParty(null);
                  setPersonModalOpen(true);
                }}
              />
            )}
          </div>
        </div>

        {/* Workspace Banner Feedback */}
        {banner && (
          <DaywellStatusBanner
            tone={banner.tone}
            message={banner.message}
            onDismiss={() => setBanner(null)}
          />
        )}

        {/* Focus Navigation Banner */}
        {activeFocus &&
          (activeFocus.noticeMessage ||
            activeFocus.matchedDebtId ||
            activeFocus.matchedPartyId) && (
            <DaywellStatusBanner
              tone={activeFocus.isMissingRecord ? 'warning' : 'info'}
              message={
                activeFocus.noticeMessage ||
                (activeFocus.matchedPartyId
                  ? `Focused from transaction detail: ${
                      partyById.get(activeFocus.matchedPartyId)?.name || 'Selected person'
                    }`
                  : 'Focused on unassigned receivable from transaction detail')
              }
              actionLabel={
                activeFocus.matchedPartyId
                  ? `Open ${partyById.get(activeFocus.matchedPartyId)?.name || 'Person'}'s Detail`
                  : activeFocus.isUnassignedSection
                    ? 'Review Unassigned'
                    : undefined
              }
              onActionPressed={
                activeFocus.matchedPartyId
                  ? () => setSelectedPartyId(activeFocus.matchedPartyId!)
                  : activeFocus.isUnassignedSection
                    ? () => {
                        setSelectedPartyId(null);
                        setSection('unassigned');
                      }
                    : undefined
              }
              onDismiss={() => {
                if (requestedPeopleFocus && onDismissFocus) onDismissFocus();
              }}
            />
          )}

        {/* Unassigned Receivables Alert Strip */}
        {summary.unassignedReceivableCount > 0 && section !== 'unassigned' && !selectedPartyId && (
          <DaywellStatusBanner
            tone="info"
            title={`${summary.unassignedReceivableCount} unassigned receivable(s) (${formatBirr(
              summary.unassignedReceivableCents
            )})`}
            message="Shared or split receivables without a person yet stay visible here until you assign them."
            actionLabel="Review Unassigned"
            onActionPressed={() => {
              setSelectedPartyId(null);
              setSection('unassigned');
            }}
          />
        )}

        <DaywellContentState isLoading={isLoading} error={errorMessage}>
          {/* 3-Card Summary Row */}
          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div className="p-3.5 rounded-[var(--dw-radius-md)] border border-[var(--dw-income)]/25 bg-[var(--dw-income-container)]/40 space-y-1">
              <span className="text-[11px] font-semibold uppercase tracking-wider text-[var(--dw-on-income-container)] block">
                Total Owed to Me
              </span>
              <span className="text-lg font-bold font-mono tabular-nums text-[var(--dw-on-income-container)] block">
                {formatBirr(summary.grossReceivablesCents)}
              </span>
              <div className="flex flex-wrap items-center gap-1.5 text-[11px] text-[var(--dw-text-secondary)]">
                <span>{summary.activeReceivableCount} active receivable(s)</span>
                {summary.overdueReceivableCount > 0 && (
                  <DaywellStatusBadge
                    tone="error"
                    showIcon={false}
                    label={`${summary.overdueReceivableCount} overdue (${formatBirr(
                      summary.overdueReceivableCents
                    )})`}
                  />
                )}
              </div>
            </div>

            <div className="p-3.5 rounded-[var(--dw-radius-md)] border border-[var(--dw-expense)]/25 bg-[var(--dw-expense-container)]/40 space-y-1">
              <span className="text-[11px] font-semibold uppercase tracking-wider text-[var(--dw-on-expense-container)] block">
                Total I Owe
              </span>
              <span className="text-lg font-bold font-mono tabular-nums text-[var(--dw-on-expense-container)] block">
                {formatBirr(summary.grossPayablesCents)}
              </span>
              <div className="flex flex-wrap items-center gap-1.5 text-[11px] text-[var(--dw-text-secondary)]">
                <span>{summary.activePayableCount} active payable(s)</span>
                {summary.overduePayableCount > 0 && (
                  <DaywellStatusBadge
                    tone="error"
                    showIcon={false}
                    label={`${summary.overduePayableCount} overdue (${formatBirr(
                      summary.overduePayableCents
                    )})`}
                  />
                )}
              </div>
            </div>

            <div className="p-3.5 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] space-y-1">
              <div className="flex items-center justify-between gap-2">
                <span className="text-[11px] font-semibold uppercase tracking-wider text-[var(--dw-text-muted)]">
                  Net Position
                </span>
                <DaywellStatusBadge tone="neutral" showIcon={false} label="Display only" />
              </div>
              <span className="text-lg font-bold font-mono tabular-nums text-[var(--dw-text-primary)] block">
                {formatSignedNetEtb(summary.netPositionCents)}
              </span>
              <p className="text-[11px] text-[var(--dw-text-muted)]">
                Receivables minus payables for reference only. Separate debts are never auto-offset.
              </p>
            </div>
          </div>

          {/* Section Switcher */}
          <div className="flex flex-wrap items-center gap-1.5 pt-1">
            {sectionTabs.map((tab) => {
              const active = section === tab.id && (!selectedPartyId || tab.id === 'people');
              return (
                <button
                  key={tab.id}
                  type="button"
                  onClick={() => {
                    setSection(tab.id);
                    if (tab.id !== 'people') setSelectedPartyId(null);
                  }}
                  className={`min-h-[38px] px-3 py-1.5 rounded-[var(--dw-radius-md)] text-xs font-semibold border flex items-center gap-1.5 cursor-pointer transition-colors ${
                    active
                      ? 'bg-[var(--dw-primary-brand)] text-white border-[var(--dw-primary-brand)]'
                      : 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] border-[var(--dw-border)] hover:bg-[var(--dw-surface-muted)]'
                  }`}
                >
                  <span>{tab.label}</span>
                  {typeof tab.count === 'number' && (
                    <span
                      className={`px-1.5 py-0.2 rounded-[var(--dw-radius-sm)] text-[10px] font-bold tabular-nums ${
                        active
                          ? 'bg-white/20 text-white'
                          : 'bg-[var(--dw-card)] text-[var(--dw-text-muted)]'
                      }`}
                    >
                      {tab.count}
                    </span>
                  )}
                </button>
              );
            })}
          </div>

          {/* Dedicated Person Detail Drill-In (when opened from Overview / Unassigned / Archived) */}
          {selectedPartyId && selectedPersonSummary && section !== 'people' ? (
            renderPersonDetail(selectedPersonSummary, true)
          ) : section === 'people' ? (
            <div className="space-y-3">
              <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2.5">
                <DaywellSearchField
                  value={searchQuery}
                  onChange={setSearchQuery}
                  placeholder="Search people by name, type, phone, or notes..."
                  ariaLabel="Search people"
                  className="sm:max-w-xs w-full"
                />
                {renderPersonFilters()}
              </div>

              <div className="grid grid-cols-1 lg:grid-cols-12 gap-4 items-start">
                <div className={`space-y-2.5 ${selectedPersonSummary ? 'lg:col-span-5' : 'lg:col-span-12'}`}>
                  {filteredActivePeople.length === 0 ? (
                    <DaywellEmptyState
                      icon={<Users className="w-7 h-7" />}
                      message={
                        activePeopleSummaries.length === 0
                          ? 'No people added yet'
                          : 'No people match your search or filter'
                      }
                      subtitle={
                        activePeopleSummaries.length === 0
                          ? 'Add a person or record lending/borrowing to track balances.'
                          : 'Try clearing search text or switching filters.'
                      }
                      actionLabel={
                        activePeopleSummaries.length === 0 && onCreateParty
                          ? 'New Person'
                          : normalizedQuery || personFilter !== 'all'
                            ? 'Clear Filters'
                            : undefined
                      }
                      onActionPressed={
                        activePeopleSummaries.length === 0 && onCreateParty
                          ? () => {
                              setEditingParty(null);
                              setPersonModalOpen(true);
                            }
                          : () => {
                              setSearchQuery('');
                              setPersonFilter('all');
                            }
                      }
                    />
                  ) : (
                    filteredActivePeople.map(renderPersonSummaryCard)
                  )}
                </div>

                {selectedPersonSummary && (
                  <div className="lg:col-span-7">
                    {renderPersonDetail(selectedPersonSummary, true)}
                  </div>
                )}
              </div>
            </div>
          ) : section === 'all_records' ? (
            <div className="space-y-3">
              <div className="flex flex-col gap-2.5">
                <DaywellSearchField
                  value={searchQuery}
                  onChange={setSearchQuery}
                  placeholder="Search records by person, description, or source..."
                  ariaLabel="Search debt records"
                  className="sm:max-w-sm w-full"
                />
                {renderRecordFilters()}
              </div>

              {filteredRecordItems.length === 0 ? (
                <DaywellEmptyState
                  icon={<Users className="w-7 h-7" />}
                  message={
                    allTimelineItems.length === 0
                      ? 'No receivables or payables recorded yet'
                      : 'No debt records match your search or filter'
                  }
                  subtitle={
                    allTimelineItems.length === 0
                      ? 'Add a balance when lending, borrowing, splitting an expense, or entering a prior balance.'
                      : 'Try adjusting your filter or search terms.'
                  }
                  actionLabel={
                    allTimelineItems.length === 0
                      ? 'Add Balance'
                      : 'Clear Filters'
                  }
                  onActionPressed={
                    allTimelineItems.length === 0
                      ? () => {
                          setAddBalanceDefaultPartyId(undefined);
                          setAddBalanceOpen(true);
                        }
                      : () => {
                          setSearchQuery('');
                          setRecordFilter('all');
                        }
                  }
                />
              ) : (
                <div className="space-y-2.5">{filteredRecordItems.map(renderDebtCard)}</div>
              )}
            </div>
          ) : section === 'unassigned' ? (
            <div ref={unassignedSectionRef} className="space-y-3">
              <DaywellStatusBanner
                tone="info"
                message="Unassigned receivables come from splits or balances where a person hasn't been chosen yet. Assigning a person preserves the original transaction and balance amounts."
              />
              {allUnassignedItems.length === 0 ? (
                <DaywellEmptyState
                  icon={<UserCheck className="w-7 h-7" />}
                  message="All receivables are assigned"
                  subtitle="Any future unassigned split or receivable will show up here for identification."
                />
              ) : (
                <div className="space-y-2.5">{allUnassignedItems.map(renderDebtCard)}</div>
              )}
            </div>
          ) : section === 'archived_people' ? (
            <div className="space-y-3">
              <DaywellStatusBanner
                tone="info"
                message="People are never permanently deleted. Unarchiving restores them to active selection while keeping all historical balances and ledger history intact."
              />
              <DaywellSearchField
                value={searchQuery}
                onChange={setSearchQuery}
                placeholder="Search archived people..."
                ariaLabel="Search archived people"
                className="sm:max-w-xs w-full"
              />
              {filteredArchivedPeople.length === 0 ? (
                <DaywellEmptyState
                  icon={<Archive className="w-7 h-7" />}
                  message={
                    archivedPeopleSummaries.length === 0
                      ? 'No archived people'
                      : 'No archived people match your search'
                  }
                  subtitle="People with zero open ETB balances can be archived from their detail view."
                />
              ) : (
                <div className="space-y-2.5">
                  {filteredArchivedPeople.map((p) => (
                    <div
                      key={p.party.id}
                      className="p-3 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] flex flex-wrap items-center justify-between gap-3"
                    >
                      <button
                        type="button"
                        onClick={() => setSelectedPartyId(p.party.id)}
                        className="text-left min-w-0 flex-1 cursor-pointer space-y-0.5"
                      >
                        <div className="flex flex-wrap items-center gap-1.5">
                          <span className="text-sm font-semibold text-[var(--dw-text-primary)]">
                            {p.party.name}
                          </span>
                          <DaywellStatusBadge tone="warning" showIcon={false} label="Archived" />
                        </div>
                        <p className="text-[11px] text-[var(--dw-text-muted)]">
                          {p.settledOrClosedCount} closed record(s)
                          {p.excludedHistoricalOrNonEtbCount > 0
                            ? ` · ${p.excludedHistoricalOrNonEtbCount} legacy`
                            : ''}
                          {p.party.phone ? ` · ${p.party.phone}` : ''}
                        </p>
                      </button>
                      <div className="flex items-center gap-1.5 shrink-0">
                        <DaywellButton
                          label="Details"
                          variant="outlined"
                          size="compact"
                          onClick={() => setSelectedPartyId(p.party.id)}
                        />
                        <DaywellButton
                          label="Unarchive"
                          variant="secondary"
                          size="compact"
                          leadingIcon={<RotateCcw className="w-3.5 h-3.5" />}
                          onClick={() => handleUnarchive(p.party)}
                        />
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>
          ) : section === 'historical' ? (
            <div className="space-y-3">
              <DaywellStatusBanner
                tone="warning"
                message="Historical and non-ETB records are preserved read-only for reference and excluded from active ETB totals."
              />
              {summary.excludedHistoricalOrNonEtbDebts.length === 0 ? (
                <DaywellEmptyState
                  icon={<Users className="w-7 h-7" />}
                  message="No historical or non-ETB records"
                />
              ) : (
                <div className="space-y-2.5">
                  {summary.excludedHistoricalOrNonEtbDebts.map(renderDebtCard)}
                </div>
              )}
            </div>
          ) : (
            /* Overview Default View */
            <div className="space-y-5">
              {/* Unassigned / To Identify Section */}
              {allUnassignedItems.length > 0 && (
                <div
                  ref={unassignedSectionRef}
                  className="p-3 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-muted)]/35 space-y-2.5"
                >
                  <div className="flex flex-wrap items-center justify-between gap-2 pb-2 border-b border-[var(--dw-divider)]">
                    <span className="text-xs font-semibold text-[var(--dw-text-primary)]">
                      Unassigned / To Identify ({allUnassignedItems.length})
                    </span>
                    <span className="text-xs font-mono tabular-nums text-[var(--dw-text-secondary)]">
                      Outstanding: {formatBirr(summary.unassignedReceivableCents)}
                    </span>
                  </div>
                  <div className="space-y-2.5">{allUnassignedItems.map(renderDebtCard)}</div>
                </div>
              )}

              {/* Search & People Directory */}
              <div className="space-y-3">
                <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2.5">
                  <DaywellSearchField
                    value={searchQuery}
                    onChange={setSearchQuery}
                    placeholder="Search people or debt records..."
                    ariaLabel="Search people and balances"
                    className="sm:max-w-xs w-full"
                  />
                  {renderPersonFilters()}
                </div>

                {activePeopleSummaries.length > 0 && (
                  <div className="space-y-2">
                    <div className="flex items-center justify-between gap-2">
                      <h4 className="text-xs font-bold uppercase tracking-wider text-[var(--dw-text-muted)]">
                        People ({filteredActivePeople.length})
                      </h4>
                      <DaywellButton
                        label="Open Directory"
                        variant="text"
                        size="compact"
                        onClick={() => setSection('people')}
                      />
                    </div>
                    {filteredActivePeople.length === 0 ? (
                      <p className="text-xs text-[var(--dw-text-muted)]">
                        No people match the current search or filter.
                      </p>
                    ) : (
                      <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                        {filteredActivePeople.map(renderPersonSummaryCard)}
                      </div>
                    )}
                  </div>
                )}
              </div>

              {/* Separated Receivables & Payables Records */}
              {debts.length === 0 ? (
                <DaywellEmptyState
                  icon={<Users className="w-8 h-8" />}
                  message="No receivables or payables recorded yet."
                  subtitle="Lend money, borrow money, split an expense, or record a prior balance to get started."
                  actionLabel="Add Balance"
                  onActionPressed={() => {
                    setAddBalanceDefaultPartyId(undefined);
                    setAddBalanceOpen(true);
                  }}
                />
              ) : (
                <div className="space-y-4">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <h4 className="text-xs font-bold uppercase tracking-wider text-[var(--dw-text-muted)]">
                      Records
                    </h4>
                    {renderRecordFilters()}
                  </div>

                  {overviewReceivableItems.length > 0 && (
                    <div className="space-y-2">
                      <h5 className="text-xs font-semibold text-[var(--dw-on-income-container)]">
                        They Owe Me · Receivables ({overviewReceivableItems.length})
                      </h5>
                      <div className="space-y-2.5">{overviewReceivableItems.map(renderDebtCard)}</div>
                    </div>
                  )}

                  {overviewPayableItems.length > 0 && (
                    <div className="space-y-2">
                      <h5 className="text-xs font-semibold text-[var(--dw-on-expense-container)]">
                        I Owe Them · Payables ({overviewPayableItems.length})
                      </h5>
                      <div className="space-y-2.5">{overviewPayableItems.map(renderDebtCard)}</div>
                    </div>
                  )}

                  {overviewClosedItems.length > 0 && (
                    <div className="space-y-2">
                      <h5 className="text-xs font-semibold text-[var(--dw-text-secondary)]">
                        Closed &amp; Written-Off ({overviewClosedItems.length})
                      </h5>
                      <div className="space-y-2.5">{overviewClosedItems.map(renderDebtCard)}</div>
                    </div>
                  )}

                  {overviewHistoricalItems.length > 0 && (
                    <div className="space-y-2">
                      <h5 className="text-xs font-semibold text-[var(--dw-on-warning-container)]">
                        Historical &amp; Non-ETB · Read-only ({overviewHistoricalItems.length})
                      </h5>
                      <div className="space-y-2.5">{overviewHistoricalItems.map(renderDebtCard)}</div>
                    </div>
                  )}

                  {overviewReceivableItems.length === 0 &&
                    overviewPayableItems.length === 0 &&
                    overviewClosedItems.length === 0 &&
                    overviewHistoricalItems.length === 0 &&
                    allUnassignedItems.length === 0 && (
                      <DaywellEmptyState
                        icon={<Users className="w-7 h-7" />}
                        message="No records match your search or filter"
                        actionLabel="Clear Filters"
                        onActionPressed={() => {
                          setSearchQuery('');
                          setPersonFilter('all');
                          setRecordFilter('all');
                        }}
                      />
                    )}
                </div>
              )}
            </div>
          )}
        </DaywellContentState>
      </DaywellCard>

      {/* Modals */}
      <PersonFormModal
        isOpen={personModalOpen}
        editingParty={editingParty}
        parties={parties}
        onClose={() => {
          setPersonModalOpen(false);
          setEditingParty(null);
        }}
        onCreateParty={onCreateParty}
        onUpdateParty={onUpdateParty}
        onSaved={(saved) => {
          setBanner({
            tone: 'success',
            message: editingParty
              ? `Updated ${saved.name}.`
              : `Added ${saved.name} to People & Balances.`,
          });
        }}
      />

      <AddBalanceModal
        isOpen={addBalanceOpen}
        defaultPartyId={addBalanceDefaultPartyId}
        parties={parties}
        onClose={() => setAddBalanceOpen(false)}
        onOpenComposer={onOpenComposer}
        onRecordOpeningDebt={onRecordOpeningDebt}
        onCreateParty={onCreateParty}
      />

      <CashSettlementModal
        debt={cashSettleTarget}
        partyName={
          cashSettleTarget?.partyId
            ? partyById.get(cashSettleTarget.partyId)?.name || 'Person'
            : 'Unassigned'
        }
        accounts={accounts}
        categories={categories}
        onClose={() => setCashSettleTarget(null)}
        onSettleDebt={onSettleDebt}
      />

      <NonCashSettlementModal
        debt={nonCashSettleTarget}
        partyName={
          nonCashSettleTarget?.partyId
            ? partyById.get(nonCashSettleTarget.partyId)?.name || 'Person'
            : 'Unassigned'
        }
        onClose={() => setNonCashSettleTarget(null)}
        onNonCashSettleDebt={onNonCashSettleDebt}
      />

      <EditDebtInfoModal
        debt={editDebtTarget}
        onClose={() => setEditDebtTarget(null)}
        onUpdateDebtMetadata={onUpdateDebtMetadata}
      />
    </div>
  );
}
