/**
 * Daywell Finance — Stage 2B: Unified Transaction Presenter (Web Domain)
 *
 * Pure domain presentation layer that maps every `JournalEntry` + linked domain
 * records (`Posting[]`, `Account[]`, `TransactionCategory[]`, `Party[]`, `Debt[]`,
 * `SettlementAllocation[]`, `SharedCommitment[]`, `SharedCommitmentSettlement[]`,
 * `FinanceSmsDraft[]`) into one consistent `UnifiedTransactionViewModel`.
 *
 * Invariants:
 * - Presentation-only: NEVER mutates ledger records, balances, or descriptions.
 * - Strict integer minor units (1 ETB = 100 cents). Zero floating-point accounting.
 * - Classification uses structural ledger & domain links (never description heuristics alone).
 * - Zero React, DOM, localStorage, or service-layer dependencies.
 */

import {
  Account,
  collectUnambiguousHistoricalPostingNote,
  classifyJournalEntryCurrency,
  Debt,
  DebtStatus,
  DebtType,
  EntryCurrencyClassification,
  EntryCurrencyStatus,
  EntryType,
  findCategoryByIdOrAlias,
  isExpenseFeePosting,
  JournalEntry,
  Party,
  Posting,
  resolveCategoryDisplayName,
  resolveDescriptionWithHistoricalNote,
  resolveTransferDisplayEndpoints,
  SettlementAllocation,
  summarizeDirectExpense,
  summarizeTransferEntry,
  TransactionCategory,
} from './doubleEntryFinance';
import {
  canCorrectJournalEntryV7,
  extractRefundOriginEntryId,
  getExpenseRefundSummaryV7,
  isRefundEntry,
} from './financeV7Engine';
import {
  buildConciseDraftHeadline,
  buildDefaultDraftDescription,
  canApproveSmsDraft,
  effectiveDraftFeeCents,
  effectiveDraftPrincipalCents,
  effectiveSmsDraftClassification,
  FinanceSmsDraft,
  getApprovedSmsEntryIds,
  isSmsDebtClassification,
  resolveDefaultDraftOccurrenceDate,
  resolveDraftDateSource,
  SMS_FEE_DEFAULT_CATEGORY_ID,
  SmsApprovalClassification,
  SmsDateSource,
  SmsDraftStatus,
  SmsParseConfidence,
  SmsProvider,
  SmsSuggestedTransactionType,
  suggestTransferDestinationAccount,
} from './financeSms';
import {
  formatBirr,
  formatCurrencyCents,
  isEtbCurrency,
  normalizeCurrencyCode,
} from './financialEngine';
import {
  SharedCommitment,
  SharedCommitmentSettlement,
  SYSTEM_CONTROL_ACCOUNT_IDS,
} from './sharedFoundation';

export type UnifiedTransactionType =
  | 'expense'
  | 'income'
  | 'expense_refund'
  | 'transfer'
  | 'lend'
  | 'borrow'
  | 'third_party_paid_expense'
  | 'cash_settlement'
  | 'non_cash_settlement'
  | 'manual_split_expense'
  | 'sms_split_expense'
  | 'sms_split_receivable'
  | 'sms_split_transfer'
  | 'commitment_payment'
  | 'commitment_receipt'
  | 'opening_balance'
  | 'opening_debt'
  | 'debt_write_off'
  | 'adjustment'
  | 'unknown';

export type UnifiedFinancialDirection =
  | 'inflow'
  | 'outflow'
  | 'internal_transfer'
  | 'non_cash';

export type UnifiedTransactionStatus =
  | 'active'
  | 'voided'
  | 'superseded'
  | 'legacy_non_etb'
  | 'needs_currency_review';

export interface UnifiedAccountSummary {
  id: string;
  name: string;
  currencyCode: string;
  isSystem: boolean;
}

export interface UnifiedAccountingLine {
  postingId: string;
  accountId: string;
  accountName: string;
  direction: 'debit' | 'credit';
  amountCents: number;
  currencyCode?: string;
  categoryId?: string;
  categoryName?: string;
  note?: string;
  isSystemAccount: boolean;
  isFeePosting: boolean;
}

export interface UnifiedCurrencyLegSummary {
  postingId: string;
  accountId: string;
  accountName: string;
  amountCents: number;
  currencyCode: string;
}

export interface UnifiedSmsContext {
  draftId: string;
  provider: SmsProvider;
  providerDisplayName: string;
  transactionReference?: string;
  receiptUrl?: string;
  counterpartyName?: string;
  accountHint?: string;
  rawSmsText?: string;
  parsedPrincipalCents: number;
  parsedFeeCents: number;
  parsedTotalCents: number;
  transactionDateIso?: string;
  isSplit: boolean;
  approvedEntryIds: string[];
}

export interface UnifiedSplitPortionSummary {
  portionIndex: number;
  entryId?: string;
  available: boolean;
  type: UnifiedTransactionType;
  typeLabel: string;
  title: string;
  principalCents: number;
  feeCents: number;
  totalCents: number;
  direction: UnifiedFinancialDirection;
  categoryId?: string;
  categoryName?: string;
  partyId?: string;
  partyName?: string;
  isUnassignedReceivable: boolean;
  destinationAccountId?: string;
  destinationAccountName?: string;
  debtId?: string;
  debtStatus?: DebtStatus;
  debtPrincipalCents?: number;
  debtOutstandingCents?: number;
  debtDueDate?: string;
  description?: string;
  status: UnifiedTransactionStatus;
  isCurrentEntry: boolean;
}

export interface UnifiedManualSplitPortionInspection {
  parentEntryId: string;
  portionIndex: number;
  portionNumber: number;
  totalPortions: number;
  allocationKind: 'personal_expense' | 'receivable';
  allocationTypeLabel: string;
  title: string;
  portionAmountCents: number;
  categoryId?: string;
  categoryName?: string;
  partyId?: string;
  personDisplayLabel?: string;
  isUnassignedReceivable: boolean;
  debtId?: string;
  debtStatus?: DebtStatus;
  debtPrincipalCents?: number;
  debtOutstandingCents?: number;
  debtDueDate?: string;
  canOpenInPeopleBalances: boolean;
  description?: string;
  parentTitle: string;
  parentDescription?: string;
  parentOccurrenceDate: string;
  parentAccountLabel?: string;
  parentPrincipalCents: number;
  parentFeeCents: number;
  parentFeeCategoryName?: string;
  parentTotalOutflowCents: number;
  parentStatus: UnifiedTransactionStatus;
  currencyCode?: string;
  isEtb: boolean;
  isMixedCurrency: boolean;
  isVoided: boolean;
  isSuperseded: boolean;
  isLegacyReadOnly: boolean;
  isReadOnly: true;
  hasSeparateLedgerEntry: false;
  siblingPortions: UnifiedSplitPortionSummary[];
}

export interface UnifiedManualSplitPortionFeedItem {
  key: string;
  parentEntryId: string;
  portionIndex: number;
  portionNumber: number;
  totalPortions: number;
  allocationKind: 'personal_expense' | 'receivable';
  transactionType: UnifiedTransactionType;
  typeLabel: string;
  splitBadgeLabel: string;
  title: string;
  description?: string;
  occurrenceDate: string;
  createdAt: string;
  amountCents: number;
  direction: UnifiedFinancialDirection;
  currencyCode?: string;
  isEtb: boolean;
  isLegacyReadOnly: boolean;
  primaryAccountId?: string;
  primaryAccountName?: string;
  categoryId?: string;
  categoryName?: string;
  partyId?: string;
  counterpartyName?: string;
  isUnassignedReceivable: boolean;
  debtId?: string;
  debtStatus?: DebtStatus;
  debtOutstandingCents?: number;
  debtDueDate?: string;
  parentTitle: string;
  parentFeeCents: number;
  parentTotalOutflowCents: number;
  status: UnifiedTransactionStatus;
  isCorrected: boolean;
  isVoided: boolean;
  isSuperseded: boolean;
  canOpenInPeopleBalances: boolean;
}

export interface UnifiedSplitGroupInfo {
  groupId: string;
  kind: 'sms_split' | 'manual_split';
  portionIndex: number;
  totalPortions: number;
  activePortionCount: number;
  totalPrincipalCents: number;
  totalFeeCents: number;
  totalOutflowCents: number;
  hasUnavailableSiblings: boolean;
  portions: UnifiedSplitPortionSummary[];
}

export interface UnifiedTransactionViewModel {
  // Identity & Classification
  entryId: string;
  rawEntryType: EntryType;
  transactionType: UnifiedTransactionType;
  typeLabel: string;
  title: string;
  description: string;
  legacyNote?: string;
  occurrenceDate: string;
  accountMovementDate: string;
  createdAt: string;

  // Amounts & Fees (strict integer minor units)
  amountCents: number;
  principalCents: number;
  feeCents: number;
  interestCents: number;
  totalOutflowCents: number;
  personalExpenseCents?: number;
  receivableCents?: number;
  currencyCode?: string;
  isEtb: boolean;
  isMixedCurrency: boolean;
  mixedCurrencyLegSummaries: UnifiedCurrencyLegSummary[];
  currencyStatus: EntryCurrencyStatus;
  currencyStatusReason?: string;
  touchedCurrencies: string[];

  // Direction
  direction: UnifiedFinancialDirection;

  // Accounts
  primaryAccountId?: string;
  primaryAccountName?: string;
  sourceAccountId?: string;
  sourceAccountName?: string;
  destinationAccountId?: string;
  destinationAccountName?: string;
  accountsDisplayLabel?: string;
  involvedAccounts: UnifiedAccountSummary[];

  // Category
  categoryId?: string;
  categoryName?: string;
  feeCategoryId?: string;
  feeCategoryName?: string;

  // Counterparty & Debt
  partyId?: string;
  counterpartyName?: string;
  counterpartyPhone?: string;
  debtId?: string;
  linkedDebtIds: string[];
  debtType?: DebtType;
  debtStatus?: DebtStatus;
  debtPrincipalCents?: number;
  debtOutstandingCents?: number;
  debtDueDate?: string;
  isUnassignedReceivable: boolean;
  settlementAllocationCents?: number;
  isSettlement: boolean;

  // Commitment
  commitmentId?: string;
  commitmentTitle?: string;
  commitmentDirection?: 'outflow' | 'inflow';

  // Status, Lineage & Refund Tracking
  status: UnifiedTransactionStatus;
  isVoided: boolean;
  voidReason?: string;
  isSuperseded: boolean;
  supersededByEntryId?: string;
  isCorrected: boolean;
  correctedFromEntryId?: string;
  rootOriginalEntryId: string;
  correctionLineageIds: string[];
  isRefundEntry: boolean;
  refundOriginEntryId?: string;
  refundedCents: number;
  remainingRefundableCents: number;
  isPartiallyRefunded: boolean;
  isFullyRefunded: boolean;
  isLegacyReadOnly: boolean;

  // SMS & Split Relationships
  isSmsDerived: boolean;
  isSplitPortion: boolean;
  isManualSplit: boolean;
  smsContext?: UnifiedSmsContext;
  splitGroup?: UnifiedSplitGroupInfo;

  // Accounting Detail Lines (display-only)
  accountingLines: UnifiedAccountingLine[];

  // Existing Action Eligibility
  canEdit: boolean;
  editDisabledReason?: string;
  canRefund: boolean;
  refundDisabledReason?: string;
  canVoid: boolean;
  voidDisabledReason?: string;
  canRestore: boolean;
  restoreDisabledReason?: string;
  canOpenInPeopleBalances: boolean;
  canAssignPerson: boolean;
  assignableDebtIds: string[];
  canSettle: boolean;
  settleableDebtIds: string[];
  canEditDebtInfo: boolean;
  editableDebtIds: string[];
}

export interface UnifiedTransactionPresenterInput {
  accounts: Account[];
  entries: JournalEntry[];
  postings: Posting[];
  categories?: TransactionCategory[];
  parties?: Party[];
  debts?: Debt[];
  allocations?: SettlementAllocation[];
  commitments?: SharedCommitment[];
  commitmentSettlements?: SharedCommitmentSettlement[];
  smsDrafts?: FinanceSmsDraft[];
}

export interface UnifiedApprovedSmsPortionResolution {
  portionIndex: number;
  totalPortions: number;
  originalEntryId: string;
  resolvedEntryId: string | null;
  available: boolean;
  wasCorrected: boolean;
  vm: UnifiedTransactionViewModel | null;
}

export interface UnifiedApprovedSmsResolution {
  draftId: string;
  entryIds: string[];
  hasAnyEntryReference: boolean;
  isSplit: boolean;
  availableCount: number;
  missingCount: number;
  hasMissingEntries: boolean;
  hasCorrectedEntries: boolean;
  portions: UnifiedApprovedSmsPortionResolution[];
}

export type UnifiedDebtHistoryEntryKind =
  | 'origin'
  | 'repayment'
  | 'non_cash_settlement'
  | 'write_off';

export interface UnifiedDebtHistoryEntryResolution {
  kind: UnifiedDebtHistoryEntryKind;
  allocationId?: string;
  allocatedCents?: number;
  settlementDate?: string;
  splitPortionIndex?: number;
  isNonCash: boolean;
  isVoided: boolean;
  originalEntryId: string | null;
  resolvedEntryId: string | null;
  available: boolean;
  wasCorrected: boolean;
  vm: UnifiedTransactionViewModel | null;
}

export interface UnifiedDebtHistoryResolution {
  debtId: string;
  origin: UnifiedDebtHistoryEntryResolution;
  settlements: UnifiedDebtHistoryEntryResolution[];
  writeOff: UnifiedDebtHistoryEntryResolution | null;
  hasAnyInspectableEntry: boolean;
}

export type UnifiedSmsDraftLifecycleStatus =
  | 'pending'
  | 'notice'
  | 'approved'
  | 'dismissed';

export interface UnifiedSmsDraftViewModel {
  draftId: string;
  provider: SmsProvider;
  providerDisplayName: string;
  draftStatus: SmsDraftStatus;
  lifecycleStatus: UnifiedSmsDraftLifecycleStatus;
  lifecycleLabel: string;
  isPending: boolean;
  isPostedToLedger: boolean;
  suggestedType: SmsSuggestedTransactionType;
  effectiveClassification: SmsApprovalClassification;
  reviewedPartyId?: string;
  reviewedPartyName?: string;
  reviewedDebtId?: string;
  reviewedDebtLabel?: string;
  typeLabel: string;
  title: string;
  description: string;
  counterpartyName?: string;
  occurrenceDate: string;
  dateSource: SmsDateSource;
  isDateEstimated: boolean;
  transactionReference?: string;
  receiptUrl?: string;
  rawSmsText: string;
  direction: UnifiedFinancialDirection;
  principalCents: number;
  feeCents: number;
  totalOutflowCents: number;
  displayAmountCents: number;
  currencyCode: string;
  isEtb: boolean;
  primaryAccountId?: string;
  primaryAccountName?: string;
  destinationAccountId?: string;
  destinationAccountName?: string;
  accountsDisplayLabel?: string;
  categoryId?: string;
  categoryName?: string;
  feeCategoryId?: string;
  feeCategoryName?: string;
  hasAmountMismatch: boolean;
  hasReviewedSplits: boolean;
  reviewedSplitCount: number;
  confidence: SmsParseConfidence;
  isNonLedgerNotice: boolean;
  parseNotes?: string;
  reportedBalanceCents?: number;
  canApprove: boolean;
  approvedResolution?: UnifiedApprovedSmsResolution;
  resolvedEntryId?: string;
  resolvedTransaction?: UnifiedTransactionViewModel;
  hasMissingLinkedEntry: boolean;
  hasCorrectedLinkedEntry: boolean;
}

