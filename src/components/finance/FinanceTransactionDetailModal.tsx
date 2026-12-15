import React, { useEffect, useMemo, useState } from 'react';
import {
  ArrowLeft,
  ArrowUpRight,
  Ban,
  ChevronRight,
  CornerDownLeft,
  Edit3,
  MessageSquareText,
  RotateCcw,
  UserPlus,
  Users,
  X,
} from 'lucide-react';
import { collectUnambiguousHistoricalPostingNote } from '../../domain/doubleEntryFinance';
import {
  Account,
  Debt,
  findCategoryByIdOrAlias,
  formatCurrencyCents,
  getAccountSubType,
  isActiveVerifiedEtbAccount,
  JournalEntry,
  Party,
  Posting,
  resolveDescriptionWithHistoricalNote,
  SettlementAllocation,
  SharedCommitment,
  SharedCommitmentSettlement,
  SimpleTransaction,
  summarizeDirectExpense,
  summarizeTransferEntry,
  TransactionCategory,
} from '../../domain/financeV7Engine';
import { formatBirr } from '../../domain/financialEngine';
import { CalendarDate } from '../../domain/date';
import { FinanceSmsDraft } from '../../domain/financeSms';
import {
  buildManualSplitPortionInspection,
  presentUnifiedTransactions,
  UnifiedTransactionViewModel,
} from '../../domain/unifiedTransactionPresenter';
import {
  centsToInputText,
  ComposerKind,
  FinanceComposerPrefill,
  formatDualDateLabel,
  tryParseStrictDecimalToCents,
} from './financeV7Types';
import {
  DaywellButton,
  DaywellIconButton,
  DaywellStatusBadge,
  DaywellStatusBanner,
} from '../ui';

export function formatVmCents(vm: UnifiedTransactionViewModel, cents: number): string {
  if (vm.isEtb) return formatBirr(cents);
  return formatCurrencyCents(cents, vm.currencyCode || '');
}

export function formatVmSignedAmount(vm: UnifiedTransactionViewModel): string {
  if (vm.isMixedCurrency) {
    if (vm.mixedCurrencyLegSummaries.length > 0) {
      return vm.mixedCurrencyLegSummaries
        .map((leg) => formatCurrencyCents(leg.amountCents, leg.currencyCode))
        .join(' / ');
    }
    return `${centsToInputText(vm.amountCents)} (${vm.touchedCurrencies.join('/')})`;
  }
  const formatted = formatVmCents(vm, vm.amountCents);
  if (vm.direction === 'inflow') return `+${formatted}`;
  if (vm.direction === 'outflow') return `-${formatted}`;
  return formatted;
}

export function amountToneClass(vm: UnifiedTransactionViewModel): string {
  if (vm.isVoided || vm.isSuperseded) {
    return 'text-[var(--dw-text-disabled)] line-through';
  }
  if (vm.direction === 'inflow') return 'text-[var(--dw-on-income-container)]';
  if (vm.direction === 'outflow') return 'text-[var(--dw-on-expense-container)]';
  if (vm.direction === 'internal_transfer') return 'text-[var(--dw-on-transfer-container)]';
  return 'text-[var(--dw-text-secondary)]';
}

export interface FinanceTransactionDetailModalProps {
  isOpen?: boolean;
  entryId: string | null;
  onClose: () => void;
  accounts: Account[];
  entries: JournalEntry[];
  postings: Posting[];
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
  onOpenSmsDrafts?: () => void;
  onInspectSmsDraft?: (draftId: string) => void;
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
  initialInspectManualPortionIndex?: number;
}

