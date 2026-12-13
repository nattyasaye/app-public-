/**
 * Daywell Web Preview — Financial SMS Draft Persistence & Review Service (Stage 5)
 *
 * Core Invariants:
 * - Local-only storage (`daywell_finance_sms_drafts`), explicitly excluded from
 *   SharedStateBridge canonical backups/snapshots and DataPortabilityService exports.
 * - SMS messages NEVER create ledger postings automatically.
 * - Ledger mutations occur strictly upon explicit user approval via `approveDraft`.
 */

import { EthiopiaClock } from '../domain/date';
import {
  Account,
  Debt,
  DoubleEntryValidationError,
  JournalEntry,
  Party,
  Posting,
  SettlementAllocation,
  SimpleTransaction,
  TransactionCategory,
} from '../domain/doubleEntryFinance';
import {
  SharedSavingsGoal,
  syncVaultSavingsGoalsV7,
} from '../domain/financeV7Engine';
import {
  buildApprovedSmsLedgerEntry,
  FinanceSmsDraft,
  findDuplicateSmsDraft,
  parseFinancialSmsMessage,
  repairExistingSmsDraft,
  SMS_PROVIDER_LABELS,
  SmsApprovalClassification,
  SmsApprovedClassification,
  SmsDraftApprovalBuildResult,
  SmsDraftStatus,
  SmsImportBatchSummary,
  SmsProvider,
  SmsSplitAllocation,
  SmsSuggestedTransactionType,
} from '../domain/financeSms';
import { findMatchedApprovedTransferCounterpart } from '../domain/financeReconciliation';

export const FINANCE_SMS_DRAFTS_STORAGE_KEY = 'daywell_finance_sms_drafts';
export const FINANCE_SMS_PENDING_APPROVAL_KEY = 'daywell_finance_sms_pending_approval_v1';

export interface SmsDraftStorageLike {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
  removeItem?(key: string): void;
}

export interface PendingSmsApprovalIntent {
  version: 1;
  draftId: string;
  entryId: string;
  entryIds?: string[];
  postingIds: string[];
  debtIds?: string[];
  allocationIds?: string[];
  previousUpdatedDebts?: Debt[];
  simpleTxId: string;
  simpleTxIds?: string[];
  addedFeeCategoryId?: string;
  previousSavingsGoals?: SharedSavingsGoal[];
  previousDraft: FinanceSmsDraft;
  createdAt: string;
}

export interface SmsApprovalRecoveryResult {
  recovered: boolean;
  outcome?: 'rolled_back' | 'finalized_completed';
  draftId?: string;
  entryId?: string;
  entryIds?: string[];
  postingIds?: string[];
  debtIds?: string[];
  allocationIds?: string[];
  restoredDebts?: Debt[];
  simpleTxId?: string;
  simpleTxIds?: string[];
  addedFeeCategoryId?: string;
}

function resolveStorage(storage?: SmsDraftStorageLike): SmsDraftStorageLike | null {
  if (storage) return storage;
  try {
    if (typeof localStorage !== 'undefined') {
      return localStorage;
    }
  } catch {
    // Restricted storage environment
  }
  return null;
}

function clearStorageKey(store: SmsDraftStorageLike, key: string): void {
  if (typeof store.removeItem === 'function') {
    store.removeItem(key);
  } else {
    store.setItem(key, '');
  }
}

function readStoredArraySafe<T>(
  store: SmsDraftStorageLike,
  key: string
): { exists: boolean; items: T[] } {
  const raw = store.getItem(key);
  if (raw === null || raw === '') {
    return { exists: false, items: [] };
  }
  try {
    const parsed = JSON.parse(raw);
    if (Array.isArray(parsed)) {
      return { exists: true, items: parsed as T[] };
    }
  } catch {
    // Ignore malformed collection JSON during recovery inspection
  }
  return { exists: true, items: [] };
}

function isValidPendingIntent(value: unknown): value is PendingSmsApprovalIntent {
  if (!value || typeof value !== 'object') return false;
  const candidate = value as Record<string, unknown>;
  const hasEntryIds =
    candidate.entryIds === undefined ||
    (Array.isArray(candidate.entryIds) &&
      candidate.entryIds.every((id) => typeof id === 'string' && id.length > 0));
  const hasDebtIds =
    candidate.debtIds === undefined ||
    (Array.isArray(candidate.debtIds) &&
      candidate.debtIds.every((id) => typeof id === 'string' && id.length > 0));
  const hasAllocationIds =
    candidate.allocationIds === undefined ||
    (Array.isArray(candidate.allocationIds) &&
      candidate.allocationIds.every((id) => typeof id === 'string' && id.length > 0));
  const hasPreviousUpdatedDebts =
    candidate.previousUpdatedDebts === undefined ||
    (Array.isArray(candidate.previousUpdatedDebts) &&
      candidate.previousUpdatedDebts.every(
        (d) =>
          Boolean(
            d &&
              typeof d === 'object' &&
              typeof (d as { id?: unknown }).id === 'string' &&
              typeof (d as { originEntryId?: unknown }).originEntryId === 'string'
          )
      ));
  const hasSimpleTxIds =
    candidate.simpleTxIds === undefined ||
    (Array.isArray(candidate.simpleTxIds) &&
      candidate.simpleTxIds.every((id) => typeof id === 'string' && id.length > 0));
  const hasSimpleTxIdentity =
    typeof candidate.simpleTxId === 'string' &&
    (candidate.simpleTxId.length > 0 ||
      (Array.isArray(candidate.debtIds) && candidate.debtIds.length > 0) ||
      (Array.isArray(candidate.allocationIds) && candidate.allocationIds.length > 0) ||
      Array.isArray(candidate.simpleTxIds));
  return (
    candidate.version === 1 &&
    typeof candidate.draftId === 'string' &&
    candidate.draftId.length > 0 &&
    typeof candidate.entryId === 'string' &&
    candidate.entryId.length > 0 &&
    hasEntryIds &&
    hasDebtIds &&
    hasAllocationIds &&
    hasPreviousUpdatedDebts &&
    hasSimpleTxIds &&
    Array.isArray(candidate.postingIds) &&
    candidate.postingIds.every((id) => typeof id === 'string' && id.length > 0) &&
    hasSimpleTxIdentity &&
    Boolean(
      candidate.previousDraft &&
        typeof candidate.previousDraft === 'object' &&
        typeof (candidate.previousDraft as { id?: unknown }).id === 'string'
    )
  );
}

