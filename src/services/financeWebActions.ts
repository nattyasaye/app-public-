import { CalendarDate, EthiopiaClock } from '../domain/date';
import {
  assignDebtParty,
  FOUNDATION_DEFAULT_EXPENSE_CATEGORIES,
  FOUNDATION_DEFAULT_INCOME_CATEGORIES,
  JournalEntry,
  Party,
  Posting,
  SettlementAllocation,
  SimpleTransaction,
  TransactionCategory,
} from '../domain/doubleEntryFinance';
import {
  Account,
  applyDebtMetadataEdit,
  assertEtbDebtEligible,
  assertEtbPostingAccounts,
  buildDebtSettlement,
  Debt,
  ensureSystemControlAccounts,
  hydrateLedgerFromSimpleTransactions,
  recordExpenseRefundV7,
  SharedCommitment,
  SharedCommitmentSettlement,
  SharedSavingsGoal,
  syncVaultSavingsGoalsV7,
  unvoidJournalEntryGuardedV7,
  voidJournalEntryGuardedV7,
} from '../domain/financeV7Engine';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from '../domain/sharedFoundation';
import { dailyRhythmWorkflowService } from './dailyRhythmWorkflowService';
import { SharedDatabaseStateV7, SharedStateBridge } from './sharedStateBridge';

interface HydratedCanonicalFinanceContext {
  canonical: SharedDatabaseStateV7;
  accounts: Account[];
  categories: TransactionCategory[];
  entries: JournalEntry[];
  postings: Posting[];
  parties: Party[];
  debts: Debt[];
  allocations: SettlementAllocation[];
  commitments: SharedCommitment[];
  commitmentSettlements: SharedCommitmentSettlement[];
  savingsGoals: SharedSavingsGoal[];
  simpleTransactions: SimpleTransaction[];
  todayIso: string;
}

function loadHydratedCanonicalFinanceContext(): HydratedCanonicalFinanceContext {
  const canonical = SharedStateBridge.loadCanonicalState();
  const accounts = ensureSystemControlAccounts((canonical.accounts || []) as Account[]);
  const rawCategories = (canonical.categories || []) as TransactionCategory[];
  const categories =
    rawCategories.length > 0
      ? rawCategories
      : [...FOUNDATION_DEFAULT_EXPENSE_CATEGORIES, ...FOUNDATION_DEFAULT_INCOME_CATEGORIES];
  const simpleTransactions = (canonical.transactions || []) as SimpleTransaction[];
  const hydrated = hydrateLedgerFromSimpleTransactions({
    accounts,
    transactions: simpleTransactions,
    entries: (canonical.journalEntries || []) as JournalEntry[],
    postings: (canonical.postings || []) as Posting[],
  });

  return {
    canonical,
    accounts: hydrated.accounts,
    categories,
    entries: hydrated.entries,
    postings: hydrated.postings,
    parties: (canonical.parties || []) as Party[],
    debts: (canonical.debts || []) as Debt[],
    allocations: (canonical.settlementAllocations || []) as SettlementAllocation[],
    commitments: (canonical.commitments || []) as SharedCommitment[],
    commitmentSettlements: (canonical.commitmentSettlements || []) as SharedCommitmentSettlement[],
    savingsGoals: (canonical.savingsGoals || []) as SharedSavingsGoal[],
    simpleTransactions,
    todayIso: CalendarDate.today().toIsoString(),
  };
}

function toSharedAccounts(accounts: Account[]): SharedDatabaseStateV7['accounts'] {
  return accounts.map((a) => ({
    ...a,
    openingBalanceCents: a.openingBalanceCents ?? 0,
  }));
}

function toSharedCategories(
  categories: TransactionCategory[]
): SharedDatabaseStateV7['categories'] {
  return categories.map((c) => ({
    ...c,
    isDefault: c.isDefault ?? false,
    isArchived: c.isArchived ?? false,
  }));
}

function dispatchCanonicalSync(): void {
  if (typeof window === 'undefined') return;
  window.dispatchEvent(new CustomEvent(SharedStateBridge.SYNC_EVENT_NAME));
}

export function voidJournalEntryFromCanonicalStorage(
  entryId: string,
  reason: string
): { ok: boolean; error?: string } {
  try {
    const ctx = loadHydratedCanonicalFinanceContext();
    const res = voidJournalEntryGuardedV7({
      entryId,
      reason,
      accounts: ctx.accounts,
      entries: ctx.entries,
      postings: ctx.postings,
      debts: ctx.debts,
      allocations: ctx.allocations,
      commitments: ctx.commitments,
      commitmentSettlements: ctx.commitmentSettlements,
      savingsGoals: ctx.savingsGoals,
      simpleTransactions: ctx.simpleTransactions,
    });

    SharedStateBridge.saveCanonicalState({
      ...ctx.canonical,
      accounts: toSharedAccounts(ctx.accounts),
      categories: toSharedCategories(ctx.categories),
      journalEntries: res.updatedEntries,
      postings: ctx.postings,
      debts: res.updatedDebts,
      commitments: res.updatedCommitments,
      savingsGoals: res.updatedSavingsGoals,
      transactions: res.updatedSimpleTransactions,
    });

    dailyRhythmWorkflowService.notifyFinanceLedgerMutation({
      prevEntries: ctx.entries,
      prevPostings: ctx.postings,
      nextEntries: res.updatedEntries,
      nextPostings: ctx.postings,
      todayIso: ctx.todayIso,
    });
    dispatchCanonicalSync();
    return { ok: true };
  } catch (err: unknown) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : 'Cannot void journal entry.',
    };
  }
}

