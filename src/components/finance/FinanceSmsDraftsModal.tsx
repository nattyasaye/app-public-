import React, { useEffect, useMemo, useState } from 'react';
import {
  AlertTriangle,
  ArrowRight,
  Check,
  ChevronDown,
  ChevronRight,
  Edit3,
  Link2,
  MessageSquareText,
  Plus,
  RotateCcw,
  Split,
  Trash2,
  Upload,
  X,
} from 'lucide-react';
import {
  Account,
  Debt,
  getAccountSubType,
  isActiveVerifiedEtbAccount,
  SettlementAllocation,
  SharedCommitment,
  SharedCommitmentSettlement,
  SimpleTransaction,
  TransactionCategory,
} from '../../domain/financeV7Engine';
import { formatBirr } from '../../domain/financialEngine';
import {
  classifyAllJournalEntries,
  DEFAULT_EXPENSE_CATEGORIES,
  isEtbCurrency,
  JournalEntry,
  Party,
  Posting,
} from '../../domain/doubleEntryFinance';
import {
  formatDraftSignedAmount,
  presentSmsDrafts,
  resolveApprovedSmsDrafts,
  UnifiedApprovedSmsPortionResolution,
  UnifiedApprovedSmsResolution,
  UnifiedSmsDraftViewModel,
} from '../../domain/unifiedTransactionPresenter';
import {
  amountToneClass,
  FinanceTransactionDetailModal,
  formatVmCents,
  formatVmSignedAmount,
} from './FinanceTransactionDetailModal';
import { ComposerKind, FinanceComposerPrefill, formatDualDateLabel } from './financeV7Types';
import { CalendarDate } from '../../domain/date';
import {
  addSmsSplitPortion,
  baseSuggestedTypeForClassification,
  buildConciseDraftHeadline,
  buildDefaultDraftDescription,
  effectiveDraftFeeCents,
  effectiveDraftOutflowCents,
  effectiveDraftPrincipalCents,
  effectiveSmsDraftClassification,
  ensureDefaultSplitFeeAssignment,
  FinanceSmsDraft,
  getAllowedSmsClassificationsForDirection,
  getApprovedSmsEntryIds,
  initializeSmsSplitAllocations,
  isClassificationAllowedForDirection,
  isSmsDebtClassification,
  isSmsNewDebtClassification,
  isSmsSettlementClassification,
  parseSmsAmountToCents,
  recalculateSplitPortionsOnAmountEdit,
  removeSmsSplitPortion,
  resolveDefaultDraftOccurrenceDate,
  resolveDraftDateSource,
  resolveFeeIncludedBaseCents,
  resolveReviewedFeeAndPrincipal,
  shouldInitialFeeIncludedInSmsAmount,
  SMS_APPROVAL_CLASSIFICATION_LABELS,
  SMS_FEE_DEFAULT_CATEGORY_ID,
  SMS_PROVIDER_LABELS,
  SmsApprovalClassification,
  SmsApprovedClassification,
  SmsDraftStatus,
  SmsImportBatchSummary,
  SmsProvider,
  SmsSplitAllocation,
  SmsSplitAllocationType,
  totalDraftFeesCents,
  validateSmsSplitAllocations,
} from '../../domain/financeSms';
import { CreatePartyOptions } from './financeV7Types';
import { PersonFormModal } from './PeopleBalancesModals';
import {
  buildMatchedPendingTransferPairs,
  classifySmsDraftReviewIssues,
  findMatchedApprovedTransferCounterpart,
  MatchedPendingTransferPair,
  resolveSafeDraftAccountSelection,
  resolveSafeTransferDestinationSelection,
  resolveTransferDestinationOnSourceChange,
  SmsDraftReviewSeverity,
} from '../../domain/financeReconciliation';
import { SHARED_DESIGN_TOKENS } from '../../domain/sharedFoundation';
import { splitSmsBatchInput } from '../../services/financeSmsService';
import {
  DaywellButton,
  DaywellCard,
  DaywellEmptyState,
  DaywellIconButton,
  DaywellStatusBadge,
  DaywellStatusBanner,
  DaywellStatusTone,
} from '../ui';

type DraftFilterTab = 'needs_review' | 'unrecognized' | 'approved' | 'dismissed';

const STAGE3B4A_CHOICE_LABELS: Record<SmsApprovedClassification, string> = {
  expense: 'Ordinary expense',
  income: 'Ordinary income',
  transfer: 'Transfer',
  lend: 'Lend money',
  borrow: 'Borrow money',
  repay_debt: 'Pay back debt',
  collect_repayment: 'Collect repayment',
};

interface SplitRowDraft {
  id: string;
  type: SmsSplitAllocationType;
  amountInput: string;
  occurrenceDate: string;
  categoryId: string;
  partyId: string;
  dueDate: string;
  destinationAccountId: string;
  description: string;
  feeAssigned: boolean;
}

interface DraftEditState {
  sourceUpdatedAt: string;
  finalClassification: SmsApprovalClassification;
  finalType: 'expense' | 'income' | 'transfer' | '';
  accountId: string;
  destinationAccountId: string;
  categoryId: string;
  partyId: string;
  debtId: string;
  dueDate: string;
  feeInput: string;
  feeIncludedInSmsAmount: boolean;
  feeCategoryId: string;
  occurrenceDate: string;
  description: string;
  payee: string;
  splitEnabled: boolean;
  finalPortionManualOverride: boolean;
  splitRows: SplitRowDraft[];
}

interface InModalBannerState {
  tone: 'success' | 'info' | 'warning';
  message: string;
  undoDraftId?: string;
  counterpartIgnoreDraftId?: string;
  counterpartIgnoreLabel?: string;
}

export interface FinanceSmsDraftsModalProps {
  isOpen: boolean;
  drafts: FinanceSmsDraft[];
  accounts: Account[];
  categories: TransactionCategory[];
  parties?: Party[];
  entries?: JournalEntry[];
  postings?: Posting[];
  debts?: Debt[];
  allocations?: SettlementAllocation[];
  commitments?: SharedCommitment[];
  commitmentSettlements?: SharedCommitmentSettlement[];
  simpleTransactions?: SimpleTransaction[];
  onClose: () => void;
  onCreateParty?: (name: string, options?: CreatePartyOptions) => Party;
  onOpenComposer?: (
    kind: ComposerKind,
    correctedFromEntryId?: string,
    prefill?: Omit<FinanceComposerPrefill, 'nonce' | 'kind' | 'correctedFromEntryId'>
  ) => void;
  onVoidEntry?: (entryId: string, reason: string) => { ok: boolean; error?: string } | void;
  onRestoreEntry?: (entryId: string) => { ok: boolean; error?: string } | void;
  onRefundExpense?: (payload: {
    originalEntryId: string;
    refundAccountId: string;
    refundCents: number;
    refundDateIso: string;
  }) => { ok: boolean; error?: string };
  onOpenPeopleBalances?: (focus?: { partyId?: string; debtId?: string }) => void;
  onAssignDebtParty?: (debtId: string, partyId: string) => { ok: boolean; error?: string };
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
  onRequestConfirm?: (
    title: string,
    message: string,
    confirmLabel: string,
    tone: 'danger' | 'primary',
    onConfirm: () => void
  ) => void;
  onImportMessages: (payload: {
    rawMessages: string[];
    providerHint?: SmsProvider;
  }) => SmsImportBatchSummary;
  onUpdateDraftReview: (payload: {
    draftId: string;
    suggestedType?: 'expense' | 'income' | 'transfer' | 'unknown';
    reviewedClassification?: SmsApprovalClassification;
    clearReviewedClassification?: boolean;
    reviewedPartyId?: string;
    clearReviewedPartyId?: boolean;
    reviewedDebtId?: string;
    clearReviewedDebtId?: boolean;
    reviewedDueDate?: string;
    clearReviewedDueDate?: boolean;
    suggestedAccountId?: string;
    clearSuggestedAccountId?: boolean;
    suggestedCategoryId?: string;
    clearSuggestedCategoryId?: boolean;
    reviewedPrincipalCents?: number;
    clearReviewedPrincipalCents?: boolean;
    reviewedFeeCents?: number;
    clearReviewedFeeCents?: boolean;
    reviewedDestinationAccountId?: string;
    clearReviewedDestinationAccountId?: boolean;
    reviewedFeeCategoryId?: string;
    clearReviewedFeeCategoryId?: boolean;
    reviewedOccurrenceDate?: string;
    clearReviewedOccurrenceDate?: boolean;
    reviewedDescription?: string;
    clearReviewedDescription?: boolean;
    reviewedPayee?: string;
    clearReviewedPayee?: boolean;
    reviewedSplitAllocations?: SmsSplitAllocation[];
    clearReviewedSplitAllocations?: boolean;
  }) => { ok: boolean; error?: string };
  onDismissDraft: (draftId: string) => { ok: boolean; error?: string };
  onRestoreDraft?: (draftId: string) => { ok: boolean; error?: string };
  onApproveDraft: (payload: {
    draftId: string;
    finalType?: 'expense' | 'income' | 'transfer';
    finalClassification?: SmsApprovedClassification;
    accountId: string;
    destinationAccountId?: string;
    categoryId?: string;
    feeCategoryId?: string;
    partyId?: string;
    debtId?: string;
    dueDate?: string;
    principalCentsOverride?: number;
    feeCentsOverride?: number;
    splitAllocations?: SmsSplitAllocation[];
    occurrenceDate: string;
    description: string;
    payee?: string;
  }) => { ok: boolean; error?: string };
  initialEditingDraftId?: string;
  initialSplitEnabled?: boolean;
  initialFilterTab?: DraftFilterTab;
  initialInspectEntryId?: string | null;
  initialInspectDraftId?: string | null;
}

function statusBadgeMeta(status: SmsDraftStatus): { label: string; tone: DaywellStatusTone } {
  switch (status) {
    case 'needs_review':
      return { label: 'Pending · Not in balances', tone: 'warning' };
    case 'approved':
      return { label: 'Approved', tone: 'success' };
    case 'dismissed':
      return { label: 'Ignored · Not in balances', tone: 'neutral' };
    case 'unrecognized':
    default:
      return { label: 'Notice · Not in balances', tone: 'info' };
  }
}

function draftAmountToneClass(vm: UnifiedSmsDraftViewModel): string {
  if (vm.direction === 'inflow') return 'text-[var(--dw-on-income-container)]';
  if (vm.direction === 'outflow') return 'text-[var(--dw-on-expense-container)]';
  if (vm.direction === 'internal_transfer') return 'text-[var(--dw-on-transfer-container)]';
  return 'text-[var(--dw-text-secondary)]';
}

function draftDirectionHeadline(vm: UnifiedSmsDraftViewModel): string {
  if (vm.lifecycleStatus === 'notice' || vm.isNonLedgerNotice) return 'Non-ledger notice';
  if (vm.direction === 'inflow') return 'Money In';
  if (vm.direction === 'outflow') return 'Money Out';
  if (vm.direction === 'internal_transfer') return 'Account Transfer';
  return 'Pending Review';
}

function draftAccentBorderClass(status: SmsDraftStatus): string {
  switch (status) {
    case 'needs_review':
      return 'border-l-4 border-l-[var(--dw-warning)]';
    case 'unrecognized':
      return 'border-l-4 border-l-[var(--dw-info)]';
    case 'dismissed':
      return 'border-l-4 border-l-[var(--dw-border)] opacity-85';
    case 'approved':
    default:
      return '';
  }
}

function severityBadgeMeta(severity: SmsDraftReviewSeverity): {
  label: string;
  tone: DaywellStatusTone;
} {
  switch (severity) {
    case 'action_required':
      return { label: 'Needs attention', tone: 'warning' };
    case 'duplicate_or_pair':
      return { label: 'Possible duplicate', tone: 'warning' };
    case 'warning':
      return { label: 'Check total', tone: 'warning' };
    case 'info':
      return { label: 'Est. date', tone: 'info' };
    case 'ready':
    default:
      return { label: 'Ready', tone: 'success' };
  }
}