function sortDraftsDesc(drafts: FinanceSmsDraft[]): FinanceSmsDraft[] {
  return [...drafts].sort((a, b) => {
    const recCmp = b.receivedAtUtc.localeCompare(a.receivedAtUtc);
    if (recCmp !== 0) return recCmp;
    return b.createdAt.localeCompare(a.createdAt);
  });
}

/**
 * Splits a multi-message paste block into individual SMS messages.
 * Supports explicit `---` separators or blank-line paragraph breaks.
 */
export function splitSmsBatchInput(rawInput: string): string[] {
  const normalized = rawInput.replace(/\r\n?/g, '\n').trim();
  if (!normalized) return [];

  const chunks = normalized.split(/\n\s*---+\s*\n|\n\s*\n+/g);
  return chunks.map((chunk) => chunk.trim()).filter((chunk) => chunk.length > 0);
}

export class FinanceSmsService {
  public static readonly STORAGE_KEY = FINANCE_SMS_DRAFTS_STORAGE_KEY;
  public static readonly PENDING_APPROVAL_KEY = FINANCE_SMS_PENDING_APPROVAL_KEY;

  /**
   * Checks for an interrupted SMS approval write-ahead intent (`daywell_finance_sms_pending_approval_v1`).
   * - If all ledger records and the `approved` draft status were completely committed (only intent cleanup
   *   was interrupted), finalizes by clearing the intent key without undoing the valid transaction.
   * - If the approval was interrupted mid-commit (partial ledger keys or missing `approved` draft status),
   *   idempotently rolls back any partial ledger records and restores the draft to its pre-approval state
   *   before clearing the intent key.
   */
  public static recoverPendingApproval(
    storage?: SmsDraftStorageLike
  ): SmsApprovalRecoveryResult {
    const store = resolveStorage(storage);
    if (!store) return { recovered: false };

    let rawIntent: string | null = null;
    try {
      rawIntent = store.getItem(FINANCE_SMS_PENDING_APPROVAL_KEY);
    } catch {
      return { recovered: false };
    }
    if (!rawIntent || !rawIntent.trim()) {
      return { recovered: false };
    }

    let parsedIntent: unknown;
    try {
      parsedIntent = JSON.parse(rawIntent);
    } catch {
      clearStorageKey(store, FINANCE_SMS_PENDING_APPROVAL_KEY);
      return { recovered: false };
    }

    if (!isValidPendingIntent(parsedIntent)) {
      clearStorageKey(store, FINANCE_SMS_PENDING_APPROVAL_KEY);
      return { recovered: false };
    }

    const intent = parsedIntent;
    const targetEntryIds =
      intent.entryIds && intent.entryIds.length > 0 ? intent.entryIds : [intent.entryId];
    const targetEntryIdSet = new Set(targetEntryIds);
    const postingIdSet = new Set(intent.postingIds);
    const targetSimpleTxIds =
      intent.simpleTxIds !== undefined
        ? intent.simpleTxIds
        : intent.simpleTxId
          ? [intent.simpleTxId]
          : [];
    const targetSimpleTxIdSet = new Set(targetSimpleTxIds);
    const targetDebtIds = intent.debtIds ?? [];
    const targetDebtIdSet = new Set(targetDebtIds);
    const targetAllocationIds = intent.allocationIds ?? [];
    const targetAllocationIdSet = new Set(targetAllocationIds);
    const previousUpdatedDebts = intent.previousUpdatedDebts ?? [];

    const storedEntries = readStoredArraySafe<JournalEntry>(store, 'daywell_journal_entries');
    const storedPostings = readStoredArraySafe<Posting>(store, 'daywell_postings');
    const storedDebts = readStoredArraySafe<Debt>(store, 'daywell_debts');
    const storedAllocations = readStoredArraySafe<SettlementAllocation>(
      store,
      'daywell_settlement_allocations'
    );
    const storedFinanceTxs = readStoredArraySafe<SimpleTransaction>(
      store,
      'daywell_finance_transactions'
    );
    const storedLegacyTxs = readStoredArraySafe<SimpleTransaction>(store, 'daywell_transactions');
    const storedDrafts = readStoredArraySafe<FinanceSmsDraft>(
      store,
      FINANCE_SMS_DRAFTS_STORAGE_KEY
    );

    const hasEntries = targetEntryIds.every((eid) =>
      storedEntries.items.some((e) => e && e.id === eid)
    );
    const entryPostings = storedPostings.items.filter(
      (p) => p && targetEntryIdSet.has(p.entryId)
    );
    const hasAllPostings =
      intent.postingIds.length > 0 &&
      intent.postingIds.every((pid) => entryPostings.some((p) => p.id === pid));
    const hasFinanceTxs = targetSimpleTxIds.every((tid) =>
      storedFinanceTxs.items.some((t) => t && t.id === tid)
    );
    const hasLegacyTxs = targetSimpleTxIds.every((tid) =>
      storedLegacyTxs.items.some((t) => t && t.id === tid)
    );
    const hasDebts = targetDebtIds.every((did) =>
      storedDebts.items.some((d) => d && d.id === did)
    );
    const hasAllocations = targetAllocationIds.every((aid) =>
      storedAllocations.items.some((a) => a && a.id === aid)
    );
    const hasUpdatedDebts = previousUpdatedDebts.every((prev) => {
      const current = storedDebts.items.find((d) => d && d.id === prev.id);
      return Boolean(current && current.outstandingCents !== prev.outstandingCents);
    });
    const currentDraft = storedDrafts.items.find((d) => d && d.id === intent.draftId);
    const isDraftApproved = Boolean(
      currentDraft &&
        currentDraft.status === 'approved' &&
        (currentDraft.approvedEntryId === intent.entryId ||
          targetEntryIds.every((eid) => currentDraft.approvedEntryIds?.includes(eid)))
    );

    if (
      hasEntries &&
      hasAllPostings &&
      hasFinanceTxs &&
      hasLegacyTxs &&
      hasDebts &&
      hasAllocations &&
      hasUpdatedDebts &&
      isDraftApproved
    ) {
      clearStorageKey(store, FINANCE_SMS_PENDING_APPROVAL_KEY);
      return {
        recovered: true,
        outcome: 'finalized_completed',
        draftId: intent.draftId,
        entryId: intent.entryId,
        entryIds: targetEntryIds,
      };
    }

    // Interrupted mid-commit: idempotently roll back draft first, then partial ledger records,
    // resync savings goals, and clear the pending approval intent LAST.
    if (storedDrafts.exists) {
      const draftIdx = storedDrafts.items.findIndex((d) => d && d.id === intent.draftId);
      if (draftIdx !== -1) {
        const existingDraft = storedDrafts.items[draftIdx];
        const needsDraftRestore =
          existingDraft.status !== intent.previousDraft.status ||
          existingDraft.approvedEntryId !== intent.previousDraft.approvedEntryId ||
          JSON.stringify(existingDraft.approvedEntryIds ?? []) !==
            JSON.stringify(intent.previousDraft.approvedEntryIds ?? []) ||
          existingDraft.updatedAt !== intent.previousDraft.updatedAt;
        if (needsDraftRestore) {
          const restoredDrafts = [...storedDrafts.items];
          restoredDrafts[draftIdx] = intent.previousDraft;
          store.setItem(
            FINANCE_SMS_DRAFTS_STORAGE_KEY,
            JSON.stringify(sortDraftsDesc(restoredDrafts))
          );
        }
      }
    }

    let cleanedFinanceTxs = storedFinanceTxs.items;
    if (storedFinanceTxs.exists) {
      cleanedFinanceTxs = storedFinanceTxs.items.filter(
        (t) =>
          t &&
          !targetSimpleTxIdSet.has(t.id) &&
          !(t.journalEntryId && targetEntryIdSet.has(t.journalEntryId))
      );
      if (cleanedFinanceTxs.length !== storedFinanceTxs.items.length) {
        store.setItem('daywell_finance_transactions', JSON.stringify(cleanedFinanceTxs));
      }
    }

    if (storedLegacyTxs.exists) {
      const cleanedLegacyTxs = storedLegacyTxs.items.filter(
        (t) =>
          t &&
          !targetSimpleTxIdSet.has(t.id) &&
          !(t.journalEntryId && targetEntryIdSet.has(t.journalEntryId))
      );
      if (cleanedLegacyTxs.length !== storedLegacyTxs.items.length) {
        store.setItem('daywell_transactions', JSON.stringify(cleanedLegacyTxs));
      }
    }

    if (storedAllocations.exists) {
      const cleanedAllocations = storedAllocations.items.filter(
        (a) =>
          a &&
          !targetAllocationIdSet.has(a.id) &&
          !targetEntryIdSet.has(a.settlementEntryId)
      );
      if (cleanedAllocations.length !== storedAllocations.items.length) {
        store.setItem(
          'daywell_settlement_allocations',
          JSON.stringify(cleanedAllocations)
        );
      }
    }

    if (storedDebts.exists) {
      const prevUpdatedById = new Map(previousUpdatedDebts.map((d) => [d.id, d]));
      const filteredDebts = storedDebts.items.filter(
        (d) =>
          d && !targetDebtIdSet.has(d.id) && !targetEntryIdSet.has(d.originEntryId)
      );
      const restoredDebtsList = filteredDebts.map(
        (d) => prevUpdatedById.get(d.id) ?? d
      );
      for (const prev of previousUpdatedDebts) {
        if (!restoredDebtsList.some((d) => d.id === prev.id)) {
          restoredDebtsList.push(prev);
        }
      }
      if (JSON.stringify(restoredDebtsList) !== JSON.stringify(storedDebts.items)) {
        store.setItem('daywell_debts', JSON.stringify(restoredDebtsList));
      }
    }

    let cleanedPostings = storedPostings.items;
    if (storedPostings.exists) {
      cleanedPostings = storedPostings.items.filter(
        (p) => p && !targetEntryIdSet.has(p.entryId) && !postingIdSet.has(p.id)
      );
      if (cleanedPostings.length !== storedPostings.items.length) {
        store.setItem('daywell_postings', JSON.stringify(cleanedPostings));
      }
    }

    let cleanedEntries = storedEntries.items;
    if (storedEntries.exists) {
      cleanedEntries = storedEntries.items.filter((e) => e && !targetEntryIdSet.has(e.id));
      if (cleanedEntries.length !== storedEntries.items.length) {
        store.setItem('daywell_journal_entries', JSON.stringify(cleanedEntries));
      }
    }

    if (intent.addedFeeCategoryId) {
      const storedCategories = readStoredArraySafe<TransactionCategory>(
        store,
        'daywell_categories'
      );
      if (storedCategories.exists) {
        const stillReferenced =
          cleanedPostings.some((p) => p.categoryId === intent.addedFeeCategoryId) ||
          cleanedFinanceTxs.some((t) => t.categoryId === intent.addedFeeCategoryId);
        if (!stillReferenced) {
          const cleanedCategories = storedCategories.items.filter(
            (c) => c && c.id !== intent.addedFeeCategoryId
          );
          if (cleanedCategories.length !== storedCategories.items.length) {
            store.setItem('daywell_categories', JSON.stringify(cleanedCategories));
          }
        }
      }
    }

    const storedGoals = readStoredArraySafe<SharedSavingsGoal>(store, 'daywell_savings_goals');
    if (storedGoals.exists) {
      const storedAccounts = readStoredArraySafe<Account>(store, 'daywell_accounts');
      let restoredGoals: SharedSavingsGoal[] | null = null;
      if (storedAccounts.exists && storedAccounts.items.length > 0) {
        restoredGoals = syncVaultSavingsGoalsV7({
          accounts: storedAccounts.items,
          entries: cleanedEntries,
          postings: cleanedPostings,
          savingsGoals: storedGoals.items,
        });
      } else if (Array.isArray(intent.previousSavingsGoals)) {
        restoredGoals = intent.previousSavingsGoals;
      }
      if (
        restoredGoals &&
        JSON.stringify(restoredGoals) !== JSON.stringify(storedGoals.items)
      ) {
        store.setItem('daywell_savings_goals', JSON.stringify(restoredGoals));
      }
    }

    clearStorageKey(store, FINANCE_SMS_PENDING_APPROVAL_KEY);
    return {
      recovered: true,
      outcome: 'rolled_back',
      draftId: intent.draftId,
      entryId: intent.entryId,
      entryIds: targetEntryIds,
      postingIds: intent.postingIds,
      debtIds: targetDebtIds,
      ...(targetAllocationIds.length > 0 ? { allocationIds: targetAllocationIds } : {}),
      ...(previousUpdatedDebts.length > 0 ? { restoredDebts: previousUpdatedDebts } : {}),
      simpleTxId: intent.simpleTxId,
      simpleTxIds: targetSimpleTxIds,
      ...(intent.addedFeeCategoryId ? { addedFeeCategoryId: intent.addedFeeCategoryId } : {}),
    };
  }

