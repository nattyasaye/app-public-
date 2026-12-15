/**
 * Stage 4 Finance Reconciliation & SMS Review Classification Helpers (Pure Domain)
 *
 * - Read-only derivations over existing double-entry balances and local SMS drafts.
 * - Never mutates ledger balances, creates parallel balances, or auto-posts SMS drafts.
 */

import {
  Account,
  classifyAllJournalEntries,
  Debt,
  JournalEntry,
  Party,
  Posting,
  SettlementAllocation,
} from './doubleEntryFinance';
import { calculateV7AccountBalance, isEtbCurrency } from './financeV7Engine';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import {
  baseSuggestedTypeForClassification,
  effectiveDraftFeeCents,
  effectiveDraftPrincipalCents,
  effectiveSmsDraftClassification,
  FinanceSmsDraft,
  getApprovedSmsEntryIds,
  isClassificationAllowedForDirection,
  isSmsDebtClassification,
  SMS_PROVIDER_LABELS,
  SmsApprovalClassification,
  suggestTransferDestinationAccount,
} from './financeSms';

export interface AccountReconciliationSummary {
  accountId: string;
  accountName: string;
  recordedBalanceCents: number;
  reportedBalanceCents?: number;
  differenceCents?: number;
  isDiscrepancy: boolean;
  latestDraftId?: string;
  latestDraftStatus?: FinanceSmsDraft['status'];
  latestReportedAtIso?: string;
  latestProviderLabel?: string;
  pendingDraftCountForAccount: number;
}

export type SmsDraftReviewSeverity =
  | 'ready'
  | 'info'
  | 'action_required'
  | 'warning'
  | 'duplicate_or_pair';

export interface SmsDraftReviewIssueSummary {
  isUncertain: boolean;
  canQuickApprove: boolean;
  missingAccount: boolean;
  missingDestination: boolean;
  missingPerson: boolean;
  missingDebt: boolean;
  debtOverpayment: boolean;
  uncertainTypeOrDirection: boolean;
  amountMismatch: boolean;
  estimatedDate: boolean;
  nonLedgerNotice: boolean;
  possiblePairOrDuplicateTitle?: string;
  isMatchedApprovedTransferCounterpart: boolean;
  linkedApprovedDraftId?: string;
  linkedApprovedEntryId?: string;
  warnings: string[];
  severity: SmsDraftReviewSeverity;
  shouldAutoExpandEdit: boolean;
}

export interface MatchedApprovedTransferCounterpart {
  approvedDraft: FinanceSmsDraft;
  approvedEntryId: string;
  sourceAccountId?: string;
  destinationAccountId?: string;
}

export interface MatchedPendingTransferPair {
  primaryDraft: FinanceSmsDraft;
  counterpartDraft: FinanceSmsDraft;
  sourceAccountId?: string;
  destinationAccountId?: string;
}

function getDraftSortTimestampMs(draft: FinanceSmsDraft): number {
  const candidate = draft.transactionTimestampIso || draft.receivedAtUtc || draft.createdAt;
  const parsed = Date.parse(candidate);
  return Number.isNaN(parsed) ? 0 : parsed;
}

function areDraftsWithin48Hours(a: FinanceSmsDraft, b: FinanceSmsDraft): boolean {
  const timeA = getDraftSortTimestampMs(a);
  const timeB = getDraftSortTimestampMs(b);
  if (timeA > 0 && timeB > 0) {
    return Math.abs(timeA - timeB) <= 48 * 3600 * 1000;
  }
  return Boolean(
    a.transactionDateIso &&
      b.transactionDateIso &&
      a.transactionDateIso === b.transactionDateIso
  );
}

function matchesAccountFallback(draft: FinanceSmsDraft, account: Account): boolean {
  if (draft.suggestedAccountId === account.id) return true;
  if (draft.suggestedAccountId) return false;
  const hint = draft.accountHint?.trim().toLowerCase();
  if (!hint) return false;
  const name = account.name.trim().toLowerCase();
  return name.includes(hint);
}

/**
 * Resolves initial source/primary account strictly from unambiguous draft association.
 * NEVER falls back silently to `accountPool[0]` when unmatched.
 */