const SYSTEM_CONTROL_ID_SET = new Set<string>(Object.values(SYSTEM_CONTROL_ACCOUNT_IDS));

const SMS_PROVIDER_DISPLAY_NAMES: Readonly<Record<SmsProvider, string>> = {
  cbe: 'CBE',
  telebirr: 'Telebirr',
  boa: 'Bank of Abyssinia (BOA)',
  unknown: 'Unknown',
};

const TYPE_LABELS: Readonly<Record<UnifiedTransactionType, string>> = {
  expense: 'Expense',
  income: 'Income',
  expense_refund: 'Expense Refund',
  transfer: 'Transfer',
  lend: 'Lent Money',
  borrow: 'Borrowed Money',
  third_party_paid_expense: 'Third-Party Paid Expense',
  cash_settlement: 'Debt Settlement',
  non_cash_settlement: 'Non-Cash Settlement',
  manual_split_expense: 'Split Expense',
  sms_split_expense: 'SMS Split Expense',
  sms_split_receivable: 'SMS Split Receivable',
  sms_split_transfer: 'SMS Split Transfer',
  commitment_payment: 'Commitment Payment',
  commitment_receipt: 'Commitment Receipt',
  opening_balance: 'Opening Balance',
  opening_debt: 'Opening Debt',
  debt_write_off: 'Debt Write-Off',
  adjustment: 'Adjustment',
  unknown: 'Transaction',
};

function isSystemAccountId(accountId: string, accountById: Map<string, Account>): boolean {
  if (SYSTEM_CONTROL_ID_SET.has(accountId)) return true;
  return Boolean(accountById.get(accountId)?.isSystem);
}

function isExpenseAccountId(accountId: string, accountById: Map<string, Account>): boolean {
  if (accountId === SYSTEM_CONTROL_ACCOUNT_IDS.expense) return true;
  return accountById.get(accountId)?.type === 'expense';
}

function isIncomeAccountId(accountId: string, accountById: Map<string, Account>): boolean {
  if (accountId === SYSTEM_CONTROL_ACCOUNT_IDS.income) return true;
  return accountById.get(accountId)?.type === 'income';
}

function isReceivableAccountId(accountId: string, accountById: Map<string, Account>): boolean {
  if (accountId === SYSTEM_CONTROL_ACCOUNT_IDS.receivable) return true;
  return accountById.get(accountId)?.subType === 'receivable';
}

function isPayableAccountId(accountId: string, accountById: Map<string, Account>): boolean {
  if (accountId === SYSTEM_CONTROL_ACCOUNT_IDS.payable) return true;
  return accountById.get(accountId)?.subType === 'payable';
}

function isEquityAccountId(accountId: string, accountById: Map<string, Account>): boolean {
  if (accountId === SYSTEM_CONTROL_ACCOUNT_IDS.equity) return true;
  const acc = accountById.get(accountId);
  return acc?.subType === 'opening_equity' || acc?.type === 'equity';
}

function isLegacyClearingAccountId(accountId: string, accountById: Map<string, Account>): boolean {
  if (accountId === SYSTEM_CONTROL_ACCOUNT_IDS.legacyOffset) return true;
  return accountById.get(accountId)?.subType === 'legacy_clearing';
}

function isInterestPosting(posting: Posting, accountById: Map<string, Account>): boolean {
  if (isExpenseFeePosting(posting)) return false;
  if (
    posting.categoryId === 'cat-interest-exp' ||
    posting.categoryId === 'cat-interest-inc'
  ) {
    return true;
  }
  if (posting.id.endsWith('-dr-interest') || posting.id.endsWith('-cr-interest')) {
    return true;
  }
  return (
    (isExpenseAccountId(posting.accountId, accountById) ||
      isIncomeAccountId(posting.accountId, accountById)) &&
    posting.id.includes('-interest')
  );
}

interface PresenterIndexes {
  accounts: Account[];
  entries: JournalEntry[];
  postings: Posting[];
  categories: TransactionCategory[];
  parties: Party[];
  debts: Debt[];
  allocations: SettlementAllocation[];
  commitments: SharedCommitment[];
  commitmentSettlements: SharedCommitmentSettlement[];
  smsDrafts: FinanceSmsDraft[];

  accountById: Map<string, Account>;
  entryById: Map<string, JournalEntry>;
  postingsByEntryId: Map<string, Posting[]>;
  partyById: Map<string, Party>;
  debtById: Map<string, Debt>;
  debtsByOriginEntryId: Map<string, Debt[]>;
  debtsByWriteOffEntryId: Map<string, Debt[]>;
  allocationsBySettlementEntryId: Map<string, SettlementAllocation[]>;
  allocationsByDebtId: Map<string, SettlementAllocation[]>;
  commitmentById: Map<string, SharedCommitment>;
  commitmentSettlementByEntryId: Map<string, SharedCommitmentSettlement>;
  commitmentBySettlementEntryId: Map<string, SharedCommitment>;
  smsDraftById: Map<string, FinanceSmsDraft>;
  smsDraftByApprovedEntryId: Map<string, FinanceSmsDraft>;
  replacementsByParentEntryId: Map<string, JournalEntry[]>;
  activeRefundsByOriginEntryId: Map<string, JournalEntry[]>;
  voidedEntryIds: Set<string>;
}

function buildIndexes(input: UnifiedTransactionPresenterInput): PresenterIndexes {
  const categories = input.categories ?? [];
  const parties = input.parties ?? [];
  const debts = input.debts ?? [];
  const allocations = input.allocations ?? [];
  const commitments = input.commitments ?? [];
  const commitmentSettlements = input.commitmentSettlements ?? [];
  const smsDrafts = input.smsDrafts ?? [];

  const accountById = new Map<string, Account>(input.accounts.map((a) => [a.id, a]));
  const entryById = new Map<string, JournalEntry>(input.entries.map((e) => [e.id, e]));
  const partyById = new Map<string, Party>(parties.map((p) => [p.id, p]));
  const debtById = new Map<string, Debt>(debts.map((d) => [d.id, d]));
  const commitmentById = new Map<string, SharedCommitment>(
    commitments.map((c) => [c.id, c])
  );
  const smsDraftById = new Map<string, FinanceSmsDraft>(
    smsDrafts.map((d) => [d.id, d])
  );

  const postingsByEntryId = new Map<string, Posting[]>();
  for (const p of input.postings) {
    const list = postingsByEntryId.get(p.entryId) ?? [];
    list.push(p);
    postingsByEntryId.set(p.entryId, list);
  }

  const debtsByOriginEntryId = new Map<string, Debt[]>();
  const debtsByWriteOffEntryId = new Map<string, Debt[]>();
  for (const d of debts) {
    const originList = debtsByOriginEntryId.get(d.originEntryId) ?? [];
    originList.push(d);
    debtsByOriginEntryId.set(d.originEntryId, originList);
    if (d.writeOffEntryId) {
      const woList = debtsByWriteOffEntryId.get(d.writeOffEntryId) ?? [];
      woList.push(d);
      debtsByWriteOffEntryId.set(d.writeOffEntryId, woList);
    }
  }

  const allocationsBySettlementEntryId = new Map<string, SettlementAllocation[]>();
  const allocationsByDebtId = new Map<string, SettlementAllocation[]>();
  for (const a of allocations) {
    const sList = allocationsBySettlementEntryId.get(a.settlementEntryId) ?? [];
    sList.push(a);
    allocationsBySettlementEntryId.set(a.settlementEntryId, sList);
    const dList = allocationsByDebtId.get(a.debtId) ?? [];
    dList.push(a);
    allocationsByDebtId.set(a.debtId, dList);
  }

  const commitmentSettlementByEntryId = new Map<string, SharedCommitmentSettlement>();
  for (const s of commitmentSettlements) {
    if (!commitmentSettlementByEntryId.has(s.entryId)) {
      commitmentSettlementByEntryId.set(s.entryId, s);
    }
  }
  const commitmentBySettlementEntryId = new Map<string, SharedCommitment>();
  for (const c of commitments) {
    if (c.settlementEntryId && !commitmentBySettlementEntryId.has(c.settlementEntryId)) {
      commitmentBySettlementEntryId.set(c.settlementEntryId, c);
    }
  }

  const smsDraftByApprovedEntryId = new Map<string, FinanceSmsDraft>();
  for (const draft of smsDrafts) {
    for (const approvedId of getApprovedSmsEntryIds(draft)) {
      if (!smsDraftByApprovedEntryId.has(approvedId)) {
        smsDraftByApprovedEntryId.set(approvedId, draft);
      }
    }
  }

  const replacementsByParentEntryId = new Map<string, JournalEntry[]>();
  const activeRefundsByOriginEntryId = new Map<string, JournalEntry[]>();
  const voidedEntryIds = new Set<string>();
  for (const e of input.entries) {
    if (e.isVoided) {
      voidedEntryIds.add(e.id);
    }
    if (e.correctedFromEntryId) {
      const list = replacementsByParentEntryId.get(e.correctedFromEntryId) ?? [];
      list.push(e);
      replacementsByParentEntryId.set(e.correctedFromEntryId, list);
    }
    if (!e.isVoided) {
      const originId = extractRefundOriginEntryId(e);
      if (originId) {
        const rList = activeRefundsByOriginEntryId.get(originId) ?? [];
        rList.push(e);
        activeRefundsByOriginEntryId.set(originId, rList);
      }
    }
  }

  return {
    accounts: input.accounts,
    entries: input.entries,
    postings: input.postings,
    categories,
    parties,
    debts,
    allocations,
    commitments,
    commitmentSettlements,
    smsDrafts,
    accountById,
    entryById,
    postingsByEntryId,
    partyById,
    debtById,
    debtsByOriginEntryId,
    debtsByWriteOffEntryId,
    allocationsBySettlementEntryId,
    allocationsByDebtId,
    commitmentById,
    commitmentSettlementByEntryId,
    commitmentBySettlementEntryId,
    smsDraftById,
    smsDraftByApprovedEntryId,
    replacementsByParentEntryId,
    activeRefundsByOriginEntryId,
    voidedEntryIds,
  };
}

function resolveCorrectionLineage(
  entry: JournalEntry,
  idx: PresenterIndexes
): {
  rootOriginalEntryId: string;
  correctionLineageIds: string[];
  isCorrected: boolean;
  isSuperseded: boolean;
  supersededByEntryId?: string;
} {
  const backwardIds: string[] = [entry.id];
  const visited = new Set<string>([entry.id]);
  let cursor: JournalEntry | undefined = entry;
  while (cursor?.correctedFromEntryId) {
    const parentId = cursor.correctedFromEntryId.trim();
    if (!parentId || visited.has(parentId)) break;
    visited.add(parentId);
    backwardIds.push(parentId);
    cursor = idx.entryById.get(parentId);
  }
  const correctionLineageIds = [...backwardIds].reverse();
  const rootOriginalEntryId = correctionLineageIds[0] ?? entry.id;
  const isCorrected = Boolean(entry.correctedFromEntryId?.trim());

  // Resolve forward replacement (BFS to active replacement, preferring non-voided)
  let supersededByEntryId: string | undefined;
  const queue: string[] = [entry.id];
  const fwdVisited = new Set<string>([entry.id]);
  while (queue.length > 0) {
    const currentId = queue.shift()!;
    const children = idx.replacementsByParentEntryId.get(currentId) ?? [];
    const activeChild = children.find((c) => !c.isVoided);
    if (activeChild) {
      supersededByEntryId = activeChild.id;
      break;
    }
    for (const child of children) {
      if (!fwdVisited.has(child.id)) {
        fwdVisited.add(child.id);
        queue.push(child.id);
      }
    }
  }

  return {
    rootOriginalEntryId,
    correctionLineageIds,
    isCorrected,
    isSuperseded: Boolean(supersededByEntryId),
    ...(supersededByEntryId ? { supersededByEntryId } : {}),
  };
}

function resolveActiveReplacementOrSelf(
  originEntryId: string,
  idx: PresenterIndexes
): JournalEntry | undefined {
  const origin = idx.entryById.get(originEntryId);
  if (!origin) return undefined;
  const lineage = resolveCorrectionLineage(origin, idx);
  if (lineage.supersededByEntryId) {
    return idx.entryById.get(lineage.supersededByEntryId) ?? origin;
  }
  return origin;
}

function resolveLineageLinkedDebts(
  lineageIdsNewestFirst: string[],
  idx: PresenterIndexes
): Debt[] {
  for (const id of lineageIdsNewestFirst) {
    const found = idx.debtsByOriginEntryId.get(id);
    if (found && found.length > 0) return found;
  }
  return [];
}

function resolveLineageSmsDraft(
  lineageIdsNewestFirst: string[],
  linkedDebts: Debt[],
  idx: PresenterIndexes
): FinanceSmsDraft | undefined {
  for (const id of lineageIdsNewestFirst) {
    const draft = idx.smsDraftByApprovedEntryId.get(id);
    if (draft) return draft;
  }
  for (const d of linkedDebts) {
    if (
      (d.sourceType === 'sms_split' ||
        d.sourceType === 'sms_lend' ||
        d.sourceType === 'sms_borrow') &&
      d.sourceRef
    ) {
      const draft = idx.smsDraftById.get(d.sourceRef);
      if (draft) return draft;
    }
  }
  return undefined;
}

function resolveStatus(
  entry: JournalEntry,
  isSuperseded: boolean,
  currencyClass: EntryCurrencyClassification
): UnifiedTransactionStatus {
  if (isSuperseded) return 'superseded';
  if (entry.isVoided) return 'voided';
  if (currencyClass.status === 'excluded_non_etb') return 'legacy_non_etb';
  if (currencyClass.status === 'mixed_or_ambiguous') return 'needs_currency_review';
  return 'active';
}

function resolveEffectiveCategoryName(
  categories: TransactionCategory[],
  categoryId?: string
): string | undefined {
  if (!categoryId?.trim()) return undefined;
  const found = findCategoryByIdOrAlias(categories, categoryId);
  if (found) return found.name;
  const resolved = resolveCategoryDisplayName(categories, categoryId);
  return resolved || categoryId;
}