  private static readRawDrafts(storage?: SmsDraftStorageLike): FinanceSmsDraft[] {
    const store = resolveStorage(storage);
    if (!store) return [];
    this.recoverPendingApproval(store);
    try {
      const raw = store.getItem(FINANCE_SMS_DRAFTS_STORAGE_KEY);
      if (!raw) return [];
      const parsed = JSON.parse(raw);
      if (!Array.isArray(parsed)) return [];
      return sortDraftsDesc(
        parsed.filter(
          (item): item is FinanceSmsDraft =>
            Boolean(item && typeof item === 'object' && typeof item.id === 'string')
        )
      );
    } catch {
      return [];
    }
  }

  /**
   * Reprocesses existing pending (`needs_review` / `unrecognized`) drafts in place from stored `rawSmsText`.
   * Preserves draft identity, dedup fields, user-set valid selections, `dismissed` drafts, and `approved` drafts/ledger.
   */
  public static repairPendingDrafts(options?: {
    accounts?: Account[];
    categories?: TransactionCategory[];
    nowIso?: string;
    storage?: SmsDraftStorageLike;
  }): { drafts: FinanceSmsDraft[]; repairedCount: number } {
    const existing = this.readRawDrafts(options?.storage);
    if (existing.length === 0) {
      return { drafts: [], repairedCount: 0 };
    }
    let repairedCount = 0;
    const next = existing.map((draft) => {
      if (draft.status !== 'needs_review' && draft.status !== 'unrecognized') {
        return draft;
      }
      const res = repairExistingSmsDraft(draft, {
        accounts: options?.accounts,
        categories: options?.categories,
        nowIso: options?.nowIso,
      });
      if (res.changed) {
        repairedCount += 1;
      }
      return res.draft;
    });

    if (repairedCount === 0) {
      return { drafts: existing, repairedCount: 0 };
    }
    const saved = this.saveDrafts(next, options?.storage);
    return { drafts: saved, repairedCount };
  }

