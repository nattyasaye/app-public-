/**
 * Stage 4 Finance Reconciliation & SMS Review Classification Helpers (Pure Domain)
 *
 * - Read-only derivations over existing double-entry balances and local SMS drafts.
 * - Never mutates ledger balances, creates parallel balances, or auto-posts SMS drafts.
 */

import { Account, JournalEntry, Posting } from './doubleEntryFinance';
import { calculateV7AccountBalance, isEtbCurrency } from './financeV7Engine';
import { FinanceSmsDraft, SMS_PROVIDER_LABELS } from './financeSms';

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

export interface SmsDraftReviewIssueSummary {
  isUncertain: boolean;
  canQuickApprove: boolean;
  missingAccount: boolean;
  missingDestination: boolean;
  uncertainTypeOrDirection: boolean;
  amountMismatch: boolean;
  estimatedDate: boolean;
  nonLedgerNotice: boolean;
  possiblePairOrDuplicateTitle?: string;
  warnings: string[];
}

function getDraftSortTimestampMs(draft: FinanceSmsDraft): number {
  const candidate = draft.transactionTimestampIso || draft.receivedAtUtc || draft.createdAt;
  const parsed = Date.parse(candidate);
  return Number.isNaN(parsed) ? 0 : parsed;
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

/**
 * Classifies whether a parsed SMS draft needs user clarification or extra caution
 * before approval (missing account/destination, unclear type/direction, amount mismatch,
 * estimated date, POS notice, or possible duplicate/transfer pair).
 */
export function classifySmsDraftReviewIssues(params: {
  draft: FinanceSmsDraft;
  allDrafts: FinanceSmsDraft[];
  selectedType?: FinanceSmsDraft['suggestedType'];
  selectedAccountId?: string;
  selectedDestinationAccountId?: string;
}): SmsDraftReviewIssueSummary {
  const { draft, allDrafts } = params;
  const effectiveType = params.selectedType ?? draft.suggestedType;
  const effectiveAccountId =
    params.selectedAccountId !== undefined ? params.selectedAccountId : draft.suggestedAccountId;
  const effectiveDestinationId = params.selectedDestinationAccountId;

  const warnings: string[] = [];
  const nonLedgerNotice = draft.isNonLedgerNotice;
  const uncertainTypeOrDirection =
    effectiveType === 'unknown' || draft.direction === 'uncertain';
  const missingAccount = !nonLedgerNotice && !effectiveAccountId?.trim();
  const missingDestination =
    !nonLedgerNotice &&
    effectiveType === 'transfer' &&
    (!effectiveDestinationId?.trim() || effectiveDestinationId === effectiveAccountId);
  const amountMismatch = Boolean(draft.hasAmountMismatch);
  const estimatedDate = Boolean(draft.isDateEstimated);

  if (nonLedgerNotice) {
    warnings.push('Card authorization or lock notice — not a settled transaction.');
  }
  if (uncertainTypeOrDirection) {
    warnings.push('Transaction type or direction is unclear. Choose Expense, Income, or Transfer.');
  }
  if (missingAccount) {
    warnings.push('No matching account found. Select an account before approving.');
  }
  if (missingDestination) {
    warnings.push('Select a different destination account for this transfer.');
  }
  if (amountMismatch) {
    warnings.push('SMS total does not match principal + fees. Verify amounts carefully.');
  }
  if (estimatedDate) {
    warnings.push('Date was estimated from import time. Confirm the transaction date.');
  }

  const isMatchedCompleteTransfer =
    !nonLedgerNotice &&
    effectiveType === 'transfer' &&
    !missingAccount &&
    !missingDestination &&
    !uncertainTypeOrDirection;

  let possiblePairOrDuplicateTitle: string | undefined;
  if (!nonLedgerNotice && draft.principalCents > 0) {
    const draftTimeMs = getDraftSortTimestampMs(draft);
    const candidate = allDrafts.find((other) => {
      if (other.id === draft.id || other.status === 'dismissed' || other.isNonLedgerNotice) {
        return false;
      }
      if (other.principalCents !== draft.principalCents) return false;
      const otherTimeMs = getDraftSortTimestampMs(other);
      const within48h =
        draftTimeMs > 0 && otherTimeMs > 0
          ? Math.abs(draftTimeMs - otherTimeMs) <= 48 * 3600 * 1000
          : other.transactionDateIso &&
            draft.transactionDateIso &&
            other.transactionDateIso === draft.transactionDateIso;
      if (!within48h) return false;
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
    amountMismatch ||
    estimatedDate ||
    draft.confidence === 'low' ||
    draft.confidence === 'unrecognized' ||
    Boolean(possiblePairOrDuplicateTitle);

  const canQuickApprove =
    (draft.status === 'needs_review' || draft.status === 'unrecognized') &&
    !nonLedgerNotice &&
    effectiveType !== 'unknown' &&
    draft.principalCents > 0 &&
    !missingAccount &&
    !missingDestination;

  return {
    isUncertain,
    canQuickApprove,
    missingAccount,
    missingDestination,
    uncertainTypeOrDirection,
    amountMismatch,
    estimatedDate,
    nonLedgerNotice,
    possiblePairOrDuplicateTitle,
    warnings,
  };
}