export function resolveSafeDraftAccountSelection(
  draft: FinanceSmsDraft,
  eligibleAccounts: Account[]
): string {
  if (!draft.suggestedAccountId) return '';
  return eligibleAccounts.some((a) => a.id === draft.suggestedAccountId)
    ? draft.suggestedAccountId
    : '';
}

/**
 * Resolves initial transfer destination strictly from saved review edit or unambiguous
 * provider/account cue, never picking an arbitrary fallback account and never matching source.
 */
export function resolveSafeTransferDestinationSelection(params: {
  draft: FinanceSmsDraft;
  sourceAccountId: string;
  accounts: Account[];
  transferableAccounts: Account[];
}): string {
  const { draft, sourceAccountId, accounts, transferableAccounts } = params;
  const isValidDest = (id?: string): id is string =>
    Boolean(
      id &&
        id !== sourceAccountId &&
        transferableAccounts.some((a) => a.id === id)
    );

  if (isValidDest(draft.reviewedDestinationAccountId)) {
    return draft.reviewedDestinationAccountId;
  }
  const suggested = suggestTransferDestinationAccount(
    { ...draft, suggestedAccountId: sourceAccountId || undefined },
    accounts
  );
  return isValidDest(suggested) ? suggested : '';
}

/**
 * Updates transfer destination cleanly whenever source account changes, clearing any invalid
 * self-transfer collision instead of leaving a stale or hidden invalid selection.
 */
export function resolveTransferDestinationOnSourceChange(params: {
  draft: FinanceSmsDraft;
  nextSourceAccountId: string;
  currentDestinationAccountId: string;
  accounts: Account[];
  transferableAccounts: Account[];
}): string {
  const {
    draft,
    nextSourceAccountId,
    currentDestinationAccountId,
    accounts,
    transferableAccounts,
  } = params;
  if (
    currentDestinationAccountId &&
    currentDestinationAccountId !== nextSourceAccountId &&
    transferableAccounts.some((a) => a.id === currentDestinationAccountId)
  ) {
    return currentDestinationAccountId;
  }
  const suggested = suggestTransferDestinationAccount(
    { ...draft, suggestedAccountId: nextSourceAccountId || undefined },
    accounts
  );
  if (
    suggested &&
    suggested !== nextSourceAccountId &&
    transferableAccounts.some((a) => a.id === suggested)
  ) {
    return suggested;
  }
  return '';
}

function hasExplicitProviderOrAccountCorrespondence(params: {
  outDraft: FinanceSmsDraft;
  inDraft: FinanceSmsDraft;
  outEffectiveType: FinanceSmsDraft['suggestedType'];
  outSrcId?: string;
  outDstId?: string;
  inAccId?: string;
  accounts: Account[];
}): boolean {
  const {
    outDraft,
    inDraft,
    outEffectiveType,
    outSrcId,
    outDstId,
    inAccId,
    accounts,
  } = params;

  // Same resolved account on both legs is never a transfer between two accounts.
  if (outSrcId && inAccId && outSrcId === inAccId) {
    return false;
  }

  // Case 1: Outgoing leg already identified/selected as a transfer targeting the incoming account.
  if (outEffectiveType === 'transfer' && outDstId) {
    if (inAccId) {
      return outDstId === inAccId;
    }
    return outDraft.provider !== inDraft.provider;
  }

  // Case 2: Outgoing leg counterparty/hint unambiguously suggests incoming account (or vice versa).
  const suggestedDestFromOut = suggestTransferDestinationAccount(
    { ...outDraft, suggestedAccountId: outSrcId },
    accounts
  );
  if (suggestedDestFromOut && inAccId && suggestedDestFromOut === inAccId) {
    return true;
  }

  const suggestedSourceFromIn = suggestTransferDestinationAccount(
    { ...inDraft, suggestedAccountId: inAccId },
    accounts
  );
  if (suggestedSourceFromIn && outSrcId && suggestedSourceFromIn === outSrcId) {
    return true;
  }

  // Case 3: Cross-provider pending transfer cues with distinct owned accounts (e.g. CBE -> Telebirr)
  // without grouping ordinary unrelated same-amount expenses/incomes.
  if (outDraft.provider !== inDraft.provider && outSrcId && inAccId && outSrcId !== inAccId) {
    if (outEffectiveType === 'transfer' || outDraft.suggestedType === 'transfer') {
      return true;
    }
    const inProviderLabel = (SMS_PROVIDER_LABELS[inDraft.provider] || inDraft.provider).toLowerCase();
    const outProviderLabel = (SMS_PROVIDER_LABELS[outDraft.provider] || outDraft.provider).toLowerCase();
    const outCp = `${outDraft.counterpartyName ?? ''} ${outDraft.counterpartyHint ?? ''}`.toLowerCase();
    const inCp = `${inDraft.counterpartyName ?? ''} ${inDraft.counterpartyHint ?? ''}`.toLowerCase();
    if (
      outCp.includes(inProviderLabel) ||
      outCp.includes(inDraft.provider.toLowerCase()) ||
      inCp.includes(outProviderLabel) ||
      inCp.includes(outDraft.provider.toLowerCase())
    ) {
      return true;
    }
  }

  return false;
}