export function unvoidJournalEntryFromCanonicalStorage(
  entryId: string
): { ok: boolean; error?: string } {
  try {
    const ctx = loadHydratedCanonicalFinanceContext();
    const res = unvoidJournalEntryGuardedV7({
      entryId,
      accounts: ctx.accounts,
      entries: ctx.entries,
      postings: ctx.postings,
      debts: ctx.debts,
      allocations: ctx.allocations,
      commitments: ctx.commitments,
      commitmentSettlements: ctx.commitmentSettlements,
      savingsGoals: ctx.savingsGoals,
      simpleTransactions: ctx.simpleTransactions,
    });

    SharedStateBridge.saveCanonicalState({
      ...ctx.canonical,
      accounts: toSharedAccounts(ctx.accounts),
      categories: toSharedCategories(ctx.categories),
      journalEntries: res.updatedEntries,
      postings: ctx.postings,
      debts: res.updatedDebts,
      commitments: res.updatedCommitments,
      savingsGoals: res.updatedSavingsGoals,
      transactions: res.updatedSimpleTransactions,
    });

    dailyRhythmWorkflowService.notifyFinanceLedgerMutation({
      prevEntries: ctx.entries,
      prevPostings: ctx.postings,
      nextEntries: res.updatedEntries,
      nextPostings: ctx.postings,
      todayIso: ctx.todayIso,
    });
    dispatchCanonicalSync();
    return { ok: true };
  } catch (err: unknown) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : 'Only Verified ETB entries can be restored.',
    };
  }
}

export function refundExpenseFromCanonicalStorage(payload: {
  originalEntryId: string;
  refundAccountId: string;
  refundCents: number;
  refundDateIso: string;
}): { ok: boolean; error?: string } {
  try {
    const ctx = loadHydratedCanonicalFinanceContext();
    const res = recordExpenseRefundV7({
      originalEntryId: payload.originalEntryId,
      refundAccountId: payload.refundAccountId,
      refundCents: payload.refundCents,
      refundDateIso: payload.refundDateIso,
      entries: ctx.entries,
      postings: ctx.postings,
      accounts: ctx.accounts,
      debts: ctx.debts,
      allocations: ctx.allocations,
    });

    const nextEntries = [res.entry, ...ctx.entries];
    const nextPostings = [...res.postings, ...ctx.postings];
    const nextSavingsGoals = syncVaultSavingsGoalsV7({
      accounts: ctx.accounts,
      entries: nextEntries,
      postings: nextPostings,
      savingsGoals: ctx.savingsGoals,
    });

    SharedStateBridge.saveCanonicalState({
      ...ctx.canonical,
      accounts: toSharedAccounts(ctx.accounts),
      categories: toSharedCategories(ctx.categories),
      journalEntries: nextEntries,
      postings: nextPostings,
      savingsGoals: nextSavingsGoals,
      transactions: ctx.simpleTransactions,
    });

    dailyRhythmWorkflowService.notifyFinanceLedgerMutation({
      prevEntries: ctx.entries,
      prevPostings: ctx.postings,
      nextEntries,
      nextPostings,
      todayIso: ctx.todayIso,
    });
    dispatchCanonicalSync();
    return { ok: true };
  } catch (err: unknown) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : 'Failed to record expense refund.',
    };
  }
}

export function createPartyFromCanonicalStorage(name: string): Party {
  const ctx = loadHydratedCanonicalFinanceContext();
  const normalizedName = name.trim();
  const existing = ctx.parties.find(
    (party) => party.name.toLowerCase() === normalizedName.toLowerCase()
  );
  if (existing) return existing;

  const created: Party = {
    id: `party-${Date.now()}-${Math.random().toString(36).slice(2, 5)}`,
    name: normalizedName,
    isArchived: false,
    createdAt: EthiopiaClock.nowUtc().toISOString(),
  };

  SharedStateBridge.saveCanonicalState({
    ...ctx.canonical,
    accounts: toSharedAccounts(ctx.accounts),
    categories: toSharedCategories(ctx.categories),
    journalEntries: ctx.entries,
    postings: ctx.postings,
    parties: [...ctx.parties, created],
    transactions: ctx.simpleTransactions,
  });
  dispatchCanonicalSync();
  return created;
}