  public static loadDrafts(
    storageOrOptions?:
      | SmsDraftStorageLike
      | {
          storage?: SmsDraftStorageLike;
          accounts?: Account[];
          categories?: TransactionCategory[];
          skipRepair?: boolean;
        }
  ): FinanceSmsDraft[] {
    const isStorageLike =
      storageOrOptions &&
      typeof (storageOrOptions as SmsDraftStorageLike).getItem === 'function';
    const storage = isStorageLike
      ? (storageOrOptions as SmsDraftStorageLike)
      : (storageOrOptions as { storage?: SmsDraftStorageLike } | undefined)?.storage;
    const options = isStorageLike
      ? undefined
      : (storageOrOptions as
          | {
              storage?: SmsDraftStorageLike;
              accounts?: Account[];
              categories?: TransactionCategory[];
              skipRepair?: boolean;
            }
          | undefined);

    if (options?.skipRepair) {
      return this.readRawDrafts(storage);
    }
    return this.repairPendingDrafts({
      storage,
      accounts: options?.accounts,
      categories: options?.categories,
    }).drafts;
  }

  public static saveDrafts(
    drafts: FinanceSmsDraft[],
    storage?: SmsDraftStorageLike
  ): FinanceSmsDraft[] {
    const sorted = sortDraftsDesc(drafts);
    const store = resolveStorage(storage);
    if (store) {
      try {
        store.setItem(FINANCE_SMS_DRAFTS_STORAGE_KEY, JSON.stringify(sorted));
      } catch (e) {
        console.error('Failed to persist SMS drafts locally:', e);
      }
    }
    return sorted;
  }

  public static importSmsMessages(params: {
    rawMessages: string[];
    providerHint?: SmsProvider;
    receivedAtUtc?: string;
    accounts: Account[];
    categories: TransactionCategory[];
    storage?: SmsDraftStorageLike;
  }): { drafts: FinanceSmsDraft[]; summary: SmsImportBatchSummary } {
    const existing = this.loadDrafts({
      storage: params.storage,
      accounts: params.accounts,
      categories: params.categories,
    });
    const known = [...existing];
    const isEstimatedTimestamp = params.receivedAtUtc === undefined;
    const effectiveReceivedAt =
      params.receivedAtUtc ?? EthiopiaClock.nowUtc().toISOString();

    let importedCount = 0;
    let unrecognizedCount = 0;
    let duplicateCount = 0;
    let ignoredCount = 0;
    const importedDrafts: FinanceSmsDraft[] = [];
    const duplicateMatches: Array<{
      reference?: string;
      existingStatus: SmsDraftStatus;
    }> = [];
    const ignoredReasons: string[] = [];

    for (const rawMsg of params.rawMessages) {
      const outcome = parseFinancialSmsMessage(rawMsg, {
        providerHint: params.providerHint,
        receivedAtUtc: effectiveReceivedAt,
        isReceivedAtEstimated: isEstimatedTimestamp,
        accounts: params.accounts,
        categories: params.categories,
      });

      if (outcome.kind === 'ignored_non_transactional' || !outcome.draft) {
        ignoredCount += 1;
        if (outcome.reason) ignoredReasons.push(outcome.reason);
        continue;
      }

      const candidate = outcome.draft;
      const dup = findDuplicateSmsDraft(candidate, known);
      if (dup.isDuplicate) {
        if (
          dup.existingDraft &&
          (dup.existingDraft.status === 'needs_review' ||
            dup.existingDraft.status === 'unrecognized')
        ) {
          const repaired = repairExistingSmsDraft(dup.existingDraft, {
            accounts: params.accounts,
            categories: params.categories,
            upgradeReceivedAtUtc: isEstimatedTimestamp ? undefined : effectiveReceivedAt,
            upgradeIsDateEstimated: isEstimatedTimestamp,
          });
          if (repaired.changed) {
            const idx = known.findIndex((d) => d.id === dup.existingDraft!.id);
            if (idx !== -1) {
              known[idx] = repaired.draft;
            }
          }
        }
        duplicateCount += 1;
        duplicateMatches.push({
          reference: candidate.transactionReference ?? dup.existingDraft?.transactionReference,
          existingStatus: dup.existingDraft?.status ?? candidate.status,
        });
        continue;
      }

      known.push(candidate);
      importedDrafts.push(candidate);
      if (candidate.status === 'unrecognized') {
        unrecognizedCount += 1;
      } else {
        importedCount += 1;
      }
    }

    const saved = this.saveDrafts(known, params.storage);
    return {
      drafts: saved,
      summary: {
        importedCount,
        unrecognizedCount,
        duplicateCount,
        ignoredCount,
        importedDrafts,
        duplicateMatches,
        ignoredReasons,
      },
    };
  }