function computeVoidEligibility(
  entry: JournalEntry,
  entryPostings: Posting[],
  currencyClass: EntryCurrencyClassification,
  idx: PresenterIndexes
): { canVoid: boolean; voidDisabledReason?: string } {
  if (entry.isVoided) {
    return { canVoid: false, voidDisabledReason: 'Entry is already voided.' };
  }
  if (entryPostings.some((p) => isLegacyClearingAccountId(p.accountId, idx.accountById))) {
    return {
      canVoid: false,
      voidDisabledReason: 'Legacy clearing entries are read-only and cannot be voided.',
    };
  }
  if (!currencyClass.isEligibleEtb) {
    return {
      canVoid: false,
      voidDisabledReason: 'Legacy non-ETB entries are read-only and cannot be voided.',
    };
  }
  if (entry.legacySourceTxId?.startsWith('open:')) {
    return {
      canVoid: false,
      voidDisabledReason:
        'Opening balance entries cannot be voided directly. Edit the account opening balance instead.',
    };
  }

  const originDebts = idx.debtsByOriginEntryId.get(entry.id) ?? [];
  for (const debt of originDebts) {
    const debtAllocs = idx.allocationsByDebtId.get(debt.id) ?? [];
    if (debtAllocs.some((a) => !idx.voidedEntryIds.has(a.settlementEntryId))) {
      return {
        canVoid: false,
        voidDisabledReason:
          'Cannot void a debt-origin entry that has active settlements. Void the settlement entries first.',
      };
    }
    if (debt.writeOffEntryId && !idx.voidedEntryIds.has(debt.writeOffEntryId)) {
      return {
        canVoid: false,
        voidDisabledReason:
          'Cannot void a debt-origin entry with an active write-off. Void the write-off entry first.',
      };
    }
  }

  const targetAllocs = idx.allocationsBySettlementEntryId.get(entry.id) ?? [];
  for (const alloc of targetAllocs) {
    const debt = idx.debtById.get(alloc.debtId);
    if (debt?.writeOffEntryId && !idx.voidedEntryIds.has(debt.writeOffEntryId)) {
      return {
        canVoid: false,
        voidDisabledReason:
          'Cannot void a settlement while its debt has an active write-off. Void the write-off first.',
      };
    }
  }

  const activeRefunds = idx.activeRefundsByOriginEntryId.get(entry.id) ?? [];
  if (activeRefunds.length > 0) {
    return {
      canVoid: false,
      voidDisabledReason:
        'Cannot void an expense entry that has active refunds. Void the refund entries first.',
    };
  }

  return { canVoid: true };
}

function computeRestoreEligibility(params: {
  entry: JournalEntry;
  entryPostings: Posting[];
  currencyClass: EntryCurrencyClassification;
  isSuperseded: boolean;
  refundOriginEntryId?: string;
  idx: PresenterIndexes;
}): { canRestore: boolean; restoreDisabledReason?: string } {
  const { entry, entryPostings, currencyClass, isSuperseded, refundOriginEntryId, idx } = params;
  if (!entry.isVoided) {
    return { canRestore: false };
  }
  if (entryPostings.some((p) => isLegacyClearingAccountId(p.accountId, idx.accountById))) {
    return {
      canRestore: false,
      restoreDisabledReason: 'Legacy clearing entries cannot be restored in ETB mode.',
    };
  }
  if (currencyClass.status !== 'eligible_etb') {
    return {
      canRestore: false,
      restoreDisabledReason: 'Legacy non-ETB entries are read-only and cannot be restored.',
    };
  }
  if (isSuperseded) {
    return {
      canRestore: false,
      restoreDisabledReason:
        'Cannot restore an entry that has an active replacement. Void the replacement entry first.',
    };
  }
  if (entry.legacySourceTxId?.startsWith('open:')) {
    return {
      canRestore: false,
      restoreDisabledReason:
        'Opening balance entries cannot be restored directly. Edit the account opening balance instead.',
    };
  }
  if (entry.entryType === 'write_off') {
    return {
      canRestore: false,
      restoreDisabledReason:
        'Write-off entries cannot be restored directly. Record a new write-off from the debt record if needed.',
    };
  }
  const targetAllocs = idx.allocationsBySettlementEntryId.get(entry.id) ?? [];
  for (const alloc of targetAllocs) {
    const debt = idx.debtById.get(alloc.debtId);
    if (!debt) {
      return {
        canRestore: false,
        restoreDisabledReason:
          'Cannot restore settlement because its debt record no longer exists.',
      };
    }
    const origin = idx.entryById.get(debt.originEntryId);
    if (!origin || origin.isVoided || debt.status === 'voided') {
      return {
        canRestore: false,
        restoreDisabledReason:
          'Cannot restore settlement because the underlying debt origin is voided.',
      };
    }
    if (debt.writeOffEntryId && !idx.voidedEntryIds.has(debt.writeOffEntryId)) {
      return {
        canRestore: false,
        restoreDisabledReason:
          'Cannot restore settlement while the debt has an active write-off.',
      };
    }
    const currentSettled = (idx.allocationsByDebtId.get(debt.id) ?? [])
      .filter((a) => !idx.voidedEntryIds.has(a.settlementEntryId))
      .reduce((sum, a) => sum + a.allocatedCents, 0);
    if (currentSettled + alloc.allocatedCents > debt.principalCents) {
      return {
        canRestore: false,
        restoreDisabledReason:
          'Cannot restore settlement because total settled principal would exceed the debt principal.',
      };
    }
  }

  if (refundOriginEntryId) {
    const summary = getExpenseRefundSummaryV7({
      originalEntryId: refundOriginEntryId,
      entries: idx.entries,
      postings: idx.postings,
      accounts: idx.accounts,
      debts: idx.debts,
      allocations: idx.allocations,
    });
    if (!summary.eligible) {
      return {
        canRestore: false,
        restoreDisabledReason:
          summary.reason ||
          'Cannot restore refund because the original expense is no longer active or eligible.',
      };
    }
    const refundAmount = entryPostings
      .filter((p) => p.direction === 'credit' && isExpenseAccountId(p.accountId, idx.accountById))
      .reduce((sum, p) => sum + p.amountCents, 0);
    if (refundAmount > summary.remainingRefundableCents) {
      return {
        canRestore: false,
        restoreDisabledReason:
          'Cannot restore refund because total refunded amount would exceed the original expense.',
      };
    }
  }

  const cmSettlement = idx.commitmentSettlementByEntryId.get(entry.id);
  if (cmSettlement) {
    const cm = idx.commitmentById.get(cmSettlement.commitmentId);
    if (cm) {
      const settledCents = idx.commitmentSettlements
        .filter((s) => s.commitmentId === cm.id && !idx.voidedEntryIds.has(s.entryId))
        .reduce((sum, s) => sum + s.amountCents, 0);
      if (settledCents + cmSettlement.amountCents > cm.amountCents) {
        return {
          canRestore: false,
          restoreDisabledReason:
            'Cannot restore commitment installment because total settled amount would exceed the commitment amount.',
        };
      }
    }
  }

  return { canRestore: true };
}

const GENERIC_TITLES = new Set([
  'debt',
  'settlement',
  'debt settlement',
  'non-cash settlement',
  'debt settlement: receivable',
  'debt settlement: payable',
  'lend',
  'lent',
  'lent money',
  'borrow',
  'borrowed',
  'borrowed money',
  'loan',
  'transfer',
  'split expense',
  'sms split',
  'sms split expense',
  'sms split receivable',
  'sms split transfer',
  'transaction',
  'unknown',
  'standard',
  'receivable',
  'payable',
]);

function synthesizeMeaningfulTitle(params: {
  resolvedTitleBase: string;
  transactionType: UnifiedTransactionType;
  direction: UnifiedFinancialDirection;
  counterpartyName?: string;
  categoryName?: string;
  primaryAccountName?: string;
  sourceAccountName?: string;
  destinationAccountName?: string;
  commitmentTitle?: string;
  typeLabel: string;
}): string {
  const trimmed = params.resolvedTitleBase.trim();
  const normalized = trimmed.toLowerCase();
  const isGeneric = trimmed.length === 0 || GENERIC_TITLES.has(normalized);
  if (!isGeneric) {
    return trimmed;
  }

  const namedCounterparty =
    params.counterpartyName && params.counterpartyName.trim() !== 'Unassigned'
      ? params.counterpartyName
      : undefined;

  switch (params.transactionType) {
    case 'lend':
      return namedCounterparty ? `Lent to ${namedCounterparty}` : 'Lent Money';
    case 'sms_split_receivable':
      return namedCounterparty
        ? `Receivable from ${namedCounterparty}`
        : 'Shared payment receivable (Unassigned)';
    case 'borrow':
      return namedCounterparty
        ? `Borrowed from ${namedCounterparty}`
        : 'Borrowed Money';
    case 'third_party_paid_expense':
      if (params.categoryName && namedCounterparty) {
        return `${params.categoryName} (paid by ${namedCounterparty})`;
      }
      return namedCounterparty
        ? `Paid by ${namedCounterparty}`
        : 'Third-Party Paid Expense';
    case 'cash_settlement':
      if (params.direction === 'inflow') {
        return namedCounterparty
          ? `Repayment from ${namedCounterparty}`
          : 'Repayment Received';
      }
      return namedCounterparty
        ? `Repayment to ${namedCounterparty}`
        : 'Repayment Paid';
    case 'non_cash_settlement':
      return namedCounterparty
        ? `Non-cash settlement with ${namedCounterparty}`
        : 'Non-Cash Settlement';
    case 'debt_write_off':
      return namedCounterparty
        ? `Debt write-off (${namedCounterparty})`
        : 'Debt Write-Off';
    case 'opening_debt':
      return namedCounterparty
        ? `Opening balance (${namedCounterparty})`
        : 'Opening Debt';
    case 'opening_balance':
      return params.primaryAccountName
        ? `Opening balance (${params.primaryAccountName})`
        : 'Opening Balance';
    case 'sms_split_expense':
      return params.categoryName
        ? `Personal portion (${params.categoryName})`
        : 'Personal portion of a shared payment';
    case 'sms_split_transfer':
    case 'transfer':
      if (params.destinationAccountName) {
        return `Transfer to ${params.destinationAccountName}`;
      }
      return params.typeLabel;
    case 'expense_refund':
      return params.categoryName ? `Refund (${params.categoryName})` : 'Expense Refund';
    case 'commitment_payment':
    case 'commitment_receipt':
      return params.commitmentTitle || params.typeLabel;
    case 'expense':
      return params.categoryName || 'Expense';
    case 'income':
      return params.categoryName || 'Income';
    default:
      return namedCounterparty || params.typeLabel;
  }
}

function buildAccountingLines(
  entryPostings: Posting[],
  currencyClass: EntryCurrencyClassification,
  idx: PresenterIndexes
): UnifiedAccountingLine[] {
  const singleCurrency =
    currencyClass.touchedCurrencies.length === 1 ? currencyClass.touchedCurrencies[0] : undefined;
  const fallbackCurrency =
    singleCurrency && singleCurrency !== 'UNVERIFIED' ? singleCurrency : undefined;

  return entryPostings.map((p) => {
    const acc = idx.accountById.get(p.accountId);
    const isSystemAccount = isSystemAccountId(p.accountId, idx.accountById);
    const currencyCode = isSystemAccount
      ? currencyClass.nativeCurrencyCode || fallbackCurrency
      : acc?.currencyCode;
    return {
      postingId: p.id,
      accountId: p.accountId,
      accountName: acc?.name ?? p.accountId,
      direction: p.direction,
      amountCents: p.amountCents,
      ...(currencyCode ? { currencyCode } : {}),
      ...(p.categoryId?.trim() ? { categoryId: p.categoryId.trim() } : {}),
      ...(p.categoryId?.trim()
        ? { categoryName: resolveEffectiveCategoryName(idx.categories, p.categoryId) }
        : {}),
      ...(p.note?.trim() ? { note: p.note.trim() } : {}),
      isSystemAccount,
      isFeePosting: isExpenseFeePosting(p),
    };
  });
}

function buildMixedCurrencyLegSummaries(
  entryPostings: Posting[],
  currencyClass: EntryCurrencyClassification,
  idx: PresenterIndexes
): UnifiedCurrencyLegSummary[] {
  if (currencyClass.touchedCurrencies.length <= 1) return [];
  return entryPostings
    .filter((p) => !isSystemAccountId(p.accountId, idx.accountById))
    .map((p) => {
      const acc = idx.accountById.get(p.accountId);
      return {
        postingId: p.id,
        accountId: p.accountId,
        accountName: acc?.name ?? p.accountId,
        amountCents: p.amountCents,
        currencyCode: acc?.currencyCode || 'ETB',
      };
    });
}

function buildInvolvedAccounts(
  entryPostings: Posting[],
  accountById: Map<string, Account>
): UnifiedAccountSummary[] {
  const seen = new Set<string>();
  const nonSystem: UnifiedAccountSummary[] = [];
  const systemFallback: UnifiedAccountSummary[] = [];

  for (const p of entryPostings) {
    if (seen.has(p.accountId)) continue;
    seen.add(p.accountId);
    const acc = accountById.get(p.accountId);
    const summary: UnifiedAccountSummary = {
      id: p.accountId,
      name: acc?.name ?? p.accountId,
      currencyCode: acc?.currencyCode || 'ETB',
      isSystem: isSystemAccountId(p.accountId, accountById),
    };
    if (summary.isSystem) {
      systemFallback.push(summary);
    } else {
      nonSystem.push(summary);
    }
  }

  return nonSystem.length > 0 ? nonSystem : systemFallback;
}