export function FinanceSmsDraftsModal({
  isOpen,
  drafts,
  accounts,
  categories,
  parties = [],
  entries,
  postings,
  debts = [],
  allocations = [],
  commitments = [],
  commitmentSettlements = [],
  simpleTransactions = [],
  onClose,
  onCreateParty,
  onOpenComposer,
  onVoidEntry,
  onRestoreEntry,
  onRefundExpense,
  onOpenPeopleBalances,
  onAssignDebtParty,
  onSettleDebt,
  onUpdateDebtMetadata,
  onRequestConfirm,
  onImportMessages,
  onUpdateDraftReview,
  onDismissDraft,
  onRestoreDraft,
  onApproveDraft,
  initialEditingDraftId,
  initialSplitEnabled = false,
  initialFilterTab,
  initialInspectEntryId = null,
  initialInspectDraftId = null,
}: FinanceSmsDraftsModalProps) {
  const [filterTab, setFilterTab] = useState<DraftFilterTab>(
    initialFilterTab ?? 'needs_review'
  );
  const [importOpen, setImportOpen] = useState(false);
  const [pasteInput, setPasteInput] = useState('');
  const [providerHint, setProviderHint] = useState<'auto' | SmsProvider>('auto');
  const [importSummary, setImportSummary] = useState<SmsImportBatchSummary | null>(null);
  const [errorByDraftId, setErrorByDraftId] = useState<Record<string, string>>({});
  const [globalError, setGlobalError] = useState<string | null>(null);
  const [actionBanner, setActionBanner] = useState<InModalBannerState | null>(null);
  const [editingDraftId, setEditingDraftId] = useState<string | null>(initialEditingDraftId ?? null);
  const [workingEdit, setWorkingEdit] = useState<DraftEditState | null>(null);
  const [confirmDuplicateDraftId, setConfirmDuplicateDraftId] = useState<string | null>(null);
  const [newPersonByRowId, setNewPersonByRowId] = useState<Record<string, string>>({});
  const [personModalOpen, setPersonModalOpen] = useState(false);
  const [inspectEntryId, setInspectEntryId] = useState<string | null>(initialInspectEntryId);
  const [inspectDraftId, setInspectDraftId] = useState<string | null>(initialInspectDraftId);

  const activeParties = useMemo(
    () => parties.filter((p) => !p.isArchived),
    [parties]
  );

  const activeEtbAccounts = useMemo(
    () => accounts.filter((a) => isActiveVerifiedEtbAccount(a)),
    [accounts]
  );

  const accountNameById = useMemo(
    () => new Map(accounts.map((a) => [a.id, a.name])),
    [accounts]
  );

  const spendableAccounts = useMemo(
    () =>
      activeEtbAccounts.filter((a) => {
        const sub = getAccountSubType(a);
        return (
          (a.type === 'asset' && sub !== 'savings_vault' && sub !== 'receivable') ||
          (a.type === 'liability' && sub === 'credit_card')
        );
      }),
    [activeEtbAccounts]
  );

  const transferableAccounts = useMemo(
    () =>
      activeEtbAccounts.filter((a) => {
        const sub = getAccountSubType(a);
        return (
          (a.type === 'asset' && sub !== 'receivable') ||
          (a.type === 'liability' && sub === 'credit_card')
        );
      }),
    [activeEtbAccounts]
  );

  const expenseCategories = useMemo(
    () => categories.filter((c) => c.type === 'expense' && !c.isArchived),
    [categories]
  );
  const incomeCategories = useMemo(
    () => categories.filter((c) => c.type === 'income' && !c.isArchived),
    [categories]
  );
  const feeCategoryOptions = useMemo(() => {
    if (expenseCategories.some((c) => c.id === SMS_FEE_DEFAULT_CATEGORY_ID)) {
      return expenseCategories;
    }
    return [
      {
        id: SMS_FEE_DEFAULT_CATEGORY_ID,
        name: 'Financial Fees',
        type: 'expense' as const,
        colorHex:
          DEFAULT_EXPENSE_CATEGORIES.find((c) => c.id === SMS_FEE_DEFAULT_CATEGORY_ID)?.colorHex ??
          SHARED_DESIGN_TOKENS.colors.text.mutedLight,
        isArchived: false,
      },
      ...expenseCategories,
    ];
  }, [expenseCategories]);

  const partyById = useMemo(
    () => new Map(parties.map((p) => [p.id, p])),
    [parties]
  );

  const debtById = useMemo(
    () => new Map(debts.map((d) => [d.id, d])),
    [debts]
  );

  const { eligiblePayableDebts, eligibleReceivableDebts } = useMemo(() => {
    const activeDebts = debts.filter(
      (d) => d.status === 'active' && d.outstandingCents > 0
    );
    const hasLedgerIndex = Boolean(entries && postings);
    const entryClassifications = hasLedgerIndex
      ? classifyAllJournalEntries({
          accounts,
          entries: entries!,
          postings: postings!,
          debts: activeDebts,
          allocations,
        })
      : null;
    const isDebtEligible = (d: Debt): boolean => {
      if (d.currencyCode && !isEtbCurrency(d.currencyCode)) return false;
      if (entryClassifications) {
        return Boolean(entryClassifications.get(d.originEntryId)?.isEligibleEtb);
      }
      return true;
    };
    const payables: Debt[] = [];
    const receivables: Debt[] = [];
    for (const d of activeDebts) {
      if (!isDebtEligible(d)) continue;
      if (d.debtType === 'payable') {
        payables.push(d);
      } else {
        receivables.push(d);
      }
    }
    return {
      eligiblePayableDebts: payables,
      eligibleReceivableDebts: receivables,
    };
  }, [debts, accounts, entries, postings, allocations]);

  const getEligibleSettlementDebts = (
    classification: SmsApprovalClassification
  ): Debt[] => {
    if (classification === 'repay_debt') return eligiblePayableDebts;
    if (classification === 'collect_repayment') return eligibleReceivableDebts;
    return [];
  };

  const getDebtPartyDisplayName = (debt: Debt): string => {
    const party = debt.partyId ? partyById.get(debt.partyId) : undefined;
    if (party?.name) return party.name;
    return debt.debtType === 'receivable'
      ? 'Unassigned receivable'
      : 'Unassigned payable';
  };

  const formatDebtOptionLabel = (debt: Debt): string => {
    const person = getDebtPartyDisplayName(debt);
    const desc = debt.description?.trim();
    return [person, desc, `Remaining ${formatBirr(debt.outstandingCents)}`]
      .filter(Boolean)
      .join(' · ');
  };

  const counts = useMemo(() => {
    let needsReview = 0;
    let unrecognized = 0;
    let approved = 0;
    let dismissed = 0;
    for (const d of drafts) {
      if (d.status === 'needs_review') needsReview += 1;
      else if (d.status === 'unrecognized') unrecognized += 1;
      else if (d.status === 'approved') approved += 1;
      else if (d.status === 'dismissed') dismissed += 1;
    }
    return {
      needsReview,
      unrecognized,
      approved,
      dismissed,
    };
  }, [drafts]);

  useEffect(() => {
    if (!isOpen) return;
    setGlobalError(null);
    setErrorByDraftId({});
    setActionBanner(null);
    const initialDraft = initialEditingDraftId
      ? drafts.find((d) => d.id === initialEditingDraftId)
      : undefined;
    if (initialDraft) {
      const baseEdit = buildEffectiveDraftValues(initialDraft);
      setEditingDraftId(initialDraft.id);
      if (
        initialSplitEnabled &&
        !baseEdit.splitEnabled &&
        baseEdit.finalClassification === 'expense'
      ) {
        const feeRes = resolveEditFeeAndPrincipal(initialDraft, baseEdit);
        const defaultExpCat =
          expenseCategories.find((c) => c.id === baseEdit.categoryId)?.id ||
          expenseCategories[0]?.id ||
          'cat-other-exp';
        const defaultOccDate =
          baseEdit.occurrenceDate.trim() || resolveDefaultDraftOccurrenceDate(initialDraft);
        const initialized = initializeSmsSplitAllocations({
          totalAmountCents: feeRes.totalOutflowCents,
          defaultCategoryId: defaultExpCat,
          defaultOccurrenceDate: defaultOccDate,
          feeCents: feeRes.feeCents,
        });
        setWorkingEdit({
          ...baseEdit,
          splitEnabled: true,
          finalPortionManualOverride: false,
          splitRows: initialized.map((s) => ({
            id: s.id,
            type: s.type,
            amountInput: (s.amountCents / 100).toFixed(2),
            occurrenceDate: s.occurrenceDate || defaultOccDate,
            categoryId: s.categoryId || defaultExpCat,
            partyId: s.partyId || '',
            dueDate: s.dueDate || '',
            destinationAccountId: s.destinationAccountId || '',
            description: s.description || '',
            feeAssigned: Boolean(s.feeAssigned),
          })),
        });
      } else {
        setWorkingEdit(baseEdit);
      }
    } else {
      setEditingDraftId(null);
      setWorkingEdit(null);
    }
    setConfirmDuplicateDraftId(null);
    setInspectEntryId(initialInspectEntryId ?? null);
    setInspectDraftId(initialInspectDraftId ?? null);
    const initialInspectDraft = initialInspectDraftId
      ? drafts.find((d) => d.id === initialInspectDraftId)
      : undefined;
    const hasPending = drafts.some((d) => d.status === 'needs_review');
    setImportOpen(!hasPending && !initialFilterTab && !initialInspectDraftId);
    if (initialFilterTab) {
      setFilterTab(initialFilterTab);
    } else if (initialInspectDraft) {
      setFilterTab(initialInspectDraft.status);
    } else if (!hasPending && drafts.some((d) => d.status === 'unrecognized')) {
      setFilterTab('unrecognized');
    } else {
      setFilterTab('needs_review');
    }
    // Initialize once per modal open so scanning/editing doesn't jump tabs unexpectedly.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [isOpen, initialInspectDraftId]);

  useEffect(() => {
    if (!isOpen || typeof window === 'undefined') return;
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        if (inspectEntryId !== null) {
          setInspectEntryId(null);
          return;
        }
        if (inspectDraftId !== null) {
          setInspectDraftId(null);
          return;
        }
        onClose();
      }
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [isOpen, inspectEntryId, inspectDraftId, onClose]);

  const buildEffectiveDraftValues = (draft: FinanceSmsDraft): DraftEditState => {
    const rawClassification = effectiveSmsDraftClassification(draft);
    const finalClassification: SmsApprovalClassification =
      rawClassification !== 'unknown' &&
      isClassificationAllowedForDirection(rawClassification, draft.direction)
        ? rawClassification
        : draft.suggestedType === 'expense' ||
            draft.suggestedType === 'income' ||
            draft.suggestedType === 'transfer'
          ? draft.suggestedType
          : 'unknown';
    const mappedType = baseSuggestedTypeForClassification(finalClassification);
    const finalType: DraftEditState['finalType'] =
      mappedType === 'unknown' ? '' : mappedType;

    const accountPool =
      finalClassification === 'transfer' ? transferableAccounts : spendableAccounts;
    const validAccountId = resolveSafeDraftAccountSelection(draft, accountPool);
    const validDestId =
      finalClassification === 'transfer'
        ? resolveSafeTransferDestinationSelection({
            draft,
            sourceAccountId: validAccountId,
            accounts,
            transferableAccounts,
          })
        : draft.reviewedDestinationAccountId &&
            transferableAccounts.some((a) => a.id === draft.reviewedDestinationAccountId)
          ? draft.reviewedDestinationAccountId
          : '';
    const catPool = finalType === 'income' ? incomeCategories : expenseCategories;
    const validCatId =
      draft.suggestedCategoryId && catPool.some((c) => c.id === draft.suggestedCategoryId)
        ? draft.suggestedCategoryId
        : catPool[0]?.id || (finalType === 'income' ? 'cat-other-inc' : 'cat-other-exp');
    const validFeeCatId =
      draft.reviewedFeeCategoryId &&
      feeCategoryOptions.some((c) => c.id === draft.reviewedFeeCategoryId)
        ? draft.reviewedFeeCategoryId
        : SMS_FEE_DEFAULT_CATEGORY_ID;

    const isNewDebt = isSmsNewDebtClassification(finalClassification);
    const isSettlement = isSmsSettlementClassification(finalClassification);
    const validPartyId =
      isNewDebt &&
      draft.reviewedPartyId &&
      activeParties.some((p) => p.id === draft.reviewedPartyId)
        ? draft.reviewedPartyId
        : '';
    const matchingSettlementPool = isSettlement
      ? getEligibleSettlementDebts(finalClassification)
      : [];
    const validDebtId =
      isSettlement &&
      draft.reviewedDebtId &&
      matchingSettlementPool.some((d) => d.id === draft.reviewedDebtId)
        ? draft.reviewedDebtId
        : '';
    const validDueDate = isNewDebt ? draft.reviewedDueDate?.trim() || '' : '';

    const effectiveFee = effectiveDraftFeeCents(draft);
    const feeIncludedInSmsAmount =
      finalClassification === 'borrow' || finalClassification === 'collect_repayment'
        ? false
        : shouldInitialFeeIncludedInSmsAmount(draft);
    const defaultOccDate =
      draft.reviewedOccurrenceDate?.trim() || resolveDefaultDraftOccurrenceDate(draft);

    const savedSplits =
      finalClassification === 'expense' &&
      draft.reviewedSplitAllocations &&
      draft.reviewedSplitAllocations.length > 0
        ? ensureDefaultSplitFeeAssignment(draft.reviewedSplitAllocations, effectiveFee)
        : [];
    const defaultExpCat =
      expenseCategories.find((c) => c.id === validCatId)?.id ||
      expenseCategories[0]?.id ||
      'cat-other-exp';

    const targetTotalOnLoad = effectiveDraftPrincipalCents(draft) + effectiveFee;
    const savedTotal = savedSplits.reduce((sum, s) => sum + s.amountCents, 0);

    return {
      sourceUpdatedAt: draft.updatedAt,
      finalClassification,
      finalType,
      accountId: validAccountId,
      destinationAccountId: validDestId,
      categoryId: validCatId,
      partyId: validPartyId,
      debtId: validDebtId,
      dueDate: validDueDate,
      feeInput: effectiveFee > 0 ? (effectiveFee / 100).toFixed(2) : '',
      feeIncludedInSmsAmount,
      feeCategoryId: validFeeCatId,
      occurrenceDate: defaultOccDate,
      description:
        draft.reviewedDescription !== undefined
          ? draft.reviewedDescription
          : buildDefaultDraftDescription(draft),
      payee:
        draft.reviewedPayee !== undefined
          ? draft.reviewedPayee
          : draft.counterpartyName || '',
      splitEnabled: savedSplits.length > 0,
      finalPortionManualOverride:
        savedSplits.length >= 2 && savedTotal !== targetTotalOnLoad,
      splitRows: savedSplits.map((s) => ({
        id: s.id,
        type: s.type,
        amountInput: (s.amountCents / 100).toFixed(2),
        occurrenceDate: s.occurrenceDate?.trim() || defaultOccDate,
        categoryId: s.categoryId || defaultExpCat,
        partyId: s.partyId || '',
        dueDate: s.dueDate || '',
        destinationAccountId: s.destinationAccountId || '',
        description: s.description || '',
        feeAssigned: Boolean(s.feeAssigned),
      })),
    };
  };

  const resolveEditFeeAndPrincipal = (
    draft: FinanceSmsDraft,
    state: DraftEditState
  ): {
    valid: boolean;
    error?: string;
    principalCents: number;
    feeCents: number;
    totalOutflowCents: number;
  } => {
    if (state.finalClassification === 'income') {
      const p = effectiveDraftPrincipalCents(draft);
      return {
        valid: p > 0,
        principalCents: p,
        feeCents: 0,
        totalOutflowCents: p,
      };
    }
    const rawFee = state.feeInput.trim();
    const parsedFee = rawFee === '' ? 0 : parseSmsAmountToCents(rawFee);
    if (parsedFee === null || parsedFee < 0) {
      return {
        valid: false,
        error: 'Enter a valid transfer fee (0.00 ETB or greater).',
        principalCents: draft.principalCents,
        feeCents: 0,
        totalOutflowCents: draft.principalCents,
      };
    }
    if (
      state.finalClassification === 'borrow' ||
      state.finalClassification === 'collect_repayment'
    ) {
      const p = effectiveDraftPrincipalCents(draft);
      return {
        valid: p > 0,
        principalCents: p,
        feeCents: parsedFee,
        totalOutflowCents: p,
      };
    }
    return resolveReviewedFeeAndPrincipal({
      draft,
      reviewedFeeCents: parsedFee,
      feeIncludedInSmsAmount: state.feeIncludedInSmsAmount,
    });
  };

  const splitRowsToAllocations = (rows: SplitRowDraft[]): SmsSplitAllocation[] =>
    rows.map((r) => {
      const parsed = parseSmsAmountToCents(r.amountInput);
      const amountCents = parsed !== null ? parsed : -1;
      return {
        id: r.id,
        type: r.type,
        amountCents: r.amountInput.trim() === '' ? 0 : amountCents,
        ...(r.occurrenceDate.trim() ? { occurrenceDate: r.occurrenceDate.trim() } : {}),
        ...(r.type === 'personal_expense'
          ? { categoryId: r.categoryId }
          : r.type === 'receivable'
            ? {
                ...(r.partyId.trim() ? { partyId: r.partyId.trim() } : {}),
                ...(r.dueDate.trim() ? { dueDate: r.dueDate.trim() } : {}),
              }
            : {
                ...(r.destinationAccountId.trim()
                  ? { destinationAccountId: r.destinationAccountId.trim() }
                  : {}),
              }),
        ...(r.description.trim() ? { description: r.description.trim() } : {}),
        ...(r.feeAssigned ? { feeAssigned: true } : {}),
      };
    });

  const syncSplitRowsWithDraftAmounts = (
    draft: FinanceSmsDraft,
    nextState: DraftEditState
  ): DraftEditState => {
    if (!nextState.splitEnabled || nextState.splitRows.length === 0) {
      return nextState;
    }
    const nextFeeRes = resolveEditFeeAndPrincipal(draft, nextState);
    if (!nextFeeRes.valid) return nextState;
    let allocs = ensureDefaultSplitFeeAssignment(
      splitRowsToAllocations(nextState.splitRows),
      nextFeeRes.feeCents
    );
    let finalUpdated = false;
    if (!nextState.finalPortionManualOverride && allocs.length >= 2) {
      const lastIdx = allocs.length - 1;
      const othersSum = allocs.reduce(
        (sum, item, idx) => (idx === lastIdx ? sum : sum + Math.max(0, item.amountCents)),
        0
      );
      const remainder = Math.max(0, nextFeeRes.totalOutflowCents - othersSum);
      if (allocs[lastIdx].amountCents !== remainder) {
        allocs = allocs.map((item, idx) =>
          idx === lastIdx ? { ...item, amountCents: remainder } : item
        );
        finalUpdated = true;
      }
    }
    return {
      ...nextState,
      splitRows: nextState.splitRows.map((row, idx) => ({
        ...row,
        feeAssigned: Boolean(allocs[idx]?.feeAssigned),
        ...(finalUpdated && idx === nextState.splitRows.length - 1
          ? { amountInput: (allocs[idx].amountCents / 100).toFixed(2) }
          : {}),
      })),
    };
  };

  const getEffectiveValuesForDraft = (draft: FinanceSmsDraft): DraftEditState => {
    if (editingDraftId === draft.id) {
      if (workingEdit) return workingEdit;
      const baseEdit = buildEffectiveDraftValues(draft);
      if (
        initialSplitEnabled &&
        !baseEdit.splitEnabled &&
        baseEdit.finalClassification === 'expense'
      ) {
        const feeRes = resolveEditFeeAndPrincipal(draft, baseEdit);
        const defaultExpCat =
          expenseCategories.find((c) => c.id === baseEdit.categoryId)?.id ||
          expenseCategories[0]?.id ||
          'cat-other-exp';
        const defaultOccDate =
          baseEdit.occurrenceDate.trim() || resolveDefaultDraftOccurrenceDate(draft);
        const initialized = initializeSmsSplitAllocations({
          totalAmountCents: feeRes.totalOutflowCents,
          defaultCategoryId: defaultExpCat,
          defaultOccurrenceDate: defaultOccDate,
          feeCents: feeRes.feeCents,
        });
        return {
          ...baseEdit,
          splitEnabled: true,
          finalPortionManualOverride: false,
          splitRows: initialized.map((s) => ({
            id: s.id,
            type: s.type,
            amountInput: (s.amountCents / 100).toFixed(2),
            occurrenceDate: s.occurrenceDate || defaultOccDate,
            categoryId: s.categoryId || defaultExpCat,
            partyId: s.partyId || '',
            dueDate: s.dueDate || '',
            destinationAccountId: s.destinationAccountId || '',
            description: s.description || '',
            feeAssigned: Boolean(s.feeAssigned),
          })),
        };
      }
      return baseEdit;
    }
    return buildEffectiveDraftValues(draft);
  };

  const openEditorForDraft = (draft: FinanceSmsDraft) => {
    setConfirmDuplicateDraftId(null);
    setErrorByDraftId((prev) => {
      const next = { ...prev };
      delete next[draft.id];
      return next;
    });
    setEditingDraftId(draft.id);
    setWorkingEdit(buildEffectiveDraftValues(draft));
  };

  const cancelEditor = () => {
    setEditingDraftId(null);
    setWorkingEdit(null);
  };

  const { matchedPairs, checkFirstDrafts, readyDrafts, otherTabDrafts } = useMemo(() => {
    const pairOverrides: Record<
      string,
      {
        finalType?: FinanceSmsDraft['suggestedType'];
        finalClassification?: SmsApprovalClassification;
        accountId?: string;
        destinationAccountId?: string;
      }
    > = {};
    if (editingDraftId && workingEdit) {
      pairOverrides[editingDraftId] = {
        finalType: workingEdit.finalType || 'unknown',
        finalClassification: workingEdit.finalClassification,
        accountId: workingEdit.accountId,
        destinationAccountId: workingEdit.destinationAccountId,
      };
    }

    const { pairs, pairedDraftIds } = buildMatchedPendingTransferPairs({
      drafts,
      accounts,
      editOverrides: pairOverrides,
    });

    const pendingSingles = drafts.filter(
      (d) =>
        d.status === 'needs_review' &&
        !d.isNonLedgerNotice &&
        !pairedDraftIds.has(d.id)
    );

    const checkFirst: FinanceSmsDraft[] = [];
    const ready: FinanceSmsDraft[] = [];
    for (const d of pendingSingles) {
      const vals =
        editingDraftId === d.id && workingEdit
          ? workingEdit
          : buildEffectiveDraftValues(d);
      const feeRes = resolveEditFeeAndPrincipal(d, vals);
      const issue = classifySmsDraftReviewIssues({
        draft: d,
        allDrafts: drafts,
        selectedType: vals.finalType || 'unknown',
        selectedClassification: vals.finalClassification,
        selectedAccountId: vals.accountId,
        selectedDestinationAccountId: vals.destinationAccountId,
        selectedPartyId: vals.partyId,
        selectedDebtId: vals.debtId,
        selectedPrincipalCentsOverride: feeRes.valid ? feeRes.principalCents : undefined,
        accounts,
        entries,
        postings,
        parties,
        debts,
        allocations,
      });
      if (
        issue.severity === 'action_required' ||
        issue.severity === 'duplicate_or_pair' ||
        issue.severity === 'warning' ||
        !issue.canQuickApprove
      ) {
        checkFirst.push(d);
      } else {
        ready.push(d);
      }
    }

    return {
      matchedPairs: pairs,
      checkFirstDrafts: checkFirst,
      readyDrafts: ready,
      otherTabDrafts:
        filterTab === 'needs_review'
          ? []
          : drafts.filter((d) => d.status === filterTab),
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [drafts, accounts, categories, parties, debts, allocations, entries, postings, filterTab, editingDraftId, workingEdit]);

  const draftVmById = useMemo(() => {
    const presented = presentSmsDrafts({
      drafts,
      accounts,
      categories,
      entries: entries ?? [],
      postings: postings ?? [],
      parties,
      debts,
      allocations,
      commitments,
      commitmentSettlements,
      smsDrafts: drafts,
    });
    return new Map(presented.map((vm) => [vm.draftId, vm]));
  }, [
    drafts,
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

  const approvedResolutions = useMemo(() => {
    if (filterTab !== 'approved' || otherTabDrafts.length === 0) {
      return new Map<string, UnifiedApprovedSmsResolution>();
    }
    return resolveApprovedSmsDrafts({
      drafts: otherTabDrafts,
      accounts,
      entries: entries ?? [],
      postings: postings ?? [],
      categories,
      parties,
      debts,
      allocations,
      commitments,
      commitmentSettlements,
      smsDrafts: drafts,
    });
  }, [
    filterTab,
    otherTabDrafts,
    accounts,
    entries,
    postings,
    categories,
    parties,
    debts,
    allocations,
    commitments,
    commitmentSettlements,
    drafts,
  ]);

  if (!isOpen) return null;

  const handleImportSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const messages = splitSmsBatchInput(pasteInput);
    if (messages.length === 0) {
      setGlobalError('Paste one or more CBE, Telebirr, or BOA SMS messages first.');
      return;
    }
    setGlobalError(null);
    const summary = onImportMessages({
      rawMessages: messages,
      providerHint: providerHint === 'auto' ? undefined : providerHint,
    });
    setImportSummary(summary);
    setPasteInput('');
    if (summary.importedCount > 0) {
      setFilterTab('needs_review');
      setImportOpen(false);
    } else if (summary.unrecognizedCount > 0) {
      setFilterTab('unrecognized');
    }
  };

  const persistLocalDraftEdits = (draft: FinanceSmsDraft, state: DraftEditState) => {
    const feeRes = resolveEditFeeAndPrincipal(draft, state);
    if (!feeRes.valid) {
      return { ok: false, error: feeRes.error || 'Enter a valid transfer fee.' };
    }
    const isNewDebt = isSmsNewDebtClassification(state.finalClassification);
    const isSettlement = isSmsSettlementClassification(state.finalClassification);
    const isDebt = isSmsDebtClassification(state.finalClassification);
    const baseType = baseSuggestedTypeForClassification(state.finalClassification);
    const parsedFees = totalDraftFeesCents(draft);
    const allowFee = state.finalClassification !== 'income';
    const shouldSaveFeeOverride =
      allowFee && (feeRes.feeCents !== parsedFees || draft.hasAmountMismatch);
    const shouldSavePrincipalOverride =
      state.finalClassification !== 'income' &&
      state.finalClassification !== 'borrow' &&
      state.finalClassification !== 'collect_repayment' &&
      feeRes.principalCents !== draft.principalCents;

    return onUpdateDraftReview({
      draftId: draft.id,
      suggestedType: baseType,
      ...(state.finalClassification !== 'unknown'
        ? { reviewedClassification: state.finalClassification }
        : { clearReviewedClassification: true }),
      ...(isNewDebt && state.partyId.trim()
        ? { reviewedPartyId: state.partyId.trim() }
        : { clearReviewedPartyId: true }),
      ...(isSettlement && state.debtId.trim()
        ? { reviewedDebtId: state.debtId.trim() }
        : { clearReviewedDebtId: true }),
      ...(isNewDebt && state.dueDate.trim()
        ? { reviewedDueDate: state.dueDate.trim() }
        : { clearReviewedDueDate: true }),
      ...(state.accountId
        ? { suggestedAccountId: state.accountId }
        : { clearSuggestedAccountId: true }),
      ...(state.finalClassification !== 'transfer' && !isDebt && state.categoryId
        ? { suggestedCategoryId: state.categoryId }
        : state.finalClassification === 'transfer' || isDebt
          ? { clearSuggestedCategoryId: true }
          : { clearSuggestedCategoryId: true }),
      ...(shouldSavePrincipalOverride
        ? { reviewedPrincipalCents: feeRes.principalCents }
        : { clearReviewedPrincipalCents: true }),
      ...(shouldSaveFeeOverride
        ? { reviewedFeeCents: feeRes.feeCents }
        : { clearReviewedFeeCents: true }),
      ...(state.finalClassification === 'transfer' && state.destinationAccountId
        ? { reviewedDestinationAccountId: state.destinationAccountId }
        : { clearReviewedDestinationAccountId: true }),
      ...(allowFee && feeRes.feeCents > 0 && state.feeCategoryId
        ? { reviewedFeeCategoryId: state.feeCategoryId }
        : { clearReviewedFeeCategoryId: true }),
      reviewedOccurrenceDate: state.occurrenceDate.trim() || resolveDefaultDraftOccurrenceDate(draft),
      reviewedDescription: state.description.trim() || buildDefaultDraftDescription(draft),
      ...(state.finalClassification !== 'transfer' && !isDebt
        ? state.payee.trim()
          ? { reviewedPayee: state.payee.trim() }
          : { clearReviewedPayee: true }
        : { clearReviewedPayee: true }),
      ...(state.finalClassification === 'expense' &&
      state.splitEnabled &&
      state.splitRows.length > 0
        ? { reviewedSplitAllocations: splitRowsToAllocations(state.splitRows) }
        : { clearReviewedSplitAllocations: true }),
    });
  };

  const executeApprove = (
    draft: FinanceSmsDraft,
    values: DraftEditState,
    options?: {
      counterpart?: FinanceSmsDraft;
      saveEditsFirst?: boolean;
    }
  ) => {
    const classification = values.finalClassification;
    if (
      classification === 'unknown' ||
      !isClassificationAllowedForDirection(classification, draft.direction)
    ) {
      setErrorByDraftId((prev) => ({
        ...prev,
        [draft.id]: 'Choose a valid classification for this SMS direction before approving.',
      }));
      return;
    }
    if (!values.accountId) {
      setErrorByDraftId((prev) => ({
        ...prev,
        [draft.id]: 'Select an account before approving.',
      }));
      return;
    }
    if (
      classification === 'transfer' &&
      (!values.destinationAccountId || values.destinationAccountId === values.accountId)
    ) {
      setErrorByDraftId((prev) => ({
        ...prev,
        [draft.id]: 'Select a different destination account for this transfer.',
      }));
      return;
    }

    const isNewDebt = isSmsNewDebtClassification(classification);
    const isSettlement = isSmsSettlementClassification(classification);
    const isDebt = isSmsDebtClassification(classification);
    if (isNewDebt) {
      const cleanPartyId = values.partyId.trim();
      if (!cleanPartyId || !activeParties.some((p) => p.id === cleanPartyId)) {
        setErrorByDraftId((prev) => ({
          ...prev,
          [draft.id]:
            classification === 'lend'
              ? 'Select an active person before approving this lending SMS.'
              : 'Select an active person or organization before approving this borrowing SMS.',
        }));
        return;
      }
      if (values.dueDate.trim() && !CalendarDate.tryParse(values.dueDate.trim())) {
        setErrorByDraftId((prev) => ({
          ...prev,
          [draft.id]: 'Enter a valid due date (YYYY-MM-DD).',
        }));
        return;
      }
    }

    const feeRes = resolveEditFeeAndPrincipal(draft, values);
    if (!feeRes.valid) {
      setErrorByDraftId((prev) => ({
        ...prev,
        [draft.id]: feeRes.error || 'Enter a valid transfer fee before approving.',
      }));
      return;
    }

    if (isSettlement) {
      const cleanDebtId = values.debtId.trim();
      const matchingPool = getEligibleSettlementDebts(classification);
      const selectedDebt = cleanDebtId
        ? matchingPool.find((d) => d.id === cleanDebtId)
        : undefined;
      if (!cleanDebtId || !selectedDebt) {
        setErrorByDraftId((prev) => ({
          ...prev,
          [draft.id]:
            classification === 'repay_debt'
              ? 'Select an active payable debt to repay before approving.'
              : 'Select an active receivable debt to collect before approving.',
        }));
        return;
      }
      if (feeRes.principalCents > selectedDebt.outstandingCents) {
        setErrorByDraftId((prev) => ({
          ...prev,
          [draft.id]: `SMS principal (${formatBirr(feeRes.principalCents)}) exceeds remaining debt balance (${formatBirr(selectedDebt.outstandingCents)}). Separate bank fees or pick a matching debt before approving.`,
        }));
        return;
      }
    }

    if (!isDebt) {
      const effectiveDraftForMatch: FinanceSmsDraft = {
        ...draft,
        reviewedClassification: classification,
        reviewedPrincipalCents: feeRes.principalCents,
        reviewedFeeCents: feeRes.feeCents,
      };

      const matchedApproved = findMatchedApprovedTransferCounterpart({
        draft: effectiveDraftForMatch,
        allDrafts: drafts,
        accounts,
        entries,
        postings,
        selectedAccountId: values.accountId,
      });
      if (matchedApproved) {
        const otherLabel = SMS_PROVIDER_LABELS[matchedApproved.approvedDraft.provider];
        setErrorByDraftId((prev) => ({
          ...prev,
          [draft.id]: `Already recorded by approved ${otherLabel} transfer (${matchedApproved.approvedEntryId}). Ignore this alert instead of creating a duplicate.`,
        }));
        return;
      }
    }

    if (options?.saveEditsFirst) {
      const saveRes = persistLocalDraftEdits(draft, values);
      if (!saveRes.ok) {
        setErrorByDraftId((prev) => ({
          ...prev,
          [draft.id]: saveRes.error || 'Could not save draft edits.',
        }));
        return;
      }
    }

    const isSplitApproval =
      classification === 'expense' && values.splitEnabled && values.splitRows.length > 0;
    const splitAllocations = isSplitApproval
      ? ensureDefaultSplitFeeAssignment(splitRowsToAllocations(values.splitRows), feeRes.feeCents)
      : undefined;
    if (isSplitApproval && splitAllocations) {
      const splitCheck = validateSmsSplitAllocations({
        originalCents: feeRes.totalOutflowCents,
        feeCents: feeRes.feeCents,
        allocations: splitAllocations,
        sourceAccountId: values.accountId,
        accounts,
        categories,
        parties,
      });
      if (!splitCheck.ok) {
        setErrorByDraftId((prev) => ({
          ...prev,
          [draft.id]: splitCheck.error || 'Complete split allocations before approving.',
        }));
        return;
      }
    }

    const baseType = baseSuggestedTypeForClassification(classification);
    const approvedClass = classification as SmsApprovedClassification;
    const res = onApproveDraft({
      draftId: draft.id,
      finalType: baseType === 'unknown' ? undefined : baseType,
      finalClassification: approvedClass,
      accountId: values.accountId,
      destinationAccountId:
        classification === 'transfer' ? values.destinationAccountId : undefined,
      categoryId:
        classification === 'transfer' || isDebt ? undefined : values.categoryId,
      feeCategoryId: feeRes.feeCents > 0 ? values.feeCategoryId : undefined,
      partyId: isNewDebt ? values.partyId.trim() : undefined,
      debtId: isSettlement ? values.debtId.trim() : undefined,
      dueDate: isNewDebt && values.dueDate.trim() ? values.dueDate.trim() : undefined,
      principalCentsOverride: feeRes.principalCents,
      feeCentsOverride: feeRes.feeCents,
      splitAllocations,
      occurrenceDate: values.occurrenceDate.trim() || resolveDefaultDraftOccurrenceDate(draft),
      description: values.description.trim() || buildDefaultDraftDescription(draft),
      payee:
        classification !== 'transfer' && !isDebt
          ? values.payee.trim() || undefined
          : undefined,
    });
    if (!res.ok) {
      setErrorByDraftId((prev) => ({
        ...prev,
        [draft.id]: res.error || 'Could not approve draft.',
      }));
      return;
    }

    setConfirmDuplicateDraftId(null);
    if (editingDraftId === draft.id) {
      setEditingDraftId(null);
      setWorkingEdit(null);
    }

    const providerLabel = SMS_PROVIDER_LABELS[draft.provider];
    const typeText = SMS_APPROVAL_CLASSIFICATION_LABELS[classification];
    if (options?.counterpart) {
      const otherLabel = SMS_PROVIDER_LABELS[options.counterpart.provider];
      setActionBanner({
        tone: 'success',
        message: `Transfer saved (${formatBirr(feeRes.principalCents)}). Matching ${otherLabel} alert is still in Inbox.`,
        counterpartIgnoreDraftId: options.counterpart.id,
        counterpartIgnoreLabel: `Ignore ${otherLabel} alert`,
      });
    } else if (isSplitApproval && splitAllocations && splitAllocations.length > 1) {
      setActionBanner({
        tone: 'success',
        message: `Saved ${splitAllocations.length} ${providerLabel} transactions (${formatBirr(feeRes.totalOutflowCents)}).`,
      });
    } else {
      setActionBanner({
        tone: 'success',
        message: `Saved ${providerLabel} ${typeText} (${formatBirr(feeRes.principalCents)}).`,
      });
    }
  };

  const handleIgnoreDraft = (draft: FinanceSmsDraft, customMessage?: string) => {
    const res = onDismissDraft(draft.id);
    if (!res.ok) {
      setErrorByDraftId((prev) => ({
        ...prev,
        [draft.id]: res.error || 'Could not ignore draft.',
      }));
      return;
    }
    if (editingDraftId === draft.id) {
      setEditingDraftId(null);
      setWorkingEdit(null);
    }
    setConfirmDuplicateDraftId(null);
    setActionBanner({
      tone: 'info',
      message: customMessage || `Ignored ${SMS_PROVIDER_LABELS[draft.provider]} alert.`,
      undoDraftId: onRestoreDraft ? draft.id : undefined,
    });
  };

  const handleRestoreDraft = (draftId: string) => {
    if (!onRestoreDraft) return;
    const res = onRestoreDraft(draftId);
    if (!res.ok) {
      setGlobalError(res.error || 'Could not restore draft to Inbox.');
      return;
    }
    setActionBanner({
      tone: 'success',
      message: 'Moved back to Inbox for review.',
    });
  };

  const renderDetailsDrawer = (draft: FinanceSmsDraft) => {
    const parsedFeesCents = totalDraftFeesCents(draft);
    const effectiveFee = effectiveDraftFeeCents(draft);
    const effectivePrincipal = effectiveDraftPrincipalCents(draft);
    const hasExactBreakdown =
      draft.serviceFeeCents > 0 || draft.vatCents > 0 || draft.otherChargesCents > 0;
    return (
      <details className="rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] p-2.5 text-xs">
        <summary className="cursor-pointer font-semibold text-[var(--dw-text-secondary)] hover:text-[var(--dw-text-primary)] select-none">
          Details &amp; original SMS
        </summary>
        <div className="pt-2.5 space-y-2 text-[11px] text-[var(--dw-text-secondary)]">
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-1.5">
            <div>
              Principal:{' '}
              <span className="font-mono font-semibold tabular-nums text-[var(--dw-text-primary)]">
                {formatBirr(effectivePrincipal)}
              </span>
            </div>
            {(parsedFeesCents > 0 || effectiveFee > 0) && (
              <div>
                {draft.reviewedFeeCents !== undefined && draft.reviewedFeeCents !== parsedFeesCents
                  ? 'Reviewed transfer fee: '
                  : 'Reported fees: '}
                <span className="font-mono font-semibold tabular-nums text-[var(--dw-text-primary)]">
                  {formatBirr(effectiveFee)}
                </span>
              </div>
            )}
            {hasExactBreakdown && (
              <div className="sm:col-span-2">
                Fee breakdown:{' '}
                {[
                  draft.serviceFeeCents > 0
                    ? `Service ${formatBirr(draft.serviceFeeCents)}`
                    : null,
                  draft.vatCents > 0 ? `VAT ${formatBirr(draft.vatCents)}` : null,
                  draft.otherChargesCents > 0
                    ? `Other ${formatBirr(draft.otherChargesCents)}`
                    : null,
                ]
                  .filter(Boolean)
                  .join(' · ')}
              </div>
            )}
            {draft.totalAmountCents !== undefined && draft.totalAmountCents > 0 && (
              <div>
                SMS total:{' '}
                <span className="font-mono font-semibold tabular-nums text-[var(--dw-text-primary)]">
                  {formatBirr(draft.totalAmountCents)}
                </span>
              </div>
            )}
            {draft.reportedBalanceCents !== undefined && (
              <div>
                SMS balance:{' '}
                <span className="font-mono font-semibold tabular-nums text-[var(--dw-text-primary)]">
                  {formatBirr(draft.reportedBalanceCents)}
                </span>
              </div>
            )}
            {draft.accountHint && <div>Account hint: {draft.accountHint}</div>}
            {draft.transactionReference && <div>Reference: {draft.transactionReference}</div>}
            {draft.receiptUrl && (
              <div className="sm:col-span-2 truncate">Receipt ref: {draft.receiptUrl}</div>
            )}
          </div>
          <pre className="p-2.5 rounded-[var(--dw-radius-sm)] bg-[var(--dw-card)] border border-[var(--dw-border)] whitespace-pre-wrap break-words font-mono text-[var(--dw-text-primary)]">
            {draft.rawSmsText}
          </pre>
        </div>
      </details>
    );
  };

  const renderInlineEditor = (draft: FinanceSmsDraft, counterpart?: FinanceSmsDraft) => {
    if (editingDraftId !== draft.id) return null;
    const activeEdit = workingEdit ?? getEffectiveValuesForDraft(draft);
    return ((workingEdit: DraftEditState) => {
      const feeRes = resolveEditFeeAndPrincipal(draft, workingEdit);
      const effectivePrincipal = feeRes.principalCents;
      const feesCents = feeRes.feeCents;
      const totalOutflowCents = feeRes.totalOutflowCents;
    const smsOriginalTotalCents = resolveFeeIncludedBaseCents(draft);
    const feeCatName =
      feeCategoryOptions.find((c) => c.id === workingEdit.feeCategoryId)?.name ||
      'Financial Fees';
    const accountPool =
      workingEdit.finalClassification === 'transfer' ? transferableAccounts : spendableAccounts;
    const catPool =
      workingEdit.finalClassification === 'income' ? incomeCategories : expenseCategories;
    const isNewDebtEdit = isSmsNewDebtClassification(workingEdit.finalClassification);
    const isSettlementEdit = isSmsSettlementClassification(workingEdit.finalClassification);
    const isDebtEdit = isSmsDebtClassification(workingEdit.finalClassification);
    const isReceiveNoFeeInPrincipal =
      workingEdit.finalClassification === 'borrow' ||
      workingEdit.finalClassification === 'collect_repayment';
    const eligibleSettlementPool = isSettlementEdit
      ? getEligibleSettlementDebts(workingEdit.finalClassification)
      : [];
    const selectedSettlementDebt =
      isSettlementEdit && workingEdit.debtId
        ? eligibleSettlementPool.find((d) => d.id === workingEdit.debtId)
        : undefined;
    const settlementOverpays = Boolean(
      selectedSettlementDebt && effectivePrincipal > selectedSettlementDebt.outstandingCents
    );
    const allowedClassifications = getAllowedSmsClassificationsForDirection(draft.direction);
    const typeChoices = allowedClassifications.map((id) => ({
      id,
      label: STAGE3B4A_CHOICE_LABELS[id] || SMS_APPROVAL_CLASSIFICATION_LABELS[id],
    }));

    const fromName = workingEdit.accountId
      ? accountNameById.get(workingEdit.accountId) || 'Source account'
      : 'Source account';
    const toName = workingEdit.destinationAccountId
      ? accountNameById.get(workingEdit.destinationAccountId) || 'Destination account'
      : 'Destination account';
    const matchedApprovedInEdit = isDebtEdit
      ? null
      : findMatchedApprovedTransferCounterpart({
          draft: {
            ...draft,
            reviewedClassification: workingEdit.finalClassification,
            reviewedPrincipalCents: effectivePrincipal,
            reviewedFeeCents: feesCents,
          },
          allDrafts: drafts,
          accounts,
          entries,
          postings,
          selectedAccountId: workingEdit.accountId,
        });
    const validSelectedParty = Boolean(
      workingEdit.partyId && activeParties.some((p) => p.id === workingEdit.partyId)
    );
    const validSelectedSettlementDebt = Boolean(
      selectedSettlementDebt && !settlementOverpays
    );

    return (
      <div className="space-y-3 p-3.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)]">
        {/* Summary Bar */}
        <div className="flex flex-wrap items-center justify-between gap-2 pb-2 border-b border-[var(--dw-divider)] text-xs">
          <span className="font-semibold text-[var(--dw-text-primary)]">
            {workingEdit.finalClassification === 'income'
              ? 'Amount '
              : workingEdit.finalClassification === 'lend'
                ? 'Principal lent '
                : workingEdit.finalClassification === 'borrow'
                  ? 'Principal borrowed '
                  : workingEdit.finalClassification === 'repay_debt'
                    ? 'Debt repayment '
                    : workingEdit.finalClassification === 'collect_repayment'
                      ? 'Collection '
                      : 'Principal '}
            {formatBirr(effectivePrincipal)}
            {workingEdit.finalClassification !== 'income' &&
              feesCents > 0 &&
              ` + ${formatBirr(feesCents)} fee`}
          </span>
          {isReceiveNoFeeInPrincipal ? (
            <span className="font-mono tabular-nums text-[var(--dw-text-secondary)]">
              Debt excludes bank fee
            </span>
          ) : workingEdit.finalClassification !== 'income' ? (
            <span className="font-mono tabular-nums text-[var(--dw-text-secondary)]">
              Bank deduction {formatBirr(totalOutflowCents)}
            </span>
          ) : null}
        </div>

        {/* Direction-Scoped Classification Switcher */}
        <div className="space-y-1.5">
          <span className="block text-[11px] font-semibold text-[var(--dw-text-muted)]">
            Classification
          </span>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-1.5" role="group" aria-label="Classification">
            {typeChoices.map((choice) => {
              const selected = workingEdit.finalClassification === choice.id;
              return (
                <button
                  key={choice.id}
                  type="button"
                  aria-pressed={selected}
                  onClick={() => {
                    const nextClass = choice.id;
                    const nextMappedType = baseSuggestedTypeForClassification(nextClass);
                    const nextFinalType: DraftEditState['finalType'] =
                      nextMappedType === 'unknown' ? '' : nextMappedType;
                    const nextPool =
                      nextClass === 'transfer' ? transferableAccounts : spendableAccounts;
                    const keptAccountId = nextPool.some((a) => a.id === workingEdit.accountId)
                      ? workingEdit.accountId
                      : '';
                    const nextCats =
                      nextClass === 'income' ? incomeCategories : expenseCategories;
                    const keptCategoryId = nextCats.some((c) => c.id === workingEdit.categoryId)
                      ? workingEdit.categoryId
                      : nextCats[0]?.id ||
                        (nextClass === 'income' ? 'cat-other-inc' : 'cat-other-exp');
                    const nextDestId =
                      nextClass === 'transfer'
                        ? resolveTransferDestinationOnSourceChange({
                            draft,
                            nextSourceAccountId: keptAccountId,
                            currentDestinationAccountId: workingEdit.destinationAccountId,
                            accounts,
                            transferableAccounts,
                          })
                        : workingEdit.destinationAccountId;
                    const nextDebtPool = getEligibleSettlementDebts(nextClass);
                    const keptDebtId =
                      isSmsSettlementClassification(nextClass) &&
                      nextDebtPool.some((d) => d.id === workingEdit.debtId)
                        ? workingEdit.debtId
                        : '';
                    setWorkingEdit({
                      ...workingEdit,
                      finalClassification: nextClass,
                      finalType: nextFinalType,
                      accountId: keptAccountId,
                      destinationAccountId: nextDestId,
                      categoryId: keptCategoryId,
                      debtId: keptDebtId,
                      splitEnabled:
                        nextClass === 'expense' ? workingEdit.splitEnabled : false,
                      feeIncludedInSmsAmount:
                        nextClass === 'borrow' || nextClass === 'collect_repayment'
                          ? false
                          : workingEdit.feeIncludedInSmsAmount,
                    });
                  }}
                  className={`min-h-[44px] px-3 py-2 rounded-[var(--dw-radius-sm)] text-xs font-semibold border transition-colors cursor-pointer ${
                    selected
                      ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] border-[var(--dw-primary)]'
                      : 'bg-[var(--dw-card)] text-[var(--dw-text-secondary)] border-[var(--dw-border)] hover:text-[var(--dw-text-primary)]'
                  }`}
                >
                  {choice.label}
                </button>
              );
            })}
          </div>
        </div>

        {/* Relevant Account / Category / Person / Debt Fields */}
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5 text-xs">
          <div>
            <label
              htmlFor={`sms-acc-${draft.id}`}
              className="block text-[11px] font-medium text-[var(--dw-text-muted)] mb-1"
            >
              {workingEdit.finalClassification === 'transfer'
                ? 'From account'
                : workingEdit.finalClassification === 'income'
                  ? 'Deposit into account'
                  : workingEdit.finalClassification === 'borrow'
                    ? 'Receive borrowed money into'
                    : workingEdit.finalClassification === 'collect_repayment'
                      ? 'Receive repayment into'
                      : workingEdit.finalClassification === 'lend'
                        ? 'Lend from account'
                        : 'Paid from account'}
            </label>
            <select
              id={`sms-acc-${draft.id}`}
              value={workingEdit.accountId}
              onChange={(e) => {
                const nextAccId = e.target.value;
                const nextDestId =
                  workingEdit.finalClassification === 'transfer'
                    ? resolveTransferDestinationOnSourceChange({
                        draft,
                        nextSourceAccountId: nextAccId,
                        currentDestinationAccountId: workingEdit.destinationAccountId,
                        accounts,
                        transferableAccounts,
                      })
                    : workingEdit.destinationAccountId;
                const nextSplitRows = workingEdit.splitRows.map((row) =>
                  row.type === 'transfer' && row.destinationAccountId === nextAccId
                    ? { ...row, destinationAccountId: '' }
                    : row
                );
                setWorkingEdit({
                  ...workingEdit,
                  accountId: nextAccId,
                  destinationAccountId: nextDestId,
                  splitRows: nextSplitRows,
                });
              }}
              className="w-full min-h-[44px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
            >
              <option value="">
                {accountPool.length === 0 ? 'No active ETB account' : 'Select account...'}
              </option>
              {accountPool.map((acc) => (
                <option key={acc.id} value={acc.id}>
                  {acc.name}
                </option>
              ))}
            </select>
          </div>

          {workingEdit.finalClassification === 'transfer' ? (
            <div>
              <label
                htmlFor={`sms-dest-${draft.id}`}
                className="block text-[11px] font-medium text-[var(--dw-text-muted)] mb-1"
              >
                To account
              </label>
              <select
                id={`sms-dest-${draft.id}`}
                value={workingEdit.destinationAccountId}
                onChange={(e) =>
                  setWorkingEdit({
                    ...workingEdit,
                    destinationAccountId: e.target.value,
                  })
                }
                className="w-full min-h-[44px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
              >
                <option value="">Select destination...</option>
                {transferableAccounts
                  .filter((a) => a.id !== workingEdit.accountId)
                  .map((acc) => (
                    <option key={acc.id} value={acc.id}>
                      {acc.name}
                    </option>
                  ))}
              </select>
            </div>
          ) : isNewDebtEdit ? (
            <div>
              <div className="flex items-center justify-between gap-2 mb-1">
                <label
                  htmlFor={`sms-party-${draft.id}`}
                  className="block text-[11px] font-medium text-[var(--dw-text-muted)]"
                >
                  {workingEdit.finalClassification === 'lend'
                    ? 'Person receiving money'
                    : 'Person or organization lending money'}
                </label>
                {onCreateParty && (
                  <button
                    type="button"
                    onClick={() => setPersonModalOpen(true)}
                    className="text-[11px] font-semibold text-[var(--dw-primary)] hover:underline cursor-pointer"
                  >
                    + New person
                  </button>
                )}
              </div>
              <select
                id={`sms-party-${draft.id}`}
                value={workingEdit.partyId}
                onChange={(e) =>
                  setWorkingEdit({
                    ...workingEdit,
                    partyId: e.target.value,
                  })
                }
                className="w-full min-h-[44px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
              >
                <option value="">
                  {activeParties.length === 0
                    ? 'No people yet — create one'
                    : workingEdit.finalClassification === 'lend'
                      ? 'Select person...'
                      : 'Select person or organization...'}
                </option>
                {activeParties.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.name}
                  </option>
                ))}
              </select>
              {!validSelectedParty && (
                <p className="mt-1 text-[11px] text-[var(--dw-warning)]">
                  Explicit selection required — SMS names are never auto-assigned.
                </p>
              )}
            </div>
          ) : isSettlementEdit ? (
            <div>
              <label
                htmlFor={`sms-debt-${draft.id}`}
                className="block text-[11px] font-medium text-[var(--dw-text-muted)] mb-1"
              >
                {workingEdit.finalClassification === 'repay_debt'
                  ? 'Payable debt to repay'
                  : 'Receivable debt to collect'}
              </label>
              <select
                id={`sms-debt-${draft.id}`}
                value={workingEdit.debtId}
                onChange={(e) =>
                  setWorkingEdit({
                    ...workingEdit,
                    debtId: e.target.value,
                  })
                }
                className="w-full min-h-[44px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
              >
                <option value="">
                  {eligibleSettlementPool.length === 0
                    ? workingEdit.finalClassification === 'repay_debt'
                      ? 'No active ETB payables found'
                      : 'No active ETB receivables found'
                    : workingEdit.finalClassification === 'repay_debt'
                      ? 'Select payable debt...'
                      : 'Select receivable debt...'}
                </option>
                {eligibleSettlementPool.map((debtItem) => (
                  <option key={debtItem.id} value={debtItem.id}>
                    {formatDebtOptionLabel(debtItem)}
                  </option>
                ))}
              </select>
              {!selectedSettlementDebt && (
                <p className="mt-1 text-[11px] text-[var(--dw-warning)]">
                  {eligibleSettlementPool.length === 0
                    ? workingEdit.finalClassification === 'repay_debt'
                      ? 'No active payable debts available to repay. Use Ordinary expense or Lend money instead.'
                      : 'No active receivable debts available to collect. Use Ordinary income or Borrow money instead.'
                    : 'Explicit debt selection required — settles existing debt without creating a new one.'}
                </p>
              )}
            </div>
          ) : workingEdit.finalClassification === 'expense' && workingEdit.splitEnabled ? (
            <div className="flex items-end">
              <div className="w-full min-h-[44px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-surface-muted)] text-[11px] text-[var(--dw-text-secondary)] flex items-center">
                Categories set per portion below
              </div>
            </div>
          ) : (
            <div>
              <label
                htmlFor={`sms-cat-${draft.id}`}
                className="block text-[11px] font-medium text-[var(--dw-text-muted)] mb-1"
              >
                Category
              </label>
              <select
                id={`sms-cat-${draft.id}`}
                value={workingEdit.categoryId}
                onChange={(e) =>
                  setWorkingEdit({
                    ...workingEdit,
                    categoryId: e.target.value,
                  })
                }
                className="w-full min-h-[44px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
              >
                {catPool.map((cat) => (
                  <option key={cat.id} value={cat.id}>
                    {cat.name}
                  </option>
                ))}
              </select>
            </div>
          )}
        </div>

        {isNewDebtEdit && (
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5 text-xs items-end">
            <div>
              <label
                htmlFor={`sms-due-${draft.id}`}
                className="block text-[11px] font-medium text-[var(--dw-text-muted)] mb-1"
              >
                Due date (optional)
              </label>
              <input
                id={`sms-due-${draft.id}`}
                type="date"
                value={workingEdit.dueDate}
                onChange={(e) =>
                  setWorkingEdit({
                    ...workingEdit,
                    dueDate: e.target.value,
                  })
                }
                className="w-full min-h-[44px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
              />
            </div>
            <div className="min-h-[44px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[11px] text-[var(--dw-text-secondary)] flex items-center">
              {workingEdit.finalClassification === 'lend'
                ? 'Creates a receivable in People & Balances (fees excluded).'
                : 'Creates a payable in People & Balances (fees excluded).'}
            </div>
          </div>
        )}

        {isSettlementEdit && selectedSettlementDebt && (
          <div
            className={`rounded-[var(--dw-radius-sm)] border p-2.5 space-y-1 text-[11px] ${
              settlementOverpays
                ? 'border-[var(--dw-error)] bg-[var(--dw-error-container)]/25 text-[var(--dw-on-error-container)]'
                : 'border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)]'
            }`}
          >
            <div className="flex flex-wrap items-center justify-between gap-2 font-semibold text-[var(--dw-text-primary)]">
              <span>{getDebtPartyDisplayName(selectedSettlementDebt)}</span>
              <span className="font-mono tabular-nums">
                Remaining {formatBirr(selectedSettlementDebt.outstandingCents)}
              </span>
            </div>
            {selectedSettlementDebt.description && (
              <div className="text-[var(--dw-text-muted)]">
                {selectedSettlementDebt.description}
              </div>
            )}
            <div className="flex flex-wrap items-center justify-between gap-2 pt-0.5">
              <span>
                {workingEdit.finalClassification === 'repay_debt'
                  ? 'SMS principal to apply'
                  : 'SMS collection to apply'}
              </span>
              <span className="font-mono font-semibold tabular-nums text-[var(--dw-text-primary)]">
                {formatBirr(effectivePrincipal)}
              </span>
            </div>
            {settlementOverpays ? (
              <div className="font-medium text-[var(--dw-error)] pt-0.5">
                Cannot settle more than remaining balance ({formatBirr(selectedSettlementDebt.outstandingCents)}).
                {workingEdit.finalClassification === 'repay_debt' && feesCents > 0
                  ? ' Enable "Fee included in SMS amount" below if bank fees are part of this total, or choose another debt.'
                  : ' Select another debt before approving.'}
              </div>
            ) : (
              <div className="flex flex-wrap items-center justify-between gap-2 border-t border-[var(--dw-divider)] pt-1 text-[var(--dw-text-primary)] font-medium">
                <span>
                  {effectivePrincipal === selectedSettlementDebt.outstandingCents
                    ? 'Full settlement · Remaining after approval'
                    : 'Partial settlement · Remaining after approval'}
                </span>
                <span className="font-mono tabular-nums">
                  {formatBirr(selectedSettlementDebt.outstandingCents - effectivePrincipal)}
                </span>
              </div>
            )}
          </div>
        )}

        {workingEdit.finalClassification === 'transfer' && (
          <div className="text-[11px] text-[var(--dw-text-secondary)]">
            Money moves out of <span className="font-semibold text-[var(--dw-text-primary)]">{fromName}</span> and into{' '}
            <span className="font-semibold text-[var(--dw-text-primary)]">{toName}</span>.
          </div>
        )}

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5 text-xs">
          <div>
            <label
              htmlFor={`sms-date-${draft.id}`}
              className="block text-[11px] font-medium text-[var(--dw-text-muted)] mb-1"
            >
              Date
            </label>
            <input
              id={`sms-date-${draft.id}`}
              type="date"
              value={workingEdit.occurrenceDate}
              onChange={(e) =>
                setWorkingEdit({
                  ...workingEdit,
                  occurrenceDate: e.target.value,
                })
              }
              className="w-full min-h-[44px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
            />
          </div>

          {workingEdit.finalClassification !== 'income' && (
            <div>
              <label
                htmlFor={`sms-fee-${draft.id}`}
                className="block text-[11px] font-medium text-[var(--dw-text-muted)] mb-1"
              >
                {isReceiveNoFeeInPrincipal
                  ? 'Your bank fee (ETB · optional, never added to debt)'
                  : 'Transfer / Bank Fee (ETB · your expense)'}
              </label>
              <input
                id={`sms-fee-${draft.id}`}
                type="text"
                inputMode="decimal"
                placeholder="0.00"
                value={workingEdit.feeInput}
                onChange={(e) =>
                  setWorkingEdit(
                    syncSplitRowsWithDraftAmounts(draft, {
                      ...workingEdit,
                      feeInput: e.target.value,
                    })
                  )
                }
                className="w-full min-h-[44px] px-2.5 py-2 font-mono rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
              />
            </div>
          )}

          {workingEdit.finalClassification !== 'income' && feesCents > 0 && (
            <div className="sm:col-span-2 grid grid-cols-1 sm:grid-cols-2 gap-2.5 items-center">
              <div>
                <label
                  htmlFor={`sms-feecat-${draft.id}`}
                  className="block text-[11px] font-medium text-[var(--dw-text-muted)] mb-1"
                >
                  Fee category
                </label>
                <select
                  id={`sms-feecat-${draft.id}`}
                  value={workingEdit.feeCategoryId}
                  onChange={(e) =>
                    setWorkingEdit({
                      ...workingEdit,
                      feeCategoryId: e.target.value,
                    })
                  }
                  className="w-full min-h-[44px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
                >
                  {feeCategoryOptions.map((cat) => (
                    <option key={cat.id} value={cat.id}>
                      {cat.name}
                    </option>
                  ))}
                </select>
              </div>

              {!isReceiveNoFeeInPrincipal ? (
                <label className="flex items-start gap-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] px-2.5 py-2 cursor-pointer text-[11px] text-[var(--dw-text-secondary)]">
                  <input
                    type="checkbox"
                    checked={workingEdit.feeIncludedInSmsAmount}
                    onChange={(e) =>
                      setWorkingEdit(
                        syncSplitRowsWithDraftAmounts(draft, {
                          ...workingEdit,
                          feeIncludedInSmsAmount: e.target.checked,
                        })
                      )
                    }
                    className="mt-0.5"
                  />
                  <span>
                    Fee included in SMS amount ({formatBirr(smsOriginalTotalCents)})
                  </span>
                </label>
              ) : (
                <div className="rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] px-2.5 py-2 text-[11px] text-[var(--dw-text-secondary)]">
                  {workingEdit.finalClassification === 'collect_repayment'
                    ? `Recorded strictly as your personal fee (${feeCatName}). Never subtracted from collected repayment.`
                    : `Recorded strictly as your personal fee (${feeCatName}). Never included in borrowed principal.`}
                </div>
              )}
            </div>
          )}
        </div>

        {!feeRes.valid && feeRes.error && (
          <div className="text-[11px] font-medium text-[var(--dw-error)]">
            {feeRes.error}
          </div>
        )}

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5 text-xs">
          <div
            className={
              workingEdit.finalClassification === 'transfer' || isDebtEdit
                ? 'sm:col-span-2'
                : ''
            }
          >
            <label
              htmlFor={`sms-desc-${draft.id}`}
              className="block text-[11px] font-medium text-[var(--dw-text-muted)] mb-1"
            >
              Description
            </label>
            <input
              id={`sms-desc-${draft.id}`}
              type="text"
              value={workingEdit.description}
              onChange={(e) =>
                setWorkingEdit({
                  ...workingEdit,
                  description: e.target.value,
                })
              }
              className="w-full min-h-[44px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
            />
          </div>

          {workingEdit.finalClassification !== 'transfer' && !isDebtEdit && (
            <div>
              <label
                htmlFor={`sms-payee-${draft.id}`}
                className="block text-[11px] font-medium text-[var(--dw-text-muted)] mb-1"
              >
                Payee / Counterparty (optional)
              </label>
              <input
                id={`sms-payee-${draft.id}`}
                type="text"
                value={workingEdit.payee}
                placeholder="Merchant or sender"
                onChange={(e) =>
                  setWorkingEdit({
                    ...workingEdit,
                    payee: e.target.value,
                  })
                }
                className="w-full min-h-[44px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
              />
            </div>
          )}
        </div>

        {workingEdit.finalClassification !== 'income' &&
          feesCents > 0 &&
          !workingEdit.splitEnabled && (
            <div className="rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] p-2.5 space-y-1 text-[11px]">
              <div className="font-semibold text-[var(--dw-text-primary)]">
                Accounting preview
              </div>
              <div className="flex justify-between text-[var(--dw-text-secondary)]">
                <span>
                  {workingEdit.finalClassification === 'transfer'
                    ? 'Transfer amount'
                    : workingEdit.finalClassification === 'lend'
                      ? 'Debt principal lent (person owes)'
                      : workingEdit.finalClassification === 'borrow'
                        ? 'Debt principal borrowed (you owe)'
                        : workingEdit.finalClassification === 'repay_debt'
                          ? 'Debt principal repaid (applied to debt)'
                          : workingEdit.finalClassification === 'collect_repayment'
                            ? 'Receivable principal collected'
                            : 'Expense amount'}
                </span>
                <span className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                  {formatBirr(effectivePrincipal)}
                </span>
              </div>
              <div className="flex justify-between text-[var(--dw-text-secondary)]">
                <span>Your bank fee ({feeCatName})</span>
                <span className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                  {formatBirr(feesCents)}
                </span>
              </div>
              {!isReceiveNoFeeInPrincipal && (
                <div className="flex justify-between font-semibold border-t border-[var(--dw-divider)] pt-1 text-[var(--dw-text-primary)]">
                  <span>Total bank deduction</span>
                  <span className="font-mono tabular-nums">
                    {formatBirr(totalOutflowCents)}
                  </span>
                </div>
              )}
            </div>
          )}

        {/* Optional Flexible Split Transaction Section (Ordinary expense drafts only) */}
        {workingEdit.finalClassification === 'expense' && draft.principalCents > 0 && (() => {
          const defaultExpCat =
            expenseCategories.find((c) => c.id === workingEdit.categoryId)?.id ||
            expenseCategories[0]?.id ||
            'cat-other-exp';
          const defaultOccDate =
            workingEdit.occurrenceDate.trim() || resolveDefaultDraftOccurrenceDate(draft);
          const splitAllocs = workingEdit.splitEnabled
            ? ensureDefaultSplitFeeAssignment(
                splitRowsToAllocations(workingEdit.splitRows),
                feesCents
              )
            : [];
          const splitValidation = workingEdit.splitEnabled
            ? validateSmsSplitAllocations({
                originalCents: totalOutflowCents,
                feeCents: feesCents,
                allocations: splitAllocs,
                sourceAccountId: workingEdit.accountId,
                accounts,
                categories,
                parties,
              })
            : null;
          const transferableDestOptions = transferableAccounts.filter(
            (a) => a.id !== workingEdit.accountId
          );

          const startSplit = () => {
            const initialized = initializeSmsSplitAllocations({
              totalAmountCents: totalOutflowCents,
              defaultCategoryId: defaultExpCat,
              defaultOccurrenceDate: defaultOccDate,
              feeCents: feesCents,
            });
            setWorkingEdit({
              ...workingEdit,
              splitEnabled: true,
              finalPortionManualOverride: false,
              splitRows: initialized.map((s) => ({
                id: s.id,
                type: s.type,
                amountInput: (s.amountCents / 100).toFixed(2),
                occurrenceDate: s.occurrenceDate || defaultOccDate,
                categoryId: s.categoryId || defaultExpCat,
                partyId: s.partyId || '',
                dueDate: s.dueDate || '',
                destinationAccountId: s.destinationAccountId || '',
                description: s.description || '',
                feeAssigned: Boolean(s.feeAssigned),
              })),
            });
          };

          const updateRow = (rowId: string, patch: Partial<SplitRowDraft>) => {
            setWorkingEdit({
              ...workingEdit,
              splitRows: workingEdit.splitRows.map((r) =>
                r.id === rowId ? { ...r, ...patch } : r
              ),
            });
          };

          const handleAmountChange = (rowIdx: number, rawInput: string) => {
            const parsed =
              rawInput.trim() === '' ? 0 : (parseSmsAmountToCents(rawInput) ?? 0);
            const currentAllocs = splitRowsToAllocations(workingEdit.splitRows);
            const res = recalculateSplitPortionsOnAmountEdit({
              allocations: currentAllocs,
              editedIndex: rowIdx,
              newAmountCents: parsed,
              targetTotalCents: totalOutflowCents,
              finalPortionManualOverride: workingEdit.finalPortionManualOverride,
            });
            const lastIdx = workingEdit.splitRows.length - 1;
            const autoUpdatedLast =
              !res.finalPortionManualOverride &&
              rowIdx !== lastIdx &&
              res.allocations.length >= 2;
            setWorkingEdit({
              ...workingEdit,
              finalPortionManualOverride: res.finalPortionManualOverride,
              splitRows: workingEdit.splitRows.map((row, idx) => {
                if (idx === rowIdx) {
                  return { ...row, amountInput: rawInput };
                }
                if (autoUpdatedLast && idx === lastIdx) {
                  return {
                    ...row,
                    amountInput: (res.allocations[lastIdx].amountCents / 100).toFixed(2),
                  };
                }
                return row;
              }),
            });
          };

          const handleTypeChange = (rowIdx: number, nextType: SmsSplitAllocationType) => {
            const currentRow = workingEdit.splitRows[rowIdx];
            if (!currentRow) return;
            const nextDest =
              nextType === 'transfer'
                ? currentRow.destinationAccountId &&
                  currentRow.destinationAccountId !== workingEdit.accountId
                  ? currentRow.destinationAccountId
                  : transferableDestOptions[0]?.id || ''
                : '';
            const nextRows = workingEdit.splitRows.map((r, idx) =>
              idx === rowIdx
                ? {
                    ...r,
                    type: nextType,
                    categoryId:
                      nextType === 'personal_expense' ? r.categoryId || defaultExpCat : '',
                    partyId: nextType === 'receivable' ? r.partyId : '',
                    dueDate: nextType === 'receivable' ? r.dueDate : '',
                    destinationAccountId: nextDest,
                  }
                : r
            );
            setWorkingEdit({
              ...workingEdit,
              splitRows: nextRows,
            });
          };

          const assignFeeToPortion = (rowIdx: number) => {
            setWorkingEdit({
              ...workingEdit,
              splitRows: workingEdit.splitRows.map((r, idx) => ({
                ...r,
                feeAssigned: idx === rowIdx,
              })),
            });
          };

          const addPortion = () => {
            const existingById = new Map(workingEdit.splitRows.map((r) => [r.id, r]));
            const res = addSmsSplitPortion({
              allocations: splitRowsToAllocations(workingEdit.splitRows),
              targetTotalCents: totalOutflowCents,
              defaultCategoryId: defaultExpCat,
              defaultOccurrenceDate: defaultOccDate,
              feeCents: feesCents,
            });
            setWorkingEdit({
              ...workingEdit,
              finalPortionManualOverride: res.finalPortionManualOverride,
              splitRows: res.allocations.map((alloc) => {
                const prev = existingById.get(alloc.id);
                return {
                  id: alloc.id,
                  type: alloc.type,
                  amountInput: prev
                    ? prev.amountInput
                    : (alloc.amountCents / 100).toFixed(2),
                  occurrenceDate: alloc.occurrenceDate || defaultOccDate,
                  categoryId: alloc.categoryId || defaultExpCat,
                  partyId: alloc.partyId || '',
                  dueDate: alloc.dueDate || '',
                  destinationAccountId: alloc.destinationAccountId || '',
                  description: alloc.description || '',
                  feeAssigned: Boolean(alloc.feeAssigned),
                };
              }),
            });
          };

          const removePortion = (idx: number) => {
            const existingById = new Map(workingEdit.splitRows.map((r) => [r.id, r]));
            const res = removeSmsSplitPortion({
              allocations: splitRowsToAllocations(workingEdit.splitRows),
              index: idx,
              targetTotalCents: totalOutflowCents,
              finalPortionManualOverride: workingEdit.finalPortionManualOverride,
              feeCents: feesCents,
            });
            const lastIdx = res.allocations.length - 1;
            setWorkingEdit({
              ...workingEdit,
              finalPortionManualOverride: res.finalPortionManualOverride,
              splitRows: res.allocations.map((alloc, i) => {
                const prev = existingById.get(alloc.id);
                const useAutoAmount =
                  !res.finalPortionManualOverride &&
                  res.allocations.length >= 2 &&
                  i === lastIdx;
                return {
                  id: alloc.id,
                  type: alloc.type,
                  amountInput:
                    !prev || useAutoAmount
                      ? (alloc.amountCents / 100).toFixed(2)
                      : prev.amountInput,
                  occurrenceDate: alloc.occurrenceDate || defaultOccDate,
                  categoryId: alloc.categoryId || defaultExpCat,
                  partyId: alloc.partyId || '',
                  dueDate: alloc.dueDate || '',
                  destinationAccountId: alloc.destinationAccountId || '',
                  description: alloc.description || '',
                  feeAssigned: Boolean(alloc.feeAssigned),
                };
              }),
            });
          };

          if (!workingEdit.splitEnabled) {
            return (
              <div className="pt-1 flex items-center justify-between gap-2">
                <span className="text-[11px] text-[var(--dw-text-muted)]">
                  Split into independent expenses, receivables, or transfers?
                </span>
                <DaywellButton
                  label="Split transaction"
                  variant="outlined"
                  size="compact"
                  leadingIcon={<Split className="w-3.5 h-3.5" />}
                  onClick={startSplit}
                />
              </div>
            );
          }

          return (
            <div className="rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-muted)]/50 p-3 space-y-2.5 text-xs">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="font-semibold text-[var(--dw-text-primary)] flex items-center gap-1.5">
                  <Split className="w-3.5 h-3.5" />
                  <span>Split transaction ({workingEdit.splitRows.length} portions)</span>
                </div>
                <DaywellButton
                  label="Cancel split"
                  variant="text"
                  size="compact"
                  onClick={() =>
                    setWorkingEdit({
                      ...workingEdit,
                      splitEnabled: false,
                      finalPortionManualOverride: false,
                      splitRows: [],
                    })
                  }
                />
              </div>

              <div className="grid grid-cols-3 gap-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] p-2 text-[11px]">
                <div>
                  <div className="text-[var(--dw-text-muted)]">Total bank deduction</div>
                  <div className="font-mono font-semibold text-[var(--dw-text-primary)] tabular-nums">
                    {formatBirr(totalOutflowCents)}
                  </div>
                </div>
                <div>
                  <div className="text-[var(--dw-text-muted)]">Allocated</div>
                  <div className="font-mono font-semibold text-[var(--dw-text-primary)] tabular-nums">
                    {formatBirr(splitValidation?.allocatedCents ?? 0)}
                  </div>
                </div>
                <div>
                  <div className="text-[var(--dw-text-muted)]">
                    {(splitValidation?.remainingCents ?? 0) < 0 ? 'Excess' : 'Remaining'}
                  </div>
                  <div
                    className={`font-mono font-semibold tabular-nums ${
                      (splitValidation?.remainingCents ?? 0) === 0
                        ? 'text-[var(--dw-success)]'
                        : 'text-[var(--dw-error)]'
                    }`}
                  >
                    {formatBirr(Math.abs(splitValidation?.remainingCents ?? 0))}
                  </div>
                </div>
              </div>

              {feesCents > 0 && (() => {
                const assignedFeeIndices = splitAllocs
                  .map((item, idx) => (item.feeAssigned ? idx : -1))
                  .filter((idx) => idx >= 0);
                const feeTone: DaywellStatusTone =
                  assignedFeeIndices.length === 1
                    ? 'success'
                    : assignedFeeIndices.length > 1
                      ? 'error'
                      : 'warning';
                const feeMessage =
                  assignedFeeIndices.length === 1
                    ? `Transfer fee: ${formatBirr(feesCents)} (personal bank fee) assigned to Portion ${assignedFeeIndices[0] + 1}.`
                    : assignedFeeIndices.length > 1
                      ? `Transfer fee: ${formatBirr(feesCents)} — Select exactly one portion (currently ${assignedFeeIndices.length} selected).`
                      : `Transfer fee: ${formatBirr(feesCents)} (personal bank fee) — Select which single portion covers this fee before approving.`;
                return <DaywellStatusBanner tone={feeTone} message={feeMessage} />;
              })()}

              <div className="space-y-2">
                {workingEdit.splitRows.map((row, idx) => {
                  const rowCents = parseSmsAmountToCents(row.amountInput) ?? 0;
                  const effectiveFeeFlag =
                    feesCents > 0 && Boolean(splitAllocs[idx]?.feeAssigned);
                  const netRowCents = effectiveFeeFlag ? rowCents - feesCents : rowCents;
                  return (
                    <div
                      key={row.id}
                      className="rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] p-2.5 space-y-2"
                    >
                      <div className="flex items-center justify-between gap-2">
                        <span className="text-[11px] font-semibold text-[var(--dw-text-secondary)]">
                          Portion {idx + 1}
                          {idx === workingEdit.splitRows.length - 1 &&
                          workingEdit.splitRows.length >= 2 &&
                          !workingEdit.finalPortionManualOverride
                            ? ' · Auto remainder'
                            : ''}
                        </span>
                        {workingEdit.splitRows.length > 1 && (
                          <button
                            type="button"
                            onClick={() => removePortion(idx)}
                            aria-label={`Remove portion ${idx + 1}`}
                            className="text-[11px] text-[var(--dw-error)] inline-flex items-center gap-1 hover:underline"
                          >
                            <Trash2 className="w-3 h-3" /> Remove
                          </button>
                        )}
                      </div>

                      <div className="grid grid-cols-1 sm:grid-cols-3 gap-2">
                        <div>
                          <label className="block text-[11px] text-[var(--dw-text-muted)] mb-0.5">
                            Type
                          </label>
                          <select
                            value={row.type}
                            onChange={(e) =>
                              handleTypeChange(idx, e.target.value as SmsSplitAllocationType)
                            }
                            className="w-full min-h-[38px] px-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
                          >
                            <option value="personal_expense">Personal expense</option>
                            <option value="receivable">Money to collect</option>
                            <option value="transfer">Account transfer</option>
                          </select>
                        </div>
                        <div>
                          <label className="block text-[11px] text-[var(--dw-text-muted)] mb-0.5">
                            Amount (ETB)
                          </label>
                          <input
                            type="text"
                            inputMode="decimal"
                            value={row.amountInput}
                            placeholder="0.00"
                            onChange={(e) => handleAmountChange(idx, e.target.value)}
                            className="w-full min-h-[38px] px-2 font-mono rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
                          />
                        </div>
                        <div>
                          <label className="block text-[11px] text-[var(--dw-text-muted)] mb-0.5">
                            Date
                          </label>
                          <input
                            type="date"
                            value={row.occurrenceDate}
                            onChange={(e) =>
                              updateRow(row.id, { occurrenceDate: e.target.value })
                            }
                            className="w-full min-h-[38px] px-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
                          />
                        </div>
                      </div>

                      {row.type === 'personal_expense' ? (
                        <div>
                          <label className="block text-[11px] text-[var(--dw-text-muted)] mb-0.5">
                            Expense category
                          </label>
                          <select
                            value={row.categoryId}
                            onChange={(e) => updateRow(row.id, { categoryId: e.target.value })}
                            className="w-full min-h-[38px] px-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
                          >
                            {expenseCategories.map((cat) => (
                              <option key={cat.id} value={cat.id}>
                                {cat.name}
                              </option>
                            ))}
                          </select>
                        </div>
                      ) : row.type === 'transfer' ? (
                        <div>
                          <label className="block text-[11px] text-[var(--dw-text-muted)] mb-0.5">
                            Destination account
                          </label>
                          <select
                            value={row.destinationAccountId}
                            onChange={(e) =>
                              updateRow(row.id, { destinationAccountId: e.target.value })
                            }
                            className="w-full min-h-[38px] px-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
                          >
                            <option value="">Select destination account...</option>
                            {transferableDestOptions.map((acc) => (
                              <option key={acc.id} value={acc.id}>
                                {acc.name}
                              </option>
                            ))}
                          </select>
                        </div>
                      ) : (
                        <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                          <div>
                            <label className="block text-[11px] text-[var(--dw-text-muted)] mb-0.5">
                              Person (optional)
                            </label>
                            <select
                              value={row.partyId}
                              onChange={(e) => updateRow(row.id, { partyId: e.target.value })}
                              className="w-full min-h-[38px] px-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
                            >
                              <option value="">Leave unassigned (identify later)</option>
                              {activeParties.map((p) => (
                                <option key={p.id} value={p.id}>
                                  {p.name}
                                </option>
                              ))}
                            </select>
                            {onCreateParty && !row.partyId && (
                              <div className="mt-1 flex items-center gap-1">
                                <input
                                  type="text"
                                  value={newPersonByRowId[row.id] || ''}
                                  onChange={(e) =>
                                    setNewPersonByRowId((prev) => ({
                                      ...prev,
                                      [row.id]: e.target.value,
                                    }))
                                  }
                                  placeholder="Or add new person"
                                  className="flex-1 min-h-[32px] px-2 text-[11px] rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
                                />
                                <DaywellButton
                                  label="Add"
                                  variant="outlined"
                                  size="compact"
                                  disabled={!(newPersonByRowId[row.id] || '').trim()}
                                  onClick={() => {
                                    const name = (newPersonByRowId[row.id] || '').trim();
                                    if (!name) return;
                                    const created = onCreateParty(name);
                                    updateRow(row.id, { partyId: created.id });
                                    setNewPersonByRowId((prev) => ({ ...prev, [row.id]: '' }));
                                  }}
                                />
                              </div>
                            )}
                          </div>
                          <div>
                            <label className="block text-[11px] text-[var(--dw-text-muted)] mb-0.5">
                              Due date (optional)
                            </label>
                            <input
                              type="date"
                              value={row.dueDate}
                              onChange={(e) => updateRow(row.id, { dueDate: e.target.value })}
                              className="w-full min-h-[38px] px-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
                            />
                          </div>
                        </div>
                      )}

                      <div>
                        <label className="block text-[11px] text-[var(--dw-text-muted)] mb-0.5">
                          Description (optional)
                        </label>
                        <input
                          type="text"
                          value={row.description}
                          placeholder={
                            row.type === 'personal_expense'
                              ? 'e.g. Lunch, household item'
                              : row.type === 'transfer'
                                ? 'e.g. Savings vault transfer'
                                : "e.g. Friend's share"
                          }
                          onChange={(e) => updateRow(row.id, { description: e.target.value })}
                          className="w-full min-h-[36px] px-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)]"
                        />
                      </div>

                      {feesCents > 0 && (
                        <div className="pt-1 border-t border-[var(--dw-divider)] space-y-1">
                          <label className="flex items-center gap-2 cursor-pointer text-[11px] text-[var(--dw-text-secondary)]">
                            <input
                              type="radio"
                              name={`sms-fee-assign-${draft.id}`}
                              checked={effectiveFeeFlag}
                              onChange={() => assignFeeToPortion(idx)}
                            />
                            <span>
                              Assign transfer fee ({formatBirr(feesCents)} personal fee) to this portion
                            </span>
                          </label>
                          {effectiveFeeFlag && rowCents > 0 && netRowCents > 0 && (
                            <div className="text-[11px] text-[var(--dw-text-muted)] font-mono tabular-nums pl-5">
                              {row.type === 'receivable'
                                ? `Friend owes ${formatBirr(netRowCents)} + your personal fee ${formatBirr(feesCents)} = ${formatBirr(rowCents)}`
                                : row.type === 'transfer'
                                  ? `Transfer ${formatBirr(netRowCents)} + your personal fee ${formatBirr(feesCents)} = ${formatBirr(rowCents)}`
                                  : `Purchase ${formatBirr(netRowCents)} + fee ${formatBirr(feesCents)} = ${formatBirr(rowCents)}`}
                            </div>
                          )}
                          {effectiveFeeFlag && rowCents > 0 && netRowCents <= 0 && (
                            <div className="text-[11px] text-[var(--dw-error)] pl-5">
                              Portion amount must exceed {formatBirr(feesCents)} fee.
                            </div>
                          )}
                        </div>
                      )}
                    </div>
                  );
                })}
              </div>

              <div className="flex flex-wrap items-center justify-between gap-2">
                <DaywellButton
                  label="Add portion"
                  variant="outlined"
                  size="compact"
                  leadingIcon={<Plus className="w-3.5 h-3.5" />}
                  onClick={addPortion}
                />
                {splitValidation && !splitValidation.ok && splitValidation.error && (
                  <span className="text-[11px] font-medium text-[var(--dw-error)]">
                    {splitValidation.error}
                  </span>
                )}
                {splitValidation?.ok && (
                  <span className="text-[11px] font-medium text-[var(--dw-success)]">
                    Ready to approve
                  </span>
                )}
              </div>

              <div className="rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] p-2.5 space-y-1 text-[11px]">
                <div className="font-semibold text-[var(--dw-text-primary)]">
                  Accounting summary
                </div>
                <div className="flex justify-between text-[var(--dw-text-secondary)]">
                  <span>Original bank deduction (SMS)</span>
                  <span className="font-mono tabular-nums">
                    {formatBirr(smsOriginalTotalCents)}
                  </span>
                </div>
                <div className="flex justify-between text-[var(--dw-text-secondary)]">
                  <span>Your personal purchases</span>
                  <span className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                    {formatBirr(splitValidation?.personalPrincipalCents ?? 0)}
                  </span>
                </div>
                <div className="flex justify-between text-[var(--dw-text-secondary)]">
                  <span>Transfer fee — your expense ({feeCatName})</span>
                  <span className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                    {formatBirr(feesCents)}
                  </span>
                </div>
                <div className="flex justify-between font-semibold text-[var(--dw-text-primary)]">
                  <span>Total personal expense</span>
                  <span className="font-mono tabular-nums">
                    {formatBirr(splitValidation?.totalPersonalExpenseCents ?? feesCents)}
                  </span>
                </div>
                <div className="flex justify-between text-[var(--dw-text-secondary)]">
                  <span>Friend receivables (zero fee added)</span>
                  <span className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                    {formatBirr(splitValidation?.receivablePrincipalCents ?? 0)}
                  </span>
                </div>
                {(splitValidation?.transferPrincipalCents ?? 0) > 0 && (
                  <div className="flex justify-between text-[var(--dw-text-secondary)]">
                    <span>Account transfers</span>
                    <span className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                      {formatBirr(splitValidation?.transferPrincipalCents ?? 0)}
                    </span>
                  </div>
                )}
                {splitValidation && splitValidation.remainingCents !== 0 && (
                  <div className="flex justify-between text-[var(--dw-error)]">
                    <span>{splitValidation.remainingCents < 0 ? 'Excess' : 'Remaining'}</span>
                    <span className="font-mono tabular-nums">
                      {formatBirr(Math.abs(splitValidation.remainingCents))}
                    </span>
                  </div>
                )}
                <div className="flex justify-between font-semibold border-t border-[var(--dw-divider)] pt-1 text-[var(--dw-text-primary)]">
                  <span>Total bank deduction</span>
                  <span className="font-mono tabular-nums">
                    {formatBirr(totalOutflowCents)}
                  </span>
                </div>
              </div>
            </div>
          );
        })()}

        {matchedApprovedInEdit && (
          <div className="text-[11px] text-[var(--dw-text-secondary)] pt-1">
            Linked to approved transfer{' '}
            <span className="font-mono text-[var(--dw-text-primary)]">
              {matchedApprovedInEdit.approvedEntryId}
            </span>
            . Save keeps local notes only; approval is disabled to prevent duplicate posting.
          </div>
        )}

        {/* Predictable Footer: Cancel / Save / Save & Approve */}
        <div className="flex flex-wrap items-center justify-end gap-2 pt-2 border-t border-[var(--dw-divider)]">
          <DaywellButton
            label="Cancel"
            variant="text"
            size="compact"
            onClick={cancelEditor}
          />
          <DaywellButton
            label="Save"
            variant="outlined"
            size="compact"
            disabled={!feeRes.valid}
            onClick={() => {
              const res = persistLocalDraftEdits(draft, workingEdit);
              if (!res.ok) {
                setErrorByDraftId((prev) => ({
                  ...prev,
                  [draft.id]: res.error || 'Could not save draft edits.',
                }));
                return;
              }
              cancelEditor();
              setActionBanner({
                tone: 'success',
                message: 'Changes saved to draft. Balances remain unchanged until approval.',
              });
            }}
          />
          <DaywellButton
            label="Save & Approve"
            variant="primary"
            size="compact"
            disabled={
              !feeRes.valid ||
              Boolean(matchedApprovedInEdit) ||
              workingEdit.finalClassification === 'unknown' ||
              !workingEdit.accountId ||
              (workingEdit.finalClassification === 'transfer' &&
                (!workingEdit.destinationAccountId ||
                  workingEdit.destinationAccountId === workingEdit.accountId)) ||
              (isNewDebtEdit && !validSelectedParty) ||
              (isSettlementEdit && !validSelectedSettlementDebt) ||
              (workingEdit.finalClassification === 'expense' &&
                workingEdit.splitEnabled &&
                !validateSmsSplitAllocations({
                  originalCents: totalOutflowCents,
                  feeCents: feesCents,
                  allocations: ensureDefaultSplitFeeAssignment(
                    splitRowsToAllocations(workingEdit.splitRows),
                    feesCents
                  ),
                  sourceAccountId: workingEdit.accountId,
                  accounts,
                  categories,
                  parties,
                }).ok)
            }
            leadingIcon={<Check className="w-3.5 h-3.5" />}
            onClick={() =>
              executeApprove(draft, workingEdit, {
                counterpart,
                saveEditsFirst: true,
              })
            }
          />
        </div>
      </div>
    );
    })(activeEdit);
  };

  const renderMatchedPairCard = (pair: MatchedPendingTransferPair) => {
    const primary = pair.primaryDraft;
    const counterpart = pair.counterpartDraft;
    const effective = getEffectiveValuesForDraft(primary);
    const effectivePrincipal = effectiveDraftPrincipalCents(primary);
    const feesCents = effectiveDraftFeeCents(primary);
    const totalDebitCents = effectiveDraftOutflowCents(primary);
    const srcId = effective.accountId || pair.sourceAccountId || '';
    const dstId = effective.destinationAccountId || pair.destinationAccountId || '';
    const srcName = srcId ? accountNameById.get(srcId) || 'Source account' : 'Select source';
    const dstName = dstId ? accountNameById.get(dstId) || 'Destination account' : 'Select destination';
    const canApprovePair = Boolean(srcId && dstId && srcId !== dstId);
    const pairErr = errorByDraftId[primary.id] || errorByDraftId[counterpart.id];
    const isEditing = editingDraftId === primary.id;
    const dateIso = effective.occurrenceDate || resolveDefaultDraftOccurrenceDate(primary);

    const primaryVm = draftVmById.get(primary.id);
    const primaryHeadline =
      effective.description.trim() || primaryVm?.title || `${srcName} → ${dstName}`;

    return (
      <DaywellCard
        key={`pair-${primary.id}-${counterpart.id}`}
        padding="md"
        radius="lg"
        className="space-y-3 border-l-4 border-l-[var(--dw-transfer)]"
      >
        <button
          type="button"
          onClick={() => setInspectDraftId(primary.id)}
          aria-label={`Inspect ${primaryHeadline}`}
          className="w-full text-left flex items-start justify-between gap-3 rounded-[var(--dw-radius-sm)] hover:bg-[var(--dw-surface-subtle)]/70 p-1 -m-1 transition-colors cursor-pointer"
        >
          <div className="min-w-0 space-y-1.5">
            <div className="flex flex-wrap items-center gap-1.5">
              <DaywellStatusBadge
                label={`${SMS_PROVIDER_LABELS[primary.provider]} → ${SMS_PROVIDER_LABELS[counterpart.provider]}`}
                tone="transfer"
                showIcon={false}
              />
              <DaywellStatusBadge
                label="Pending · Not in balances"
                tone="warning"
                showIcon={false}
              />
              <DaywellStatusBadge
                label={canApprovePair ? 'Matched Transfer' : 'Needs attention'}
                tone={canApprovePair ? 'success' : 'warning'}
                showIcon={false}
              />
            </div>
            <div className="text-sm font-semibold text-[var(--dw-text-primary)] flex items-center gap-1.5 flex-wrap">
              <span>{srcName}</span>
              <ArrowRight className="w-3.5 h-3.5 text-[var(--dw-text-muted)] shrink-0" />
              <span>{dstName}</span>
            </div>
            <div className="text-xs text-[var(--dw-text-muted)] flex flex-wrap items-center gap-1.5">
              <span className="inline-flex items-center gap-1">
                <Link2 className="w-3 h-3" />
                Matched from 2 alerts within 48h
              </span>
              <span aria-hidden="true">·</span>
              <span>{formatDualDateLabel(dateIso)}</span>
            </div>
          </div>

          <div className="text-right shrink-0">
            <div className="text-base font-bold font-mono tabular-nums text-[var(--dw-on-transfer-container)]">
              {formatBirr(effectivePrincipal)}
            </div>
            {feesCents > 0 && (
              <div className="text-[11px] font-mono tabular-nums text-[var(--dw-text-muted)]">
                + {formatBirr(feesCents)} fee · Total {formatBirr(totalDebitCents)}
              </div>
            )}
          </div>
        </button>

        <div className="text-xs text-[var(--dw-text-secondary)]">
          Approving records <span className="font-semibold text-[var(--dw-text-primary)]">1 transfer</span> on your ledger. The matching incoming alert stays in Inbox until you confirm or ignore it.
        </div>

        <details className="rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] p-2.5 text-xs">
          <summary className="cursor-pointer font-semibold text-[var(--dw-text-secondary)] hover:text-[var(--dw-text-primary)] select-none">
            Compare both SMS alerts
          </summary>
          <div className="pt-2.5 grid grid-cols-1 sm:grid-cols-2 gap-2.5 text-[11px]">
            <div className="p-2.5 rounded-[var(--dw-radius-sm)] bg-[var(--dw-card)] border border-[var(--dw-border)] space-y-1">
              <div className="font-semibold text-[var(--dw-text-primary)]">
                Outgoing · {SMS_PROVIDER_LABELS[primary.provider]}
              </div>
              <pre className="whitespace-pre-wrap break-words font-mono text-[var(--dw-text-secondary)]">
                {primary.rawSmsText}
              </pre>
            </div>
            <div className="p-2.5 rounded-[var(--dw-radius-sm)] bg-[var(--dw-card)] border border-[var(--dw-border)] space-y-1">
              <div className="font-semibold text-[var(--dw-text-primary)]">
                Incoming · {SMS_PROVIDER_LABELS[counterpart.provider]}
              </div>
              <pre className="whitespace-pre-wrap break-words font-mono text-[var(--dw-text-secondary)]">
                {counterpart.rawSmsText}
              </pre>
            </div>
          </div>
        </details>

        {pairErr && (
          <DaywellStatusBanner
            tone="error"
            message={pairErr}
            onDismiss={() =>
              setErrorByDraftId((prev) => {
                const next = { ...prev };
                delete next[primary.id];
                delete next[counterpart.id];
                return next;
              })
            }
          />
        )}

        {isEditing && renderInlineEditor(primary, counterpart)}

        {!isEditing && (
          <div className="pt-2 border-t border-[var(--dw-divider)] flex flex-wrap items-center justify-between gap-2">
            <div className="flex flex-wrap items-center gap-2">
              <DaywellButton
                label="Edit"
                variant="text"
                size="compact"
                leadingIcon={<Edit3 className="w-3.5 h-3.5" />}
                onClick={() => openEditorForDraft(primary)}
              />
              <DaywellButton
                label={`Ignore ${SMS_PROVIDER_LABELS[counterpart.provider]} alert`}
                variant="text"
                size="compact"
                onClick={() =>
                  handleIgnoreDraft(
                    counterpart,
                    `Ignored matching ${SMS_PROVIDER_LABELS[counterpart.provider]} alert.`
                  )
                }
              />
            </div>

            <div className="flex flex-wrap items-center gap-2">
              <DaywellButton
                label="Ignore both"
                variant="outlined"
                size="compact"
                onClick={() => {
                  onDismissDraft(primary.id);
                  handleIgnoreDraft(counterpart, 'Ignored both transfer alerts.');
                }}
              />
              <DaywellButton
                label="Approve Transfer"
                variant="primary"
                size="compact"
                disabled={!canApprovePair}
                leadingIcon={<Check className="w-3.5 h-3.5" />}
                onClick={() =>
                  executeApprove(
                    primary,
                    {
                      ...effective,
                      finalClassification: 'transfer',
                      finalType: 'transfer',
                      accountId: srcId,
                      destinationAccountId: dstId,
                    },
                    { counterpart }
                  )
                }
              />
            </div>
          </div>
        )}
      </DaywellCard>
    );
  };

  const renderSingleDraftCard = (draft: FinanceSmsDraft) => {
    const statusMeta = statusBadgeMeta(draft.status);
    const effectivePrincipal = effectiveDraftPrincipalCents(draft);
    const feesCents = effectiveDraftFeeCents(draft);
    const totalReportedCents = effectiveDraftOutflowCents(draft);
    const dateSource = resolveDraftDateSource(draft);
    const values = getEffectiveValuesForDraft(draft);
    const isNewDebtDraft = isSmsNewDebtClassification(values.finalClassification);
    const isSettlementDraft = isSmsSettlementClassification(values.finalClassification);
    const isDebtDraft = isSmsDebtClassification(values.finalClassification);
    const cardFeeRes = resolveEditFeeAndPrincipal(draft, values);
    const selectedSettlementDebt = isSettlementDraft && values.debtId
      ? getEligibleSettlementDebts(values.finalClassification).find(
          (d) => d.id === values.debtId
        )
      : undefined;
    const issueSummary = classifySmsDraftReviewIssues({
      draft,
      allDrafts: drafts,
      selectedType: values.finalType || 'unknown',
      selectedClassification: values.finalClassification,
      selectedAccountId: values.accountId,
      selectedDestinationAccountId: values.destinationAccountId,
      selectedPartyId: values.partyId,
      selectedDebtId: values.debtId,
      selectedPrincipalCentsOverride: cardFeeRes.valid ? cardFeeRes.principalCents : undefined,
      accounts,
      entries,
      postings,
      parties,
      debts,
      allocations,
    });
    const hasBlockingIssue =
      !issueSummary.canQuickApprove ||
      issueSummary.isMatchedApprovedTransferCounterpart ||
      issueSummary.missingPerson ||
      issueSummary.missingDebt ||
      issueSummary.debtOverpayment ||
      values.finalClassification === 'unknown' ||
      !values.finalType ||
      !values.accountId ||
      (values.finalClassification === 'transfer' &&
        (!values.destinationAccountId || values.destinationAccountId === values.accountId)) ||
      (isNewDebtDraft &&
        (!values.partyId || !activeParties.some((p) => p.id === values.partyId))) ||
      (isSettlementDraft &&
        (!selectedSettlementDebt ||
          effectivePrincipal > selectedSettlementDebt.outstandingCents));
    const isEditing = editingDraftId === draft.id;
    const draftErr = errorByDraftId[draft.id];
    const sevMeta = issueSummary.isMatchedApprovedTransferCounterpart
      ? { label: 'Already recorded', tone: 'transfer' as DaywellStatusTone }
      : severityBadgeMeta(issueSummary.severity);

    const resolvedAccountName = values.accountId
      ? accountNameById.get(values.accountId) || 'Account'
      : 'Select account';
    const resolvedDestName = values.destinationAccountId
      ? accountNameById.get(values.destinationAccountId) || 'Destination'
      : 'Select destination';

    const typeLabel =
      values.finalClassification === 'lend'
        ? 'Lend money'
        : values.finalClassification === 'borrow'
          ? 'Borrow money'
          : values.finalClassification === 'repay_debt'
            ? 'Pay back debt'
            : values.finalClassification === 'collect_repayment'
              ? 'Collect repayment'
              : values.finalType === 'income'
                ? 'Income'
                : values.finalType === 'transfer'
                  ? 'Transfer'
                  : values.finalType === 'expense'
                    ? 'Expense'
                    : 'Unclear';
    const typeTone: DaywellStatusTone =
      values.finalClassification === 'borrow' ||
      values.finalClassification === 'collect_repayment' ||
      values.finalType === 'income'
        ? 'income'
        : values.finalClassification === 'lend' ||
            values.finalClassification === 'repay_debt' ||
            values.finalType === 'expense'
          ? 'expense'
          : values.finalType === 'transfer'
            ? 'transfer'
            : 'warning';

    const showConfirmDuplicate = confirmDuplicateDraftId === draft.id;
    const draftVm = draftVmById.get(draft.id);
    const rowTitle = draftVm?.title || values.description || buildConciseDraftHeadline(draft);
    const rowCategoryLabel =
      values.finalClassification !== 'transfer' && !isDebtDraft
        ? categories.find((c) => c.id === values.categoryId)?.name || draftVm?.categoryName
        : undefined;
    const selectedPartyName = isNewDebtDraft
      ? activeParties.find((p) => p.id === values.partyId)?.name
      : isSettlementDraft
        ? (selectedSettlementDebt
            ? `${getDebtPartyDisplayName(selectedSettlementDebt)} · Remaining ${formatBirr(selectedSettlementDebt.outstandingCents)}`
            : draftVm?.reviewedDebtLabel)
        : undefined;
    const rowCounterparty =
      isDebtDraft
        ? selectedPartyName
        : values.payee.trim() || draftVm?.counterpartyName || undefined;
    const signedAmountLabel = draftVm
      ? formatDraftSignedAmount(draftVm)
      : effectivePrincipal > 0
        ? formatBirr(effectivePrincipal)
        : 'Notice';
    const amountColorClass = draftVm
      ? draftAmountToneClass(draftVm)
      : 'text-[var(--dw-text-primary)]';

    return (
      <DaywellCard
        key={draft.id}
        padding="md"
        radius="lg"
        className={`space-y-3 ${draftAccentBorderClass(draft.status)}`}
      >
        {/* Zone 1: Transaction-style Summary (clickable to open Draft Detail) */}
        <button
          type="button"
          onClick={() => setInspectDraftId(draft.id)}
          aria-label={`Inspect ${rowTitle}`}
          className="w-full text-left flex items-start justify-between gap-3 rounded-[var(--dw-radius-sm)] hover:bg-[var(--dw-surface-subtle)]/70 p-1 -m-1 transition-colors cursor-pointer"
        >
          <div className="min-w-0 space-y-1">
            <div className="flex flex-wrap items-center gap-1.5">
              <DaywellStatusBadge
                label={`${SMS_PROVIDER_LABELS[draft.provider]} · ${typeLabel}`}
                tone={typeTone}
                showIcon={false}
              />
              <DaywellStatusBadge
                label={draftVm?.lifecycleLabel ?? statusMeta.label}
                tone={statusMeta.tone}
                showIcon={draft.status === 'approved'}
              />
              {draft.status === 'needs_review' && (
                <DaywellStatusBadge
                  label={sevMeta.label}
                  tone={sevMeta.tone}
                  showIcon={false}
                />
              )}
            </div>
            <div className="text-sm font-semibold text-[var(--dw-text-primary)] truncate">
              {rowTitle}
            </div>
            <div className="text-xs text-[var(--dw-text-muted)] flex flex-wrap items-center gap-1.5">
              <span>
                {values.finalType === 'transfer'
                  ? `${resolvedAccountName} → ${resolvedDestName}`
                  : resolvedAccountName}
              </span>
              {rowCategoryLabel && (
                <>
                  <span aria-hidden="true">·</span>
                  <span>{rowCategoryLabel}</span>
                </>
              )}
              {rowCounterparty && rowCounterparty !== rowTitle && (
                <>
                  <span aria-hidden="true">·</span>
                  <span>{rowCounterparty}</span>
                </>
              )}
              <span aria-hidden="true">·</span>
              <span>{formatDualDateLabel(values.occurrenceDate)}</span>
              {dateSource === 'import_fallback' && (
                <span className="text-[var(--dw-text-secondary)]">(Estimated)</span>
              )}
            </div>
          </div>

          <div className="text-right shrink-0">
            <div className={`text-base font-bold font-mono tabular-nums ${amountColorClass}`}>
              {signedAmountLabel}
            </div>
            {feesCents > 0 && (
              <div className="text-[11px] font-mono tabular-nums text-[var(--dw-text-muted)]">
                + {formatBirr(feesCents)} fee · Total {formatBirr(totalReportedCents)}
              </div>
            )}
          </div>
        </button>

        {/* Zone 2: Clear Severity Guidance & Collapsed Technical Details */}
        {issueSummary.warnings.length > 0 &&
          (draft.status === 'needs_review' || draft.status === 'unrecognized') && (
            <div
              className={`p-2.5 rounded-[var(--dw-radius-md)] border space-y-1 text-xs ${
                issueSummary.severity === 'info'
                  ? 'bg-[var(--dw-surface-subtle)] border-[var(--dw-border)] text-[var(--dw-text-secondary)]'
                  : 'bg-[var(--dw-warning-container)]/35 border-[var(--dw-warning)]/40 text-[var(--dw-on-warning-container)]'
              }`}
            >
              <div className="font-semibold flex items-center gap-1.5">
                {issueSummary.isMatchedApprovedTransferCounterpart ? (
                  <Link2 className="w-3.5 h-3.5 shrink-0" />
                ) : (
                  <AlertTriangle className="w-3.5 h-3.5 shrink-0" />
                )}
                <span>
                  {issueSummary.isMatchedApprovedTransferCounterpart
                    ? 'Already recorded by an approved transfer'
                    : issueSummary.severity === 'duplicate_or_pair'
                      ? 'Possible duplicate or matching alert'
                      : issueSummary.severity === 'info'
                        ? 'Note'
                        : 'Needs your input before approving'}
                </span>
              </div>
              <ul className="list-disc pl-4 space-y-0.5 text-[11px]">
                {issueSummary.warnings.map((warning, idx) => (
                  <li key={idx}>{warning}</li>
                ))}
              </ul>
            </div>
          )}

        {renderDetailsDrawer(draft)}

        {draftErr && (
          <DaywellStatusBanner
            tone="error"
            message={draftErr}
            onDismiss={() =>
              setErrorByDraftId((prev) => {
                const next = { ...prev };
                delete next[draft.id];
                return next;
              })
            }
          />
        )}

        {/* Duplicate Confirmation Guard before Posting */}
        {showConfirmDuplicate && (
          <div className="p-3 rounded-[var(--dw-radius-md)] bg-[var(--dw-warning-container)]/40 border border-[var(--dw-warning)] space-y-2 text-xs">
            <div className="font-semibold text-[var(--dw-on-warning-container)]">
              Confirm possible duplicate
            </div>
            <p className="text-[11px] text-[var(--dw-on-warning-container)]">
              {issueSummary.possiblePairOrDuplicateTitle ||
                'Another draft with the same amount exists nearby.'}
            </p>
            <div className="flex flex-wrap justify-end gap-2">
              <DaywellButton
                label="Cancel"
                variant="text"
                size="compact"
                onClick={() => setConfirmDuplicateDraftId(null)}
              />
              <DaywellButton
                label="Ignore Instead"
                variant="outlined"
                size="compact"
                onClick={() => handleIgnoreDraft(draft)}
              />
              <DaywellButton
                label="Confirm Approve"
                variant="primary"
                size="compact"
                onClick={() => executeApprove(draft, values)}
              />
            </div>
          </div>
        )}

        {/* Zone 3: Inline Buffered Editor OR Clean Action Row */}
        {draft.status === 'needs_review' && !draft.isNonLedgerNotice && (
          <>
            {isEditing ? (
              renderInlineEditor(draft)
            ) : (
              <div className="pt-2 border-t border-[var(--dw-divider)] flex flex-wrap items-center justify-between gap-2">
                <DaywellButton
                  label="Edit"
                  variant="text"
                  size="compact"
                  leadingIcon={<Edit3 className="w-3.5 h-3.5" />}
                  onClick={() => openEditorForDraft(draft)}
                />

                <div className="flex flex-wrap items-center gap-2">
                  <DaywellButton
                    label="Ignore"
                    variant="outlined"
                    size="compact"
                    onClick={() => handleIgnoreDraft(draft)}
                  />
                  <DaywellButton
                    label="Approve"
                    variant="primary"
                    size="compact"
                    disabled={hasBlockingIssue}
                    leadingIcon={<Check className="w-3.5 h-3.5" />}
                    onClick={() => {
                      if (issueSummary.isMatchedApprovedTransferCounterpart) {
                        return;
                      }
                      if (issueSummary.severity === 'duplicate_or_pair') {
                        setConfirmDuplicateDraftId(draft.id);
                        return;
                      }
                      executeApprove(draft, values);
                    }}
                  />
                </div>
              </div>
            )}
          </>
        )}

        {draft.status === 'unrecognized' && (
          <div className="flex justify-end pt-2 border-t border-[var(--dw-divider)]">
            <DaywellButton
              label="Ignore Notice"
              variant="outlined"
              size="compact"
              onClick={() => handleIgnoreDraft(draft)}
            />
          </div>
        )}

        {draft.status === 'dismissed' && onRestoreDraft && (
          <div className="flex justify-end pt-2 border-t border-[var(--dw-divider)]">
            <DaywellButton
              label="Restore to Inbox"
              variant="outlined"
              size="compact"
              leadingIcon={<RotateCcw className="w-3.5 h-3.5" />}
              onClick={() => handleRestoreDraft(draft.id)}
            />
          </div>
        )}

        {draft.status === 'approved' && (() => {
          const resolution = approvedResolutions.get(draft.id);
          if (!resolution || !resolution.hasAnyEntryReference) {
            return (
              <div className="text-xs text-[var(--dw-text-muted)] pt-2 border-t border-[var(--dw-divider)]">
                Saved to ledger — linked transaction reference unavailable.
              </div>
            );
          }

          const renderPortionRow = (
            portion: UnifiedApprovedSmsPortionResolution,
            showSplitIndex: boolean
          ) => {
            if (!portion.available || !portion.vm || !portion.resolvedEntryId) {
              const fallbackTitle = showSplitIndex
                ? `Portion ${portion.portionIndex + 1} unavailable`
                : 'Transaction unavailable';
              return (
                <div
                  key={`${draft.id}-portion-unavail-${portion.portionIndex}-${portion.originalEntryId}`}
                  className="min-h-[44px] p-2.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] flex items-center justify-between gap-2"
                >
                  <div className="min-w-0">
                    <div className="text-xs font-semibold text-[var(--dw-text-primary)] truncate">
                      {fallbackTitle}
                    </div>
                    <div className="text-[11px] text-[var(--dw-text-muted)] truncate">
                      This approved ledger entry is no longer available.
                    </div>
                  </div>
                  <DaywellStatusBadge tone="neutral" showIcon={false} label="Unavailable" />
                </div>
              );
            }

            const vm = portion.vm;
            const subtitle = [
              showSplitIndex ? `Portion ${portion.portionIndex + 1}` : undefined,
              vm.typeLabel,
              vm.categoryName,
              vm.counterpartyName,
              vm.isUnassignedReceivable ? 'Unassigned' : undefined,
              !showSplitIndex ? vm.accountsDisplayLabel : undefined,
              showSplitIndex && vm.feeCents > 0
                ? `Fee ${formatVmCents(vm, vm.feeCents)}`
                : undefined,
            ]
              .filter(Boolean)
              .join(' · ');

            return (
              <button
                key={`${draft.id}-portion-${portion.portionIndex}-${portion.resolvedEntryId}`}
                type="button"
                aria-label={`Inspect ${vm.title}`}
                onClick={() => setInspectEntryId(portion.resolvedEntryId)}
                className="min-h-[44px] w-full text-left p-2.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] hover:bg-[var(--dw-surface-muted)] flex items-center justify-between gap-2 cursor-pointer transition-colors"
              >
                <div className="min-w-0">
                  <div className="flex flex-wrap items-center gap-1.5">
                    <span className="text-xs font-semibold text-[var(--dw-text-primary)] truncate">
                      {vm.title}
                    </span>
                    {vm.isVoided ? (
                      <DaywellStatusBadge tone="error" showIcon={false} label="Voided" />
                    ) : portion.wasCorrected ? (
                      <DaywellStatusBadge tone="info" showIcon={false} label="Edited" />
                    ) : null}
                  </div>
                  {subtitle && (
                    <div className="text-[11px] text-[var(--dw-text-muted)] truncate">
                      {subtitle}
                    </div>
                  )}
                </div>
                <div className="flex items-center gap-1.5 shrink-0">
                  <span
                    className={`text-xs font-mono tabular-nums font-semibold ${amountToneClass(vm)}`}
                  >
                    {formatVmSignedAmount(vm)}
                  </span>
                  <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)]" />
                </div>
              </button>
            );
          };

          if (!resolution.isSplit) {
            return (
              <div className="pt-2 border-t border-[var(--dw-divider)]">
                {renderPortionRow(resolution.portions[0], false)}
              </div>
            );
          }

          return (
            <div className="pt-2 border-t border-[var(--dw-divider)] space-y-2">
              <div className="flex items-center justify-between gap-2 text-xs">
                <span className="font-semibold text-[var(--dw-text-secondary)]">
                  Created {resolution.portions.length} split transactions
                </span>
                {resolution.hasMissingEntries && (
                  <span className="text-[11px] text-[var(--dw-text-muted)]">
                    {resolution.availableCount} of {resolution.portions.length} available
                  </span>
                )}
              </div>
              <div className="space-y-1.5">
                {resolution.portions.map((portion) => renderPortionRow(portion, true))}
              </div>
            </div>
          );
        })()}
      </DaywellCard>
    );
  };

  const renderDraftDetailModal = () => {
    if (inspectDraftId === null) return null;
    const draft = drafts.find((d) => d.id === inspectDraftId);
    const vm = draftVmById.get(inspectDraftId);

    if (!draft || !vm) {
      return (
        <div
          role="dialog"
          aria-modal="true"
          aria-labelledby="sms-draft-detail-title"
          className="fixed inset-0 z-[55] bg-black/60 backdrop-blur-xs flex items-center justify-center p-3 sm:p-4"
        >
          <div className="bg-[var(--dw-elevated)] border border-[var(--dw-border)] rounded-[var(--dw-radius-xl)] max-w-lg w-full p-5 space-y-4 shadow-2xl">
            <div className="flex items-center justify-between gap-2">
              <h3 id="sms-draft-detail-title" className="dw-type-title text-[var(--dw-text-primary)]">
                SMS Draft Detail
              </h3>
              <DaywellIconButton
                label="Back to SMS Drafts"
                icon={<X className="w-4 h-4" />}
                onClick={() => setInspectDraftId(null)}
              />
            </div>
            <DaywellStatusBanner
              tone="warning"
              message="Draft unavailable — This SMS draft is no longer available."
            />
            <div className="flex justify-end">
              <DaywellButton
                label="Back to SMS Drafts"
                variant="primary"
                size="compact"
                onClick={() => setInspectDraftId(null)}
              />
            </div>
          </div>
        </div>
      );
    }

    const values = getEffectiveValuesForDraft(draft);
    const isNewDebtDraft = isSmsNewDebtClassification(values.finalClassification);
    const isSettlementDraft = isSmsSettlementClassification(values.finalClassification);
    const isDebtDraft = isSmsDebtClassification(values.finalClassification);
    const detailFeeRes = resolveEditFeeAndPrincipal(draft, values);
    const selectedSettlementDebt = isSettlementDraft && values.debtId
      ? getEligibleSettlementDebts(values.finalClassification).find(
          (d) => d.id === values.debtId
        )
      : undefined;
    const issueSummary = classifySmsDraftReviewIssues({
      draft,
      allDrafts: drafts,
      selectedType: values.finalType || 'unknown',
      selectedClassification: values.finalClassification,
      selectedAccountId: values.accountId,
      selectedDestinationAccountId: values.destinationAccountId,
      selectedPartyId: values.partyId,
      selectedDebtId: values.debtId,
      selectedPrincipalCentsOverride: detailFeeRes.valid ? detailFeeRes.principalCents : undefined,
      accounts,
      entries,
      postings,
      parties,
      debts,
      allocations,
    });
    const hasBlockingIssue =
      !issueSummary.canQuickApprove ||
      issueSummary.isMatchedApprovedTransferCounterpart ||
      issueSummary.missingPerson ||
      issueSummary.missingDebt ||
      issueSummary.debtOverpayment ||
      values.finalClassification === 'unknown' ||
      !values.finalType ||
      !values.accountId ||
      (values.finalClassification === 'transfer' &&
        (!values.destinationAccountId || values.destinationAccountId === values.accountId)) ||
      (isNewDebtDraft &&
        (!values.partyId || !activeParties.some((p) => p.id === values.partyId))) ||
      (isSettlementDraft &&
        (!selectedSettlementDebt ||
          (detailFeeRes.valid &&
            detailFeeRes.principalCents > selectedSettlementDebt.outstandingCents)));
    const isEditing = editingDraftId === draft.id;
    const draftErr = errorByDraftId[draft.id];
    const statusMeta = statusBadgeMeta(draft.status);
    const signedAmount = formatDraftSignedAmount(vm);
    const approvedPortions = vm.approvedResolution?.portions ?? [];

    return (
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="sms-draft-detail-title"
        className="fixed inset-0 z-[55] bg-black/60 backdrop-blur-xs flex items-center justify-center p-3 sm:p-4"
      >
        <div className="bg-[var(--dw-elevated)] border border-[var(--dw-border)] rounded-[var(--dw-radius-xl)] max-w-xl w-full max-h-[90vh] flex flex-col shadow-2xl overflow-hidden">
          <div className="flex items-center justify-between gap-3 px-4 py-3 border-b border-[var(--dw-divider)] bg-[var(--dw-card)]">
            <div className="min-w-0">
              <h3 id="sms-draft-detail-title" className="dw-type-title text-[var(--dw-text-primary)] truncate">
                SMS Draft Detail
              </h3>
              <p className="text-[11px] text-[var(--dw-text-muted)] truncate">
                {vm.providerDisplayName} · {vm.typeLabel}
              </p>
            </div>
            <DaywellIconButton
              label="Back to SMS Drafts"
              icon={<X className="w-4 h-4" />}
              onClick={() => setInspectDraftId(null)}
            />
          </div>

          <div className="flex-1 overflow-y-auto p-4 space-y-4">
            {draft.status !== 'approved' && (
              <DaywellStatusBanner
                tone={draft.status === 'dismissed' ? 'info' : 'warning'}
                message={`${vm.lifecycleLabel} — Balances update only after approval.`}
              />
            )}

            <DaywellCard padding="md" radius="lg" className="space-y-2">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="flex flex-wrap items-center gap-1.5">
                  <DaywellStatusBadge
                    label={vm.lifecycleLabel}
                    tone={statusMeta.tone}
                    showIcon={draft.status === 'approved'}
                  />
                  <DaywellStatusBadge
                    label={`${vm.providerDisplayName} · ${vm.typeLabel}`}
                    tone="info"
                    showIcon={false}
                  />
                </div>
                <span className="text-[11px] text-[var(--dw-text-muted)]">
                  {draftDirectionHeadline(vm)}
                </span>
              </div>

              <div className="flex items-start justify-between gap-3 pt-1">
                <div className="min-w-0">
                  <div className="text-base font-bold text-[var(--dw-text-primary)]">
                    {vm.title}
                  </div>
                  <div className="text-xs text-[var(--dw-text-muted)] mt-0.5">
                    {formatDualDateLabel(vm.occurrenceDate)}
                    {vm.isDateEstimated ? ' · Estimated' : ''}
                  </div>
                </div>
                <div className="text-right shrink-0">
                  <div className={`text-lg font-bold font-mono tabular-nums ${draftAmountToneClass(vm)}`}>
                    {signedAmount}
                  </div>
                  {vm.feeCents > 0 && (
                    <div className="text-[11px] font-mono tabular-nums text-[var(--dw-text-muted)]">
                      + {formatBirr(vm.feeCents)} fee · Total {formatBirr(vm.totalOutflowCents)}
                    </div>
                  )}
                </div>
              </div>
            </DaywellCard>

            {issueSummary.warnings.length > 0 &&
              (draft.status === 'needs_review' || draft.status === 'unrecognized') && (
                <DaywellStatusBanner
                  tone={issueSummary.severity === 'info' ? 'info' : 'warning'}
                  message={issueSummary.warnings.join(' ')}
                />
              )}

            {draftErr && (
              <DaywellStatusBanner
                tone="error"
                message={draftErr}
                onDismiss={() =>
                  setErrorByDraftId((prev) => {
                    const next = { ...prev };
                    delete next[draft.id];
                    return next;
                  })
                }
              />
            )}

            <DaywellCard padding="md" radius="lg" className="space-y-2 text-xs">
              <div className="text-[11px] font-bold uppercase tracking-wider text-[var(--dw-text-muted)]">
                Transaction information
              </div>
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                <div>
                  <div className="text-[var(--dw-text-muted)]">Date</div>
                  <div className="font-medium text-[var(--dw-text-primary)]">
                    {formatDualDateLabel(vm.occurrenceDate)}
                    {vm.isDateEstimated ? ' (Estimated)' : ''}
                  </div>
                </div>
                <div>
                  <div className="text-[var(--dw-text-muted)]">Account</div>
                  <div className="font-medium text-[var(--dw-text-primary)]">
                    {vm.accountsDisplayLabel || 'Select account'}
                  </div>
                </div>
                <div>
                  <div className="text-[var(--dw-text-muted)]">
                    {isDebtDraft ? 'Classification' : 'Category'}
                  </div>
                  <div className="font-medium text-[var(--dw-text-primary)]">
                    {isDebtDraft
                      ? SMS_APPROVAL_CLASSIFICATION_LABELS[values.finalClassification]
                      : vm.categoryName ||
                        (vm.suggestedType === 'transfer' ? 'Internal transfer' : 'Not categorized')}
                  </div>
                </div>
                <div>
                  <div className="text-[var(--dw-text-muted)]">
                    {isSettlementDraft
                      ? 'Target debt'
                      : isNewDebtDraft
                        ? 'Person / Organization'
                        : 'Counterparty / Payee'}
                  </div>
                  <div className="font-medium text-[var(--dw-text-primary)]">
                    {isSettlementDraft
                      ? (selectedSettlementDebt
                          ? formatDebtOptionLabel(selectedSettlementDebt)
                          : draft.status === 'approved' && draft.reviewedDebtId && debtById.get(draft.reviewedDebtId)
                            ? formatDebtOptionLabel(debtById.get(draft.reviewedDebtId)!)
                            : vm.reviewedDebtLabel || 'Select debt before approving')
                      : isNewDebtDraft
                        ? activeParties.find((p) => p.id === values.partyId)?.name ||
                          'Select person before approving'
                        : vm.counterpartyName || 'Not specified'}
                  </div>
                </div>
                {isNewDebtDraft && values.dueDate.trim() && (
                  <div>
                    <div className="text-[var(--dw-text-muted)]">Due date</div>
                    <div className="font-medium text-[var(--dw-text-primary)]">
                      {formatDualDateLabel(values.dueDate.trim())}
                    </div>
                  </div>
                )}
                <div className="sm:col-span-2">
                  <div className="text-[var(--dw-text-muted)]">Description</div>
                  <div className="font-medium text-[var(--dw-text-primary)]">
                    {vm.description}
                  </div>
                </div>
                {vm.feeCents > 0 && (
                  <div>
                    <div className="text-[var(--dw-text-muted)]">Fee</div>
                    <div className="font-mono font-medium text-[var(--dw-text-primary)]">
                      {formatBirr(vm.feeCents)}
                      {vm.feeCategoryName ? ` (${vm.feeCategoryName})` : ''}
                    </div>
                  </div>
                )}
                {vm.reportedBalanceCents !== undefined && (
                  <div>
                    <div className="text-[var(--dw-text-muted)]">Reported SMS balance</div>
                    <div className="font-mono font-medium text-[var(--dw-text-primary)]">
                      {formatBirr(vm.reportedBalanceCents)}
                    </div>
                  </div>
                )}
                <div>
                  <div className="text-[var(--dw-text-muted)]">Status</div>
                  <div className="font-medium text-[var(--dw-text-primary)]">
                    {vm.lifecycleLabel}
                  </div>
                </div>
              </div>
            </DaywellCard>

            <details className="rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] p-3 text-xs">
              <summary className="cursor-pointer font-semibold text-[var(--dw-text-secondary)] hover:text-[var(--dw-text-primary)] select-none">
                Original SMS context
              </summary>
              <div className="pt-2.5 space-y-2 text-[11px] text-[var(--dw-text-secondary)]">
                {vm.transactionReference && (
                  <div>Reference: {vm.transactionReference}</div>
                )}
                {vm.receiptUrl && (
                  <div className="truncate">Receipt URL: {vm.receiptUrl}</div>
                )}
                {vm.parseNotes && <div>Notes: {vm.parseNotes}</div>}
                <pre className="p-2.5 rounded-[var(--dw-radius-sm)] bg-[var(--dw-card)] border border-[var(--dw-border)] whitespace-pre-wrap break-words font-mono text-[var(--dw-text-primary)]">
                  {vm.rawSmsText}
                </pre>
              </div>
            </details>

            {draft.status === 'approved' && (
              <DaywellCard padding="md" radius="lg" className="space-y-2">
                <div className="text-[11px] font-bold uppercase tracking-wider text-[var(--dw-text-muted)]">
                  Posted Ledger Transaction{approvedPortions.length > 1 ? 's' : ''}
                </div>
                {approvedPortions.length === 0 ? (
                  <div className="text-xs text-[var(--dw-text-muted)]">
                    Transaction unavailable — Linked ledger entry is no longer available.
                  </div>
                ) : (
                  <div className="space-y-1.5">
                    {approvedPortions.map((portion) =>
                      !portion.available || !portion.vm || !portion.resolvedEntryId ? (
                        <div
                          key={`detail-portion-unavail-${portion.portionIndex}`}
                          className="p-2.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] text-xs text-[var(--dw-text-muted)]"
                        >
                          Transaction unavailable — Linked entry was removed or unavailable.
                        </div>
                      ) : (
                        <div
                          key={`detail-portion-${portion.portionIndex}-${portion.resolvedEntryId}`}
                          className="p-2.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] flex items-center justify-between gap-2"
                        >
                          <div className="min-w-0">
                            <div className="text-xs font-semibold text-[var(--dw-text-primary)] truncate">
                              {portion.vm.title}
                            </div>
                            <div className="text-[11px] text-[var(--dw-text-muted)] truncate">
                              {formatDualDateLabel(portion.vm.occurrenceDate)}
                              {portion.wasCorrected ? ' · Edited' : ''}
                            </div>
                          </div>
                          <DaywellButton
                            label="Open Transaction"
                            variant="primary"
                            size="compact"
                            onClick={() => setInspectEntryId(portion.resolvedEntryId)}
                          />
                        </div>
                      )
                    )}
                  </div>
                )}
              </DaywellCard>
            )}

            {isEditing && renderInlineEditor(draft)}
          </div>

          {!isEditing && (
            <div className="px-4 py-3 border-t border-[var(--dw-divider)] bg-[var(--dw-card)] flex flex-wrap items-center justify-between gap-2">
              <DaywellButton
                label="Back to SMS Drafts"
                variant="text"
                size="compact"
                onClick={() => setInspectDraftId(null)}
              />

              <div className="flex flex-wrap items-center gap-2">
                {draft.status === 'needs_review' && !draft.isNonLedgerNotice && (
                  <>
                    <DaywellButton
                      label="Edit"
                      variant="outlined"
                      size="compact"
                      leadingIcon={<Edit3 className="w-3.5 h-3.5" />}
                      onClick={() => openEditorForDraft(draft)}
                    />
                    <DaywellButton
                      label="Ignore"
                      variant="outlined"
                      size="compact"
                      onClick={() => {
                        handleIgnoreDraft(draft);
                        setInspectDraftId(null);
                      }}
                    />
                    <DaywellButton
                      label="Approve"
                      variant="primary"
                      size="compact"
                      disabled={hasBlockingIssue}
                      leadingIcon={<Check className="w-3.5 h-3.5" />}
                      onClick={() => executeApprove(draft, values)}
                    />
                  </>
                )}

                {draft.status === 'unrecognized' && (
                  <DaywellButton
                    label="Ignore Notice"
                    variant="outlined"
                    size="compact"
                    onClick={() => {
                      handleIgnoreDraft(draft);
                      setInspectDraftId(null);
                    }}
                  />
                )}

                {draft.status === 'dismissed' && onRestoreDraft && (
                  <DaywellButton
                    label="Restore to Inbox"
                    variant="primary"
                    size="compact"
                    leadingIcon={<RotateCcw className="w-3.5 h-3.5" />}
                    onClick={() => handleRestoreDraft(draft.id)}
                  />
                )}

                {draft.status === 'approved' && vm.resolvedEntryId && (
                  <DaywellButton
                    label="Open Transaction"
                    variant="primary"
                    size="compact"
                    onClick={() => setInspectEntryId(vm.resolvedEntryId ?? null)}
                  />
                )}
              </div>
            </div>
          )}
        </div>
      </div>
    );
  };

  const filterDefs: Array<{ id: DraftFilterTab; label: string; count: number }> = [
    { id: 'needs_review', label: 'Inbox', count: counts.needsReview },
    { id: 'unrecognized', label: 'Notices', count: counts.unrecognized },
    { id: 'approved', label: 'Approved', count: counts.approved },
    { id: 'dismissed', label: 'Ignored', count: counts.dismissed },
  ];

  const inboxHasItems =
    checkFirstDrafts.length > 0 || matchedPairs.length > 0 || readyDrafts.length > 0;

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="sms-drafts-modal-title"
      className="fixed inset-0 z-50 bg-black/60 backdrop-blur-xs flex items-center justify-center p-3 sm:p-4"
    >
      <div className="bg-[var(--dw-elevated)] border border-[var(--dw-border)] rounded-[var(--dw-radius-xl)] max-w-2xl w-full max-h-[90vh] flex flex-col shadow-2xl overflow-hidden">
        {/* Clean Header */}
        <div className="flex items-center justify-between gap-3 px-4 py-3 border-b border-[var(--dw-divider)] bg-[var(--dw-card)]">
          <div className="flex items-center gap-2.5 min-w-0">
            <span
              className="w-9 h-9 rounded-[var(--dw-radius-md)] bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] inline-flex items-center justify-center shrink-0"
              aria-hidden="true"
            >
              <MessageSquareText className="w-4 h-4" />
            </span>
            <div className="min-w-0">
              <h2
                id="sms-drafts-modal-title"
                className="dw-type-title text-[var(--dw-text-primary)] truncate"
              >
                SMS Drafts
              </h2>
              <p className="text-[11px] text-[var(--dw-text-muted)] truncate">
                Balances update only after approval
              </p>
            </div>
          </div>

          <div className="flex items-center gap-2 shrink-0">
            <DaywellButton
              label="Import SMS"
              variant={importOpen ? 'secondary' : 'outlined'}
              size="compact"
              leadingIcon={<Upload className="w-3.5 h-3.5" />}
              trailingIcon={
                importOpen ? (
                  <ChevronDown className="w-3.5 h-3.5" />
                ) : (
                  <ChevronRight className="w-3.5 h-3.5" />
                )
              }
              onClick={() => setImportOpen((prev) => !prev)}
            />
            <DaywellIconButton
              label="Close SMS drafts"
              icon={<X className="w-4 h-4" />}
              onClick={onClose}
            />
          </div>
        </div>

        {/* Scrollable Content */}
        <div className="flex-1 overflow-y-auto p-4 space-y-4">
          {globalError && (
            <DaywellStatusBanner
              tone="error"
              message={globalError}
              onDismiss={() => setGlobalError(null)}
            />
          )}

          {actionBanner && (
            <div className="p-3 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-card)] flex flex-wrap items-center justify-between gap-2 text-xs">
              <span className="font-medium text-[var(--dw-text-primary)]">
                {actionBanner.message}
              </span>
              <div className="flex items-center gap-2 shrink-0">
                {actionBanner.undoDraftId && onRestoreDraft && (
                  <DaywellButton
                    label="Undo"
                    variant="secondary"
                    size="compact"
                    leadingIcon={<RotateCcw className="w-3.5 h-3.5" />}
                    onClick={() => handleRestoreDraft(actionBanner.undoDraftId!)}
                  />
                )}
                {actionBanner.counterpartIgnoreDraftId && (
                  <DaywellButton
                    label={actionBanner.counterpartIgnoreLabel || 'Ignore matching alert'}
                    variant="outlined"
                    size="compact"
                    onClick={() => {
                      const targetId = actionBanner.counterpartIgnoreDraftId!;
                      const res = onDismissDraft(targetId);
                      if (res.ok) {
                        setActionBanner({
                          tone: 'info',
                          message: 'Matching incoming alert ignored.',
                          undoDraftId: onRestoreDraft ? targetId : undefined,
                        });
                      }
                    }}
                  />
                )}
                <DaywellIconButton
                  label="Dismiss message"
                  size="compact"
                  tone="muted"
                  icon={<X className="w-3.5 h-3.5" />}
                  onClick={() => setActionBanner(null)}
                />
              </div>
            </div>
          )}

          {/* Secondary Import / Paste Drawer (Collapsed when Inbox has pending drafts) */}
          {importOpen && (
            <div className="rounded-[var(--dw-radius-lg)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] p-3.5 space-y-3">
              <form onSubmit={handleImportSubmit} className="space-y-3">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <span className="text-[11px] text-[var(--dw-text-muted)]">
                    Paste CBE, Telebirr, or BOA SMS messages (separate multiple with --- or a blank line)
                  </span>
                  <div className="flex items-center gap-2">
                    <label
                      htmlFor="sms-provider-hint"
                      className="text-[11px] text-[var(--dw-text-muted)] font-medium"
                    >
                      Provider
                    </label>
                    <select
                      id="sms-provider-hint"
                      value={providerHint}
                      onChange={(e) => setProviderHint(e.target.value as 'auto' | SmsProvider)}
                      className="min-h-[44px] px-2.5 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-xs text-[var(--dw-text-primary)]"
                    >
                      <option value="auto">Auto-detect</option>
                      <option value="cbe">CBE</option>
                      <option value="telebirr">Telebirr</option>
                      <option value="boa">BOA</option>
                    </select>
                  </div>
                </div>

                <textarea
                  value={pasteInput}
                  onChange={(e) => setPasteInput(e.target.value)}
                  rows={3}
                  aria-label="Paste CBE, Telebirr, or BOA SMS text"
                  placeholder="Paste CBE, Telebirr, or BOA SMS messages here..."
                  className="w-full rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)] placeholder:text-[var(--dw-text-muted)] p-3 text-xs leading-relaxed focus:outline-none focus:border-[var(--dw-primary)] focus:ring-2 focus:ring-[var(--dw-primary)]/20"
                />

                <div className="flex justify-end">
                  <DaywellButton
                    type="submit"
                    label="Import as Drafts"
                    variant="primary"
                    size="compact"
                    leadingIcon={<Upload className="w-3.5 h-3.5" />}
                  />
                </div>
              </form>

              {importSummary && (
                <DaywellStatusBanner
                  tone={importSummary.importedCount > 0 ? 'success' : 'info'}
                  message={`${importSummary.importedCount} added to Inbox · ${importSummary.unrecognizedCount} notices · ${importSummary.duplicateCount} duplicates skipped.`}
                  onDismiss={() => setImportSummary(null)}
                />
              )}
            </div>
          )}

          {/* 4 Clean Tabs */}
          <div
            role="tablist"
            aria-label="SMS draft status filter"
            className="flex flex-wrap gap-1.5"
          >
            {filterDefs.map((tab) => {
              const active = filterTab === tab.id;
              return (
                <button
                  key={tab.id}
                  type="button"
                  role="tab"
                  aria-selected={active}
                  onClick={() => setFilterTab(tab.id)}
                  className={`min-h-[44px] px-3.5 py-2 rounded-[var(--dw-radius-sm)] text-xs font-semibold border transition-colors cursor-pointer ${
                    active
                      ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] border-[var(--dw-primary)]/40'
                      : 'bg-[var(--dw-card)] text-[var(--dw-text-secondary)] border-[var(--dw-border)] hover:bg-[var(--dw-surface-subtle)]'
                  }`}
                >
                  {tab.label} ({tab.count})
                </button>
              );
            })}
          </div>

          {/* Content by Selected Tab */}
          {filterTab === 'needs_review' ? (
            !inboxHasItems ? (
              <DaywellEmptyState
                icon={<MessageSquareText className="w-8 h-8" />}
                message="You're all caught up"
                subtitle="New CBE, Telebirr, and BOA alerts appear here for a quick check before saving."
                actionLabel={importOpen ? undefined : 'Import SMS'}
                onActionPressed={importOpen ? undefined : () => setImportOpen(true)}
              />
            ) : (
              <div className="space-y-4">
                {checkFirstDrafts.length > 0 && (
                  <section className="space-y-2.5">
                    <h3 className="text-xs font-bold uppercase tracking-wider text-[var(--dw-text-muted)]">
                      Check first ({checkFirstDrafts.length})
                    </h3>
                    <div className="space-y-2.5">
                      {checkFirstDrafts.map(renderSingleDraftCard)}
                    </div>
                  </section>
                )}

                {matchedPairs.length > 0 && (
                  <section className="space-y-2.5">
                    <h3 className="text-xs font-bold uppercase tracking-wider text-[var(--dw-text-muted)]">
                      Matched transfers ({matchedPairs.length})
                    </h3>
                    <div className="space-y-2.5">
                      {matchedPairs.map(renderMatchedPairCard)}
                    </div>
                  </section>
                )}

                {readyDrafts.length > 0 && (
                  <section className="space-y-2.5">
                    <h3 className="text-xs font-bold uppercase tracking-wider text-[var(--dw-text-muted)]">
                      Ready to approve ({readyDrafts.length})
                    </h3>
                    <div className="space-y-2.5">
                      {readyDrafts.map(renderSingleDraftCard)}
                    </div>
                  </section>
                )}
              </div>
            )
          ) : otherTabDrafts.length === 0 ? (
            <DaywellEmptyState
              icon={<MessageSquareText className="w-8 h-8" />}
              message={
                filterTab === 'unrecognized'
                  ? 'No bank notices or card holds'
                  : filterTab === 'approved'
                    ? 'No approved SMS drafts yet'
                    : 'No ignored SMS drafts'
              }
              subtitle={
                filterTab === 'dismissed'
                  ? 'Ignored alerts remain protected from duplicate re-import and can be restored anytime.'
                  : 'Imported messages in this category will appear here.'
              }
            />
          ) : (
            <div className="space-y-2.5">{otherTabDrafts.map(renderSingleDraftCard)}</div>
          )}
        </div>
      </div>

      {inspectDraftId !== null && renderDraftDetailModal()}

      {inspectEntryId !== null && (
        <FinanceTransactionDetailModal
          isOpen={true}
          entryId={inspectEntryId}
          onClose={() => setInspectEntryId(null)}
          accounts={accounts}
          entries={entries ?? []}
          postings={postings ?? []}
          categories={categories}
          parties={parties}
          debts={debts}
          allocations={allocations}
          commitments={commitments}
          commitmentSettlements={commitmentSettlements}
          smsDrafts={drafts}
          simpleTransactions={simpleTransactions}
          onOpenComposer={(kind, correctedFromEntryId, prefill) => {
            setInspectEntryId(null);
            onClose();
            onOpenComposer?.(kind, correctedFromEntryId, prefill);
          }}
          onVoidEntry={onVoidEntry ?? (() => ({ ok: false, error: 'Action unavailable.' }))}
          onRestoreEntry={onRestoreEntry ?? (() => ({ ok: false, error: 'Action unavailable.' }))}
          onRefundExpense={onRefundExpense}
          onInspectSmsDraft={(draftId) => {
            setInspectEntryId(null);
            setInspectDraftId(draftId);
          }}
          onOpenPeopleBalances={
            onOpenPeopleBalances
              ? (focus) => {
                  setInspectEntryId(null);
                  onClose();
                  onOpenPeopleBalances(focus);
                }
              : undefined
          }
          onAssignDebtParty={onAssignDebtParty}
          onCreateParty={onCreateParty}
          onSettleDebt={onSettleDebt}
          onUpdateDebtMetadata={onUpdateDebtMetadata}
          onRequestConfirm={
            onRequestConfirm ??
            ((_title, _message, _confirmLabel, _tone, onConfirm) => {
              onConfirm();
            })
          }
        />
      )}

      {onCreateParty && (
        <div className="relative z-[60]">
          <PersonFormModal
            isOpen={personModalOpen}
            parties={parties}
            onClose={() => setPersonModalOpen(false)}
            onCreateParty={onCreateParty}
            onSaved={(createdParty) => {
              setWorkingEdit((prev) =>
                prev
                  ? {
                      ...prev,
                      partyId: createdParty.id,
                    }
                  : prev
              );
              setPersonModalOpen(false);
            }}
          />
        </div>
      )}
    </div>
  );
}