export function FinanceTransactionDetailModal({
  isOpen,
  entryId,
  onClose,
  accounts,
  entries,
  postings,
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
  onOpenSmsDrafts,
  onInspectSmsDraft,
  onOpenPeopleBalances,
  onAssignDebtParty,
  onCreateParty,
  onSettleDebt,
  onUpdateDebtMetadata,
  onRequestConfirm,
  initialInspectManualPortionIndex,
}: FinanceTransactionDetailModalProps) {
  const effectiveOpen = isOpen ?? Boolean(entryId);
  const [activeEntryId, setActiveEntryId] = useState<string | null>(entryId);
  const [inspectError, setInspectError] = useState<string | null>(null);
  const [inspectedManualPortionIndex, setInspectedManualPortionIndex] = useState<number | null>(
    initialInspectManualPortionIndex ?? null
  );
  const [enteredPortionFromParent, setEnteredPortionFromParent] = useState(false);

  // Refund Expense modal state
  const [refundTargetEntry, setRefundTargetEntry] = useState<JournalEntry | null>(null);
  const [refundAccId, setRefundAccId] = useState('');
  const [refundAmtStr, setRefundAmtStr] = useState('');
  const [refundDate, setRefundDate] = useState(CalendarDate.today().toIsoString());
  const [refundError, setRefundError] = useState<string | null>(null);
  const [refundMaxRemainingCents, setRefundMaxRemainingCents] = useState(0);
  const [refundOriginalPrincipalCents, setRefundOriginalPrincipalCents] = useState(0);
  const [refundOriginalFeeCents, setRefundOriginalFeeCents] = useState(0);

  // Debt contextual sub-dialogs opened from Transaction Detail Section D
  const [assignDebtTarget, setAssignDebtTarget] = useState<Debt | null>(null);
  const [assignPartyId, setAssignPartyId] = useState('');
  const [newAssignPartyName, setNewAssignPartyName] = useState('');
  const [assignError, setAssignError] = useState<string | null>(null);

  const [settleDebtTarget, setSettleDebtTarget] = useState<Debt | null>(null);
  const [settleAccId, setSettleAccId] = useState('');
  const [settlePrincipalStr, setSettlePrincipalStr] = useState('');
  const [settleInterestStr, setSettleInterestStr] = useState('0');
  const [settleFeeStr, setSettleFeeStr] = useState('0');
  const [settleDate, setSettleDate] = useState(CalendarDate.today().toIsoString());
  const [settleError, setSettleError] = useState<string | null>(null);

  const [editDebtTarget, setEditDebtTarget] = useState<Debt | null>(null);
  const [editDebtDesc, setEditDebtDesc] = useState('');
  const [editDebtDueDate, setEditDebtDueDate] = useState('');
  const [editDebtError, setEditDebtError] = useState<string | null>(null);

  useEffect(() => {
    setActiveEntryId(entryId);
    setInspectError(null);
    setInspectedManualPortionIndex(initialInspectManualPortionIndex ?? null);
    setEnteredPortionFromParent(false);
    setRefundTargetEntry(null);
    setRefundError(null);
    setAssignDebtTarget(null);
    setAssignError(null);
    setSettleDebtTarget(null);
    setSettleError(null);
    setEditDebtTarget(null);
    setEditDebtError(null);
  }, [entryId, effectiveOpen, initialInspectManualPortionIndex]);

  useEffect(() => {
    if (!effectiveOpen || inspectedManualPortionIndex === null) return;
    if (typeof window === 'undefined' || typeof window.addEventListener !== 'function') return;
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        event.stopPropagation();
        if (initialInspectManualPortionIndex !== undefined && !enteredPortionFromParent) {
          onClose();
        } else {
          setInspectedManualPortionIndex(null);
        }
      }
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [
    effectiveOpen,
    inspectedManualPortionIndex,
    initialInspectManualPortionIndex,
    enteredPortionFromParent,
    onClose,
  ]);

  const accountById = useMemo(() => new Map(accounts.map((a) => [a.id, a])), [accounts]);
  const entryById = useMemo(() => new Map(entries.map((e) => [e.id, e])), [entries]);
  const debtById = useMemo(() => new Map(debts.map((d) => [d.id, d])), [debts]);
  const activeParties = useMemo(() => parties.filter((p) => !p.isArchived), [parties]);

  const refundableEtbAccounts = useMemo(
    () =>
      accounts.filter((a) => {
        if (!isActiveVerifiedEtbAccount(a)) return false;
        const sub = getAccountSubType(a);
        return (
          (a.type === 'asset' && sub !== 'savings_vault' && sub !== 'receivable') ||
          (a.type === 'liability' && sub === 'credit_card')
        );
      }),
    [accounts]
  );

  const liquidEtbAccounts = useMemo(
    () =>
      accounts.filter(
        (a) =>
          isActiveVerifiedEtbAccount(a) &&
          a.type === 'asset' &&
          getAccountSubType(a) !== 'savings_vault' &&
          getAccountSubType(a) !== 'receivable'
      ),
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
      effectiveOpen
        ? presentUnifiedTransactions({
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
          })
        : [],
    [
      effectiveOpen,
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

  const vmById = useMemo(
    () => new Map(viewModels.map((vm) => [vm.entryId, vm])),
    [viewModels]
  );

  if (!effectiveOpen) {
    return null;
  }

  const inspectVm = activeEntryId ? vmById.get(activeEntryId) ?? null : null;
  const inspectEntry = activeEntryId ? entryById.get(activeEntryId) ?? null : null;
  const inspectedPortionModel = buildManualSplitPortionInspection(
    inspectVm,
    inspectedManualPortionIndex
  );

  const switchToSiblingEntry = (siblingEntryId: string) => {
    setInspectError(null);
    setInspectedManualPortionIndex(null);
    setActiveEntryId(siblingEntryId);
  };

  const handleCorrectAndReplace = (vm: UnifiedTransactionViewModel) => {
    if (!vm.canEdit) {
      setInspectError(vm.editDisabledReason || 'This entry cannot be replaced.');
      return;
    }
    const entry = entryById.get(vm.entryId);
    if (!entry) return;
    const entryPostings = postingsByEntry.get(entry.id) || [];

    const matchedTx = simpleTransactions.find(
      (t) =>
        t.journalEntryId === entry.id ||
        (entry.legacySourceTxId && t.id === entry.legacySourceTxId)
    );

    if (entry.entryType === 'transfer') {
      const transferSummary = summarizeTransferEntry({
        entry,
        postings: entryPostings,
        accountById,
      });
      const baseDesc = resolveDescriptionWithHistoricalNote({
        description: entry.description,
        legacyNote:
          collectUnambiguousHistoricalPostingNote(entryPostings) ??
          (matchedTx as { note?: string } | undefined)?.note,
      });
      const cleanedDescription = baseDesc.replace(/\s*\(Fee:\s*[^)]*\)\s*$/, '').trim();
      onOpenComposer('transfer', entry.id, {
        amountText: centsToInputText(transferSummary.principalCents || vm.principalCents),
        description: cleanedDescription,
        accountId: vm.sourceAccountId,
        destinationAccountId: vm.destinationAccountId,
        occurrenceDate: entry.occurrenceDate,
        movementDate: vm.accountMovementDate,
        feeText: vm.feeCents > 0 ? centsToInputText(vm.feeCents) : '0',
        feeCategoryId: vm.feeCategoryId,
      });
      onClose();
      return;
    }

    const expenseSummary = summarizeDirectExpense({
      entry,
      postings: entryPostings,
      accountById,
    });
    const kind: ComposerKind = vm.direction === 'inflow' ? 'income' : 'expense';
    const payeeSep = ' — ';
    let prefillPayee = matchedTx?.payee?.trim() || undefined;
    let prefillDesc = resolveDescriptionWithHistoricalNote({
      description: entry.description,
      legacyNote:
        collectUnambiguousHistoricalPostingNote(entryPostings) ??
        (matchedTx as { note?: string } | undefined)?.note,
    });
    if (prefillPayee && prefillDesc.startsWith(`${prefillPayee}${payeeSep}`)) {
      prefillDesc = prefillDesc.slice(prefillPayee.length + payeeSep.length).trim();
    } else if (!prefillPayee && prefillDesc.includes(payeeSep)) {
      const sepIdx = prefillDesc.indexOf(payeeSep);
      if (sepIdx > 0) {
        prefillPayee = prefillDesc.slice(0, sepIdx).trim();
        prefillDesc = prefillDesc.slice(sepIdx + payeeSep.length).trim();
      }
    }

    const rawCatId = vm.categoryId;
    const matchedCatId = rawCatId
      ? findCategoryByIdOrAlias(categories, rawCatId)?.id || rawCatId
      : undefined;
    const matchedFeeCatId =
      kind === 'expense' && vm.feeCategoryId
        ? findCategoryByIdOrAlias(categories, vm.feeCategoryId)?.id || vm.feeCategoryId
        : undefined;

    onOpenComposer(kind, entry.id, {
      amountText: centsToInputText(
        kind === 'expense' && expenseSummary.isDirectExpense
          ? expenseSummary.principalCents
          : vm.principalCents
      ),
      description: prefillDesc,
      accountId: vm.primaryAccountId,
      categoryId: matchedCatId,
      feeText:
        kind === 'expense' && expenseSummary.isDirectExpense
          ? vm.feeCents > 0
            ? centsToInputText(vm.feeCents)
            : '0'
          : undefined,
      feeCategoryId: matchedFeeCatId,
      occurrenceDate: entry.occurrenceDate,
      movementDate: vm.accountMovementDate,
      payee: prefillPayee,
    });
    onClose();
  };

  const openRefundModal = (vm: UnifiedTransactionViewModel) => {
    const entry = entryById.get(vm.entryId);
    if (!entry) return;
    if (!vm.canRefund || vm.remainingRefundableCents <= 0) {
      setInspectError(
        vm.refundDisabledReason || 'This expense has no remaining refundable balance.'
      );
      return;
    }
    const todayIso = CalendarDate.today().toIsoString();
    const defaultDate = entry.occurrenceDate > todayIso ? entry.occurrenceDate : todayIso;
    const defaultAccId =
      vm.sourceAccountId && refundableEtbAccounts.some((a) => a.id === vm.sourceAccountId)
        ? vm.sourceAccountId
        : refundableEtbAccounts[0]?.id || '';
    setRefundTargetEntry(entry);
    setRefundAccId(defaultAccId);
    setRefundAmtStr(centsToInputText(vm.remainingRefundableCents));
    setRefundDate(defaultDate);
    setRefundMaxRemainingCents(vm.remainingRefundableCents);
    setRefundOriginalPrincipalCents(vm.principalCents);
    setRefundOriginalFeeCents(vm.feeCents);
    setRefundError(null);
  };

  const handleSubmitRefund = (e: React.FormEvent) => {
    e.preventDefault();
    if (!refundTargetEntry || !onRefundExpense) return;
    const cents = tryParseStrictDecimalToCents(refundAmtStr);
    if (cents === null || cents <= 0) {
      setRefundError('Enter a valid positive ETB refund amount.');
      return;
    }
    if (!refundAccId) {
      setRefundError('Select a valid active ETB refund account.');
      return;
    }
    const res = onRefundExpense({
      originalEntryId: refundTargetEntry.id,
      refundAccountId: refundAccId,
      refundCents: cents,
      refundDateIso: refundDate,
    });
    if (!res.ok) {
      setRefundError(res.error || 'Could not record expense refund.');
      return;
    }
    setRefundTargetEntry(null);
    onClose();
  };

  const openAssignModal = (debt: Debt) => {
    setAssignDebtTarget(debt);
    setAssignPartyId(activeParties[0]?.id || '');
    setNewAssignPartyName('');
    setAssignError(null);
  };

  const handleSubmitAssign = (e: React.FormEvent) => {
    e.preventDefault();
    if (!assignDebtTarget || !onAssignDebtParty) return;
    let targetPartyId = assignPartyId;
    if (!targetPartyId && newAssignPartyName.trim() && onCreateParty) {
      const created = onCreateParty(newAssignPartyName.trim());
      targetPartyId = created.id;
    }
    if (!targetPartyId) {
      setAssignError('Select an existing person or enter a new person name.');
      return;
    }
    const res = onAssignDebtParty(assignDebtTarget.id, targetPartyId);
    if (!res.ok) {
      setAssignError(res.error || 'Could not assign person.');
      return;
    }
    setAssignDebtTarget(null);
  };

  const openSettleModal = (debt: Debt) => {
    setSettleDebtTarget(debt);
    setSettleAccId(liquidEtbAccounts[0]?.id || '');
    setSettlePrincipalStr(centsToInputText(debt.outstandingCents));
    setSettleInterestStr('0');
    setSettleFeeStr('0');
    setSettleDate(CalendarDate.today().toIsoString());
    setSettleError(null);
  };

  const handleSubmitSettle = (e: React.FormEvent) => {
    e.preventDefault();
    if (!settleDebtTarget || !onSettleDebt) return;
    const principalCents = tryParseStrictDecimalToCents(settlePrincipalStr);
    const interestCents = settleInterestStr.trim()
      ? tryParseStrictDecimalToCents(settleInterestStr)
      : 0;
    const feeCents = settleFeeStr.trim() ? tryParseStrictDecimalToCents(settleFeeStr) : 0;
    if (principalCents === null || principalCents <= 0) {
      setSettleError('Enter a positive settlement principal amount.');
      return;
    }
    if (interestCents === null || interestCents < 0 || feeCents === null || feeCents < 0) {
      setSettleError('Interest and fee amounts must be non-negative.');
      return;
    }
    if (!settleAccId) {
      setSettleError('Select an active Verified ETB account.');
      return;
    }
    const res = onSettleDebt({
      debtId: settleDebtTarget.id,
      accountId: settleAccId,
      principalCents,
      interestCents,
      feeCents,
      dateIso: settleDate,
    });
    if (!res.ok) {
      setSettleError(res.error || 'Could not record debt settlement.');
      return;
    }
    setSettleDebtTarget(null);
  };

  const openEditDebtModal = (debt: Debt) => {
    setEditDebtTarget(debt);
    setEditDebtDesc(debt.description || '');
    setEditDebtDueDate(debt.dueDate || '');
    setEditDebtError(null);
  };

  const handleSubmitEditDebt = (e: React.FormEvent) => {
    e.preventDefault();
    if (!editDebtTarget || !onUpdateDebtMetadata) return;
    const cleanDesc = editDebtDesc.trim();
    if (!cleanDesc) {
      setEditDebtError('Enter a non-empty description.');
      return;
    }
    const res = onUpdateDebtMetadata({
      debtId: editDebtTarget.id,
      description: cleanDesc,
      dueDate: editDebtDueDate.trim() || undefined,
    });
    if (!res.ok) {
      setEditDebtError(res.error || 'Could not update debt information.');
      return;
    }
    setEditDebtTarget(null);
  };

  return (
    <>
      {/* Missing / Unavailable Transaction Fallback */}
      {!inspectVm && !refundTargetEntry && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Transaction Details"
          className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4"
        >
          <div className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-4 shadow-xl">
            <div className="flex items-start justify-between gap-3">
              <h3 className="dw-type-title text-[var(--dw-text-primary)]">
                Transaction Details
              </h3>
              <DaywellIconButton
                label="Close transaction details"
                size="compact"
                tone="muted"
                onClick={onClose}
                icon={<X className="w-4 h-4" />}
              />
            </div>
            <DaywellStatusBanner
              tone="warning"
              message="This transaction is no longer available."
            />
            <div className="flex justify-end">
              <DaywellButton
                label="Close"
                variant="primary"
                size="compact"
                onClick={onClose}
              />
            </div>
          </div>
        </div>
      )}

      {/* Unified Transaction Detail Modal (Sections A–E) */}
      {inspectVm && !refundTargetEntry && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label={inspectVm.title}
          className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4"
        >
          <div className="w-full max-w-lg rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-4 shadow-xl max-h-[90vh] overflow-y-auto">
            {/* Section A — Summary */}
            <div className="flex items-start justify-between gap-3">
              <div className="min-w-0">
                <div className="flex flex-wrap items-center gap-1.5 mb-1">
                  <DaywellStatusBadge tone="neutral" showIcon={false} label={inspectVm.typeLabel} />
                  {inspectVm.isSuperseded && (
                    <DaywellStatusBadge tone="neutral" showIcon={false} label="Superseded" />
                  )}
                  {!inspectVm.isSuperseded && inspectVm.isVoided && (
                    <DaywellStatusBadge tone="error" showIcon={false} label="Voided" />
                  )}
                  {inspectVm.isCorrected && !inspectVm.isSuperseded && (
                    <DaywellStatusBadge tone="info" showIcon={false} label="Edited" />
                  )}
                  {inspectVm.isRefundEntry && (
                    <DaywellStatusBadge tone="income" showIcon={false} label="Refund" />
                  )}
                  {!inspectVm.isRefundEntry && inspectVm.isFullyRefunded && (
                    <DaywellStatusBadge tone="income" showIcon={false} label="Refunded" />
                  )}
                  {!inspectVm.isRefundEntry && inspectVm.isPartiallyRefunded && (
                    <DaywellStatusBadge tone="info" showIcon={false} label="Partial Refund" />
                  )}
                </div>
                <h3 className="dw-type-title text-[var(--dw-text-primary)] break-words">
                  {inspectVm.title}
                </h3>
                <p className="text-xs text-[var(--dw-text-muted)] mt-0.5">
                  {formatDualDateLabel(inspectVm.occurrenceDate)}
                </p>
              </div>
              <DaywellIconButton
                label="Close transaction details"
                size="compact"
                tone="muted"
                onClick={onClose}
                icon={<X className="w-4 h-4" />}
              />
            </div>

            <div className="p-3.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] flex items-center justify-between gap-3">
              <div>
                <div className="text-[11px] uppercase tracking-wider font-semibold text-[var(--dw-text-muted)]">
                  Amount
                </div>
                <div className="text-xs text-[var(--dw-text-secondary)] mt-0.5">
                  {inspectVm.direction === 'inflow'
                    ? 'Money In'
                    : inspectVm.direction === 'outflow'
                      ? 'Money Out'
                      : inspectVm.direction === 'internal_transfer'
                        ? 'Internal Transfer'
                        : 'Non-Cash Record'}
                </div>
              </div>
              <div className={`text-lg font-bold font-mono tabular-nums ${amountToneClass(inspectVm)}`}>
                {formatVmSignedAmount(inspectVm)}
              </div>
            </div>

            {inspectVm.isSuperseded && (
              <DaywellStatusBanner
                tone="info"
                message="Superseded by a newer replacement entry. Audit history is preserved."
              />
            )}
            {!inspectVm.isSuperseded && inspectVm.isVoided && (
              <DaywellStatusBanner
                tone="error"
                message={`Voided: ${inspectVm.voidReason || 'Marked void'}`}
              />
            )}
            {inspectVm.isLegacyReadOnly && !inspectVm.isVoided && (
              <DaywellStatusBanner
                tone="warning"
                message={
                  inspectVm.currencyStatusReason ||
                  'Legacy non-ETB or mixed-currency record preserved read-only and excluded from ETB totals.'
                }
              />
            )}
            {inspectError && <DaywellStatusBanner tone="error" message={inspectError} />}

            {/* Section B — Transaction Information (only applicable non-empty fields) */}
            <div className="p-3.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] space-y-2 text-xs">
              <div className="text-[11px] uppercase tracking-wider font-semibold text-[var(--dw-text-muted)]">
                Transaction information
              </div>

              {(inspectVm.sourceAccountName || inspectVm.destinationAccountName) &&
              (inspectVm.transactionType === 'transfer' ||
                inspectVm.transactionType === 'sms_split_transfer') ? (
                <>
                  {inspectVm.sourceAccountName && (
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[var(--dw-text-muted)]">From account</span>
                      <span className="font-semibold text-[var(--dw-text-primary)]">
                        {inspectVm.sourceAccountName}
                      </span>
                    </div>
                  )}
                  {inspectVm.destinationAccountName && (
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[var(--dw-text-muted)]">To account</span>
                      <span className="font-semibold text-[var(--dw-text-primary)]">
                        {inspectVm.destinationAccountName}
                      </span>
                    </div>
                  )}
                </>
              ) : inspectVm.accountsDisplayLabel ? (
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[var(--dw-text-muted)]">
                    {inspectVm.involvedAccounts.length > 1 ? 'Accounts' : 'Account'}
                  </span>
                  <span className="font-semibold text-[var(--dw-text-primary)] text-right">
                    {inspectVm.accountsDisplayLabel}
                  </span>
                </div>
              ) : null}

              {inspectVm.accountMovementDate &&
                inspectVm.accountMovementDate !== inspectVm.occurrenceDate && (
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-[var(--dw-text-muted)]">Account movement</span>
                    <span className="font-semibold text-[var(--dw-text-primary)]">
                      {formatDualDateLabel(inspectVm.accountMovementDate)}
                    </span>
                  </div>
                )}

              {inspectVm.categoryName && (
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[var(--dw-text-muted)]">Category</span>
                  <span className="font-semibold text-[var(--dw-text-primary)]">
                    {inspectVm.categoryName}
                  </span>
                </div>
              )}

              {(inspectVm.counterpartyName ||
                inspectVm.isUnassignedReceivable ||
                inspectVm.debtId) && (
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[var(--dw-text-muted)]">Person</span>
                  <span className="font-semibold text-[var(--dw-text-primary)]">
                    {inspectVm.counterpartyName || 'Unassigned (To Identify)'}
                  </span>
                </div>
              )}

              {inspectVm.debtPrincipalCents !== undefined && (
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[var(--dw-text-muted)]">Debt principal</span>
                  <span className="font-semibold font-mono tabular-nums text-[var(--dw-text-primary)]">
                    {formatVmCents(inspectVm, inspectVm.debtPrincipalCents)}
                  </span>
                </div>
              )}

              {inspectVm.debtOutstandingCents !== undefined && (
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[var(--dw-text-muted)]">Outstanding balance</span>
                  <span className="font-semibold font-mono tabular-nums text-[var(--dw-text-primary)]">
                    {formatVmCents(inspectVm, inspectVm.debtOutstandingCents)}
                  </span>
                </div>
              )}

              {inspectVm.debtDueDate && (
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[var(--dw-text-muted)]">Due date</span>
                  <span className="font-semibold text-[var(--dw-text-primary)]">
                    {formatDualDateLabel(inspectVm.debtDueDate)}
                  </span>
                </div>
              )}

              {inspectVm.commitmentTitle && (
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[var(--dw-text-muted)]">Commitment</span>
                  <span className="font-semibold text-[var(--dw-text-primary)]">
                    {inspectVm.commitmentTitle}
                  </span>
                </div>
              )}

              {inspectVm.personalExpenseCents !== undefined &&
                inspectVm.receivableCents !== undefined && (
                  <>
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[var(--dw-text-muted)]">Personal expense</span>
                      <span className="font-semibold font-mono tabular-nums text-[var(--dw-text-primary)]">
                        {formatVmCents(inspectVm, inspectVm.personalExpenseCents)}
                      </span>
                    </div>
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[var(--dw-text-muted)]">Receivable portion</span>
                      <span className="font-semibold font-mono tabular-nums text-[var(--dw-text-primary)]">
                        {formatVmCents(inspectVm, inspectVm.receivableCents)}
                      </span>
                    </div>
                  </>
                )}

              {inspectVm.interestCents > 0 && !inspectVm.isMixedCurrency && (
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[var(--dw-text-muted)]">Interest</span>
                  <span className="font-semibold font-mono tabular-nums text-[var(--dw-text-primary)]">
                    {formatVmCents(inspectVm, inspectVm.interestCents)}
                  </span>
                </div>
              )}

              {inspectVm.feeCents > 0 && !inspectVm.isMixedCurrency && (
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[var(--dw-text-muted)]">
                    {inspectVm.transactionType === 'lend' ||
                    inspectVm.transactionType === 'borrow' ||
                    inspectVm.transactionType === 'cash_settlement' ||
                    inspectVm.transactionType === 'sms_split_receivable'
                      ? 'Your bank fee'
                      : 'Transaction fee'}
                  </span>
                  <span className="font-semibold font-mono tabular-nums text-[var(--dw-text-primary)]">
                    {formatVmCents(inspectVm, inspectVm.feeCents)}
                    {inspectVm.feeCategoryName ? ` (${inspectVm.feeCategoryName})` : ''}
                  </span>
                </div>
              )}

              {inspectVm.description && inspectVm.description !== inspectVm.title && (
                <div className="flex items-start justify-between gap-2 pt-1 border-t border-[var(--dw-divider)]">
                  <span className="text-[var(--dw-text-muted)] shrink-0">Description</span>
                  <span className="text-[var(--dw-text-primary)] text-right break-words">
                    {inspectVm.description}
                  </span>
                </div>
              )}

              {inspectVm.legacyNote && (
                <div className="flex items-start justify-between gap-2 pt-1 border-t border-[var(--dw-divider)]">
                  <span className="text-[var(--dw-text-muted)] shrink-0">Note</span>
                  <span className="text-[var(--dw-text-secondary)] text-right break-words">
                    {inspectVm.legacyNote}
                  </span>
                </div>
              )}
            </div>

            {/* Fee & Refund Contextual Summaries (strictly driven by presenter) */}
            {inspectVm.feeCents > 0 && !inspectVm.isMixedCurrency && (
              <>
                {inspectVm.transactionType === 'transfer' ||
                inspectVm.transactionType === 'sms_split_transfer' ? (
                  <DaywellStatusBanner
                    tone="info"
                    title="Transfer Fee Breakdown"
                    message={`Destination credited ${formatVmCents(inspectVm, inspectVm.principalCents)} + Fees ${formatVmCents(inspectVm, inspectVm.feeCents)} = Source debited ${formatVmCents(inspectVm, inspectVm.totalOutflowCents)}.`}
                  />
                ) : inspectVm.transactionType === 'lend' ||
                  inspectVm.transactionType === 'sms_split_receivable' ? (
                  <DaywellStatusBanner
                    tone="info"
                    title="Receivable & Bank Fee Breakdown"
                    message={`Friend owes ${formatVmCents(inspectVm, inspectVm.principalCents)} (fee excluded) + Your bank fee ${formatVmCents(inspectVm, inspectVm.feeCents)} = Bank debited ${formatVmCents(inspectVm, inspectVm.totalOutflowCents)}.`}
                  />
                ) : inspectVm.transactionType === 'borrow' ? (
                  <DaywellStatusBanner
                    tone="info"
                    title="Payable & Bank Fee Breakdown"
                    message={`Borrowed principal ${formatVmCents(inspectVm, inspectVm.principalCents)} (fee excluded from debt) · Your bank fee ${formatVmCents(inspectVm, inspectVm.feeCents)}.`}
                  />
                ) : inspectVm.transactionType === 'cash_settlement' ? (
                  inspectVm.direction === 'outflow' ? (
                    <DaywellStatusBanner
                      tone="info"
                      title="Debt Repayment & Bank Fee Breakdown"
                      message={`Principal repaid ${formatVmCents(inspectVm, inspectVm.principalCents)} (fee never reduces debt) + Your bank fee ${formatVmCents(inspectVm, inspectVm.feeCents)} = Source debited ${formatVmCents(inspectVm, inspectVm.totalOutflowCents)}.`}
                    />
                  ) : (
                    <DaywellStatusBanner
                      tone="info"
                      title="Repayment Collection & Bank Fee Breakdown"
                      message={`Principal collected ${formatVmCents(inspectVm, inspectVm.principalCents)} (fee excluded from debt) · Your personal bank fee ${formatVmCents(inspectVm, inspectVm.feeCents)}.`}
                    />
                  )
                ) : inspectVm.direction === 'outflow' ? (
                  <DaywellStatusBanner
                    tone="info"
                    message={`Principal ${formatVmCents(inspectVm, inspectVm.principalCents)} + Fee ${formatVmCents(inspectVm, inspectVm.feeCents)} = Total deduction ${formatVmCents(inspectVm, inspectVm.totalOutflowCents)}.`}
                  />
                ) : null}
              </>
            )}

            {inspectVm.refundedCents > 0 && (
              <DaywellStatusBanner
                tone="info"
                message={`Refunded so far: ${formatVmCents(inspectVm, inspectVm.refundedCents)} of ${formatVmCents(inspectVm, inspectVm.principalCents)} principal (${formatVmCents(inspectVm, inspectVm.remainingRefundableCents)} remaining refundable${inspectVm.feeCents > 0 ? `; excludes ${formatVmCents(inspectVm, inspectVm.feeCents)} fee` : ''}).`}
              />
            )}

            {/* Section C — Original Payment & Split Context (only when reliably resolved) */}
            {(inspectVm.smsContext || inspectVm.splitGroup) && (
              <div className="p-3.5 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] space-y-2.5 text-xs">
                <div className="text-[11px] uppercase tracking-wider font-semibold text-[var(--dw-text-muted)]">
                  Original payment &amp; split context
                </div>

                {inspectVm.smsContext && (
                  <div className="space-y-1.5">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <span className="font-semibold text-[var(--dw-text-primary)]">
                        {inspectVm.smsContext.providerDisplayName} SMS
                      </span>
                      <div className="flex flex-wrap items-center gap-2">
                        {inspectVm.smsContext.transactionDateIso && (
                          <span className="text-[var(--dw-text-muted)]">
                            {formatDualDateLabel(inspectVm.smsContext.transactionDateIso)}
                          </span>
                        )}
                        {onInspectSmsDraft && inspectVm.smsContext ? (
                          <DaywellButton
                            label="Open SMS Draft"
                            variant="outlined"
                            size="compact"
                            leadingIcon={<MessageSquareText className="w-3.5 h-3.5" />}
                            onClick={() => {
                              const targetDraftId = inspectVm.smsContext!.draftId;
                              onClose();
                              onInspectSmsDraft(targetDraftId);
                            }}
                          />
                        ) : onOpenSmsDrafts ? (
                          <DaywellButton
                            label="SMS Drafts"
                            variant="outlined"
                            size="compact"
                            leadingIcon={<MessageSquareText className="w-3.5 h-3.5" />}
                            onClick={() => {
                              onClose();
                              onOpenSmsDrafts();
                            }}
                          />
                        ) : null}
                      </div>
                    </div>
                    <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-[var(--dw-text-secondary)]">
                      <span>
                        Original payment:{' '}
                        <strong className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                          {formatBirr(inspectVm.smsContext.parsedTotalCents)}
                        </strong>
                      </span>
                      {inspectVm.smsContext.parsedFeeCents > 0 && (
                        <span className="font-mono tabular-nums">
                          (Principal {formatBirr(inspectVm.smsContext.parsedPrincipalCents)} + Fee{' '}
                          {formatBirr(inspectVm.smsContext.parsedFeeCents)})
                        </span>
                      )}
                    </div>
                    {inspectVm.smsContext.transactionReference && (
                      <div className="text-[11px] text-[var(--dw-text-muted)] font-mono">
                        Ref: {inspectVm.smsContext.transactionReference}
                      </div>
                    )}
                    {inspectVm.smsContext.rawSmsText ? (
                      <details className="rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] p-2">
                        <summary className="cursor-pointer font-semibold text-[var(--dw-text-secondary)] hover:text-[var(--dw-text-primary)] select-none">
                          Original SMS message
                        </summary>
                        <pre className="mt-2 whitespace-pre-wrap break-words text-[11px] font-mono text-[var(--dw-text-secondary)]">
                          {inspectVm.smsContext.rawSmsText}
                        </pre>
                      </details>
                    ) : (
                      <div className="text-[11px] text-[var(--dw-text-muted)]">
                        Original SMS text is unavailable for this entry.
                      </div>
                    )}
                  </div>
                )}

                {inspectVm.splitGroup && (
                  <div className="space-y-2 pt-1 border-t border-[var(--dw-divider)]">
                    <div className="flex items-center justify-between gap-2">
                      <span className="font-semibold text-[var(--dw-text-primary)]">
                        {inspectVm.splitGroup.kind === 'sms_split'
                          ? `Split portions (${inspectVm.splitGroup.portionIndex + 1} of ${inspectVm.splitGroup.totalPortions})`
                          : `Manual split portions (${inspectVm.splitGroup.portions.length})`}
                      </span>
                      <span className="font-mono tabular-nums text-[var(--dw-text-muted)]">
                        Total {formatVmCents(inspectVm, inspectVm.splitGroup.totalOutflowCents)}
                      </span>
                    </div>

                    {inspectVm.splitGroup.kind === 'manual_split' && (
                      <div className="text-[11px] text-[var(--dw-text-muted)]">
                        Tap any portion to inspect its allocation details.
                      </div>
                    )}

                    <div className="space-y-1.5">
                      {inspectVm.splitGroup.portions.map((portion) => {
                        const isManualSplit = inspectVm.splitGroup?.kind === 'manual_split';
                        const isManualInspectable = isManualSplit && portion.available;
                        const isSmsNavigable =
                          !isManualSplit &&
                          portion.available &&
                          Boolean(portion.entryId) &&
                          !portion.isCurrentEntry;
                        const isInteractive = isManualInspectable || isSmsNavigable;
                        const labelAmount = formatVmCents(inspectVm, portion.principalCents);
                        const portionSubtitle = [
                          portion.typeLabel,
                          portion.categoryName,
                          portion.partyName,
                          portion.isUnassignedReceivable ? 'Unassigned' : undefined,
                          portion.feeCents > 0
                            ? `Fee ${formatVmCents(inspectVm, portion.feeCents)}`
                            : undefined,
                        ]
                          .filter(Boolean)
                          .join(' · ');

                        if (isInteractive) {
                          return (
                            <button
                              key={`${portion.portionIndex}-${portion.entryId || 'portion'}`}
                              type="button"
                                onClick={() => {
                                  if (isManualInspectable) {
                                    setEnteredPortionFromParent(true);
                                    setInspectedManualPortionIndex(portion.portionIndex);
                                  } else if (portion.entryId) {
                                    switchToSiblingEntry(portion.entryId);
                                  }
                                }}
                                className="min-h-[44px] w-full text-left p-2.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] hover:bg-[var(--dw-surface-muted)] flex items-center justify-between gap-2 cursor-pointer transition-colors"
                              >
                                <div className="min-w-0">
                                  <div className="font-semibold text-[var(--dw-text-primary)] truncate">
                                    {portion.title}
                                  </div>
                                  <div className="text-[11px] text-[var(--dw-text-muted)] truncate">
                                    {portionSubtitle}
                                  </div>
                                </div>
                                <div className="flex items-center gap-1.5 shrink-0 font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                                  {!isManualSplit && portion.status === 'voided' && (
                                    <DaywellStatusBadge tone="error" showIcon={false} label="Voided" />
                                  )}
                                  {!isManualSplit && portion.status === 'superseded' && (
                                    <DaywellStatusBadge tone="neutral" showIcon={false} label="Superseded" />
                                  )}
                                  <span
                                    className={
                                      portion.status === 'voided' || portion.status === 'superseded'
                                        ? 'line-through text-[var(--dw-text-disabled)]'
                                        : undefined
                                    }
                                  >
                                    {labelAmount}
                                  </span>
                                  <ChevronRight className="w-3.5 h-3.5 text-[var(--dw-text-muted)]" />
                                </div>
                              </button>
                            );
                          }

                          return (
                            <div
                              key={`${portion.portionIndex}-${portion.entryId || 'unavail'}`}
                              className={`min-h-[44px] p-2.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] flex items-center justify-between gap-2 ${
                                !isManualSplit && portion.isCurrentEntry
                                  ? 'bg-[var(--dw-surface-muted)] border-[var(--dw-primary)]/40'
                                  : 'bg-[var(--dw-card)] opacity-75'
                              }`}
                            >
                              <div className="min-w-0">
                                <div className="font-semibold text-[var(--dw-text-primary)] truncate">
                                  {portion.title}
                                </div>
                                <div className="text-[11px] text-[var(--dw-text-muted)] truncate">
                                  {portion.available
                                    ? portionSubtitle
                                    : 'Unavailable — original sibling entry could not be resolved'}
                                </div>
                              </div>
                              <div className="flex items-center gap-1.5 shrink-0">
                                <span
                                  className={`font-mono tabular-nums font-semibold ${
                                    portion.status === 'voided' || portion.status === 'superseded'
                                      ? 'line-through text-[var(--dw-text-disabled)]'
                                      : 'text-[var(--dw-text-primary)]'
                                  }`}
                                >
                                  {labelAmount}
                                </span>
                                {!isManualSplit && portion.status === 'voided' && (
                                  <DaywellStatusBadge tone="error" showIcon={false} label="Voided" />
                                )}
                                {!isManualSplit && portion.status === 'superseded' && (
                                  <DaywellStatusBadge tone="neutral" showIcon={false} label="Superseded" />
                                )}
                                {!isManualSplit && portion.isCurrentEntry && (
                                  <DaywellStatusBadge tone="info" showIcon={false} label="Current" />
                                )}
                              {!portion.available && (
                                <DaywellStatusBadge
                                  tone="neutral"
                                  showIcon={false}
                                  label="Unavailable"
                                />
                              )}
                            </div>
                          </div>
                        );
                      })}
                    </div>

                    {inspectVm.splitGroup.hasUnavailableSiblings && (
                      <div className="text-[11px] text-[var(--dw-text-muted)]">
                        Some sibling entries in this split could not be resolved.
                      </div>
                    )}
                  </div>
                )}
              </div>
            )}

            {!inspectVm.isVoided &&
              !inspectVm.isLegacyReadOnly &&
              !inspectVm.canEdit &&
              inspectVm.editDisabledReason && (
                <DaywellStatusBanner tone="info" message={inspectVm.editDisabledReason} />
              )}

            {/* Section D — Contextual Actions (strictly presenter flags) */}
            <div className="flex flex-wrap items-center justify-end gap-2 pt-3 border-t border-[var(--dw-divider)]">
              {!inspectVm.isVoided ? (
                <>
                  {inspectVm.canOpenInPeopleBalances && onOpenPeopleBalances && (
                    <DaywellButton
                      label="Open in People & Balances"
                      variant="outlined"
                      size="compact"
                      leadingIcon={<Users className="w-3.5 h-3.5" />}
                      onClick={() => {
                        onClose();
                        onOpenPeopleBalances({
                          partyId: inspectVm.partyId,
                          debtId: inspectVm.debtId,
                        });
                      }}
                    />
                  )}
                  {inspectVm.canAssignPerson &&
                    onAssignDebtParty &&
                    inspectVm.assignableDebtIds[0] &&
                    debtById.get(inspectVm.assignableDebtIds[0]) && (
                      <DaywellButton
                        label="Assign Person"
                        variant="secondary"
                        size="compact"
                        leadingIcon={<UserPlus className="w-3.5 h-3.5" />}
                        onClick={() => {
                          const targetDebt = debtById.get(inspectVm.assignableDebtIds[0]);
                          if (targetDebt) openAssignModal(targetDebt);
                        }}
                      />
                    )}
                  {inspectVm.canSettle &&
                    onSettleDebt &&
                    inspectVm.settleableDebtIds[0] &&
                    debtById.get(inspectVm.settleableDebtIds[0]) && (
                      <DaywellButton
                        label="Settle"
                        variant="primary"
                        size="compact"
                        leadingIcon={<ArrowUpRight className="w-3.5 h-3.5" />}
                        onClick={() => {
                          const targetDebt = debtById.get(inspectVm.settleableDebtIds[0]);
                          if (targetDebt) openSettleModal(targetDebt);
                        }}
                      />
                    )}
                  {inspectVm.canEditDebtInfo &&
                    onUpdateDebtMetadata &&
                    inspectVm.editableDebtIds[0] &&
                    debtById.get(inspectVm.editableDebtIds[0]) && (
                      <DaywellButton
                        label="Edit Debt Information"
                        variant="outlined"
                        size="compact"
                        leadingIcon={<Edit3 className="w-3.5 h-3.5" />}
                        onClick={() => {
                          const targetDebt = debtById.get(inspectVm.editableDebtIds[0]);
                          if (targetDebt) openEditDebtModal(targetDebt);
                        }}
                      />
                    )}
                  {inspectVm.canRefund && onRefundExpense && (
                    <DaywellButton
                      label="Refund Expense"
                      variant="secondary"
                      size="compact"
                      leadingIcon={<CornerDownLeft className="w-3.5 h-3.5" />}
                      onClick={() => openRefundModal(inspectVm)}
                    />
                  )}
                  {inspectVm.canEdit && (
                    <DaywellButton
                      label="Edit / Replace"
                      variant="outlined"
                      size="compact"
                      leadingIcon={<Edit3 className="w-3.5 h-3.5" />}
                      onClick={() => handleCorrectAndReplace(inspectVm)}
                    />
                  )}
                  {inspectVm.canVoid && inspectEntry && (
                    <DaywellButton
                      label="Void Entry"
                      variant="destructive"
                      size="compact"
                      leadingIcon={<Ban className="w-3.5 h-3.5" />}
                      onClick={() =>
                        onRequestConfirm(
                          'Void Transaction?',
                          `Void "${inspectVm.title}"? This reverses its cash and report impact without deleting audit history.`,
                          'Void Entry',
                          'danger',
                          () => {
                            const res = onVoidEntry(inspectEntry.id, 'Voided by user');
                            if (res && !res.ok) {
                              setInspectError(res.error || 'Could not void transaction.');
                            } else {
                              onClose();
                            }
                          }
                        )
                      }
                    />
                  )}
                </>
              ) : inspectVm.canRestore && inspectEntry ? (
                <DaywellButton
                  label="Restore Entry"
                  variant="primary"
                  size="compact"
                  leadingIcon={<RotateCcw className="w-3.5 h-3.5" />}
                  onClick={() => {
                    const res = onRestoreEntry(inspectEntry.id);
                    if (res && !res.ok) {
                      setInspectError(res.error || 'Could not restore transaction.');
                    } else {
                      onClose();
                    }
                  }}
                />
              ) : inspectVm.restoreDisabledReason ? (
                <span className="text-xs text-[var(--dw-text-muted)]">
                  {inspectVm.restoreDisabledReason}
                </span>
              ) : null}
            </div>

            {/* Section E — Accounting Details (Collapsed by Default) */}
            <details className="rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] p-3 text-xs space-y-2">
              <summary className="cursor-pointer font-semibold text-[var(--dw-text-secondary)] hover:text-[var(--dw-text-primary)] select-none">
                Accounting details
              </summary>
              <div className="pt-2 space-y-2">
                <div className="text-[11px] text-[var(--dw-text-muted)] space-y-0.5">
                  <div>
                    Entry ID: <span className="font-mono">{inspectVm.entryId}</span> · Type:{' '}
                    {inspectVm.rawEntryType}
                  </div>
                  {(inspectVm.correctionLineageIds.length > 1 ||
                    inspectVm.supersededByEntryId) && (
                    <div>
                      Lineage:{' '}
                      <span className="font-mono">
                        {inspectVm.correctionLineageIds.join(' → ')}
                      </span>
                      {inspectVm.supersededByEntryId &&
                        ` (Superseded by ${inspectVm.supersededByEntryId})`}
                    </div>
                  )}
                </div>

                <div className="rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] divide-y divide-[var(--dw-divider)]">
                  {inspectVm.accountingLines.map((line) => (
                    <div
                      key={line.postingId}
                      className="p-2.5 flex items-center justify-between gap-2"
                    >
                      <div className="min-w-0">
                        <div className="font-medium text-[var(--dw-text-primary)] truncate">
                          {line.accountName}
                        </div>
                        <div className="text-[11px] text-[var(--dw-text-muted)]">
                          {line.direction.toUpperCase()}
                          {line.categoryName ? ` · ${line.categoryName}` : ''}
                          {line.isFeePosting ? ' · Fee' : ''}
                        </div>
                        {line.note && (
                          <div className="text-[11px] text-[var(--dw-text-secondary)] mt-0.5 break-words">
                            {line.note}
                          </div>
                        )}
                      </div>
                      <span className="font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                        {line.currencyCode === 'ETB'
                          ? formatBirr(line.amountCents)
                          : formatCurrencyCents(line.amountCents, line.currencyCode || '')}
                      </span>
                    </div>
                  ))}
                </div>
              </div>
            </details>
          </div>
        </div>
      )}

      {/* Expense Refund Modal */}
      {refundTargetEntry && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Record Expense Refund"
          className="fixed inset-0 z-50 bg-black/55 flex items-center justify-center p-4"
        >
          <form
            onSubmit={handleSubmitRefund}
            className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-3 text-xs shadow-xl"
          >
            <div className="flex items-start justify-between gap-3">
              <div>
                <h3 className="dw-type-title text-[var(--dw-text-primary)]">
                  Record Expense Refund
                </h3>
                <p className="text-[11px] text-[var(--dw-text-muted)] mt-0.5">
                  {refundTargetEntry.description} · Original date{' '}
                  {refundTargetEntry.occurrenceDate}
                </p>
              </div>
              <DaywellIconButton
                label="Close refund dialog"
                size="compact"
                tone="muted"
                onClick={() => setRefundTargetEntry(null)}
                icon={<X className="w-4 h-4" />}
              />
            </div>

            <DaywellStatusBanner
              tone="info"
              message={
                refundOriginalFeeCents > 0
                  ? `Maximum normal refund is principal only: ${formatBirr(refundMaxRemainingCents)} remaining (original principal ${formatBirr(refundOriginalPrincipalCents)}; ${formatBirr(refundOriginalFeeCents)} bank fee excluded).`
                  : `Remaining refundable principal: ${formatBirr(refundMaxRemainingCents)} of ${formatBirr(refundOriginalPrincipalCents)}.`
              }
            />

            {refundError && <DaywellStatusBanner tone="error" message={refundError} />}

            <div>
              <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                Refund To Account
              </label>
              <select
                value={refundAccId}
                onChange={(e) => setRefundAccId(e.target.value)}
                className="w-full min-h-[44px] sm:min-h-[38px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
              >
                {refundableEtbAccounts.map((a) => (
                  <option key={a.id} value={a.id}>
                    {a.name}
                  </option>
                ))}
              </select>
            </div>

            <div className="grid grid-cols-2 gap-3">
              <div>
                <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                  Refund Amount (ETB)
                </label>
                <input
                  type="number"
                  step="0.01"
                  value={refundAmtStr}
                  onChange={(e) => setRefundAmtStr(e.target.value)}
                  className="w-full min-h-[44px] sm:min-h-[38px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono tabular-nums"
                />
              </div>
              <div>
                <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                  Refund Date
                </label>
                <input
                  type="date"
                  value={refundDate}
                  min={refundTargetEntry.occurrenceDate}
                  onChange={(e) => setRefundDate(e.target.value)}
                  className="w-full min-h-[44px] sm:min-h-[38px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
                />
              </div>
            </div>

            <div className="flex justify-end gap-2 pt-2 border-t border-[var(--dw-divider)]">
              <DaywellButton
                label="Cancel"
                variant="text"
                size="compact"
                onClick={() => setRefundTargetEntry(null)}
              />
              <DaywellButton
                type="submit"
                label="Record Refund"
                variant="primary"
                size="compact"
              />
            </div>
          </form>
        </div>
      )}

      {/* Assign Person Modal */}
      {assignDebtTarget && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Assign Person"
          className="fixed inset-0 z-50 bg-black/55 flex items-center justify-center p-4"
        >
          <form
            onSubmit={handleSubmitAssign}
            className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-3 text-xs shadow-xl"
          >
            <div className="flex items-start justify-between gap-3">
              <div>
                <h3 className="dw-type-title text-[var(--dw-text-primary)]">Assign Person</h3>
                <p className="text-[11px] text-[var(--dw-text-muted)] mt-0.5">
                  {assignDebtTarget.description || 'Receivable'} ·{' '}
                  {formatBirr(assignDebtTarget.outstandingCents)}
                </p>
              </div>
              <DaywellIconButton
                label="Close assign person dialog"
                size="compact"
                tone="muted"
                onClick={() => setAssignDebtTarget(null)}
                icon={<X className="w-4 h-4" />}
              />
            </div>

            {assignError && <DaywellStatusBanner tone="error" message={assignError} />}

            <div>
              <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                Existing person
              </label>
              <select
                value={assignPartyId}
                onChange={(e) => setAssignPartyId(e.target.value)}
                className="w-full min-h-[44px] sm:min-h-[38px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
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
              <div>
                <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                  Or new person name
                </label>
                <input
                  type="text"
                  value={newAssignPartyName}
                  onChange={(e) => setNewAssignPartyName(e.target.value)}
                  placeholder="e.g. Abebe"
                  className="w-full min-h-[44px] sm:min-h-[38px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
                />
              </div>
            )}

            <div className="flex justify-end gap-2 pt-2 border-t border-[var(--dw-divider)]">
              <DaywellButton
                label="Cancel"
                variant="text"
                size="compact"
                onClick={() => setAssignDebtTarget(null)}
              />
              <DaywellButton type="submit" label="Save Person" variant="primary" size="compact" />
            </div>
          </form>
        </div>
      )}

      {/* Settle Debt Modal */}
      {settleDebtTarget && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Settle Debt"
          className="fixed inset-0 z-50 bg-black/55 flex items-center justify-center p-4"
        >
          <form
            onSubmit={handleSubmitSettle}
            className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-3 text-xs shadow-xl"
          >
            <div className="flex items-start justify-between gap-3">
              <div>
                <h3 className="dw-type-title text-[var(--dw-text-primary)]">
                  Settle {settleDebtTarget.debtType === 'receivable' ? 'Receivable' : 'Payable'}
                </h3>
                <p className="text-[11px] text-[var(--dw-text-muted)] mt-0.5">
                  Outstanding {formatBirr(settleDebtTarget.outstandingCents)}
                </p>
              </div>
              <DaywellIconButton
                label="Close settle debt dialog"
                size="compact"
                tone="muted"
                onClick={() => setSettleDebtTarget(null)}
                icon={<X className="w-4 h-4" />}
              />
            </div>

            {settleError && <DaywellStatusBanner tone="error" message={settleError} />}

            <div>
              <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                Cash / Bank Account
              </label>
              <select
                value={settleAccId}
                onChange={(e) => setSettleAccId(e.target.value)}
                className="w-full min-h-[44px] sm:min-h-[38px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
              >
                {liquidEtbAccounts.map((a) => (
                  <option key={a.id} value={a.id}>
                    {a.name}
                  </option>
                ))}
              </select>
            </div>

            <div className="grid grid-cols-3 gap-2">
              <div>
                <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                  Principal
                </label>
                <input
                  type="number"
                  step="0.01"
                  value={settlePrincipalStr}
                  onChange={(e) => setSettlePrincipalStr(e.target.value)}
                  className="w-full min-h-[44px] sm:min-h-[38px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
                />
              </div>
              <div>
                <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                  Interest
                </label>
                <input
                  type="number"
                  step="0.01"
                  value={settleInterestStr}
                  onChange={(e) => setSettleInterestStr(e.target.value)}
                  className="w-full min-h-[44px] sm:min-h-[38px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
                />
              </div>
              <div>
                <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                  Fee
                </label>
                <input
                  type="number"
                  step="0.01"
                  value={settleFeeStr}
                  onChange={(e) => setSettleFeeStr(e.target.value)}
                  className="w-full min-h-[44px] sm:min-h-[38px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
                />
              </div>
            </div>

            <div>
              <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                Settlement Date
              </label>
              <input
                type="date"
                value={settleDate}
                onChange={(e) => setSettleDate(e.target.value)}
                className="w-full min-h-[44px] sm:min-h-[38px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
              />
            </div>

            <div className="flex justify-end gap-2 pt-2 border-t border-[var(--dw-divider)]">
              <DaywellButton
                label="Cancel"
                variant="text"
                size="compact"
                onClick={() => setSettleDebtTarget(null)}
              />
              <DaywellButton
                type="submit"
                label="Post Settlement"
                variant="primary"
                size="compact"
              />
            </div>
          </form>
        </div>
      )}

      {/* Edit Debt Metadata Modal */}
      {editDebtTarget && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Edit Debt Information"
          className="fixed inset-0 z-50 bg-black/55 flex items-center justify-center p-4"
        >
          <form
            onSubmit={handleSubmitEditDebt}
            className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-3 text-xs shadow-xl"
          >
            <div className="flex items-start justify-between gap-3">
              <div>
                <h3 className="dw-type-title text-[var(--dw-text-primary)]">
                  Edit Debt Information
                </h3>
                <p className="text-[11px] text-[var(--dw-text-muted)] mt-0.5">
                  Updates description and due date without modifying ledger balances.
                </p>
              </div>
              <DaywellIconButton
                label="Close edit debt dialog"
                size="compact"
                tone="muted"
                onClick={() => setEditDebtTarget(null)}
                icon={<X className="w-4 h-4" />}
              />
            </div>

            {editDebtError && <DaywellStatusBanner tone="error" message={editDebtError} />}

            <div>
              <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                Description
              </label>
              <input
                type="text"
                value={editDebtDesc}
                onChange={(e) => setEditDebtDesc(e.target.value)}
                className="w-full min-h-[44px] sm:min-h-[38px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
              />
            </div>

            <div>
              <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                Due Date (optional)
              </label>
              <input
                type="date"
                value={editDebtDueDate}
                onChange={(e) => setEditDebtDueDate(e.target.value)}
                className="w-full min-h-[44px] sm:min-h-[38px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
              />
            </div>

            <div className="flex justify-end gap-2 pt-2 border-t border-[var(--dw-divider)]">
              <DaywellButton
                label="Cancel"
                variant="text"
                size="compact"
                onClick={() => setEditDebtTarget(null)}
              />
              <DaywellButton
                type="submit"
                label="Save Details"
                variant="primary"
                size="compact"
              />
            </div>
          </form>
        </div>
      )}

      {/* Stage 2E.2: Read-Only Manual Split Portion Inspection Dialog */}
      {inspectVm && inspectedPortionModel && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label={`Manual split portion ${inspectedPortionModel.portionNumber} of ${inspectedPortionModel.totalPortions}: ${inspectedPortionModel.title}`}
          className="fixed inset-0 z-50 bg-black/55 flex items-center justify-center p-4"
        >
          <div className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-4 shadow-xl max-h-[90vh] overflow-y-auto">
            <div className="flex items-start justify-between gap-3">
              <div className="min-w-0">
                <div className="flex flex-wrap items-center gap-1.5 mb-1">
                  <DaywellStatusBadge
                    tone="info"
                    showIcon={false}
                    label="Manual Split Allocation"
                  />
                  <DaywellStatusBadge
                    tone="neutral"
                    showIcon={false}
                    label={inspectedPortionModel.allocationTypeLabel}
                  />
                  {inspectedPortionModel.isSuperseded && (
                    <DaywellStatusBadge tone="neutral" showIcon={false} label="Superseded" />
                  )}
                  {!inspectedPortionModel.isSuperseded && inspectedPortionModel.isVoided && (
                    <DaywellStatusBadge tone="error" showIcon={false} label="Voided" />
                  )}
                </div>
                <h3 className="dw-type-title text-[var(--dw-text-primary)] break-words">
                  {inspectedPortionModel.title}
                </h3>
                <p className="text-xs text-[var(--dw-text-muted)] mt-0.5">
                  Portion {inspectedPortionModel.portionNumber} of{' '}
                  {inspectedPortionModel.totalPortions} · Allocation within manual split
                </p>
              </div>
              <DaywellIconButton
                label="Close portion detail"
                size="compact"
                tone="muted"
                onClick={() => {
                  if (initialInspectManualPortionIndex !== undefined && !enteredPortionFromParent) {
                    onClose();
                  } else {
                    setInspectedManualPortionIndex(null);
                  }
                }}
                icon={<X className="w-4 h-4" />}
              />
            </div>

            <div className="p-3.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] flex items-center justify-between gap-3">
              <div>
                <div className="text-[11px] uppercase tracking-wider font-semibold text-[var(--dw-text-muted)]">
                  Allocated amount
                </div>
                <div className="text-xs text-[var(--dw-text-secondary)] mt-0.5">
                  Portion of {formatVmCents(inspectVm, inspectedPortionModel.parentTotalOutflowCents)}{' '}
                  parent transaction
                </div>
              </div>
              <div
                className={`text-lg font-bold font-mono tabular-nums ${
                  inspectedPortionModel.isVoided || inspectedPortionModel.isSuperseded
                    ? 'text-[var(--dw-text-disabled)] line-through'
                    : 'text-[var(--dw-on-expense-container)]'
                }`}
              >
                {formatVmCents(inspectVm, inspectedPortionModel.portionAmountCents)}
              </div>
            </div>

            <DaywellStatusBanner
              tone="info"
              title="Allocation Within Parent Transaction"
              message={`This ${formatVmCents(
                inspectVm,
                inspectedPortionModel.portionAmountCents
              )} portion is an allocation inside "${
                inspectedPortionModel.parentTitle
              }" (${formatVmCents(
                inspectVm,
                inspectedPortionModel.parentTotalOutflowCents
              )} total), not a separate ledger entry. Edits, refunds, settlements, and voids apply on the parent transaction.`}
            />

            <div className="p-3.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] space-y-2 text-xs">
              <div className="text-[11px] uppercase tracking-wider font-semibold text-[var(--dw-text-muted)]">
                Allocation details
              </div>
              <div className="flex items-center justify-between gap-2">
                <span className="text-[var(--dw-text-muted)]">Allocation type</span>
                <span className="font-semibold text-[var(--dw-text-primary)]">
                  {inspectedPortionModel.allocationTypeLabel}
                </span>
              </div>

              {inspectedPortionModel.allocationKind === 'personal_expense' && (
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[var(--dw-text-muted)]">Category</span>
                  <span className="font-semibold text-[var(--dw-text-primary)]">
                    {inspectedPortionModel.categoryName || 'Not specified'}
                  </span>
                </div>
              )}

              {inspectedPortionModel.allocationKind === 'receivable' && (
                <>
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-[var(--dw-text-muted)]">Person</span>
                    <span className="font-semibold text-[var(--dw-text-primary)]">
                      {inspectedPortionModel.personDisplayLabel || 'Unassigned (To Identify)'}
                    </span>
                  </div>
                  {inspectedPortionModel.debtStatus && (
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[var(--dw-text-muted)]">Debt status</span>
                      <span className="font-semibold text-[var(--dw-text-primary)]">
                        {inspectedPortionModel.debtStatus === 'written_off'
                          ? 'Written Off'
                          : inspectedPortionModel.debtStatus === 'settled'
                            ? 'Settled'
                            : inspectedPortionModel.debtStatus === 'voided'
                              ? 'Voided'
                              : 'Active'}
                      </span>
                    </div>
                  )}
                  {inspectedPortionModel.debtOutstandingCents !== undefined && (
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[var(--dw-text-muted)]">Outstanding balance</span>
                      <span className="font-semibold font-mono tabular-nums text-[var(--dw-text-primary)]">
                        {formatVmCents(inspectVm, inspectedPortionModel.debtOutstandingCents)}
                      </span>
                    </div>
                  )}
                  {inspectedPortionModel.debtDueDate && (
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[var(--dw-text-muted)]">Due date</span>
                      <span className="font-semibold text-[var(--dw-text-primary)]">
                        {formatDualDateLabel(inspectedPortionModel.debtDueDate)}
                      </span>
                    </div>
                  )}
                </>
              )}

              {inspectedPortionModel.description && (
                <div className="flex items-start justify-between gap-2 pt-1 border-t border-[var(--dw-divider)]">
                  <span className="text-[var(--dw-text-muted)] shrink-0">Description</span>
                  <span className="text-[var(--dw-text-primary)] text-right break-words">
                    {inspectedPortionModel.description}
                  </span>
                </div>
              )}
            </div>

            <div className="p-3.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] space-y-2 text-xs">
              <div className="text-[11px] uppercase tracking-wider font-semibold text-[var(--dw-text-muted)]">
                Parent manual split transaction
              </div>
              <div className="flex items-start justify-between gap-2">
                <span className="text-[var(--dw-text-muted)] shrink-0">Parent transaction</span>
                <span className="font-semibold text-[var(--dw-text-primary)] text-right break-words">
                  {inspectedPortionModel.parentTitle}
                </span>
              </div>
              <div className="flex items-center justify-between gap-2">
                <span className="text-[var(--dw-text-muted)]">Date</span>
                <span className="font-semibold text-[var(--dw-text-primary)]">
                  {formatDualDateLabel(inspectedPortionModel.parentOccurrenceDate)}
                </span>
              </div>
              <div className="flex items-center justify-between gap-2">
                <span className="text-[var(--dw-text-muted)]">Parent total</span>
                <span className="font-semibold font-mono tabular-nums text-[var(--dw-text-primary)]">
                  {formatVmCents(inspectVm, inspectedPortionModel.parentTotalOutflowCents)}
                </span>
              </div>
              {inspectedPortionModel.parentFeeCents > 0 && !inspectedPortionModel.isMixedCurrency && (
                <div className="flex items-start justify-between gap-2">
                  <span className="text-[var(--dw-text-muted)] shrink-0">
                    Parent transaction fee
                  </span>
                  <span className="font-semibold font-mono tabular-nums text-[var(--dw-text-primary)] text-right">
                    {formatVmCents(inspectVm, inspectedPortionModel.parentFeeCents)}
                    {inspectedPortionModel.parentFeeCategoryName
                      ? ` (${inspectedPortionModel.parentFeeCategoryName})`
                      : ''}
                    {' · Applied on parent'}
                  </span>
                </div>
              )}
              {inspectedPortionModel.parentAccountLabel && (
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[var(--dw-text-muted)]">Paid from</span>
                  <span className="font-semibold text-[var(--dw-text-primary)] text-right">
                    {inspectedPortionModel.parentAccountLabel}
                  </span>
                </div>
              )}
              {inspectedPortionModel.parentDescription && (
                <div className="flex items-start justify-between gap-2 pt-1 border-t border-[var(--dw-divider)]">
                  <span className="text-[var(--dw-text-muted)] shrink-0">Parent description</span>
                  <span className="text-[var(--dw-text-secondary)] text-right break-words">
                    {inspectedPortionModel.parentDescription}
                  </span>
                </div>
              )}
            </div>

            {inspectedPortionModel.siblingPortions.length > 1 && (
              <div className="p-3.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] space-y-2 text-xs">
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[11px] uppercase tracking-wider font-semibold text-[var(--dw-text-muted)]">
                    Other portions in this split ({inspectedPortionModel.siblingPortions.length})
                  </span>
                  <span className="font-mono tabular-nums text-[var(--dw-text-muted)]">
                    Total {formatVmCents(inspectVm, inspectedPortionModel.parentTotalOutflowCents)}
                  </span>
                </div>
                <div className="space-y-1.5">
                  {inspectedPortionModel.siblingPortions.map((sib) => {
                    const isViewing = sib.portionIndex === inspectedPortionModel.portionIndex;
                    const sibAmount = formatVmCents(inspectVm, sib.principalCents);
                    const sibMeta = [
                      sib.typeLabel,
                      sib.categoryName,
                      sib.partyName,
                      sib.isUnassignedReceivable ? 'Unassigned' : undefined,
                    ]
                      .filter(Boolean)
                      .join(' · ');
                    return (
                      <button
                        key={`sib-${sib.portionIndex}`}
                        type="button"
                        disabled={isViewing || !sib.available}
                        onClick={() => setInspectedManualPortionIndex(sib.portionIndex)}
                        className={`min-h-[44px] w-full text-left p-2.5 rounded-[var(--dw-radius-sm)] border flex items-center justify-between gap-2 transition-colors ${
                          isViewing
                            ? 'bg-[var(--dw-surface-muted)] border-[var(--dw-primary)]/40 cursor-default'
                            : 'bg-[var(--dw-card)] border-[var(--dw-border)] hover:bg-[var(--dw-surface-muted)] cursor-pointer'
                        }`}
                      >
                        <div className="min-w-0">
                          <div className="font-semibold text-[var(--dw-text-primary)] truncate">
                            {sib.title}
                          </div>
                          <div className="text-[11px] text-[var(--dw-text-muted)] truncate">
                            {sibMeta}
                          </div>
                        </div>
                        <div className="flex items-center gap-1.5 shrink-0">
                          <span className="font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                            {sibAmount}
                          </span>
                          {isViewing ? (
                            <DaywellStatusBadge tone="info" showIcon={false} label="Viewing" />
                          ) : (
                            <ChevronRight className="w-3.5 h-3.5 text-[var(--dw-text-muted)]" />
                          )}
                        </div>
                      </button>
                    );
                  })}
                </div>
              </div>
            )}

            <div className="flex flex-wrap items-center justify-between gap-2 pt-2 border-t border-[var(--dw-divider)]">
              {inspectedPortionModel.canOpenInPeopleBalances && onOpenPeopleBalances ? (
                <DaywellButton
                  label="Open in People & Balances"
                  variant="outlined"
                  size="compact"
                  leadingIcon={<Users className="w-3.5 h-3.5" />}
                  onClick={() => {
                    onClose();
                    onOpenPeopleBalances({
                      partyId: inspectedPortionModel.partyId,
                      debtId: inspectedPortionModel.debtId,
                    });
                  }}
                />
              ) : (
                <span />
              )}
              <DaywellButton
                label="Back to Parent Transaction"
                variant="outlined"
                size="compact"
                leadingIcon={<ArrowLeft className="w-3.5 h-3.5" />}
                onClick={() => {
                  setEnteredPortionFromParent(false);
                  setInspectedManualPortionIndex(null);
                }}
              />
            </div>
          </div>
        </div>
      )}
    </>
  );
}