function presentEntryWithIndexes(
  entry: JournalEntry,
  idx: PresenterIndexes,
  options?: { includeSmsSiblings?: boolean }
): UnifiedTransactionViewModel {
  const includeSmsSiblings = options?.includeSmsSiblings ?? true;
  const entryPostings = idx.postingsByEntryId.get(entry.id) ?? [];

  // Classify currency with ignoreVoidFlag: true so voided/superseded entries retain
  // accurate currency metadata while still exposing voided/superseded status.
  const currencyClass = classifyJournalEntryCurrency({
    entry,
    entryPostings,
    accountById: idx.accountById,
    debts: idx.debts,
    allocations: idx.allocations,
    allEntries: idx.entries,
    allPostings: idx.postings,
    ignoreVoidFlag: true,
  });

  const lineage = resolveCorrectionLineage(entry, idx);
  const lineageNewestFirst = [...lineage.correctionLineageIds].reverse();
  const status = resolveStatus(entry, lineage.isSuperseded, currencyClass);

  const originDebts = resolveLineageLinkedDebts(lineageNewestFirst, idx);
  const writeOffDebts = idx.debtsByWriteOffEntryId.get(entry.id) ?? [];
  const settlementAllocs = idx.allocationsBySettlementEntryId.get(entry.id) ?? [];
  const settlementDebts = settlementAllocs
    .map((a) => idx.debtById.get(a.debtId))
    .filter((d): d is Debt => Boolean(d));

  const resolvedSmsDraft = resolveLineageSmsDraft(lineageNewestFirst, originDebts, idx);
  const approvedSmsEntryIds = resolvedSmsDraft
    ? getApprovedSmsEntryIds(resolvedSmsDraft)
    : [];
  const isSmsSplitDraft = Boolean(
    resolvedSmsDraft &&
      (approvedSmsEntryIds.length > 1 ||
        (resolvedSmsDraft.reviewedSplitAllocations?.length ?? 0) > 1 ||
        originDebts.some(
          (d) => d.sourceType === 'sms_split' && d.sourceRef === resolvedSmsDraft.id
        ))
  );

  const smsContext: UnifiedSmsContext | undefined = resolvedSmsDraft
    ? {
        draftId: resolvedSmsDraft.id,
        provider: resolvedSmsDraft.provider,
        providerDisplayName: SMS_PROVIDER_DISPLAY_NAMES[resolvedSmsDraft.provider],
        ...(resolvedSmsDraft.transactionReference
          ? { transactionReference: resolvedSmsDraft.transactionReference }
          : {}),
        ...(resolvedSmsDraft.receiptUrl ? { receiptUrl: resolvedSmsDraft.receiptUrl } : {}),
        ...(resolvedSmsDraft.counterpartyName
          ? { counterpartyName: resolvedSmsDraft.counterpartyName }
          : {}),
        ...(resolvedSmsDraft.accountHint ? { accountHint: resolvedSmsDraft.accountHint } : {}),
        ...(resolvedSmsDraft.rawSmsText?.trim()
          ? { rawSmsText: resolvedSmsDraft.rawSmsText.trim() }
          : {}),
        parsedPrincipalCents:
          resolvedSmsDraft.reviewedPrincipalCents !== undefined &&
          resolvedSmsDraft.reviewedPrincipalCents > 0
            ? resolvedSmsDraft.reviewedPrincipalCents
            : resolvedSmsDraft.principalCents,
        parsedFeeCents:
          resolvedSmsDraft.reviewedFeeCents !== undefined &&
          resolvedSmsDraft.reviewedFeeCents >= 0
            ? resolvedSmsDraft.reviewedFeeCents
            : resolvedSmsDraft.serviceFeeCents +
              resolvedSmsDraft.vatCents +
              resolvedSmsDraft.otherChargesCents,
        parsedTotalCents:
          resolvedSmsDraft.totalAmountCents && resolvedSmsDraft.totalAmountCents > 0
            ? resolvedSmsDraft.totalAmountCents
            : resolvedSmsDraft.principalCents +
              resolvedSmsDraft.serviceFeeCents +
              resolvedSmsDraft.vatCents +
              resolvedSmsDraft.otherChargesCents,
        ...(resolvedSmsDraft.transactionDateIso
          ? { transactionDateIso: resolvedSmsDraft.transactionDateIso }
          : {}),
        isSplit: isSmsSplitDraft,
        approvedEntryIds: approvedSmsEntryIds,
      }
    : undefined;

  // Commitment settlement lookup (checking entry & lineage)
  let commitmentSettlement: SharedCommitmentSettlement | undefined;
  let commitment: SharedCommitment | undefined;
  for (const id of lineageNewestFirst) {
    commitmentSettlement = idx.commitmentSettlementByEntryId.get(id);
    if (commitmentSettlement) {
      commitment = idx.commitmentById.get(commitmentSettlement.commitmentId);
      break;
    }
    const directCm = idx.commitmentBySettlementEntryId.get(id);
    if (directCm) {
      commitment = directCm;
      break;
    }
  }

  const nonSystemPostings = entryPostings.filter(
    (p) => !isSystemAccountId(p.accountId, idx.accountById)
  );
  const accountMovementDate =
    nonSystemPostings[0]?.accountMovementDate ??
    entryPostings[0]?.accountMovementDate ??
    entry.occurrenceDate;

  const involvedAccounts = buildInvolvedAccounts(entryPostings, idx.accountById);

  const feePostings = entryPostings.filter(
    (p) =>
      p.direction === 'debit' &&
      isExpenseAccountId(p.accountId, idx.accountById) &&
      isExpenseFeePosting(p)
  );
  const feeCentsFromPostings = feePostings.reduce((s, p) => s + p.amountCents, 0);
  const rawFeeCategoryId = feePostings.find((p) => p.categoryId?.trim())?.categoryId?.trim();

  const legacyNote = collectUnambiguousHistoricalPostingNote(entryPostings);
  const resolvedTitleBase = resolveDescriptionWithHistoricalNote({
    description: entry.description,
    legacyNote,
  });

  // Defaults
  let transactionType: UnifiedTransactionType = 'unknown';
  let direction: UnifiedFinancialDirection = 'non_cash';
  let principalCents = 0;
  let feeCents = feeCentsFromPostings;
  let interestCents = 0;
  let totalOutflowCents = 0;
  let amountCents = 0;
  let personalExpenseCents: number | undefined;
  let receivableCents: number | undefined;

  let primaryAccountId: string | undefined;
  let sourceAccountId: string | undefined;
  let destinationAccountId: string | undefined;
  let accountsDisplayLabel: string | undefined;
  let categoryId: string | undefined;
  let feeCategoryId: string | undefined =
    feeCents > 0
      ? rawFeeCategoryId || 'cat-fees'
      : undefined;

  let activeLinkedDebts: Debt[] = [];
  let settlementAllocationCents: number | undefined;
  let manualSplitPortions: UnifiedSplitPortionSummary[] | undefined;

  const refundOriginEntryId = extractRefundOriginEntryId(entry) ?? undefined;
  const isRefund = Boolean(refundOriginEntryId);

  // ------------------------------------------------------------------
  // Deterministic structural classification by entryType + ledger links
  // ------------------------------------------------------------------
  if (entry.entryType === 'write_off') {
    transactionType = 'debt_write_off';
    direction = 'non_cash';
    feeCents = 0;
    feeCategoryId = undefined;
    activeLinkedDebts = writeOffDebts;
    const debtLegSum = entryPostings
      .filter(
        (p) =>
          isReceivableAccountId(p.accountId, idx.accountById) ||
          isPayableAccountId(p.accountId, idx.accountById)
      )
      .reduce((s, p) => s + p.amountCents, 0);
    principalCents = debtLegSum;
    amountCents = principalCents;
  } else if (entry.entryType === 'settlement') {
    activeLinkedDebts = settlementDebts;
    const allocSum = settlementAllocs.reduce((s, a) => s + a.allocatedCents, 0);
    const hasReceivableLeg = entryPostings.some((p) =>
      isReceivableAccountId(p.accountId, idx.accountById)
    );
    const hasPayableLeg = entryPostings.some((p) =>
      isPayableAccountId(p.accountId, idx.accountById)
    );
    const hasEquityLeg = entryPostings.some((p) =>
      isEquityAccountId(p.accountId, idx.accountById)
    );

    const isNonCash =
      nonSystemPostings.length === 0 &&
      hasEquityLeg &&
      (hasReceivableLeg || hasPayableLeg);

    if (isNonCash) {
      transactionType = 'non_cash_settlement';
      direction = 'non_cash';
      feeCents = 0;
      feeCategoryId = undefined;
      const debtControlSum = entryPostings
        .filter(
          (p) =>
            isReceivableAccountId(p.accountId, idx.accountById) ||
            isPayableAccountId(p.accountId, idx.accountById)
        )
        .reduce((s, p) => s + p.amountCents, 0);
      principalCents = allocSum > 0 ? allocSum : debtControlSum;
      settlementAllocationCents = principalCents;
      amountCents = principalCents;
    } else {
      transactionType = 'cash_settlement';
      const inferredPayable =
        activeLinkedDebts[0]?.debtType === 'payable' ||
        (activeLinkedDebts.length === 0 && hasPayableLeg && !hasReceivableLeg);
      const debtControlSum = entryPostings
        .filter((p) =>
          inferredPayable
            ? p.direction === 'debit' && isPayableAccountId(p.accountId, idx.accountById)
            : p.direction === 'credit' && isReceivableAccountId(p.accountId, idx.accountById)
        )
        .reduce((s, p) => s + p.amountCents, 0);
      principalCents = allocSum > 0 ? allocSum : debtControlSum;
      settlementAllocationCents = principalCents;

      interestCents = entryPostings
        .filter((p) => isInterestPosting(p, idx.accountById))
        .reduce((s, p) => s + p.amountCents, 0);

      if (inferredPayable) {
        direction = 'outflow';
        const assetCredit = nonSystemPostings.find((p) => p.direction === 'credit');
        sourceAccountId = assetCredit?.accountId;
        primaryAccountId = sourceAccountId;
        totalOutflowCents = principalCents + interestCents + feeCents;
        amountCents = totalOutflowCents;
      } else {
        direction = 'inflow';
        const assetDebit = nonSystemPostings.find((p) => p.direction === 'debit');
        destinationAccountId = assetDebit?.accountId;
        primaryAccountId = destinationAccountId;
        totalOutflowCents = feeCents;
        amountCents = principalCents + interestCents;
      }
    }
  } else if (entry.entryType === 'split_expense') {
    transactionType = 'manual_split_expense';
    direction = 'outflow';
    activeLinkedDebts = originDebts;

    const personalDebits = entryPostings.filter(
      (p) =>
        p.direction === 'debit' &&
        isExpenseAccountId(p.accountId, idx.accountById) &&
        !isExpenseFeePosting(p)
    );
    const receivableDebits = entryPostings.filter(
      (p) =>
        p.direction === 'debit' && isReceivableAccountId(p.accountId, idx.accountById)
    );
    const paidAssetCredits = nonSystemPostings.filter((p) => p.direction === 'credit');
    sourceAccountId = paidAssetCredits[0]?.accountId;
    primaryAccountId = sourceAccountId;

    const personalSum = personalDebits.reduce((s, p) => s + p.amountCents, 0);
    const recSumFromDebts = activeLinkedDebts.reduce((s, d) => s + d.principalCents, 0);
    const recSum =
      recSumFromDebts > 0
        ? recSumFromDebts
        : receivableDebits.reduce((s, p) => s + p.amountCents, 0);

    personalExpenseCents = personalSum;
    receivableCents = recSum;
    principalCents = personalSum + recSum;
    totalOutflowCents = principalCents + feeCents;
    amountCents = totalOutflowCents;
    categoryId = personalDebits.find((p) => p.categoryId?.trim())?.categoryId?.trim();

    // Build portion breakdown for manual split
    const portions: UnifiedSplitPortionSummary[] = [];
    let pIdx = 0;
    for (const p of personalDebits) {
      const catName = resolveEffectiveCategoryName(idx.categories, p.categoryId);
      const cleanNote = p.note?.trim() || undefined;
      portions.push({
        portionIndex: pIdx,
        entryId: entry.id,
        available: true,
        type: 'expense',
        typeLabel: TYPE_LABELS.expense,
        title: cleanNote || catName || 'Personal Expense',
        principalCents: p.amountCents,
        feeCents: 0,
        totalCents: p.amountCents,
        direction: 'outflow',
        categoryId: p.categoryId,
        categoryName: catName,
        description: cleanNote,
        isUnassignedReceivable: false,
        status,
        isCurrentEntry: true,
      });
      pIdx += 1;
    }
    if (activeLinkedDebts.length > 0) {
      for (const d of activeLinkedDebts) {
        const party = d.partyId ? idx.partyById.get(d.partyId) : undefined;
        const cleanDesc = d.description?.trim() || undefined;
        const cleanDueDate = d.dueDate?.trim() || undefined;
        portions.push({
          portionIndex: pIdx,
          entryId: entry.id,
          available: true,
          type: 'lend',
          typeLabel: 'Receivable Portion',
          title: cleanDesc || party?.name || 'Receivable',
          principalCents: d.principalCents,
          feeCents: 0,
          totalCents: d.principalCents,
          direction: 'outflow',
          partyId: d.partyId,
          partyName: party?.name,
          isUnassignedReceivable: d.debtType === 'receivable' && !d.partyId,
          debtId: d.id,
          debtStatus: d.status,
          debtPrincipalCents: d.principalCents,
          debtOutstandingCents: d.outstandingCents,
          debtDueDate: cleanDueDate,
          description: cleanDesc,
          status,
          isCurrentEntry: true,
        });
        pIdx += 1;
      }
    } else {
      for (const p of receivableDebits) {
        const cleanNote = p.note?.trim() || undefined;
        portions.push({
          portionIndex: pIdx,
          entryId: entry.id,
          available: true,
          type: 'lend',
          typeLabel: 'Receivable Portion',
          title: cleanNote || 'Receivable',
          principalCents: p.amountCents,
          feeCents: 0,
          totalCents: p.amountCents,
          direction: 'outflow',
          description: cleanNote,
          isUnassignedReceivable: true,
          status,
          isCurrentEntry: true,
        });
        pIdx += 1;
      }
    }
    manualSplitPortions = portions;
  } else if (entry.entryType === 'debt_issuance') {
    activeLinkedDebts = originDebts;
    const primaryDebt = activeLinkedDebts[0];
    const hasReceivableLeg = entryPostings.some((p) =>
      isReceivableAccountId(p.accountId, idx.accountById)
    );
    const hasPayableLeg = entryPostings.some((p) =>
      isPayableAccountId(p.accountId, idx.accountById)
    );
    const hasEquityLeg = entryPostings.some((p) =>
      isEquityAccountId(p.accountId, idx.accountById)
    );
    const nonFeeExpenseDebits = entryPostings.filter(
      (p) =>
        p.direction === 'debit' &&
        isExpenseAccountId(p.accountId, idx.accountById) &&
        !isExpenseFeePosting(p)
    );

    const isOpeningDebtEntry =
      primaryDebt?.sourceType === 'opening_balance' ||
      (nonSystemPostings.length === 0 &&
        hasEquityLeg &&
        (hasReceivableLeg || hasPayableLeg));

    if (isOpeningDebtEntry) {
      transactionType = 'opening_debt';
      direction = 'non_cash';
      feeCents = 0;
      feeCategoryId = undefined;
      const recOrPaySum = entryPostings
        .filter(
          (p) =>
            isReceivableAccountId(p.accountId, idx.accountById) ||
            isPayableAccountId(p.accountId, idx.accountById)
        )
        .reduce((s, p) => s + p.amountCents, 0);
      principalCents = primaryDebt?.principalCents ?? recOrPaySum;
      amountCents = principalCents;
    } else if (
      (primaryDebt?.debtType === 'payable' || (!primaryDebt && hasPayableLeg)) &&
      nonSystemPostings.length === 0 &&
      nonFeeExpenseDebits.length > 0
    ) {
      transactionType = 'third_party_paid_expense';
      direction = 'outflow';
      const expSum = nonFeeExpenseDebits.reduce((s, p) => s + p.amountCents, 0);
      principalCents = primaryDebt?.principalCents ?? expSum;
      totalOutflowCents = principalCents + feeCents;
      amountCents = totalOutflowCents;
      categoryId = nonFeeExpenseDebits.find((p) => p.categoryId?.trim())?.categoryId?.trim();
    } else if (primaryDebt?.debtType === 'payable' || (!primaryDebt && hasPayableLeg)) {
      transactionType = 'borrow';
      direction = 'inflow';
      const assetDebit = nonSystemPostings.find((p) => p.direction === 'debit');
      destinationAccountId = assetDebit?.accountId;
      primaryAccountId = destinationAccountId;
      const payableSum = entryPostings
        .filter(
          (p) => p.direction === 'credit' && isPayableAccountId(p.accountId, idx.accountById)
        )
        .reduce((s, p) => s + p.amountCents, 0);
      principalCents = primaryDebt?.principalCents ?? payableSum;
      totalOutflowCents = feeCents;
      amountCents = principalCents;
    } else {
      const isSmsReceivable =
        primaryDebt?.sourceType === 'sms_split' || isSmsSplitDraft;
      transactionType = isSmsReceivable ? 'sms_split_receivable' : 'lend';
      direction = 'outflow';
      const assetCredit = nonSystemPostings.find((p) => p.direction === 'credit');
      sourceAccountId = assetCredit?.accountId;
      primaryAccountId = sourceAccountId;
      const recDebitSum = entryPostings
        .filter(
          (p) => p.direction === 'debit' && isReceivableAccountId(p.accountId, idx.accountById)
        )
        .reduce((s, p) => s + p.amountCents, 0);
      // Strict invariant: receivable principal NEVER includes the user's bank fee.
      principalCents = primaryDebt?.principalCents ?? recDebitSum;
      totalOutflowCents = principalCents + feeCents;
      amountCents = principalCents;
    }
  } else if (entry.entryType === 'transfer') {
    const summary = summarizeTransferEntry({
      entry,
      postings: entryPostings,
      accountById: idx.accountById,
    });
    const endpoints = resolveTransferDisplayEndpoints(entryPostings, idx.accountById);
    transactionType = isSmsSplitDraft ? 'sms_split_transfer' : 'transfer';
    direction = 'internal_transfer';
    principalCents = summary.principalCents;
    feeCents = summary.feeCents;
    totalOutflowCents = summary.totalOutflowCents;
    amountCents = principalCents;
    sourceAccountId = summary.sourceAccountId ?? endpoints.sourceAccountId;
    destinationAccountId = summary.destinationAccountId ?? endpoints.destinationAccountId;
    primaryAccountId = sourceAccountId ?? destinationAccountId;
    accountsDisplayLabel = endpoints.displayLabel || undefined;
    if (feeCents > 0) {
      feeCategoryId =
        summary.feeCategoryId?.trim() || 'cat-fees';
    }
  } else if (entry.entryType === 'adjustment') {
    if (entry.legacySourceTxId?.startsWith('open:')) {
      transactionType = 'opening_balance';
      direction = 'non_cash';
      feeCents = 0;
      feeCategoryId = undefined;
      const accPosting = nonSystemPostings[0] ?? entryPostings[0];
      primaryAccountId = accPosting?.accountId;
      principalCents = accPosting?.amountCents ?? 0;
      amountCents = principalCents;
    } else {
      transactionType = 'adjustment';
      const debitNonSys = nonSystemPostings
        .filter((p) => p.direction === 'debit')
        .reduce((s, p) => s + p.amountCents, 0);
      const creditNonSys = nonSystemPostings
        .filter((p) => p.direction === 'credit')
        .reduce((s, p) => s + p.amountCents, 0);
      if (debitNonSys > creditNonSys) {
        direction = 'inflow';
        destinationAccountId = nonSystemPostings.find((p) => p.direction === 'debit')?.accountId;
        primaryAccountId = destinationAccountId;
        principalCents = debitNonSys - creditNonSys;
      } else if (creditNonSys > debitNonSys) {
        direction = 'outflow';
        sourceAccountId = nonSystemPostings.find((p) => p.direction === 'credit')?.accountId;
        primaryAccountId = sourceAccountId;
        principalCents = Math.max(0, creditNonSys - debitNonSys - feeCents);
        totalOutflowCents = principalCents + feeCents;
      } else {
        direction = 'non_cash';
        primaryAccountId = nonSystemPostings[0]?.accountId;
        principalCents = entryPostings
          .filter((p) => p.direction === 'debit')
          .reduce((s, p) => s + p.amountCents, 0);
      }
      amountCents = principalCents;
    }
  } else {
    // entryType === 'standard' (and defensive fallback)
    if (isRefund) {
      transactionType = 'expense_refund';
      direction = 'inflow';
      feeCents = 0;
      feeCategoryId = undefined;
      const expCredits = entryPostings.filter(
        (p) => p.direction === 'credit' && isExpenseAccountId(p.accountId, idx.accountById)
      );
      const assetDebit = nonSystemPostings.find((p) => p.direction === 'debit');
      destinationAccountId = assetDebit?.accountId;
      primaryAccountId = destinationAccountId;
      principalCents =
        expCredits.length > 0
          ? expCredits.reduce((s, p) => s + p.amountCents, 0)
          : (assetDebit?.amountCents ?? 0);
      amountCents = principalCents;
      categoryId = expCredits.find((p) => p.categoryId?.trim())?.categoryId?.trim();
    } else if (commitment || commitmentSettlement) {
      const hasIncomeCredits = entryPostings.some(
        (p) => p.direction === 'credit' && isIncomeAccountId(p.accountId, idx.accountById)
      );
      const isCmInflow =
        commitment?.direction === 'inflow' || (!commitment && hasIncomeCredits);
      if (isCmInflow) {
        transactionType = 'commitment_receipt';
        direction = 'inflow';
        feeCents = 0;
        feeCategoryId = undefined;
        const incCredits = entryPostings.filter(
          (p) => p.direction === 'credit' && isIncomeAccountId(p.accountId, idx.accountById)
        );
        const assetDebit = nonSystemPostings.find((p) => p.direction === 'debit');
        destinationAccountId = assetDebit?.accountId;
        primaryAccountId = destinationAccountId;
        principalCents =
          incCredits.length > 0
            ? incCredits.reduce((s, p) => s + p.amountCents, 0)
            : (commitmentSettlement?.amountCents ?? assetDebit?.amountCents ?? 0);
        amountCents = principalCents;
        categoryId =
          incCredits.find((p) => p.categoryId?.trim())?.categoryId?.trim() ??
          commitment?.categoryId;
      } else {
        transactionType = 'commitment_payment';
        direction = 'outflow';
        const directSummary = summarizeDirectExpense({
          entry,
          postings: entryPostings,
          accountById: idx.accountById,
        });
        if (directSummary.isDirectExpense) {
          principalCents = directSummary.principalCents;
          feeCents = directSummary.feeCents;
          totalOutflowCents = directSummary.totalOutflowCents;
          sourceAccountId = directSummary.paidAccountId;
          primaryAccountId = sourceAccountId;
          categoryId = directSummary.primaryCategoryId ?? commitment?.categoryId;
          if (feeCents > 0) {
            feeCategoryId =
              directSummary.feeCategoryId?.trim() || 'cat-fees';
          }
        } else {
          const assetCredit = nonSystemPostings.find((p) => p.direction === 'credit');
          sourceAccountId = assetCredit?.accountId;
          primaryAccountId = sourceAccountId;
          principalCents =
            commitmentSettlement?.amountCents ?? assetCredit?.amountCents ?? 0;
          totalOutflowCents = principalCents + feeCents;
          categoryId = commitment?.categoryId;
        }
        amountCents = totalOutflowCents;
      }
    } else {
      const directExp = summarizeDirectExpense({
        entry,
        postings: entryPostings,
        accountById: idx.accountById,
      });
      if (directExp.isDirectExpense) {
        transactionType = isSmsSplitDraft ? 'sms_split_expense' : 'expense';
        direction = 'outflow';
        principalCents = directExp.principalCents;
        feeCents = directExp.feeCents;
        totalOutflowCents = directExp.totalOutflowCents;
        amountCents = totalOutflowCents;
        sourceAccountId = directExp.paidAccountId;
        primaryAccountId = sourceAccountId;
        categoryId = directExp.primaryCategoryId;
        if (feeCents > 0) {
          feeCategoryId =
            directExp.feeCategoryId?.trim() || 'cat-fees';
        }
      } else {
        const incCredits = entryPostings.filter(
          (p) => p.direction === 'credit' && isIncomeAccountId(p.accountId, idx.accountById)
        );
        const expDebits = entryPostings.filter(
          (p) =>
            p.direction === 'debit' &&
            isExpenseAccountId(p.accountId, idx.accountById) &&
            !isExpenseFeePosting(p)
        );
        if (incCredits.length > 0 && expDebits.length === 0) {
          transactionType = 'income';
          direction = 'inflow';
          feeCents = 0;
          feeCategoryId = undefined;
          const assetDebit = nonSystemPostings.find((p) => p.direction === 'debit');
          destinationAccountId = assetDebit?.accountId;
          primaryAccountId = destinationAccountId;
          principalCents = incCredits.reduce((s, p) => s + p.amountCents, 0);
          amountCents = principalCents;
          categoryId = incCredits.find((p) => p.categoryId?.trim())?.categoryId?.trim();
        } else if (expDebits.length > 0) {
          transactionType = isSmsSplitDraft ? 'sms_split_expense' : 'expense';
          direction = 'outflow';
          principalCents = expDebits.reduce((s, p) => s + p.amountCents, 0);
          totalOutflowCents = principalCents + feeCents;
          amountCents = totalOutflowCents;
          sourceAccountId = nonSystemPostings.find((p) => p.direction === 'credit')?.accountId;
          primaryAccountId = sourceAccountId;
          categoryId = expDebits.find((p) => p.categoryId?.trim())?.categoryId?.trim();
        } else {
          transactionType = 'unknown';
          direction = 'non_cash';
          principalCents = entryPostings
            .filter((p) => p.direction === 'debit')
            .reduce((s, p) => s + p.amountCents, 0);
          amountCents = principalCents;
          primaryAccountId = nonSystemPostings[0]?.accountId;
        }
      }
    }
  }

  // Account display names
  const primaryAccountName = primaryAccountId
    ? idx.accountById.get(primaryAccountId)?.name ?? primaryAccountId
    : undefined;
  const sourceAccountName = sourceAccountId
    ? idx.accountById.get(sourceAccountId)?.name ?? sourceAccountId
    : undefined;
  const destinationAccountName = destinationAccountId
    ? idx.accountById.get(destinationAccountId)?.name ?? destinationAccountId
    : undefined;

  if (!accountsDisplayLabel) {
    if (
      (transactionType === 'transfer' || transactionType === 'sms_split_transfer') &&
      sourceAccountName &&
      destinationAccountName
    ) {
      accountsDisplayLabel = `${sourceAccountName} → ${destinationAccountName}`;
    } else if (primaryAccountName) {
      accountsDisplayLabel = primaryAccountName;
    } else if (involvedAccounts.length > 0) {
      accountsDisplayLabel = involvedAccounts.map((a) => a.name).join(' · ');
    }
  }

  // Categories
  const categoryName = resolveEffectiveCategoryName(idx.categories, categoryId);
  const feeCategoryName =
    feeCents > 0 ? resolveEffectiveCategoryName(idx.categories, feeCategoryId) : undefined;

  // Counterparty & Debt Summary
  const linkedDebtIds = activeLinkedDebts.map((d) => d.id);
  const singleDebt = activeLinkedDebts.length === 1 ? activeLinkedDebts[0] : undefined;
  const distinctPartyIds = Array.from(
    new Set(
      activeLinkedDebts
        .map((d) => d.partyId?.trim())
        .filter((pid): pid is string => Boolean(pid))
    )
  );
  const hasUnassignedDebt = activeLinkedDebts.some(
    (d) => d.debtType === 'receivable' && !d.partyId?.trim()
  );

  let partyId: string | undefined;
  let counterpartyName: string | undefined;
  let counterpartyPhone: string | undefined;

  if (distinctPartyIds.length === 1 && !hasUnassignedDebt) {
    partyId = distinctPartyIds[0];
    const p = idx.partyById.get(partyId);
    counterpartyName = p?.name ?? partyId;
    counterpartyPhone = p?.phone;
  } else if (distinctPartyIds.length > 0) {
    const names = distinctPartyIds.map((pid) => idx.partyById.get(pid)?.name ?? pid);
    if (hasUnassignedDebt) {
      names.push('Unassigned');
    }
    counterpartyName = names.join(', ');
  } else if (hasUnassignedDebt) {
    counterpartyName = 'Unassigned';
  }

  const debtPrincipalCents =
    activeLinkedDebts.length > 0
      ? activeLinkedDebts.reduce((s, d) => s + d.principalCents, 0)
      : undefined;
  const debtOutstandingCents =
    activeLinkedDebts.length > 0
      ? activeLinkedDebts.reduce((s, d) => s + d.outstandingCents, 0)
      : undefined;

  // Refund status on this entry (for expenses)
  const refundSummary = getExpenseRefundSummaryV7({
    originalEntryId: entry.id,
    entries: idx.entries,
    postings: idx.postings,
    accounts: idx.accounts,
    debts: idx.debts,
    allocations: idx.allocations,
  });
  const refundedCents = refundSummary.eligible ? refundSummary.refundedCents : 0;
  const remainingRefundableCents = refundSummary.eligible
    ? refundSummary.remainingRefundableCents
    : 0;
  const isPartiallyRefunded =
    refundSummary.eligible && refundedCents > 0 && remainingRefundableCents > 0;
  const isFullyRefunded =
    refundSummary.eligible && refundedCents > 0 && remainingRefundableCents === 0;

  // Action Eligibility
  const editCheck = canCorrectJournalEntryV7({
    entry,
    entries: idx.entries,
    postings: idx.postings,
    accounts: idx.accounts,
    debts: idx.debts,
    allocations: idx.allocations,
    commitmentSettlements: idx.commitmentSettlements,
  });
  const voidCheck = computeVoidEligibility(entry, entryPostings, currencyClass, idx);
  const restoreCheck = computeRestoreEligibility({
    entry,
    entryPostings,
    currencyClass,
    isSuperseded: lineage.isSuperseded,
    refundOriginEntryId,
    idx,
  });

  let canRefund = false;
  let refundDisabledReason: string | undefined;
  if (refundSummary.eligible && remainingRefundableCents > 0 && !lineage.isSuperseded) {
    canRefund = true;
  } else if (refundSummary.eligible && remainingRefundableCents === 0) {
    refundDisabledReason = 'This expense has already been fully refunded.';
  } else {
    refundDisabledReason = refundSummary.reason;
  }

  const isEtbFlag = currencyClass.isEligibleEtb;
  const canOpenInPeopleBalances = activeLinkedDebts.length > 0;
  const assignableDebtIds =
    isEtbFlag && !entry.isVoided && !lineage.isSuperseded
      ? activeLinkedDebts
          .filter((d) => d.debtType === 'receivable' && !d.partyId?.trim() && d.status !== 'voided')
          .map((d) => d.id)
      : [];
  const settleableDebtIds =
    isEtbFlag && !entry.isVoided && !lineage.isSuperseded
      ? activeLinkedDebts
          .filter((d) => d.status === 'active' && d.outstandingCents > 0)
          .map((d) => d.id)
      : [];
  const editableDebtIds =
    isEtbFlag && !entry.isVoided && !lineage.isSuperseded
      ? activeLinkedDebts.filter((d) => d.status !== 'voided').map((d) => d.id)
      : [];
  const accountingLines = buildAccountingLines(entryPostings, currencyClass, idx);
  const mixedCurrencyLegSummaries = buildMixedCurrencyLegSummaries(
    entryPostings,
    currencyClass,
    idx
  );

  // Split Group Resolution
  let splitGroup: UnifiedSplitGroupInfo | undefined;
  if (transactionType === 'manual_split_expense' && manualSplitPortions) {
    const activePortionCount = status === 'voided' ? 0 : manualSplitPortions.length;
    splitGroup = {
      groupId: entry.id,
      kind: 'manual_split',
      portionIndex: 0,
      totalPortions: manualSplitPortions.length,
      activePortionCount,
      totalPrincipalCents: principalCents,
      totalFeeCents: feeCents,
      totalOutflowCents,
      hasUnavailableSiblings: false,
      portions: manualSplitPortions,
    };
  } else if (includeSmsSiblings && isSmsSplitDraft && resolvedSmsDraft) {
    const siblingIds =
      approvedSmsEntryIds.length > 0 ? approvedSmsEntryIds : [lineage.rootOriginalEntryId];
    const portions: UnifiedSplitPortionSummary[] = [];
    let currentPortionIdx = 0;
    let hasUnavailableSiblings = false;

    for (let i = 0; i < siblingIds.length; i += 1) {
      const origSiblingId = siblingIds[i];
      const matchesCurrent =
        origSiblingId === entry.id || lineage.correctionLineageIds.includes(origSiblingId);
      const targetEntry = matchesCurrent
        ? entry
        : resolveActiveReplacementOrSelf(origSiblingId, idx);

      if (matchesCurrent) {
        currentPortionIdx = i;
      }

      if (!targetEntry) {
        hasUnavailableSiblings = true;
        portions.push({
          portionIndex: i,
          entryId: origSiblingId,
          available: false,
          type: 'unknown',
          typeLabel: TYPE_LABELS.unknown,
          title: 'Unavailable portion',
          principalCents: 0,
          feeCents: 0,
          totalCents: 0,
          direction: 'non_cash',
          isUnassignedReceivable: false,
          status: 'active',
          isCurrentEntry: matchesCurrent,
        });
        continue;
      }

      const sibVm = matchesCurrent
        ? undefined
        : presentEntryWithIndexes(targetEntry, idx, { includeSmsSiblings: false });

      const sibType = sibVm ? sibVm.transactionType : transactionType;
      const sibTypeLabel = sibVm ? sibVm.typeLabel : TYPE_LABELS[transactionType];
      const sibTitle = sibVm
        ? sibVm.title
        : resolvedTitleBase || TYPE_LABELS[transactionType];
      const sibPrincipal = sibVm ? sibVm.principalCents : principalCents;
      const sibFee = sibVm ? sibVm.feeCents : feeCents;
      const sibTotal = sibVm ? sibVm.totalOutflowCents : totalOutflowCents;
      const sibDir = sibVm ? sibVm.direction : direction;
      const sibCatId = sibVm ? sibVm.categoryId : categoryId;
      const sibCatName = sibVm ? sibVm.categoryName : categoryName;
      const sibPartyId = sibVm ? sibVm.partyId : partyId;
      const sibPartyName = sibVm ? sibVm.counterpartyName : counterpartyName;
      const sibUnassigned = sibVm ? sibVm.isUnassignedReceivable : hasUnassignedDebt;
      const sibDestAccId = sibVm ? sibVm.destinationAccountId : destinationAccountId;
      const sibDestAccName = sibVm ? sibVm.destinationAccountName : destinationAccountName;
      const sibDebtId = sibVm ? sibVm.debtId : singleDebt?.id;
      const sibDebtStatus = sibVm ? sibVm.debtStatus : singleDebt?.status;
      const sibDebtPrincipal = sibVm ? sibVm.debtPrincipalCents : debtPrincipalCents;
      const sibDebtOutstanding = sibVm ? sibVm.debtOutstandingCents : debtOutstandingCents;
      const sibStatus = sibVm ? sibVm.status : status;

      portions.push({
        portionIndex: i,
        entryId: targetEntry.id,
        available: true,
        type: sibType,
        typeLabel: sibTypeLabel,
        title: sibTitle,
        principalCents: sibPrincipal,
        feeCents: sibFee,
        totalCents: sibTotal,
        direction: sibDir,
        categoryId: sibCatId,
        categoryName: sibCatName,
        partyId: sibPartyId,
        partyName: sibPartyName,
        isUnassignedReceivable: sibUnassigned,
        destinationAccountId: sibDestAccId,
        destinationAccountName: sibDestAccName,
        debtId: sibDebtId,
        debtStatus: sibDebtStatus,
        debtPrincipalCents: sibDebtPrincipal,
        debtOutstandingCents: sibDebtOutstanding,
        status: sibStatus,
        isCurrentEntry: matchesCurrent,
      });
    }

    const activePortions = portions.filter(
      (p) => p.available && p.status !== 'voided' && p.status !== 'superseded'
    );
    const sumSource = activePortions.length > 0 ? activePortions : portions.filter((p) => p.available);

    splitGroup = {
      groupId: resolvedSmsDraft.id,
      kind: 'sms_split',
      portionIndex: currentPortionIdx,
      totalPortions: portions.length,
      activePortionCount: activePortions.length,
      totalPrincipalCents: sumSource.reduce((s, p) => s + p.principalCents, 0),
      totalFeeCents: sumSource.reduce((s, p) => s + p.feeCents, 0),
      totalOutflowCents: sumSource.reduce((s, p) => s + p.totalCents, 0),
      hasUnavailableSiblings,
      portions,
    };
  }

  const typeLabel = TYPE_LABELS[transactionType];
  const title = synthesizeMeaningfulTitle({
    resolvedTitleBase,
    transactionType,
    direction,
    counterpartyName,
    categoryName,
    primaryAccountName,
    sourceAccountName,
    destinationAccountName,
    commitmentTitle: commitment?.title,
    typeLabel,
  });

  const isEtb = currencyClass.isEligibleEtb;
  const isMixedCurrency = currencyClass.touchedCurrencies.length > 1;
  const currencyCode =
    currencyClass.nativeCurrencyCode ||
    (isEtb ? 'ETB' : currencyClass.touchedCurrencies[0]);

  return {
    entryId: entry.id,
    rawEntryType: entry.entryType,
    transactionType,
    typeLabel,
    title,
    description: entry.description,
    ...(legacyNote && legacyNote !== title ? { legacyNote } : {}),
    occurrenceDate: entry.occurrenceDate,
    accountMovementDate,
    createdAt: entry.createdAt,

    amountCents,
    principalCents,
    feeCents,
    interestCents,
    totalOutflowCents,
    ...(personalExpenseCents !== undefined ? { personalExpenseCents } : {}),
    ...(receivableCents !== undefined ? { receivableCents } : {}),
    ...(currencyCode ? { currencyCode } : {}),
    isEtb,
    isMixedCurrency,
    mixedCurrencyLegSummaries,
    currencyStatus: currencyClass.status,
    ...(currencyClass.reason ? { currencyStatusReason: currencyClass.reason } : {}),
    touchedCurrencies: currencyClass.touchedCurrencies,

    direction,

    ...(primaryAccountId ? { primaryAccountId } : {}),
    ...(primaryAccountName ? { primaryAccountName } : {}),
    ...(sourceAccountId ? { sourceAccountId } : {}),
    ...(sourceAccountName ? { sourceAccountName } : {}),
    ...(destinationAccountId ? { destinationAccountId } : {}),
    ...(destinationAccountName ? { destinationAccountName } : {}),
    ...(accountsDisplayLabel ? { accountsDisplayLabel } : {}),
    involvedAccounts,

    ...(categoryId ? { categoryId } : {}),
    ...(categoryName ? { categoryName } : {}),
    ...(feeCategoryId ? { feeCategoryId } : {}),
    ...(feeCategoryName ? { feeCategoryName } : {}),

    ...(partyId ? { partyId } : {}),
    ...(counterpartyName ? { counterpartyName } : {}),
    ...(counterpartyPhone ? { counterpartyPhone } : {}),
    ...(singleDebt ? { debtId: singleDebt.id } : {}),
    linkedDebtIds,
    ...(activeLinkedDebts[0] ? { debtType: activeLinkedDebts[0].debtType } : {}),
    ...(singleDebt ? { debtStatus: singleDebt.status } : {}),
    ...(debtPrincipalCents !== undefined ? { debtPrincipalCents } : {}),
    ...(debtOutstandingCents !== undefined ? { debtOutstandingCents } : {}),
    ...(singleDebt?.dueDate ? { debtDueDate: singleDebt.dueDate } : {}),
    isUnassignedReceivable: hasUnassignedDebt,
    ...(settlementAllocationCents !== undefined ? { settlementAllocationCents } : {}),
    isSettlement:
      transactionType === 'cash_settlement' || transactionType === 'non_cash_settlement',

    ...(commitment ? { commitmentId: commitment.id } : {}),
    ...(commitment ? { commitmentTitle: commitment.title } : {}),
    ...(commitment?.direction ? { commitmentDirection: commitment.direction } : {}),

    status,
    isVoided: entry.isVoided,
    ...(entry.voidReason ? { voidReason: entry.voidReason } : {}),
    isSuperseded: lineage.isSuperseded,
    ...(lineage.supersededByEntryId
      ? { supersededByEntryId: lineage.supersededByEntryId }
      : {}),
    isCorrected: lineage.isCorrected,
    ...(entry.correctedFromEntryId
      ? { correctedFromEntryId: entry.correctedFromEntryId }
      : {}),
    rootOriginalEntryId: lineage.rootOriginalEntryId,
    correctionLineageIds: lineage.correctionLineageIds,
    isRefundEntry: isRefund,
    ...(refundOriginEntryId ? { refundOriginEntryId } : {}),
    refundedCents,
    remainingRefundableCents,
    isPartiallyRefunded,
    isFullyRefunded,
    isLegacyReadOnly: !isEtb,

    isSmsDerived: Boolean(smsContext),
    isSplitPortion: Boolean(splitGroup && splitGroup.kind === 'sms_split'),
    isManualSplit: transactionType === 'manual_split_expense',
    ...(smsContext ? { smsContext } : {}),
    ...(splitGroup ? { splitGroup } : {}),

    accountingLines,

    canEdit: editCheck.ok,
    ...(editCheck.error ? { editDisabledReason: editCheck.error } : {}),
    canRefund,
    ...(refundDisabledReason ? { refundDisabledReason } : {}),
    canVoid: voidCheck.canVoid,
    ...(voidCheck.voidDisabledReason ? { voidDisabledReason: voidCheck.voidDisabledReason } : {}),
    canRestore: restoreCheck.canRestore,
    ...(restoreCheck.restoreDisabledReason
      ? { restoreDisabledReason: restoreCheck.restoreDisabledReason }
      : {}),
    canOpenInPeopleBalances,
    canAssignPerson: assignableDebtIds.length > 0,
    assignableDebtIds,
    canSettle: settleableDebtIds.length > 0,
    settleableDebtIds,
    canEditDebtInfo: editableDebtIds.length > 0,
    editableDebtIds,
  };
}