/**
 * Groups genuinely matched pending transfer pairs 1-to-1 within the existing 48h window.
 * Never groups drafts merely because their amounts are equal, and never groups ambiguous
 * multi-candidate matches so genuine duplicate alerts stay visible for manual review.
 */
export function buildMatchedPendingTransferPairs(params: {
  drafts: FinanceSmsDraft[];
  accounts: Account[];
  editOverrides?: Record<
    string,
    {
      finalType?: FinanceSmsDraft['suggestedType'];
      finalClassification?: SmsApprovalClassification;
      accountId?: string;
      destinationAccountId?: string;
    }
  >;
}): {
  pairs: MatchedPendingTransferPair[];
  pairedDraftIds: Set<string>;
} {
  const { drafts, accounts, editOverrides } = params;
  const effectiveClassOf = (d: FinanceSmsDraft): SmsApprovalClassification =>
    editOverrides?.[d.id]?.finalClassification ?? effectiveSmsDraftClassification(d);
  const pendingEligible = drafts.filter(
    (d) =>
      d.status === 'needs_review' &&
      !d.isNonLedgerNotice &&
      !isSmsDebtClassification(effectiveClassOf(d)) &&
      effectiveDraftPrincipalCents(d) > 0
  );
  const outgoing = pendingEligible.filter((d) => d.direction === 'outgoing');
  const incoming = pendingEligible.filter((d) => d.direction === 'incoming');

  const effectiveTypeOf = (d: FinanceSmsDraft): FinanceSmsDraft['suggestedType'] =>
    editOverrides?.[d.id]?.finalType ?? d.suggestedType;
  const effectiveAccountOf = (d: FinanceSmsDraft): string | undefined => {
    const ov = editOverrides?.[d.id]?.accountId;
    return ov !== undefined ? (ov.trim() || undefined) : d.suggestedAccountId;
  };
  const effectiveDestOf = (d: FinanceSmsDraft): string | undefined => {
    const ov = editOverrides?.[d.id]?.destinationAccountId;
    return ov !== undefined
      ? (ov.trim() || undefined)
      : d.reviewedDestinationAccountId;
  };

  const candidatesForOut = new Map<string, FinanceSmsDraft[]>();
  const candidatesForIn = new Map<string, FinanceSmsDraft[]>();

  for (const outDraft of outgoing) {
    const outType = effectiveTypeOf(outDraft);
    const outSrcId = effectiveAccountOf(outDraft);
    const outDstId = effectiveDestOf(outDraft);
    for (const inDraft of incoming) {
      if (outDraft.id === inDraft.id) continue;
      if (effectiveDraftPrincipalCents(outDraft) !== effectiveDraftPrincipalCents(inDraft)) continue;
      if (!areDraftsWithin48Hours(outDraft, inDraft)) continue;
      const inAccId = effectiveAccountOf(inDraft);
      if (
        !hasExplicitProviderOrAccountCorrespondence({
          outDraft,
          inDraft,
          outEffectiveType: outType,
          outSrcId,
          outDstId,
          inAccId,
          accounts,
        })
      ) {
        continue;
      }
      candidatesForOut.set(outDraft.id, [...(candidatesForOut.get(outDraft.id) ?? []), inDraft]);
      candidatesForIn.set(inDraft.id, [...(candidatesForIn.get(inDraft.id) ?? []), outDraft]);
    }
  }

  const pairs: MatchedPendingTransferPair[] = [];
  const pairedDraftIds = new Set<string>();

  for (const outDraft of outgoing) {
    const inMatches = candidatesForOut.get(outDraft.id) ?? [];
    if (inMatches.length !== 1) continue;
    const inDraft = inMatches[0];
    const outMatches = candidatesForIn.get(inDraft.id) ?? [];
    if (outMatches.length !== 1) continue;
    if (pairedDraftIds.has(outDraft.id) || pairedDraftIds.has(inDraft.id)) continue;

    const srcId = effectiveAccountOf(outDraft);
    const rawDestId = effectiveDestOf(outDraft) ?? effectiveAccountOf(inDraft);
    const destId = rawDestId && rawDestId !== srcId ? rawDestId : undefined;

    pairedDraftIds.add(outDraft.id);
    pairedDraftIds.add(inDraft.id);
    pairs.push({
      primaryDraft: outDraft,
      counterpartDraft: inDraft,
      sourceAccountId: srcId,
      destinationAccountId: destId,
    });
  }

  return { pairs, pairedDraftIds };
}