  public static updateDraftReview(params: {
    draftId: string;
    suggestedType?: SmsSuggestedTransactionType;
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
    parseNotes?: string;
    storage?: SmsDraftStorageLike;
  }): { drafts: FinanceSmsDraft[]; updatedDraft: FinanceSmsDraft } {
    const existing = this.loadDrafts({ storage: params.storage, skipRepair: true });
    const idx = existing.findIndex((d) => d.id === params.draftId);
    if (idx === -1) {
      throw new DoubleEntryValidationError(`SMS draft "${params.draftId}" not found.`);
    }
    const current = existing[idx];
    if (current.status === 'approved') {
      throw new DoubleEntryValidationError('Approved SMS drafts cannot be modified.');
    }

    if (
      params.reviewedPrincipalCents !== undefined &&
      (!Number.isInteger(params.reviewedPrincipalCents) || params.reviewedPrincipalCents <= 0)
    ) {
      throw new DoubleEntryValidationError('Principal amount must be greater than zero ETB.');
    }
    if (
      params.reviewedFeeCents !== undefined &&
      (!Number.isInteger(params.reviewedFeeCents) || params.reviewedFeeCents < 0)
    ) {
      throw new DoubleEntryValidationError('Transfer fee must be 0.00 ETB or greater.');
    }

    const updatedDraft: FinanceSmsDraft = {
      ...current,
      ...(params.suggestedType ? { suggestedType: params.suggestedType } : {}),
      reviewedClassification: params.clearReviewedClassification
        ? undefined
        : params.reviewedClassification !== undefined
          ? params.reviewedClassification
          : current.reviewedClassification,
      reviewedPartyId: params.clearReviewedPartyId
        ? undefined
        : params.reviewedPartyId !== undefined
          ? params.reviewedPartyId
          : current.reviewedPartyId,
      reviewedDebtId: params.clearReviewedDebtId
        ? undefined
        : params.reviewedDebtId !== undefined
          ? params.reviewedDebtId
          : current.reviewedDebtId,
      reviewedDueDate: params.clearReviewedDueDate
        ? undefined
        : params.reviewedDueDate !== undefined
          ? params.reviewedDueDate
          : current.reviewedDueDate,
      suggestedAccountId: params.clearSuggestedAccountId
        ? undefined
        : params.suggestedAccountId !== undefined
          ? params.suggestedAccountId
          : current.suggestedAccountId,
      suggestedCategoryId: params.clearSuggestedCategoryId
        ? undefined
        : params.suggestedCategoryId !== undefined
          ? params.suggestedCategoryId
          : current.suggestedCategoryId,
      reviewedPrincipalCents: params.clearReviewedPrincipalCents
        ? undefined
        : params.reviewedPrincipalCents !== undefined
          ? params.reviewedPrincipalCents
          : current.reviewedPrincipalCents,
      reviewedFeeCents: params.clearReviewedFeeCents
        ? undefined
        : params.reviewedFeeCents !== undefined
          ? params.reviewedFeeCents
          : current.reviewedFeeCents,
      reviewedDestinationAccountId: params.clearReviewedDestinationAccountId
        ? undefined
        : params.reviewedDestinationAccountId !== undefined
          ? params.reviewedDestinationAccountId
          : current.reviewedDestinationAccountId,
      reviewedFeeCategoryId: params.clearReviewedFeeCategoryId
        ? undefined
        : params.reviewedFeeCategoryId !== undefined
          ? params.reviewedFeeCategoryId
          : current.reviewedFeeCategoryId,
      reviewedOccurrenceDate: params.clearReviewedOccurrenceDate
        ? undefined
        : params.reviewedOccurrenceDate !== undefined
          ? params.reviewedOccurrenceDate
          : current.reviewedOccurrenceDate,
      reviewedDescription: params.clearReviewedDescription
        ? undefined
        : params.reviewedDescription !== undefined
          ? params.reviewedDescription
          : current.reviewedDescription,
      reviewedPayee: params.clearReviewedPayee
        ? undefined
        : params.reviewedPayee !== undefined
          ? params.reviewedPayee
          : current.reviewedPayee,
      reviewedSplitAllocations: params.clearReviewedSplitAllocations
        ? undefined
        : params.reviewedSplitAllocations !== undefined
          ? params.reviewedSplitAllocations
          : current.reviewedSplitAllocations,
      ...(params.parseNotes !== undefined ? { parseNotes: params.parseNotes } : {}),
      updatedAt: EthiopiaClock.nowUtc().toISOString(),
    };

    const next = [...existing];
    next[idx] = updatedDraft;
    const saved = this.saveDrafts(next, params.storage);
    return { drafts: saved, updatedDraft };
  }