/**
 * Presents a single journal entry using the surrounding ledger and domain records.
 */
export function presentUnifiedTransaction(
  params: UnifiedTransactionPresenterInput & { entryId: string }
): UnifiedTransactionViewModel | undefined {
  const idx = buildIndexes(params);
  const entry = idx.entryById.get(params.entryId);
  if (!entry) return undefined;
  return presentEntryWithIndexes(entry, idx);
}

/**
 * Presents all journal entries in `params.entries` with shared pre-built indexes.
 */
export function presentUnifiedTransactions(
  params: UnifiedTransactionPresenterInput
): UnifiedTransactionViewModel[] {
  const idx = buildIndexes(params);
  return params.entries.map((entry) => presentEntryWithIndexes(entry, idx));
}

function resolveApprovedSmsDraftWithIndexes(
  draft: FinanceSmsDraft,
  idx: PresenterIndexes
): UnifiedApprovedSmsResolution {
  const entryIds = getApprovedSmsEntryIds(draft);
  const portions: UnifiedApprovedSmsPortionResolution[] = [];
  let availableCount = 0;
  let missingCount = 0;
  let hasCorrectedEntries = false;

  for (let i = 0; i < entryIds.length; i++) {
    const origId = entryIds[i];
    const targetEntry = resolveActiveReplacementOrSelf(origId, idx);
    if (!targetEntry) {
      missingCount += 1;
      portions.push({
        portionIndex: i,
        totalPortions: entryIds.length,
        originalEntryId: origId,
        resolvedEntryId: null,
        available: false,
        wasCorrected: false,
        vm: null,
      });
      continue;
    }

    const vm = presentEntryWithIndexes(targetEntry, idx);
    const wasCorrected = targetEntry.id !== origId || vm.isCorrected;
    if (wasCorrected) {
      hasCorrectedEntries = true;
    }
    availableCount += 1;
    portions.push({
      portionIndex: i,
      totalPortions: entryIds.length,
      originalEntryId: origId,
      resolvedEntryId: vm.entryId,
      available: true,
      wasCorrected,
      vm,
    });
  }

  return {
    draftId: draft.id,
    entryIds,
    hasAnyEntryReference: entryIds.length > 0,
    isSplit: entryIds.length > 1,
    availableCount,
    missingCount,
    hasMissingEntries: missingCount > 0,
    hasCorrectedEntries,
    portions,
  };
}