/**
 * Compares recorded ledger balances for active ETB accounts against the most recent
 * SMS-reported balance snapshot referencing that account (if any).
 * Never assumes balances match and never mutates ledger state.
 */
export function buildAccountReconciliationSummaries(params: {
  accounts: Account[];
  entries: JournalEntry[];
  postings: Posting[];
  smsDrafts: FinanceSmsDraft[];
}): AccountReconciliationSummary[] {
  const { accounts, entries, postings, smsDrafts } = params;
  const activeEtbAccounts = accounts.filter(
    (a) => !a.isSystem && !a.isArchived && isEtbCurrency(a.currencyCode)
  );

  return activeEtbAccounts.map((acc) => {
    const recordedBalanceCents = calculateV7AccountBalance(acc, postings, entries);
    const matchingDrafts = smsDrafts.filter(
      (d) => d.status !== 'dismissed' && matchesAccountFallback(d, acc)
    );
    const pendingDraftCountForAccount = matchingDrafts.filter(
      (d) => d.status === 'needs_review' || d.status === 'unrecognized'
    ).length;

    const draftsWithBalance = matchingDrafts
      .filter((d) => typeof d.reportedBalanceCents === 'number')
      .sort((a, b) => getDraftSortTimestampMs(b) - getDraftSortTimestampMs(a));

    const latest = draftsWithBalance[0];
    if (!latest || typeof latest.reportedBalanceCents !== 'number') {
      return {
        accountId: acc.id,
        accountName: acc.name,
        recordedBalanceCents,
        isDiscrepancy: false,
        pendingDraftCountForAccount,
      };
    }

    const differenceCents = latest.reportedBalanceCents - recordedBalanceCents;
    return {
      accountId: acc.id,
      accountName: acc.name,
      recordedBalanceCents,
      reportedBalanceCents: latest.reportedBalanceCents,
      differenceCents,
      isDiscrepancy: differenceCents !== 0,
      latestDraftId: latest.id,
      latestDraftStatus: latest.status,
      latestReportedAtIso: latest.transactionDateIso || latest.transactionTimestampIso || latest.receivedAtUtc,
      latestProviderLabel: SMS_PROVIDER_LABELS[latest.provider] || latest.provider.toUpperCase(),
      pendingDraftCountForAccount,
    };
  });
}

function extractTransferAccountsFromPostings(
  entryId: string,
  postings: Posting[]
): { sourceAccountId?: string; destinationAccountId?: string } {
  const entryPostings = postings.filter((p) => p.entryId === entryId);
  const destPosting = entryPostings.find(
    (p) =>
      p.direction === 'debit' &&
      !p.categoryId &&
      p.accountId !== SYSTEM_CONTROL_ACCOUNT_IDS.expense &&
      !p.id.endsWith('-dr-fee')
  );
  const srcPosting = entryPostings.find(
    (p) =>
      p.direction === 'credit' &&
      p.accountId !== SYSTEM_CONTROL_ACCOUNT_IDS.expense
  );
  return {
    sourceAccountId: srcPosting?.accountId,
    destinationAccountId: destPosting?.accountId,
  };
}

/**
 * Checks whether a pending (`needs_review`) SMS draft is the unapproved counterpart
 * of an already-approved transfer draft within the 48-hour matching window.
 *
 * When `entries` are supplied, requires the linked transfer JournalEntry to exist and
 * remain non-voided (`!isVoided` and `entryType === 'transfer'`), so voided transfers or
 * restored snapshots without that entry do not falsely block review.
 * When `postings` are supplied, verifies actual transfer source/destination accounts.
 */
