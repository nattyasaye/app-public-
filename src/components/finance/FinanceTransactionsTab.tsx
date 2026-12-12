import React, { useEffect, useMemo, useState } from 'react';
import {
  ArrowUpRight,
  Ban,
  ChevronDown,
  ChevronRight,
  CornerDownLeft,
  Edit3,
  MessageSquareText,
  Plus,
  ReceiptText,
  RotateCcw,
  SlidersHorizontal,
  UserPlus,
  Users,
  X,
} from 'lucide-react';
import {
  collectUnambiguousHistoricalPostingNote,
} from '../../domain/doubleEntryFinance';
import {
  Account,
  Debt,
  findCategoryByIdOrAlias,
  formatCurrencyCents,
  getAccountSubType,
  isActiveVerifiedEtbAccount,
  JournalEntry,
  normalizeCurrencyCode,
  Party,
  Posting,
  resolveCategoryDisplayName,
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
import {
  createEmptyDailyRhythmDay,
  DailyRhythmDayRecord,
} from '../../domain/dailyRhythm';
import { inspectDailyRhythmFinanceDay } from '../../domain/dailyRhythmWorkflows';
import { FinanceSmsDraft } from '../../domain/financeSms';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from '../../domain/sharedFoundation';
import {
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
import { DailyFinanceCloseCard } from '../daily-rhythm';
import {
  DaywellButton,
  DaywellCard,
  DaywellEmptyState,
  DaywellIconButton,
  DaywellSearchField,
  DaywellStatusBadge,
  DaywellStatusBanner,
} from '../ui';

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
  requestedShowVoidedNonce?: number;
  initialInspectEntryId?: string;
}

type EverydayFilter = 'all' | 'expense' | 'income' | 'transfer';

function formatVmCents(vm: UnifiedTransactionViewModel, cents: number): string {
  if (vm.isEtb) return formatBirr(cents);
  return formatCurrencyCents(cents, vm.currencyCode || '');
}

function formatVmSignedAmount(vm: UnifiedTransactionViewModel): string {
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

function amountToneClass(vm: UnifiedTransactionViewModel): string {
  if (vm.isVoided || vm.isSuperseded) {
    return 'text-[var(--dw-text-disabled)] line-through';
  }
  if (vm.direction === 'inflow') return 'text-[var(--dw-on-income-container)]';
  if (vm.direction === 'outflow') return 'text-[var(--dw-on-expense-container)]';
  if (vm.direction === 'internal_transfer') return 'text-[var(--dw-on-transfer-container)]';
  return 'text-[var(--dw-text-secondary)]';
}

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

function matchesTypeFilter(vm: UnifiedTransactionViewModel, typeFilter: string): boolean {
  if (typeFilter === 'all') return true;
  if (typeFilter === 'sms_split') return vm.isSplitPortion && vm.isSmsDerived;
  return vm.rawEntryType === typeFilter;
}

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
  requestedShowVoidedNonce,
  initialInspectEntryId,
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
  const [inspectEntryId, setInspectEntryId] = useState<string | null>(
    initialInspectEntryId ?? null
  );
  const [inspectError, setInspectError] = useState<string | null>(null);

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

  const accountById = useMemo(() => new Map(accounts.map((a) => [a.id, a])), [accounts]);
  const entryById = useMemo(() => new Map(entries.map((e) => [e.id, e])), [entries]);
  const debtById = useMemo(() => new Map(debts.map((d) => [d.id, d])), [debts]);
  const activeParties = useMemo(() => parties.filter((p) => !p.isArchived), [parties]);

  const userEtbAccounts = useMemo(
    () => accounts.filter((a) => !a.isSystem && normalizeCurrencyCode(a.currencyCode) === 'ETB'),
    [accounts]
  );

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

  const vmById = useMemo(
    () => new Map(viewModels.map((vm) => [vm.entryId, vm])),
    [viewModels]
  );

  const financeDaySummary = useMemo(
    () => inspectDailyRhythmFinanceDay({ entries }),
    [entries]
  );

  const filteredViewModels = useMemo(() => {
    const today = CalendarDate.today();
    const todayIso = today.toIsoString();
    const weekStartIso = today.subtractDays(today.weekday - 1).toIsoString();
    const weekEndIso = today.addDays(7 - today.weekday).toIsoString();
    const monthStartIso = today.startOfGregorianMonth.toIsoString();
    const monthEndIso = today.endOfGregorianMonth.toIsoString();
    const q = query.trim().toLowerCase();

    return [...viewModels]
      .sort((a, b) => {
        if (a.occurrenceDate !== b.occurrenceDate) {
          return b.occurrenceDate.localeCompare(a.occurrenceDate);
        }
        return (b.createdAt || '').localeCompare(a.createdAt || '');
      })
      .filter((vm) => {
        if (!showVoided && vm.isVoided) return false;
        if (!matchesTypeFilter(vm, typeFilter)) return false;
        if (!matchesEverydayFilter(vm, everydayFilter)) return false;

        if (datePreset === 'today' && vm.occurrenceDate !== todayIso) return false;
        if (
          datePreset === 'week' &&
          (vm.occurrenceDate < weekStartIso || vm.occurrenceDate > weekEndIso)
        ) {
          return false;
        }
        if (
          datePreset === 'month' &&
          (vm.occurrenceDate < monthStartIso || vm.occurrenceDate > monthEndIso)
        ) {
          return false;
        }
        if (datePreset === 'custom') {
          if (customStart && vm.occurrenceDate < customStart) return false;
          if (customEnd && vm.occurrenceDate > customEnd) return false;
        }

        if (accountFilter !== 'all') {
          const entryPostings = postingsByEntry.get(vm.entryId) || [];
          const hasAcc =
            vm.involvedAccounts.some((a) => a.id === accountFilter) ||
            entryPostings.some((p) => p.accountId === accountFilter);
          if (!hasAcc) return false;
        }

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
    viewModels,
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

  const etbFilteredVms = useMemo(
    () => filteredViewModels.filter((vm) => vm.isEtb),
    [filteredViewModels]
  );

  const legacyFilteredVms = useMemo(
    () => filteredViewModels.filter((vm) => !vm.isEtb),
    [filteredViewModels]
  );

  const activeAdvancedFilterCount =
    (typeFilter !== 'all' ? 1 : 0) +
    (accountFilter !== 'all' ? 1 : 0) +
    (datePreset !== 'all' ? 1 : 0) +
    (showVoided ? 1 : 0);

  const openInspectModal = (entryId: string) => {
    setInspectError(null);
    setInspectEntryId(entryId);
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
      setInspectEntryId(null);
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
    setInspectEntryId(null);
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
    setInspectEntryId(null);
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

  const inspectVm = inspectEntryId ? vmById.get(inspectEntryId) ?? null : null;
  const inspectEntry = inspectEntryId ? entryById.get(inspectEntryId) ?? null : null;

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
                <option value="split_expense">Split Expense</option>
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

      {/* Transactions List (ETB) */}
      <DaywellCard
        padding="none"
        radius="lg"
        className="divide-y divide-[var(--dw-divider)] overflow-hidden"
      >
        {etbFilteredVms.length === 0 ? (
          <DaywellEmptyState
            icon={<ReceiptText className="w-8 h-8" />}
            message="No matching transactions"
            subtitle="Record an expense, income, or transfer to see it here."
          />
        ) : (
          etbFilteredVms.map((vm) => {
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
      {legacyFilteredVms.length > 0 && (
        <DaywellCard padding="lg" radius="lg" className="space-y-3">
          <button
            type="button"
            onClick={() => setShowLegacyEntries((v) => !v)}
            aria-expanded={showLegacyEntries}
            className="min-h-[44px] w-full flex items-center justify-between gap-2 text-left cursor-pointer"
          >
            <div>
              <h3 className="text-sm font-semibold text-[var(--dw-text-primary)]">
                Legacy Non-ETB Entries ({legacyFilteredVms.length}) · Read-Only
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
              {legacyFilteredVms.map((vm) => {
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

      {/* Unified Transaction Detail Modal (Sections A–E) */}
      {inspectVm && (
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
                onClick={() => setInspectEntryId(null)}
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
                      {inspectVm.smsContext.transactionDateIso && (
                        <span className="text-[var(--dw-text-muted)]">
                          {formatDualDateLabel(inspectVm.smsContext.transactionDateIso)}
                        </span>
                      )}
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

                    <div className="space-y-1.5">
                      {inspectVm.splitGroup.portions.map((portion) => {
                        const isNavigable =
                          portion.available &&
                          Boolean(portion.entryId) &&
                          !portion.isCurrentEntry;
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

                        if (isNavigable) {
                          return (
                            <button
                              key={`${portion.portionIndex}-${portion.entryId}`}
                              type="button"
                              onClick={() => openInspectModal(portion.entryId!)}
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
                                <span>{labelAmount}</span>
                                <ChevronRight className="w-3.5 h-3.5 text-[var(--dw-text-muted)]" />
                              </div>
                            </button>
                          );
                        }

                        return (
                          <div
                            key={`${portion.portionIndex}-${portion.entryId || 'unavail'}`}
                            className={`min-h-[44px] p-2.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] flex items-center justify-between gap-2 ${
                              portion.isCurrentEntry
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
                              <span className="font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                                {labelAmount}
                              </span>
                              {portion.isCurrentEntry && (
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

            {!inspectVm.isVoided && !inspectVm.isLegacyReadOnly && !inspectVm.canEdit && inspectVm.editDisabledReason && (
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
                        setInspectEntryId(null);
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
                              setInspectEntryId(null);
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
                      setInspectEntryId(null);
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
    </div>
  );
}