/**
 * Resolves the resulting transaction(s) for a single approved SMS draft via its
 * canonical `approvedEntryIds` / `approvedEntryId` list and correction lineage.
 * Never fabricates or substitutes unrelated entries when an ID is missing.
 */
export function resolveApprovedSmsTransactions(
  params: UnifiedTransactionPresenterInput & { draft: FinanceSmsDraft }
): UnifiedApprovedSmsResolution {
  const existingDrafts = params.smsDrafts ?? [];
  const effectiveDrafts = existingDrafts.some((d) => d.id === params.draft.id)
    ? existingDrafts
    : [...existingDrafts, params.draft];
  const idx = buildIndexes({
    ...params,
    smsDrafts: effectiveDrafts,
  });
  return resolveApprovedSmsDraftWithIndexes(params.draft, idx);
}

/**
 * Batch-resolves approved SMS drafts with shared pre-built indexes.
 */
export function resolveApprovedSmsDrafts(
  params: UnifiedTransactionPresenterInput & { drafts: FinanceSmsDraft[] }
): Map<string, UnifiedApprovedSmsResolution> {
  const mergedById = new Map<string, FinanceSmsDraft>();
  for (const d of params.smsDrafts ?? []) {
    mergedById.set(d.id, d);
  }
  for (const d of params.drafts) {
    mergedById.set(d.id, d);
  }
  const idx = buildIndexes({
    ...params,
    smsDrafts: Array.from(mergedById.values()),
  });
  const result = new Map<string, UnifiedApprovedSmsResolution>();
  for (const draft of params.drafts) {
    result.set(draft.id, resolveApprovedSmsDraftWithIndexes(draft, idx));
  }
  return result;
}