export function findMatchedApprovedTransferCounterpart(params: {
  draft: FinanceSmsDraft;
  allDrafts: FinanceSmsDraft[];
  accounts?: Account[];
  entries?: JournalEntry[];
  postings?: Posting[];
  selectedAccountId?: string;
}): MatchedApprovedTransferCounterpart | null {
  const { draft, allDrafts, accounts = [], entries, postings, selectedAccountId } = params;
  const draftClass = effectiveSmsDraftClassification(draft);
  if (
    draft.status !== 'needs_review' ||
    draft.isNonLedgerNotice ||
    isSmsDebtClassification(draftClass) ||
    effectiveDraftPrincipalCents(draft) <= 0 ||
    (draft.direction !== 'incoming' && draft.direction !== 'outgoing')
  ) {
    return null;
  }

  for (const other of allDrafts) {
    if (other.id === draft.id) continue;
    if (other.status !== 'approved' || other.isNonLedgerNotice) continue;
    if (effectiveSmsDraftClassification(other) !== 'transfer') continue;
    const approvedIds = getApprovedSmsEntryIds(other);
    const approvedEntryId = approvedIds[0];
    if (!approvedEntryId) continue;
    if (effectiveDraftPrincipalCents(other) !== effectiveDraftPrincipalCents(draft)) continue;
    if (!areDraftsWithin48Hours(draft, other)) continue;

    const oppositeDirection =
      (other.direction === 'outgoing' && draft.direction === 'incoming') ||
      (other.direction === 'incoming' && draft.direction === 'outgoing');
    if (!oppositeDirection) continue;

    if (entries) {
      const linkedEntry = entries.find((e) => e.id === approvedEntryId);
      if (!linkedEntry || linkedEntry.isVoided || linkedEntry.entryType !== 'transfer') {
        continue;
      }
    }

    const postingAccounts = postings
      ? extractTransferAccountsFromPostings(approvedEntryId, postings)
      : undefined;

    const candidateAccountIds = new Set<string>();
    if (draft.suggestedAccountId?.trim()) {
      candidateAccountIds.add(draft.suggestedAccountId.trim());
    }
    if (selectedAccountId?.trim()) {
      candidateAccountIds.add(selectedAccountId.trim());
    }

    const matchesWithTargetAcc = (targetAccId?: string): boolean => {
      if (other.direction === 'outgoing') {
        const srcId = postingAccounts?.sourceAccountId ?? other.suggestedAccountId;
        const dstId =
          postingAccounts?.destinationAccountId ?? other.reviewedDestinationAccountId;
        if (srcId && targetAccId && srcId === targetAccId) {
          return false;
        }
        if (!targetAccId && dstId && accounts.length > 0) {
          const destAcc = accounts.find((a) => a.id === dstId);
          if (destAcc?.subType === 'savings_vault') {
            return false;
          }
        }
        return hasExplicitProviderOrAccountCorrespondence({
          outDraft: other,
          inDraft: draft,
          outEffectiveType: 'transfer',
          outSrcId: srcId,
          outDstId: dstId,
          inAccId: targetAccId,
          accounts,
        });
      }

      const srcId = postingAccounts?.sourceAccountId;
      const dstId = postingAccounts?.destinationAccountId ?? other.suggestedAccountId;
      if (dstId && targetAccId && dstId === targetAccId) {
        return false;
      }
      if (srcId && targetAccId) {
        return srcId === targetAccId;
      }
      return hasExplicitProviderOrAccountCorrespondence({
        outDraft: draft,
        inDraft: other,
        outEffectiveType: 'transfer',
        outSrcId: targetAccId,
        outDstId: dstId,
        inAccId: other.suggestedAccountId,
        accounts,
      });
    };

    const matched =
      candidateAccountIds.size > 0
        ? Array.from(candidateAccountIds).some((accId) => matchesWithTargetAcc(accId))
        : matchesWithTargetAcc(undefined);

    if (matched) {
      return {
        approvedDraft: other,
        approvedEntryId,
        sourceAccountId: postingAccounts?.sourceAccountId ?? other.suggestedAccountId,
        destinationAccountId:
          postingAccounts?.destinationAccountId ?? other.reviewedDestinationAccountId,
      };
    }
  }

  return null;
}