  public static dismissDraft(params: {
    draftId: string;
    storage?: SmsDraftStorageLike;
  }): { drafts: FinanceSmsDraft[]; updatedDraft: FinanceSmsDraft } {
    const existing = this.loadDrafts({ storage: params.storage, skipRepair: true });
    const idx = existing.findIndex((d) => d.id === params.draftId);
    if (idx === -1) {
      throw new DoubleEntryValidationError(`SMS draft "${params.draftId}" not found.`);
    }
    const current = existing[idx];
    if (current.status === 'approved') {
      throw new DoubleEntryValidationError('Approved SMS drafts cannot be dismissed.');
    }

    const updatedDraft: FinanceSmsDraft = {
      ...current,
      status: 'dismissed',
      updatedAt: EthiopiaClock.nowUtc().toISOString(),
    };
    const next = [...existing];
    next[idx] = updatedDraft;
    const saved = this.saveDrafts(next, params.storage);
    return { drafts: saved, updatedDraft };
  }

  /**
   * Restores a previously dismissed (`ignored`) SMS draft back into the active review queue
   * (`needs_review` or `unrecognized`) while preserving raw SMS text, amounts, deduplication
   * fingerprint, and any saved review edits. Never creates duplicate drafts or ledger entries.
   */
  public static restoreDraft(params: {
    draftId: string;
    storage?: SmsDraftStorageLike;
  }): { drafts: FinanceSmsDraft[]; updatedDraft: FinanceSmsDraft } {
    const existing = this.loadDrafts({ storage: params.storage, skipRepair: true });
    const idx = existing.findIndex((d) => d.id === params.draftId);
    if (idx === -1) {
      throw new DoubleEntryValidationError(`SMS draft "${params.draftId}" not found.`);
    }
    const current = existing[idx];
    if (current.status === 'approved') {
      throw new DoubleEntryValidationError('Approved SMS drafts cannot be restored to review.');
    }
    if (current.status !== 'dismissed') {
      return { drafts: existing, updatedDraft: current };
    }

    const restoredStatus: SmsDraftStatus =
      current.isNonLedgerNotice || current.confidence === 'unrecognized' || current.principalCents <= 0
        ? 'unrecognized'
        : 'needs_review';
    const updatedDraft: FinanceSmsDraft = {
      ...current,
      status: restoredStatus,
      updatedAt: EthiopiaClock.nowUtc().toISOString(),
    };
    const next = [...existing];
    next[idx] = updatedDraft;
    const saved = this.saveDrafts(next, params.storage);
    return { drafts: saved, updatedDraft };
  }