function resolveSingleDebtHistoryEntryRef(
  kind: UnifiedDebtHistoryEntryKind,
  rawEntryId: string | undefined,
  idx: PresenterIndexes,
  meta?: {
    allocationId?: string;
    allocatedCents?: number;
    settlementDate?: string;
    debtId?: string;
  }
): UnifiedDebtHistoryEntryResolution {
  const cleanId = rawEntryId?.trim() || null;
  if (!cleanId) {
    return {
      kind,
      ...(meta?.allocationId ? { allocationId: meta.allocationId } : {}),
      ...(meta?.allocatedCents !== undefined ? { allocatedCents: meta.allocatedCents } : {}),
      ...(meta?.settlementDate ? { settlementDate: meta.settlementDate } : {}),
      isNonCash: kind === 'non_cash_settlement',
      isVoided: false,
      originalEntryId: null,
      resolvedEntryId: null,
      available: false,
      wasCorrected: false,
      vm: null,
    };
  }

  const targetEntry = resolveActiveReplacementOrSelf(cleanId, idx);
  if (!targetEntry) {
    return {
      kind,
      ...(meta?.allocationId ? { allocationId: meta.allocationId } : {}),
      ...(meta?.allocatedCents !== undefined ? { allocatedCents: meta.allocatedCents } : {}),
      ...(meta?.settlementDate ? { settlementDate: meta.settlementDate } : {}),
      isNonCash: kind === 'non_cash_settlement',
      isVoided: false,
      originalEntryId: cleanId,
      resolvedEntryId: null,
      available: false,
      wasCorrected: false,
      vm: null,
    };
  }

  const vm = presentEntryWithIndexes(targetEntry, idx);
  const isNonCash =
    kind !== 'origin' &&
    kind !== 'write_off' &&
    vm.transactionType === 'non_cash_settlement';
  const effectiveKind: UnifiedDebtHistoryEntryKind =
    kind === 'origin' || kind === 'write_off'
      ? kind
      : isNonCash
      ? 'non_cash_settlement'
      : 'repayment';
  const wasCorrected = targetEntry.id !== cleanId || vm.isCorrected;
  let splitPortionIndex: number | undefined;
  if (
    kind === 'origin' &&
    meta?.debtId &&
    vm.transactionType === 'manual_split_expense' &&
    vm.splitGroup?.kind === 'manual_split'
  ) {
    const matchedPortion = vm.splitGroup.portions.find(
      (p) => p.available && p.debtId === meta.debtId
    );
    if (matchedPortion) {
      splitPortionIndex = matchedPortion.portionIndex;
    }
  }

  return {
    kind: effectiveKind,
    ...(meta?.allocationId ? { allocationId: meta.allocationId } : {}),
    ...(meta?.allocatedCents !== undefined ? { allocatedCents: meta.allocatedCents } : {}),
    ...(meta?.settlementDate ? { settlementDate: meta.settlementDate } : {}),
    ...(splitPortionIndex !== undefined ? { splitPortionIndex } : {}),
    isNonCash,
    isVoided: vm.isVoided,
    originalEntryId: cleanId,
    resolvedEntryId: vm.entryId,
    available: true,
    wasCorrected,
    vm,
  };
}

function resolveDebtHistoryWithIndexes(
  debt: Debt,
  idx: PresenterIndexes
): UnifiedDebtHistoryResolution {
  const origin = resolveSingleDebtHistoryEntryRef('origin', debt.originEntryId, idx, {
    debtId: debt.id,
  });

  const debtAllocations = [...(idx.allocationsByDebtId.get(debt.id) ?? [])].sort((a, b) => {
    if (a.settlementDate !== b.settlementDate) {
      return b.settlementDate.localeCompare(a.settlementDate);
    }
    return b.id.localeCompare(a.id);
  });

  const settlements = debtAllocations.map((alloc) =>
    resolveSingleDebtHistoryEntryRef('repayment', alloc.settlementEntryId, idx, {
      allocationId: alloc.id,
      allocatedCents: alloc.allocatedCents,
      settlementDate: alloc.settlementDate,
    })
  );

  const hasWriteOffContext =
    Boolean(debt.writeOffEntryId?.trim()) || debt.status === 'written_off';
  const writeOff = hasWriteOffContext
    ? resolveSingleDebtHistoryEntryRef('write_off', debt.writeOffEntryId, idx)
    : null;

  return {
    debtId: debt.id,
    origin,
    settlements,
    writeOff,
    hasAnyInspectableEntry:
      origin.available ||
      settlements.some((s) => s.available) ||
      Boolean(writeOff?.available),
  };
}

/**
 * Resolves reliable ledger entry references for a debt's origin, repayments /
 * non-cash settlements, and write-off via correction lineage (`correctedFromEntryId`).
 * Never fabricates or substitutes unrelated entries when an ID is missing.
 */
export function resolveDebtHistoryTransactions(
  params: UnifiedTransactionPresenterInput & { debt: Debt }
): UnifiedDebtHistoryResolution {
  const existingDebts = params.debts ?? [];
  const effectiveDebts = existingDebts.some((d) => d.id === params.debt.id)
    ? existingDebts
    : [...existingDebts, params.debt];
  const idx = buildIndexes({
    ...params,
    debts: effectiveDebts,
  });
  return resolveDebtHistoryWithIndexes(params.debt, idx);
}

/**
 * Batch-resolves debt histories across all debts with shared pre-built indexes.
 */
export function resolveDebtHistories(
  params: UnifiedTransactionPresenterInput & { debts: Debt[] }
): Map<string, UnifiedDebtHistoryResolution> {
  const idx = buildIndexes(params);
  const result = new Map<string, UnifiedDebtHistoryResolution>();
  for (const debt of params.debts) {
    result.set(debt.id, resolveDebtHistoryWithIndexes(debt, idx));
  }
  return result;
}

/**
 * Builds a strict read-only inspection model for a single portion of a manual split
 * transaction without creating synthetic entry IDs or independent financial actions.
 */
export function buildManualSplitPortionInspection(
  vm: UnifiedTransactionViewModel | null | undefined,
  portionIndex: number | null | undefined
): UnifiedManualSplitPortionInspection | null {
  if (!vm || portionIndex === null || portionIndex === undefined) {
    return null;
  }
  const split = vm.splitGroup;
  if (!split || split.kind !== 'manual_split') {
    return null;
  }
  const portion = split.portions.find((p) => p.portionIndex === portionIndex && p.available);
  if (!portion) {
    return null;
  }

  const isReceivable = portion.type === 'lend';
  const cleanPortionDesc = portion.description?.trim() || undefined;
  const cleanTitle = portion.title.trim() || (isReceivable ? 'Receivable' : 'Personal Expense');
  const cleanParentDesc = vm.description.trim();
  const siblingPortions = split.portions.map((candidate) => ({
    ...candidate,
    isCurrentEntry: candidate.portionIndex === portion.portionIndex,
  }));

  return {
    parentEntryId: vm.entryId,
    portionIndex: portion.portionIndex,
    portionNumber: portion.portionIndex + 1,
    totalPortions: split.totalPortions,
    allocationKind: isReceivable ? 'receivable' : 'personal_expense',
    allocationTypeLabel: isReceivable ? 'Receivable allocation' : 'Personal expense allocation',
    title: cleanTitle,
    portionAmountCents: portion.principalCents,
    categoryId: portion.categoryId,
    categoryName: portion.categoryName?.trim() || undefined,
    partyId: portion.partyId,
    personDisplayLabel: isReceivable
      ? portion.partyName?.trim() ||
        (portion.isUnassignedReceivable ? 'Unassigned (To Identify)' : 'Not specified')
      : undefined,
    isUnassignedReceivable: portion.isUnassignedReceivable,
    debtId: portion.debtId,
    debtStatus: portion.debtStatus,
    debtPrincipalCents: portion.debtPrincipalCents,
    debtOutstandingCents: portion.debtOutstandingCents,
    debtDueDate: portion.debtDueDate?.trim() || undefined,
    canOpenInPeopleBalances:
      isReceivable && Boolean(portion.debtId || portion.partyId || vm.canOpenInPeopleBalances),
    description:
      cleanPortionDesc &&
      cleanPortionDesc !== portion.categoryName?.trim() &&
      cleanPortionDesc !== portion.partyName?.trim()
        ? cleanPortionDesc
        : undefined,
    parentTitle: vm.title,
    parentDescription:
      cleanParentDesc && cleanParentDesc !== vm.title ? cleanParentDesc : undefined,
    parentOccurrenceDate: vm.occurrenceDate,
    parentAccountLabel:
      vm.sourceAccountName ?? vm.primaryAccountName ?? vm.accountsDisplayLabel,
    parentPrincipalCents: vm.principalCents,
    parentFeeCents: vm.feeCents,
    parentFeeCategoryName: vm.feeCategoryName,
    parentTotalOutflowCents: vm.totalOutflowCents,
    parentStatus: vm.status,
    currencyCode: vm.currencyCode,
    isEtb: vm.isEtb,
    isMixedCurrency: vm.isMixedCurrency,
    isVoided: vm.isVoided,
    isSuperseded: vm.isSuperseded,
    isLegacyReadOnly: vm.isLegacyReadOnly,
    isReadOnly: true,
    hasSeparateLedgerEntry: false,
    siblingPortions,
  };
}

/**
 * Extracts first-class transaction feed items from a manual split transaction
 * without fabricating separate journal entries or inflating ledger totals.
 */
export function buildManualSplitPortionFeedItems(
  vm: UnifiedTransactionViewModel | null | undefined
): UnifiedManualSplitPortionFeedItem[] {
  if (!vm || vm.transactionType !== 'manual_split_expense') return [];
  const split = vm.splitGroup;
  if (!split || split.kind !== 'manual_split') return [];

  const accountId = vm.sourceAccountId ?? vm.primaryAccountId;
  const accountName =
    vm.sourceAccountName ?? vm.primaryAccountName ?? vm.accountsDisplayLabel;

  return split.portions
    .filter((portion) => portion.available)
    .map((portion) => {
      const isReceivable = portion.type === 'lend';
      const portionNumber = portion.portionIndex + 1;
      const cleanTitle =
        portion.title.trim() || (isReceivable ? 'Receivable' : 'Personal Expense');
      return {
        key: `${vm.entryId}#portion-${portion.portionIndex}`,
        parentEntryId: vm.entryId,
        portionIndex: portion.portionIndex,
        portionNumber,
        totalPortions: split.totalPortions,
        allocationKind: isReceivable ? 'receivable' : 'personal_expense',
        transactionType: portion.type,
        typeLabel: isReceivable ? 'Receivable' : 'Expense',
        splitBadgeLabel: `Split ${portionNumber}/${split.totalPortions}`,
        title: cleanTitle,
        ...(portion.description?.trim() ? { description: portion.description.trim() } : {}),
        occurrenceDate: vm.occurrenceDate,
        createdAt: vm.createdAt,
        amountCents: portion.principalCents,
        direction: 'outflow' as UnifiedFinancialDirection,
        ...(vm.currencyCode ? { currencyCode: vm.currencyCode } : {}),
        isEtb: vm.isEtb,
        isLegacyReadOnly: vm.isLegacyReadOnly,
        ...(accountId ? { primaryAccountId: accountId } : {}),
        ...(accountName ? { primaryAccountName: accountName } : {}),
        ...(portion.categoryId ? { categoryId: portion.categoryId } : {}),
        ...(portion.categoryName ? { categoryName: portion.categoryName } : {}),
        ...(portion.partyId ? { partyId: portion.partyId } : {}),
        ...(portion.partyName
          ? { counterpartyName: portion.partyName }
          : portion.isUnassignedReceivable
            ? { counterpartyName: 'Unassigned person' }
            : {}),
        isUnassignedReceivable: portion.isUnassignedReceivable,
        ...(portion.debtId ? { debtId: portion.debtId } : {}),
        ...(portion.debtStatus ? { debtStatus: portion.debtStatus } : {}),
        ...(portion.debtOutstandingCents !== undefined
          ? { debtOutstandingCents: portion.debtOutstandingCents }
          : {}),
        ...(portion.debtDueDate ? { debtDueDate: portion.debtDueDate } : {}),
        parentTitle: vm.title,
        parentFeeCents: vm.feeCents,
        parentTotalOutflowCents: vm.totalOutflowCents,
        status: vm.status,
        isCorrected: vm.isCorrected,
        isVoided: vm.isVoided,
        isSuperseded: vm.isSuperseded,
        canOpenInPeopleBalances:
          isReceivable && Boolean(portion.debtId || portion.partyId || vm.canOpenInPeopleBalances),
      };
    });
}

export function matchesManualSplitPortionQuery(
  item: UnifiedManualSplitPortionFeedItem,
  query: string
): boolean {
  const q = query.trim().toLowerCase();
  if (!q) return true;
  const fields = [
    item.title,
    item.description,
    item.typeLabel,
    item.splitBadgeLabel,
    item.parentTitle,
    item.categoryName,
    item.counterpartyName,
    item.primaryAccountName,
    item.isUnassignedReceivable ? 'unassigned' : undefined,
  ];
  return fields.some((f) => Boolean(f && f.toLowerCase().includes(q)));
}