/**
 * Classifies whether a parsed SMS draft needs user clarification or extra caution
 * before approval (missing account/destination, unclear type/direction, amount mismatch,
 * estimated date, POS notice, already-approved transfer counterpart, or possible duplicate/pair).
 */
export function classifySmsDraftReviewIssues(params: {
  draft: FinanceSmsDraft;
  allDrafts: FinanceSmsDraft[];
  selectedType?: FinanceSmsDraft['suggestedType'];
  selectedClassification?: SmsApprovalClassification;
  selectedAccountId?: string;
  selectedDestinationAccountId?: string;
  selectedPartyId?: string;
  selectedDebtId?: string;
  selectedPrincipalCentsOverride?: number;
  accounts?: Account[];
  entries?: JournalEntry[];
  postings?: Posting[];
  parties?: Party[];
  debts?: Debt[];
  allocations?: SettlementAllocation[];
}): SmsDraftReviewIssueSummary {
  const { draft, allDrafts } = params;
  const effectiveClassification: SmsApprovalClassification =
    params.selectedClassification ??
    (params.selectedType && params.selectedType !== 'unknown'
      ? params.selectedType
      : effectiveSmsDraftClassification(draft));
  const effectiveType = baseSuggestedTypeForClassification(effectiveClassification);
  const effectiveAccountId =
    params.selectedAccountId !== undefined ? params.selectedAccountId : draft.suggestedAccountId;
  const effectiveDestinationId =
    params.selectedDestinationAccountId !== undefined
      ? params.selectedDestinationAccountId
      : draft.reviewedDestinationAccountId;
  const effectivePartyId =
    params.selectedPartyId !== undefined ? params.selectedPartyId : draft.reviewedPartyId;
  const effectiveDebtId =
    params.selectedDebtId !== undefined ? params.selectedDebtId : draft.reviewedDebtId;

  const warnings: string[] = [];
  const nonLedgerNotice = draft.isNonLedgerNotice;
  const invalidDirectionClass =
    effectiveClassification !== 'unknown' &&
    !isClassificationAllowedForDirection(effectiveClassification, draft.direction);
  const uncertainTypeOrDirection =
    effectiveType === 'unknown' || draft.direction === 'uncertain' || invalidDirectionClass;
  const missingAccount = !nonLedgerNotice && !effectiveAccountId?.trim();
  const missingDestination =
    !nonLedgerNotice &&
    effectiveClassification === 'transfer' &&
    (!effectiveDestinationId?.trim() || effectiveDestinationId === effectiveAccountId);

  const isLendOrBorrow =
    effectiveClassification === 'lend' || effectiveClassification === 'borrow';
  let missingPerson = false;
  if (!nonLedgerNotice && isLendOrBorrow) {
    const cleanPartyId = effectivePartyId?.trim() || '';
    if (!cleanPartyId) {
      missingPerson = true;
    } else if (params.parties) {
      const matchedParty = params.parties.find((p) => p.id === cleanPartyId);
      if (!matchedParty || matchedParty.isArchived) {
        missingPerson = true;
      }
    }
  }

  const effectivePrincipal =
    params.selectedPrincipalCentsOverride !== undefined &&
    params.selectedPrincipalCentsOverride > 0
      ? params.selectedPrincipalCentsOverride
      : effectiveDraftPrincipalCents(draft);
  const isSettlementClass =
    effectiveClassification === 'repay_debt' ||
    effectiveClassification === 'collect_repayment';
  let missingDebt = false;
  let debtOverpayment = false;
  if (!nonLedgerNotice && isSettlementClass) {
    const cleanDebtId = effectiveDebtId?.trim() || '';
    const targetDebt =
      cleanDebtId && params.debts
        ? params.debts.find((d) => d.id === cleanDebtId)
        : undefined;
    const expectedDebtType =
      effectiveClassification === 'repay_debt' ? 'payable' : 'receivable';
    if (!cleanDebtId) {
      missingDebt = true;
    } else if (params.debts) {
      if (
        !targetDebt ||
        targetDebt.status !== 'active' ||
        targetDebt.outstandingCents <= 0 ||
        targetDebt.debtType !== expectedDebtType
      ) {
        missingDebt = true;
      } else {
        let isDebtEtbEligible = !targetDebt.currencyCode || isEtbCurrency(targetDebt.currencyCode);
        if (isDebtEtbEligible && params.accounts && params.entries && params.postings) {
          const classifications = classifyAllJournalEntries({
            accounts: params.accounts,
            entries: params.entries,
            postings: params.postings,
            debts: [targetDebt],
            allocations: params.allocations,
          });
          isDebtEtbEligible = Boolean(classifications.get(targetDebt.originEntryId)?.isEligibleEtb);
        }
        if (!isDebtEtbEligible) {
          missingDebt = true;
        } else if (effectivePrincipal > targetDebt.outstandingCents) {
          debtOverpayment = true;
          warnings.push(
            `SMS principal (${(effectivePrincipal / 100).toFixed(2)} ETB) exceeds remaining debt balance (${(targetDebt.outstandingCents / 100).toFixed(2)} ETB). Review fee allocation or choose another debt.`
          );
        }
      }
    }
  }

  const effectiveFee = effectiveDraftFeeCents(draft);
  const hasReviewedFeeOrPrincipal =
    draft.reviewedFeeCents !== undefined || draft.reviewedPrincipalCents !== undefined;
  const resolvedMismatchByEdit =
    hasReviewedFeeOrPrincipal &&
    (draft.totalAmountCents === undefined ||
      effectivePrincipal + effectiveFee === draft.totalAmountCents);
  const amountMismatch = Boolean(draft.hasAmountMismatch) && !resolvedMismatchByEdit;
  const estimatedDate = Boolean(draft.isDateEstimated);

  if (nonLedgerNotice) {
    warnings.push('Card authorization or lock notice — not a settled transaction.');
  }
  if (uncertainTypeOrDirection) {
    warnings.push('Transaction type or direction is unclear. Choose a valid classification before approving.');
  }
  if (missingAccount) {
    warnings.push('No matching account found. Select an account before approving.');
  }
  if (missingDestination) {
    warnings.push('Select a different destination account for this transfer.');
  }
  if (missingPerson) {
    warnings.push(
      effectiveClassification === 'lend'
        ? 'Select an active person before approving this lending SMS.'
        : 'Select an active lender before approving this borrowing SMS.'
    );
  }
  if (missingDebt) {
    warnings.push(
      effectiveClassification === 'repay_debt'
        ? 'Select an active payable debt to repay before approving.'
        : 'Select an active receivable debt to collect before approving.'
    );
  }
  if (amountMismatch) {
    warnings.push('SMS total does not match principal + fees. Open Edit to confirm or correct the fee before approving.');
  }
  if (estimatedDate) {
    warnings.push('Date was estimated from import time. Confirm the transaction date.');
  }

  const matchedApprovedTransfer = findMatchedApprovedTransferCounterpart({
    draft: {
      ...draft,
      reviewedClassification: effectiveClassification,
    },
    allDrafts,
    accounts: params.accounts,
    entries: params.entries,
    postings: params.postings,
    selectedAccountId: effectiveAccountId,
  });

  const isMatchedCompleteTransfer =
    !nonLedgerNotice &&
    effectiveClassification === 'transfer' &&
    !missingAccount &&
    !missingDestination &&
    !uncertainTypeOrDirection;

  let possiblePairOrDuplicateTitle: string | undefined;
  let isMatchedApprovedTransferCounterpart = false;
  let linkedApprovedDraftId: string | undefined;
  let linkedApprovedEntryId: string | undefined;

  if (matchedApprovedTransfer) {
    isMatchedApprovedTransferCounterpart = true;
    linkedApprovedDraftId = matchedApprovedTransfer.approvedDraft.id;
    linkedApprovedEntryId = matchedApprovedTransfer.approvedEntryId;
    const otherLabel =
      SMS_PROVIDER_LABELS[matchedApprovedTransfer.approvedDraft.provider] ||
      matchedApprovedTransfer.approvedDraft.provider.toUpperCase();
    possiblePairOrDuplicateTitle = `Already recorded by an already-approved ${otherLabel} transfer (${matchedApprovedTransfer.approvedEntryId}). Ignore this alert to remove it from Inbox without posting a duplicate.`;
    warnings.push(possiblePairOrDuplicateTitle);
  } else if (!nonLedgerNotice && effectivePrincipal > 0) {
    const candidate = allDrafts.find((other) => {
      if (other.id === draft.id || other.status === 'dismissed' || other.isNonLedgerNotice) {
        return false;
      }
      if (effectiveDraftPrincipalCents(other) !== effectivePrincipal) return false;
      if (!areDraftsWithin48Hours(draft, other)) return false;
      const otherEntryIds = getApprovedSmsEntryIds(other);
      if (other.status === 'approved' && otherEntryIds.length > 0 && params.entries) {
        const hasActiveEntry = otherEntryIds.some((eid) => {
          const linked = params.entries!.find((e) => e.id === eid);
          return linked && !linked.isVoided;
        });
        if (!hasActiveEntry) {
          return false;
        }
      }
      const oppositeDirection =
        (draft.direction === 'outgoing' && other.direction === 'incoming') ||
        (draft.direction === 'incoming' && other.direction === 'outgoing');
      const sameProvider = draft.provider === other.provider;

      if (oppositeDirection && isMatchedCompleteTransfer && other.status !== 'approved') {
        const matchesCounterpartAccount = other.suggestedAccountId
          ? draft.direction === 'outgoing'
            ? other.suggestedAccountId === effectiveDestinationId
            : other.suggestedAccountId === effectiveAccountId
          : !sameProvider;
        if (matchesCounterpartAccount) {
          return false;
        }
      }

      return oppositeDirection || sameProvider;
    });

    if (candidate) {
      const otherLabel = SMS_PROVIDER_LABELS[candidate.provider] || candidate.provider.toUpperCase();
      if (
        (draft.direction === 'outgoing' && candidate.direction === 'incoming') ||
        (draft.direction === 'incoming' && candidate.direction === 'outgoing')
      ) {
        possiblePairOrDuplicateTitle =
          candidate.status === 'approved'
            ? `Possible transfer pair with an already-approved ${otherLabel} draft. Ignore this draft if the transfer is already recorded.`
            : `Possible transfer pair with a ${otherLabel} draft (${candidate.status.replace('_', ' ')}). Verify to avoid double counting.`;
      } else {
        possiblePairOrDuplicateTitle = `Similar ${otherLabel} draft with the same amount exists nearby. Check for duplicates.`;
      }
      warnings.push(possiblePairOrDuplicateTitle);
    }
  }

  const isUncertain =
    nonLedgerNotice ||
    uncertainTypeOrDirection ||
    missingAccount ||
    missingDestination ||
    missingPerson ||
    missingDebt ||
    debtOverpayment ||
    amountMismatch ||
    estimatedDate ||
    draft.confidence === 'low' ||
    draft.confidence === 'unrecognized' ||
    Boolean(possiblePairOrDuplicateTitle);

  const canQuickApprove =
    (draft.status === 'needs_review' || draft.status === 'unrecognized') &&
    !nonLedgerNotice &&
    !isMatchedApprovedTransferCounterpart &&
    !amountMismatch &&
    !invalidDirectionClass &&
    effectiveType !== 'unknown' &&
    effectivePrincipal > 0 &&
    !missingAccount &&
    !missingDestination &&
    !missingPerson &&
    !missingDebt &&
    !debtOverpayment;

  const severity: SmsDraftReviewSeverity = possiblePairOrDuplicateTitle
    ? 'duplicate_or_pair'
    : missingAccount ||
        missingDestination ||
        missingPerson ||
        missingDebt ||
        debtOverpayment ||
        uncertainTypeOrDirection
      ? 'action_required'
      : amountMismatch || draft.confidence === 'low'
        ? 'warning'
        : nonLedgerNotice || estimatedDate
          ? 'info'
          : 'ready';

  return {
    isUncertain,
    canQuickApprove,
    missingAccount,
    missingDestination,
    missingPerson,
    missingDebt,
    debtOverpayment,
    uncertainTypeOrDirection,
    amountMismatch,
    estimatedDate,
    nonLedgerNotice,
    possiblePairOrDuplicateTitle,
    isMatchedApprovedTransferCounterpart,
    ...(linkedApprovedDraftId ? { linkedApprovedDraftId } : {}),
    ...(linkedApprovedEntryId ? { linkedApprovedEntryId } : {}),
    warnings,
    severity,
    shouldAutoExpandEdit: false,
  };
}