  public static approveDraft(params: {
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
    movementDate?: string;
    description: string;
    payee?: string;
    accounts: Account[];
    categories: TransactionCategory[];
    parties?: Party[];
    debts?: Debt[];
    allocations?: SettlementAllocation[];
    entries?: JournalEntry[];
    postings?: Posting[];
    entryId?: string;
    storage?: SmsDraftStorageLike;
  }): { drafts: FinanceSmsDraft[]; result: SmsDraftApprovalBuildResult } {
    const existing = this.loadDrafts({ storage: params.storage, skipRepair: true });
    const idx = existing.findIndex((d) => d.id === params.draftId);
    if (idx === -1) {
      throw new DoubleEntryValidationError(`SMS draft "${params.draftId}" not found.`);
    }
    const current = existing[idx];
    const effectiveDraftForMatch: FinanceSmsDraft = {
      ...current,
      ...(params.finalClassification
        ? { reviewedClassification: params.finalClassification }
        : {}),
      ...(params.principalCentsOverride !== undefined
        ? { reviewedPrincipalCents: params.principalCentsOverride }
        : {}),
      ...(params.feeCentsOverride !== undefined
        ? { reviewedFeeCents: params.feeCentsOverride }
        : {}),
    };
    const matchedApproved = findMatchedApprovedTransferCounterpart({
      draft: effectiveDraftForMatch,
      allDrafts: existing,
      accounts: params.accounts,
      selectedAccountId: params.accountId,
    });
    if (matchedApproved) {
      const otherLabel =
        SMS_PROVIDER_LABELS[matchedApproved.approvedDraft.provider] ||
        matchedApproved.approvedDraft.provider.toUpperCase();
      throw new DoubleEntryValidationError(
        `This SMS alert is already represented by approved ${otherLabel} transfer (${matchedApproved.approvedEntryId}). Ignore it instead of posting a duplicate transaction.`
      );
    }

    const nowIso = EthiopiaClock.nowUtc().toISOString();
    const entryId =
      params.entryId ??
      `entry-sms-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;

    const result = buildApprovedSmsLedgerEntry({
      draft: current,
      finalType: params.finalType,
      finalClassification: params.finalClassification,
      accountId: params.accountId,
      destinationAccountId: params.destinationAccountId,
      categoryId: params.categoryId,
      feeCategoryId: params.feeCategoryId,
      partyId: params.partyId,
      debtId: params.debtId,
      dueDate: params.dueDate,
      principalCentsOverride: params.principalCentsOverride,
      feeCentsOverride: params.feeCentsOverride,
      splitAllocations: params.splitAllocations,
      occurrenceDate: params.occurrenceDate,
      movementDate: params.movementDate,
      description: params.description,
      payee: params.payee,
      entryId,
      accounts: params.accounts,
      categories: params.categories,
      parties: params.parties,
      debts: params.debts,
      allocations: params.allocations,
      entries: params.entries,
      postings: params.postings,
      nowIso,
    });

    const next = [...existing];
    next[idx] = result.updatedDraft;
    const saved = this.saveDrafts(next, params.storage);
    return { drafts: saved, result };
  }

  /**
   * Builds, validates, and commits the ledger records and `approved` SMS draft status
   * to localStorage using:
   * 1. A single-key write-ahead pending approval intent (`daywell_finance_sms_pending_approval_v1`)
   *    persisted before any target ledger/draft key is mutated so abrupt tab/browser/device
   *    termination mid-commit is deterministically recovered on restart or retry; and
   * 2. Synchronous exception rollback across written keys when a storage write throws.
   *
   * Note: Browser localStorage has no multi-key native transaction; the single-key intent
   * record provides crash-recovery consistency across multi-key commits without a second
   * competing persistence engine.
   */
  public static approveDraftAtomically(params: {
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
    movementDate?: string;
    description: string;
    payee?: string;
    accounts: Account[];
    categories: TransactionCategory[];
    parties?: Party[];
    debts?: Debt[];
    allocations?: SettlementAllocation[];
    entries: JournalEntry[];
    postings: Posting[];
    simpleTransactions: SimpleTransaction[];
    savingsGoals: SharedSavingsGoal[];
    entryId?: string;
    storage?: SmsDraftStorageLike;
  }): {
    drafts: FinanceSmsDraft[];
    result: SmsDraftApprovalBuildResult;
    categories: TransactionCategory[];
    entries: JournalEntry[];
    postings: Posting[];
    debts: Debt[];
    allocations: SettlementAllocation[];
    simpleTransactions: SimpleTransaction[];
    savingsGoals: SharedSavingsGoal[];
  } {
    const recovery = this.recoverPendingApproval(params.storage);
    const rolledBackEntryIds = new Set(
      recovery.recovered && recovery.outcome === 'rolled_back'
        ? (recovery.entryIds ?? (recovery.entryId ? [recovery.entryId] : []))
        : []
    );
    const rolledBackPostingIds = new Set(
      recovery.recovered && recovery.outcome === 'rolled_back'
        ? (recovery.postingIds ?? [])
        : []
    );
    const rolledBackDebtIds = new Set(
      recovery.recovered && recovery.outcome === 'rolled_back'
        ? (recovery.debtIds ?? [])
        : []
    );
    const rolledBackAllocationIds = new Set(
      recovery.recovered && recovery.outcome === 'rolled_back'
        ? (recovery.allocationIds ?? [])
        : []
    );
    const restoredDebtById = new Map(
      (recovery.recovered && recovery.outcome === 'rolled_back'
        ? (recovery.restoredDebts ?? [])
        : []
      ).map((d) => [d.id, d])
    );
    const rolledBackSimpleTxIds = new Set(
      recovery.recovered && recovery.outcome === 'rolled_back'
        ? (recovery.simpleTxIds ?? (recovery.simpleTxId ? [recovery.simpleTxId] : []))
        : []
    );
    const baseEntries =
      rolledBackEntryIds.size > 0
        ? params.entries.filter((e) => !rolledBackEntryIds.has(e.id))
        : params.entries;
    const basePostings =
      rolledBackEntryIds.size > 0 || rolledBackPostingIds.size > 0
        ? params.postings.filter(
            (p) =>
              !rolledBackEntryIds.has(p.entryId) && !rolledBackPostingIds.has(p.id)
          )
        : params.postings;
    const baseSimpleTransactions =
      rolledBackEntryIds.size > 0 || rolledBackSimpleTxIds.size > 0
        ? params.simpleTransactions.filter(
            (t) =>
              !rolledBackSimpleTxIds.has(t.id) &&
              !(t.journalEntryId && rolledBackEntryIds.has(t.journalEntryId))
          )
        : params.simpleTransactions;
    const rawBaseAllocations = params.allocations ?? [];
    const baseAllocations =
      rolledBackEntryIds.size > 0 || rolledBackAllocationIds.size > 0
        ? rawBaseAllocations.filter(
            (a) =>
              !rolledBackAllocationIds.has(a.id) &&
              !rolledBackEntryIds.has(a.settlementEntryId)
          )
        : rawBaseAllocations;
    const rawBaseDebts = params.debts ?? [];
    const filteredBaseDebts =
      rolledBackEntryIds.size > 0 || rolledBackDebtIds.size > 0
        ? rawBaseDebts.filter(
            (d) =>
              !rolledBackDebtIds.has(d.id) &&
              !rolledBackEntryIds.has(d.originEntryId)
          )
        : rawBaseDebts;
    const baseDebts =
      restoredDebtById.size > 0
        ? filteredBaseDebts.map((d) => restoredDebtById.get(d.id) ?? d)
        : filteredBaseDebts;

    const existing = this.loadDrafts({ storage: params.storage, skipRepair: true });
    const idx = existing.findIndex((d) => d.id === params.draftId);
    if (idx === -1) {
      throw new DoubleEntryValidationError(`SMS draft "${params.draftId}" not found.`);
    }
    const current = existing[idx];
    const effectiveDraftForMatch: FinanceSmsDraft = {
      ...current,
      ...(params.finalClassification
        ? { reviewedClassification: params.finalClassification }
        : {}),
      ...(params.principalCentsOverride !== undefined
        ? { reviewedPrincipalCents: params.principalCentsOverride }
        : {}),
      ...(params.feeCentsOverride !== undefined
        ? { reviewedFeeCents: params.feeCentsOverride }
        : {}),
    };
    const matchedApproved = findMatchedApprovedTransferCounterpart({
      draft: effectiveDraftForMatch,
      allDrafts: existing,
      accounts: params.accounts,
      entries: baseEntries,
      postings: basePostings,
      selectedAccountId: params.accountId,
    });
    if (matchedApproved) {
      const otherLabel =
        SMS_PROVIDER_LABELS[matchedApproved.approvedDraft.provider] ||
        matchedApproved.approvedDraft.provider.toUpperCase();
      throw new DoubleEntryValidationError(
        `This SMS alert is already represented by approved ${otherLabel} transfer (${matchedApproved.approvedEntryId}). Ignore it instead of posting a duplicate transaction.`
      );
    }

    const nowIso = EthiopiaClock.nowUtc().toISOString();
    const entryId =
      params.entryId ??
      `entry-sms-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;

    if (baseEntries.some((e) => e.id === entryId)) {
      throw new DoubleEntryValidationError(
        `Journal entry "${entryId}" already exists in the ledger.`
      );
    }

    const result = buildApprovedSmsLedgerEntry({
      draft: current,
      finalType: params.finalType,
      finalClassification: params.finalClassification,
      accountId: params.accountId,
      destinationAccountId: params.destinationAccountId,
      categoryId: params.categoryId,
      feeCategoryId: params.feeCategoryId,
      partyId: params.partyId,
      debtId: params.debtId,
      dueDate: params.dueDate,
      principalCentsOverride: params.principalCentsOverride,
      feeCentsOverride: params.feeCentsOverride,
      splitAllocations: params.splitAllocations,
      occurrenceDate: params.occurrenceDate,
      movementDate: params.movementDate,
      description: params.description,
      payee: params.payee,
      entryId,
      accounts: params.accounts,
      categories: params.categories,
      parties: params.parties,
      debts: baseDebts,
      allocations: baseAllocations,
      entries: baseEntries,
      postings: basePostings,
      nowIso,
    });

    const baseEntryIdSet = new Set(baseEntries.map((e) => e.id));
    for (const createdEntry of result.entries) {
      if (baseEntryIdSet.has(createdEntry.id)) {
        throw new DoubleEntryValidationError(
          `Journal entry "${createdEntry.id}" already exists in the ledger.`
        );
      }
    }

    const addedFeeCategoryId =
      result.feeCategoryToAdd &&
      !params.categories.some((c) => c.id === result.feeCategoryToAdd!.id)
        ? result.feeCategoryToAdd.id
        : undefined;
    const nextCategories = addedFeeCategoryId
      ? [...params.categories, result.feeCategoryToAdd!]
      : params.categories;
    const nextEntries = [...result.entries, ...baseEntries];
    const nextPostings = [...result.postings, ...basePostings];

    const updatedDebtById = new Map(result.updatedDebts.map((d) => [d.id, d]));
    const previousUpdatedDebts = result.updatedDebts
      .map((ud) => baseDebts.find((d) => d.id === ud.id))
      .filter((d): d is Debt => Boolean(d));
    const mergedBaseDebts =
      updatedDebtById.size > 0
        ? baseDebts.map((d) => updatedDebtById.get(d.id) ?? d)
        : baseDebts;
    const nextDebts =
      result.debts.length > 0 ? [...result.debts, ...mergedBaseDebts] : mergedBaseDebts;
    const nextAllocations =
      result.allocations.length > 0
        ? [...result.allocations, ...baseAllocations]
        : baseAllocations;

    const nextSimpleTransactions =
      result.simpleTxs.length > 0
        ? [...result.simpleTxs, ...baseSimpleTransactions]
        : baseSimpleTransactions;
    const nextSavingsGoals = syncVaultSavingsGoalsV7({
      accounts: params.accounts,
      entries: nextEntries,
      postings: nextPostings,
      savingsGoals: params.savingsGoals,
    });

    const nextDrafts = [...existing];
    nextDrafts[idx] = result.updatedDraft;
    const sortedDrafts = sortDraftsDesc(nextDrafts);

    const store = resolveStorage(params.storage);
    if (store) {
      const debtsMutated =
        result.debts.length > 0 ||
        result.updatedDebts.length > 0 ||
        rolledBackDebtIds.size > 0 ||
        rolledBackEntryIds.size > 0 ||
        restoredDebtById.size > 0;
      const allocationsMutated =
        result.allocations.length > 0 ||
        rolledBackAllocationIds.size > 0 ||
        rolledBackEntryIds.size > 0;

      const stagedWrites: Array<[string, string]> = [
        ['daywell_categories', JSON.stringify(nextCategories)],
        ['daywell_journal_entries', JSON.stringify(nextEntries)],
        ['daywell_postings', JSON.stringify(nextPostings)],
        ...(allocationsMutated
          ? ([
              ['daywell_settlement_allocations', JSON.stringify(nextAllocations)],
            ] as Array<[string, string]>)
          : []),
        ...(debtsMutated
          ? ([['daywell_debts', JSON.stringify(nextDebts)]] as Array<[string, string]>)
          : []),
        ['daywell_finance_transactions', JSON.stringify(nextSimpleTransactions)],
        ['daywell_transactions', JSON.stringify(nextSimpleTransactions)],
        ['daywell_savings_goals', JSON.stringify(nextSavingsGoals)],
        [FINANCE_SMS_DRAFTS_STORAGE_KEY, JSON.stringify(sortedDrafts)],
      ];
      const previousValues = new Map<string, string | null>();
      for (const [key] of stagedWrites) {
        previousValues.set(key, store.getItem(key));
      }

      const savingsGoalsChanged =
        JSON.stringify(nextSavingsGoals) !== JSON.stringify(params.savingsGoals);
      const intent: PendingSmsApprovalIntent = {
        version: 1,
        draftId: current.id,
        entryId: result.entry.id,
        entryIds: result.entries.map((e) => e.id),
        postingIds: result.postings.map((p) => p.id),
        ...(result.debts.length > 0 ? { debtIds: result.debts.map((d) => d.id) } : {}),
        ...(result.allocations.length > 0
          ? { allocationIds: result.allocations.map((a) => a.id) }
          : {}),
        ...(previousUpdatedDebts.length > 0 ? { previousUpdatedDebts } : {}),
        simpleTxId: result.simpleTx?.id ?? '',
        simpleTxIds: result.simpleTxs.map((t) => t.id),
        ...(addedFeeCategoryId ? { addedFeeCategoryId } : {}),
        ...(savingsGoalsChanged ? { previousSavingsGoals: params.savingsGoals } : {}),
        previousDraft: current,
        createdAt: nowIso,
      };
      store.setItem(FINANCE_SMS_PENDING_APPROVAL_KEY, JSON.stringify(intent));

      const writtenKeys: string[] = [];
      try {
        for (const [key, serialized] of stagedWrites) {
          store.setItem(key, serialized);
          writtenKeys.push(key);
        }
        clearStorageKey(store, FINANCE_SMS_PENDING_APPROVAL_KEY);
      } catch (err) {
        let rollbackClean = true;
        for (const key of writtenKeys.reverse()) {
          const prev = previousValues.get(key) ?? null;
          try {
            if (prev === null) {
              clearStorageKey(store, key);
            } else {
              store.setItem(key, prev);
            }
          } catch {
            rollbackClean = false;
          }
        }
        if (rollbackClean) {
          try {
            clearStorageKey(store, FINANCE_SMS_PENDING_APPROVAL_KEY);
          } catch {
            // Keep pending approval intent if cleanup fails so startup recovery cleans up
          }
        }
        throw err instanceof Error
          ? err
          : new Error('Atomic SMS draft approval storage commit failed.');
      }
    }

    return {
      drafts: sortedDrafts,
      result,
      categories: nextCategories,
      entries: nextEntries,
      postings: nextPostings,
      debts: nextDebts,
      allocations: nextAllocations,
      simpleTransactions: nextSimpleTransactions,
      savingsGoals: nextSavingsGoals,
    };
  }
}