function resolveSmsDraftTypeLabel(
  draft: FinanceSmsDraft,
  lifecycleStatus: UnifiedSmsDraftLifecycleStatus
): string {
  if (lifecycleStatus === 'notice' || draft.isNonLedgerNotice) {
    return 'Notice';
  }
  switch (effectiveSmsDraftClassification(draft)) {
    case 'lend':
      return TYPE_LABELS.lend;
    case 'borrow':
      return TYPE_LABELS.borrow;
    case 'repay_debt':
      return 'Debt Repayment';
    case 'collect_repayment':
      return 'Repayment Collection';
    case 'expense':
      return 'Expense';
    case 'income':
      return 'Income';
    case 'transfer':
      return 'Transfer';
    case 'unknown':
    default:
      return 'Needs Classification';
  }
}

function resolveSmsDraftDirection(
  draft: FinanceSmsDraft,
  lifecycleStatus: UnifiedSmsDraftLifecycleStatus,
  principalCents: number
): UnifiedFinancialDirection {
  if (lifecycleStatus === 'notice' || draft.isNonLedgerNotice) {
    return 'non_cash';
  }
  const effectiveClass = effectiveSmsDraftClassification(draft);
  if (effectiveClass === 'transfer') {
    return 'internal_transfer';
  }
  if (
    effectiveClass === 'income' ||
    effectiveClass === 'borrow' ||
    effectiveClass === 'collect_repayment'
  ) {
    return 'inflow';
  }
  if (
    effectiveClass === 'expense' ||
    effectiveClass === 'lend' ||
    effectiveClass === 'repay_debt'
  ) {
    return 'outflow';
  }
  if (principalCents <= 0) {
    return 'non_cash';
  }
  if (draft.direction === 'incoming') return 'inflow';
  if (draft.direction === 'outgoing') return 'outflow';
  return 'non_cash';
}

function presentSmsDraftWithIndexes(
  draft: FinanceSmsDraft,
  idx: PresenterIndexes
): UnifiedSmsDraftViewModel {
  const providerDisplayName = SMS_PROVIDER_DISPLAY_NAMES[draft.provider] ?? 'Unknown';
  const lifecycleStatus: UnifiedSmsDraftLifecycleStatus =
    draft.status === 'approved'
      ? 'approved'
      : draft.status === 'dismissed'
        ? 'dismissed'
        : draft.status === 'unrecognized' || draft.isNonLedgerNotice
          ? 'notice'
          : 'pending';

  const lifecycleLabel =
    lifecycleStatus === 'approved'
      ? 'Approved'
      : lifecycleStatus === 'dismissed'
        ? 'Ignored · Not in balances'
        : lifecycleStatus === 'notice'
          ? 'Notice · Not in balances'
          : 'Pending · Not in balances';

  const isPending = lifecycleStatus === 'pending' || lifecycleStatus === 'notice';
  const currencyCode = normalizeCurrencyCode(draft.currencyCode || 'ETB');
  const isEtb = isEtbCurrency(currencyCode);
  const effectiveClassification = effectiveSmsDraftClassification(draft);

  const reviewedPartyId = draft.reviewedPartyId?.trim() || undefined;
  const reviewedParty = reviewedPartyId ? idx.partyById.get(reviewedPartyId) : undefined;
  const reviewedDebtId = draft.reviewedDebtId?.trim() || undefined;
  const reviewedDebt = reviewedDebtId ? idx.debtById.get(reviewedDebtId) : undefined;
  const reviewedDebtParty =
    reviewedDebt?.partyId ? idx.partyById.get(reviewedDebt.partyId) : undefined;
  const reviewedPartyName =
    reviewedParty?.name ??
    reviewedDebtParty?.name ??
    (reviewedDebt && reviewedDebt.debtType === 'receivable' && !reviewedDebt.partyId
      ? 'Unassigned'
      : undefined);
  const reviewedDebtLabel = reviewedDebt
    ? [
        reviewedDebtParty?.name ??
          (reviewedDebt.debtType === 'receivable' && !reviewedDebt.partyId
            ? 'Unassigned receivable'
            : undefined),
        reviewedDebt.description?.trim(),
        `Remaining ${formatBirr(reviewedDebt.outstandingCents)}`,
      ]
        .filter(Boolean)
        .join(' · ')
    : undefined;

  let principalCents = Math.max(0, Math.trunc(effectiveDraftPrincipalCents(draft)));
  let feeCents = Math.max(0, Math.trunc(effectiveDraftFeeCents(draft)));
  let totalOutflowCents =
    effectiveClassification === 'income' ||
    effectiveClassification === 'borrow' ||
    effectiveClassification === 'collect_repayment'
      ? feeCents
      : principalCents + feeCents;
  let direction = resolveSmsDraftDirection(draft, lifecycleStatus, principalCents);
  let typeLabel = resolveSmsDraftTypeLabel(draft, lifecycleStatus);

  let title = buildConciseDraftHeadline(draft).trim();
  if (!title) {
    title = `${providerDisplayName} message`;
  }
  const reviewedDesc = draft.reviewedDescription?.trim();
  let description = reviewedDesc || buildDefaultDraftDescription(draft);
  let counterpartyName =
    reviewedPartyName ||
    draft.reviewedPayee?.trim() ||
    draft.counterpartyName?.trim() ||
    undefined;
  let occurrenceDate =
    draft.reviewedOccurrenceDate?.trim() || resolveDefaultDraftOccurrenceDate(draft);
  const dateSource = resolveDraftDateSource(draft);

  const primaryAccount = draft.suggestedAccountId
    ? idx.accountById.get(draft.suggestedAccountId)
    : undefined;
  let primaryAccountId = primaryAccount?.id;
  let primaryAccountName = primaryAccount?.name;

  let destinationAccountId: string | undefined;
  let destinationAccountName: string | undefined;
  if (effectiveClassification === 'transfer') {
    const destIdCandidate =
      draft.reviewedDestinationAccountId?.trim() ||
      suggestTransferDestinationAccount(draft, idx.accounts);
    const destAcc =
      destIdCandidate && destIdCandidate !== primaryAccountId
        ? idx.accountById.get(destIdCandidate)
        : undefined;
    destinationAccountId = destAcc?.id;
    destinationAccountName = destAcc?.name;
  }

  let accountsDisplayLabel: string | undefined =
    effectiveClassification === 'transfer'
      ? primaryAccountName || destinationAccountName
        ? `${primaryAccountName || draft.accountHint?.trim() || 'Select source'} → ${destinationAccountName || 'Select destination'}`
        : draft.accountHint?.trim() || undefined
      : primaryAccountName || draft.accountHint?.trim() || undefined;

  let categoryId =
    effectiveClassification !== 'transfer' && !isSmsDebtClassification(effectiveClassification)
      ? draft.suggestedCategoryId?.trim() || undefined
      : undefined;
  let categoryName = categoryId
    ? resolveCategoryDisplayName(idx.categories, categoryId)
    : undefined;
  let feeCategoryId =
    feeCents > 0
      ? draft.reviewedFeeCategoryId?.trim() || SMS_FEE_DEFAULT_CATEGORY_ID
      : undefined;
  let feeCategoryName = feeCategoryId
    ? resolveCategoryDisplayName(idx.categories, feeCategoryId)
    : undefined;

  let approvedResolution: UnifiedApprovedSmsResolution | undefined;
  let resolvedEntryId: string | undefined;
  let resolvedTransaction: UnifiedTransactionViewModel | undefined;
  let hasMissingLinkedEntry = false;
  let hasCorrectedLinkedEntry = false;

  if (draft.status === 'approved') {
    approvedResolution = resolveApprovedSmsDraftWithIndexes(draft, idx);
    const firstAvailable = approvedResolution.portions.find(
      (p) => p.available && p.resolvedEntryId && p.vm
    );
    resolvedEntryId = firstAvailable?.resolvedEntryId ?? undefined;
    resolvedTransaction = firstAvailable?.vm ?? undefined;
    hasMissingLinkedEntry =
      !approvedResolution.hasAnyEntryReference ||
      approvedResolution.hasMissingEntries ||
      approvedResolution.availableCount === 0;
    hasCorrectedLinkedEntry = approvedResolution.hasCorrectedEntries;

    if (!approvedResolution.isSplit && resolvedTransaction) {
      title = resolvedTransaction.title;
      description = resolvedTransaction.description || description;
      occurrenceDate = resolvedTransaction.occurrenceDate;
      direction = resolvedTransaction.direction;
      typeLabel = resolvedTransaction.typeLabel;
      principalCents = resolvedTransaction.principalCents;
      feeCents = resolvedTransaction.feeCents;
      totalOutflowCents = resolvedTransaction.totalOutflowCents;
      primaryAccountId = resolvedTransaction.primaryAccountId ?? primaryAccountId;
      primaryAccountName = resolvedTransaction.primaryAccountName ?? primaryAccountName;
      destinationAccountId =
        resolvedTransaction.destinationAccountId ?? destinationAccountId;
      destinationAccountName =
        resolvedTransaction.destinationAccountName ?? destinationAccountName;
      accountsDisplayLabel =
        resolvedTransaction.accountsDisplayLabel ?? accountsDisplayLabel;
      categoryId = resolvedTransaction.categoryId;
      categoryName = resolvedTransaction.categoryName;
      feeCategoryId = resolvedTransaction.feeCategoryId;
      feeCategoryName = resolvedTransaction.feeCategoryName;
      counterpartyName = resolvedTransaction.counterpartyName ?? counterpartyName;
    }
  }

  const displayAmountCents =
    (draft.isNonLedgerNotice || lifecycleStatus === 'notice') && principalCents <= 0
      ? 0
      : draft.status === 'approved' && !approvedResolution?.isSplit && resolvedTransaction
        ? resolvedTransaction.amountCents
        : principalCents;

  const reviewedSplitCount =
    effectiveClassification === 'expense' && draft.reviewedSplitAllocations
      ? draft.reviewedSplitAllocations.length
      : 0;

  return {
    draftId: draft.id,
    provider: draft.provider,
    providerDisplayName,
    draftStatus: draft.status,
    lifecycleStatus,
    lifecycleLabel,
    isPending,
    isPostedToLedger:
      draft.status === 'approved' && Boolean(approvedResolution && approvedResolution.availableCount > 0),
    suggestedType: draft.suggestedType,
    effectiveClassification,
    ...(reviewedPartyId ? { reviewedPartyId } : {}),
    ...(reviewedPartyName ? { reviewedPartyName } : {}),
    ...(reviewedDebtId ? { reviewedDebtId } : {}),
    ...(reviewedDebtLabel ? { reviewedDebtLabel } : {}),
    typeLabel,
    title,
    description,
    ...(counterpartyName ? { counterpartyName } : {}),
    occurrenceDate,
    dateSource,
    isDateEstimated: dateSource === 'import_fallback',
    ...(draft.transactionReference?.trim()
      ? { transactionReference: draft.transactionReference.trim() }
      : {}),
    ...(draft.receiptUrl?.trim() ? { receiptUrl: draft.receiptUrl.trim() } : {}),
    rawSmsText: draft.rawSmsText,
    direction,
    principalCents,
    feeCents,
    totalOutflowCents,
    displayAmountCents,
    currencyCode,
    isEtb,
    ...(primaryAccountId ? { primaryAccountId } : {}),
    ...(primaryAccountName ? { primaryAccountName } : {}),
    ...(destinationAccountId ? { destinationAccountId } : {}),
    ...(destinationAccountName ? { destinationAccountName } : {}),
    ...(accountsDisplayLabel ? { accountsDisplayLabel } : {}),
    ...(categoryId ? { categoryId } : {}),
    ...(categoryName ? { categoryName } : {}),
    ...(feeCategoryId ? { feeCategoryId } : {}),
    ...(feeCategoryName ? { feeCategoryName } : {}),
    hasAmountMismatch: draft.hasAmountMismatch,
    hasReviewedSplits: reviewedSplitCount > 0,
    reviewedSplitCount,
    confidence: draft.confidence,
    isNonLedgerNotice: draft.isNonLedgerNotice,
    ...(draft.parseNotes?.trim() ? { parseNotes: draft.parseNotes.trim() } : {}),
    ...(draft.reportedBalanceCents !== undefined
      ? { reportedBalanceCents: draft.reportedBalanceCents }
      : {}),
    canApprove: canApproveSmsDraft(draft).ok,
    ...(approvedResolution ? { approvedResolution } : {}),
    ...(resolvedEntryId ? { resolvedEntryId } : {}),
    ...(resolvedTransaction ? { resolvedTransaction } : {}),
    hasMissingLinkedEntry,
    hasCorrectedLinkedEntry,
  };
}

/**
 * Formats a draft amount with consistent direction sign matching
 * `formatVmSignedAmount` (`+X.XX ETB`, `-X.XX ETB`, `X.XX ETB`, or `Notice`).
 */
export function formatDraftSignedAmount(
  vm: Pick<
    UnifiedSmsDraftViewModel,
    'displayAmountCents' | 'direction' | 'isNonLedgerNotice' | 'lifecycleStatus' | 'currencyCode' | 'isEtb'
  >
): string {
  if ((vm.isNonLedgerNotice || vm.lifecycleStatus === 'notice') && vm.displayAmountCents <= 0) {
    return 'Notice';
  }
  const base = vm.isEtb
    ? formatBirr(vm.displayAmountCents)
    : formatCurrencyCents(vm.displayAmountCents, vm.currencyCode || 'ETB');
  if (vm.direction === 'inflow') return `+${base}`;
  if (vm.direction === 'outflow') return `-${base}`;
  return base;
}

/**
 * Presents a single SMS draft as a first-class transaction view model without
 * mutating ledger records or creating synthetic journal entries.
 */
export function presentSmsDraft(
  params: UnifiedTransactionPresenterInput & { draft: FinanceSmsDraft }
): UnifiedSmsDraftViewModel {
  const existingDrafts = params.smsDrafts ?? [];
  const effectiveDrafts = existingDrafts.some((d) => d.id === params.draft.id)
    ? existingDrafts
    : [...existingDrafts, params.draft];
  const idx = buildIndexes({
    ...params,
    smsDrafts: effectiveDrafts,
  });
  return presentSmsDraftWithIndexes(params.draft, idx);
}

/**
 * Batch-presents SMS drafts using shared pre-built presenter indexes.
 */
export function presentSmsDrafts(
  params: UnifiedTransactionPresenterInput & { drafts: FinanceSmsDraft[] }
): UnifiedSmsDraftViewModel[] {
  const mergedById = new Map<string, FinanceSmsDraft>();
  for (const d of params.smsDrafts ?? []) {
    mergedById.set(d.id, d);
  }
  for (const d of params.drafts) {
    mergedById.set(d.id, d);
  }
  const idx = buildIndexes({
    ...params,
    smsDrafts: Array.from(mergedById.values()),
  });
  return params.drafts.map((draft) => presentSmsDraftWithIndexes(draft, idx));
}