export function assignDebtPartyFromCanonicalStorage(
  debtId: string,
  partyId: string
): { ok: boolean; error?: string } {
  const ctx = loadHydratedCanonicalFinanceContext();
  const target = ctx.debts.find((d) => d.id === debtId);
  if (!target) return { ok: false, error: 'Receivable not found.' };

  try {
    const updated = assignDebtParty({ debt: target, partyId, parties: ctx.parties });
    SharedStateBridge.saveCanonicalState({
      ...ctx.canonical,
      accounts: toSharedAccounts(ctx.accounts),
      categories: toSharedCategories(ctx.categories),
      journalEntries: ctx.entries,
      postings: ctx.postings,
      debts: ctx.debts.map((d) => (d.id === debtId ? updated : d)),
      transactions: ctx.simpleTransactions,
    });
    dispatchCanonicalSync();
    return { ok: true };
  } catch (err: unknown) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : 'Failed to assign person.',
    };
  }
}

export function settleDebtFromCanonicalStorage(payload: {
  debtId: string;
  accountId: string;
  principalCents: number;
  interestCents: number;
  feeCents: number;
  dateIso: string;
  feeCategoryId?: string;
  description?: string;
}): { ok: boolean; error?: string } {
  const ctx = loadHydratedCanonicalFinanceContext();
  const target = ctx.debts.find((d) => d.id === payload.debtId);
  if (!target) return { ok: false, error: 'Debt not found.' };

  try {
    assertEtbPostingAccounts({
      accounts: ctx.accounts,
      accountIds: [payload.accountId],
      roleLabels: ['Settlement account'],
    });
    assertEtbDebtEligible({
      debt: target,
      entries: ctx.entries,
      postings: ctx.postings,
      accounts: ctx.accounts,
      allocations: ctx.allocations,
    });

    const entryId = `entry-dset-${Date.now()}`;
    const res = buildDebtSettlement({
      settlementEntryId: entryId,
      debt: target,
      settlementAccountId: payload.accountId,
      debtAccountId:
        target.debtType === 'payable'
          ? SYSTEM_CONTROL_ACCOUNT_IDS.payable
          : SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      interestAccountId:
        target.debtType === 'payable'
          ? SYSTEM_CONTROL_ACCOUNT_IDS.expense
          : SYSTEM_CONTROL_ACCOUNT_IDS.income,
      feeAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: payload.feeCategoryId,
      allocatedPrincipalCents: payload.principalCents,
      interestCents: payload.interestCents,
      feeCents: payload.feeCents,
      settlementDate: payload.dateIso,
      description:
        payload.description?.trim() ||
        `Debt Settlement: ${
          ctx.parties.find((p) => p.id === target.partyId)?.name || target.debtType
        }`,
    });

    const nextOutstanding = Math.max(0, target.outstandingCents - payload.principalCents);
    const nextDebts: Debt[] = ctx.debts.map((d) =>
      d.id === target.id
        ? {
            ...d,
            outstandingCents: nextOutstanding,
            status: nextOutstanding === 0 ? 'settled' : 'active',
          }
        : d
    );
    const nextEntries = [res.entry, ...ctx.entries];
    const nextPostings = [...res.postings, ...ctx.postings];

    SharedStateBridge.saveCanonicalState({
      ...ctx.canonical,
      accounts: toSharedAccounts(ctx.accounts),
      categories: toSharedCategories(ctx.categories),
      debts: nextDebts,
      settlementAllocations: [res.allocation, ...ctx.allocations],
      journalEntries: nextEntries,
      postings: nextPostings,
      transactions: ctx.simpleTransactions,
    });

    dailyRhythmWorkflowService.notifyFinanceLedgerMutation({
      prevEntries: ctx.entries,
      prevPostings: ctx.postings,
      nextEntries,
      nextPostings,
      todayIso: ctx.todayIso,
    });
    dispatchCanonicalSync();
    return { ok: true };
  } catch (err: unknown) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : 'Debt settlement failed.',
    };
  }
}

export function updateDebtMetadataFromCanonicalStorage(payload: {
  debtId: string;
  description: string;
  dueDate?: string;
  clearDueDate?: boolean;
  notes?: string;
  clearNotes?: boolean;
}): { ok: boolean; error?: string } {
  const ctx = loadHydratedCanonicalFinanceContext();
  const target = ctx.debts.find((d) => d.id === payload.debtId);
  if (!target) return { ok: false, error: 'Debt record not found.' };

  try {
    const updated = applyDebtMetadataEdit({
      debt: target,
      description: payload.description,
      dueDate: payload.dueDate,
      clearDueDate: payload.clearDueDate,
      notes: payload.notes,
      clearNotes: payload.clearNotes,
    });

    SharedStateBridge.saveCanonicalState({
      ...ctx.canonical,
      accounts: toSharedAccounts(ctx.accounts),
      categories: toSharedCategories(ctx.categories),
      journalEntries: ctx.entries,
      postings: ctx.postings,
      debts: ctx.debts.map((d) => (d.id === payload.debtId ? updated : d)),
      transactions: ctx.simpleTransactions,
    });
    dispatchCanonicalSync();
    return { ok: true };
  } catch (err: unknown) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : 'Failed to update debt details.',
    };
  }
}
