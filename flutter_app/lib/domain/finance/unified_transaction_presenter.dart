import 'double_entry_engine.dart';
import 'finance_models.dart';
import 'finance_sms_models.dart';
import 'finance_sms_parsers.dart';

/// Daywell Finance — Stage 2B: Unified Transaction Presenter (Flutter Domain)
///
/// Pure domain presentation layer that maps every [JournalEntryModel] and linked
/// domain records into one consistent [UnifiedTransactionViewModel].
///
/// Invariants:
/// - Presentation-only: NEVER mutates ledger records, balances, or descriptions.
/// - Strict integer minor units (1 ETB = 100 cents). Zero floating-point accounting.
/// - Classification uses structural ledger & domain links (never description heuristics alone).
/// - Zero Flutter widget, Drift, or SQLite dependencies.

enum UnifiedTransactionType {
  expense('expense', 'Expense'),
  income('income', 'Income'),
  expenseRefund('expense_refund', 'Expense Refund'),
  transfer('transfer', 'Transfer'),
  lend('lend', 'Lent Money'),
  borrow('borrow', 'Borrowed Money'),
  thirdPartyPaidExpense('third_party_paid_expense', 'Third-Party Paid Expense'),
  receivableSettledExpense(
    'receivable_settled_expense',
    'Receivable-Funded Expense',
  ),
  cashSettlement('cash_settlement', 'Debt Settlement'),
  nonCashSettlement('non_cash_settlement', 'Non-Cash Settlement'),
  manualSplitExpense('manual_split_expense', 'Split Expense'),
  smsSplitExpense('sms_split_expense', 'SMS Split Expense'),
  smsSplitReceivable('sms_split_receivable', 'SMS Split Receivable'),
  smsSplitTransfer('sms_split_transfer', 'SMS Split Transfer'),
  commitmentPayment('commitment_payment', 'Commitment Payment'),
  commitmentReceipt('commitment_receipt', 'Commitment Receipt'),
  openingBalance('opening_balance', 'Opening Balance'),
  openingDebt('opening_debt', 'Opening Debt'),
  debtWriteOff('debt_write_off', 'Debt Write-Off'),
  adjustment('adjustment', 'Adjustment'),
  unknown('unknown', 'Transaction');

  final String wireValue;
  final String label;
  const UnifiedTransactionType(this.wireValue, this.label);
}

enum UnifiedFinancialDirection {
  inflow('inflow'),
  outflow('outflow'),
  internalTransfer('internal_transfer'),
  nonCash('non_cash');

  final String wireValue;
  const UnifiedFinancialDirection(this.wireValue);
}

enum UnifiedTransactionStatus {
  active('active'),
  voided('voided'),
  superseded('superseded'),
  legacyNonEtb('legacy_non_etb'),
  needsCurrencyReview('needs_currency_review');

  final String wireValue;
  const UnifiedTransactionStatus(this.wireValue);
}

enum UnifiedSplitGroupKind {
  smsSplit('sms_split'),
  manualSplit('manual_split');

  final String wireValue;
  const UnifiedSplitGroupKind(this.wireValue);
}

class UnifiedAccountSummary {
  final String id;
  final String name;
  final String currencyCode;
  final bool isSystem;

  const UnifiedAccountSummary({
    required this.id,
    required this.name,
    required this.currencyCode,
    required this.isSystem,
  });
}

class UnifiedAccountingLine {
  final String postingId;
  final String accountId;
  final String accountName;
  final PostingDirection direction;
  final int amountCents;
  final String? currencyCode;
  final String? categoryId;
  final String? categoryName;
  final String? note;
  final bool isSystemAccount;
  final bool isFeePosting;

  const UnifiedAccountingLine({
    required this.postingId,
    required this.accountId,
    required this.accountName,
    required this.direction,
    required this.amountCents,
    this.currencyCode,
    this.categoryId,
    this.categoryName,
    this.note,
    required this.isSystemAccount,
    required this.isFeePosting,
  });
}

class UnifiedCurrencyLegSummary {
  final String postingId;
  final String accountId;
  final String accountName;
  final int amountCents;
  final String currencyCode;

  const UnifiedCurrencyLegSummary({
    required this.postingId,
    required this.accountId,
    required this.accountName,
    required this.amountCents,
    required this.currencyCode,
  });
}

class UnifiedSmsContext {
  final String draftId;
  final SmsProvider provider;
  final String providerDisplayName;
  final String? transactionReference;
  final String? receiptUrl;
  final String? counterpartyName;
  final String? accountHint;
  final String? rawSmsText;
  final int parsedPrincipalCents;
  final int parsedFeeCents;
  final int parsedTotalCents;
  final String? transactionDateIso;
  final bool isSplit;
  final List<String> approvedEntryIds;

  const UnifiedSmsContext({
    required this.draftId,
    required this.provider,
    required this.providerDisplayName,
    this.transactionReference,
    this.receiptUrl,
    this.counterpartyName,
    this.accountHint,
    this.rawSmsText,
    required this.parsedPrincipalCents,
    required this.parsedFeeCents,
    required this.parsedTotalCents,
    this.transactionDateIso,
    required this.isSplit,
    required this.approvedEntryIds,
  });
}

class UnifiedSplitPortionSummary {
  final int portionIndex;
  final String? entryId;
  final bool available;
  final UnifiedTransactionType type;
  final String typeLabel;
  final String title;
  final int principalCents;
  final int feeCents;
  final int totalCents;
  final UnifiedFinancialDirection direction;
  final String? categoryId;
  final String? categoryName;
  final String? partyId;
  final String? partyName;
  final bool isUnassignedReceivable;
  final String? destinationAccountId;
  final String? destinationAccountName;
  final String? debtId;
  final DebtStatus? debtStatus;
  final int? debtPrincipalCents;
  final int? debtOutstandingCents;
  final String? debtDueDate;
  final String? description;
  final UnifiedTransactionStatus status;
  final bool isCurrentEntry;

  const UnifiedSplitPortionSummary({
    required this.portionIndex,
    this.entryId,
    required this.available,
    required this.type,
    required this.typeLabel,
    required this.title,
    required this.principalCents,
    required this.feeCents,
    required this.totalCents,
    required this.direction,
    this.categoryId,
    this.categoryName,
    this.partyId,
    this.partyName,
    required this.isUnassignedReceivable,
    this.destinationAccountId,
    this.destinationAccountName,
    this.debtId,
    this.debtStatus,
    this.debtPrincipalCents,
    this.debtOutstandingCents,
    this.debtDueDate,
    this.description,
    required this.status,
    required this.isCurrentEntry,
  });
}

enum UnifiedManualSplitAllocationKind { personalExpense, receivable }

class UnifiedManualSplitPortionInspection {
  final String parentEntryId;
  final int portionIndex;
  final int portionNumber;
  final int totalPortions;
  final UnifiedManualSplitAllocationKind allocationKind;
  final String allocationTypeLabel;
  final String title;
  final int portionAmountCents;
  final String? categoryId;
  final String? categoryName;
  final String? partyId;
  final String? personDisplayLabel;
  final bool isUnassignedReceivable;
  final String? debtId;
  final DebtStatus? debtStatus;
  final int? debtPrincipalCents;
  final int? debtOutstandingCents;
  final String? debtDueDate;
  final bool canOpenInPeopleBalances;
  final String? description;
  final String parentTitle;
  final String? parentDescription;
  final String parentOccurrenceDate;
  final String? parentAccountLabel;
  final int parentPrincipalCents;
  final int parentFeeCents;
  final String? parentFeeCategoryName;
  final int parentTotalOutflowCents;
  final UnifiedTransactionStatus parentStatus;
  final String? currencyCode;
  final bool isEtb;
  final bool isMixedCurrency;
  final bool isVoided;
  final bool isSuperseded;
  final bool isLegacyReadOnly;
  final bool isReadOnly;
  final bool hasSeparateLedgerEntry;
  final List<UnifiedSplitPortionSummary> siblingPortions;

  const UnifiedManualSplitPortionInspection({
    required this.parentEntryId,
    required this.portionIndex,
    required this.portionNumber,
    required this.totalPortions,
    required this.allocationKind,
    required this.allocationTypeLabel,
    required this.title,
    required this.portionAmountCents,
    this.categoryId,
    this.categoryName,
    this.partyId,
    this.personDisplayLabel,
    required this.isUnassignedReceivable,
    this.debtId,
    this.debtStatus,
    this.debtPrincipalCents,
    this.debtOutstandingCents,
    this.debtDueDate,
    this.canOpenInPeopleBalances = false,
    this.description,
    required this.parentTitle,
    this.parentDescription,
    required this.parentOccurrenceDate,
    this.parentAccountLabel,
    required this.parentPrincipalCents,
    required this.parentFeeCents,
    this.parentFeeCategoryName,
    required this.parentTotalOutflowCents,
    required this.parentStatus,
    this.currencyCode,
    required this.isEtb,
    required this.isMixedCurrency,
    required this.isVoided,
    required this.isSuperseded,
    required this.isLegacyReadOnly,
    this.isReadOnly = true,
    this.hasSeparateLedgerEntry = false,
    this.siblingPortions = const <UnifiedSplitPortionSummary>[],
  });
}

class UnifiedManualSplitPortionFeedItem {
  final String key;
  final String parentEntryId;
  final int portionIndex;
  final int portionNumber;
  final int totalPortions;
  final UnifiedManualSplitAllocationKind allocationKind;
  final UnifiedTransactionType transactionType;
  final String typeLabel;
  final String splitBadgeLabel;
  final String title;
  final String? description;
  final String occurrenceDate;
  final DateTime createdAt;
  final int amountCents;
  final UnifiedFinancialDirection direction;
  final String? currencyCode;
  final bool isEtb;
  final bool isLegacyReadOnly;
  final String? primaryAccountId;
  final String? primaryAccountName;
  final String? categoryId;
  final String? categoryName;
  final String? partyId;
  final String? counterpartyName;
  final bool isUnassignedReceivable;
  final String? debtId;
  final DebtStatus? debtStatus;
  final int? debtOutstandingCents;
  final String? debtDueDate;
  final String parentTitle;
  final int parentFeeCents;
  final int parentTotalOutflowCents;
  final UnifiedTransactionStatus status;
  final bool isCorrected;
  final bool isVoided;
  final bool isSuperseded;
  final bool canOpenInPeopleBalances;

  const UnifiedManualSplitPortionFeedItem({
    required this.key,
    required this.parentEntryId,
    required this.portionIndex,
    required this.portionNumber,
    required this.totalPortions,
    required this.allocationKind,
    required this.transactionType,
    required this.typeLabel,
    required this.splitBadgeLabel,
    required this.title,
    this.description,
    required this.occurrenceDate,
    required this.createdAt,
    required this.amountCents,
    required this.direction,
    this.currencyCode,
    required this.isEtb,
    required this.isLegacyReadOnly,
    this.primaryAccountId,
    this.primaryAccountName,
    this.categoryId,
    this.categoryName,
    this.partyId,
    this.counterpartyName,
    required this.isUnassignedReceivable,
    this.debtId,
    this.debtStatus,
    this.debtOutstandingCents,
    this.debtDueDate,
    required this.parentTitle,
    this.parentFeeCents = 0,
    required this.parentTotalOutflowCents,
    required this.status,
    this.isCorrected = false,
    required this.isVoided,
    required this.isSuperseded,
    this.canOpenInPeopleBalances = false,
  });
}

class UnifiedSplitGroupInfo {
  final String groupId;
  final UnifiedSplitGroupKind kind;
  final int portionIndex;
  final int totalPortions;
  final int activePortionCount;
  final int totalPrincipalCents;
  final int totalFeeCents;
  final int totalOutflowCents;
  final bool hasUnavailableSiblings;
  final List<UnifiedSplitPortionSummary> portions;

  const UnifiedSplitGroupInfo({
    required this.groupId,
    required this.kind,
    required this.portionIndex,
    required this.totalPortions,
    required this.activePortionCount,
    required this.totalPrincipalCents,
    required this.totalFeeCents,
    required this.totalOutflowCents,
    required this.hasUnavailableSiblings,
    required this.portions,
  });
}

/// Resolution result for a single ledger entry referenced by an approved SMS draft
/// (either a standalone transaction or one portion of a split SMS).
class UnifiedApprovedSmsPortionResolution {
  final int portionIndex;
  final int totalPortions;
  final String originalEntryId;
  final String? resolvedEntryId;
  final bool available;
  final bool wasCorrected;
  final UnifiedTransactionViewModel? vm;

  const UnifiedApprovedSmsPortionResolution({
    required this.portionIndex,
    required this.totalPortions,
    required this.originalEntryId,
    required this.resolvedEntryId,
    required this.available,
    required this.wasCorrected,
    required this.vm,
  });
}

/// Resolution summary mapping an approved [FinanceSmsDraftModel] through its
/// canonical approved entry IDs and correction lineage (`correctedFromEntryId`).
class UnifiedApprovedSmsResolution {
  final String draftId;
  final List<String> entryIds;
  final bool hasAnyEntryReference;
  final bool isSplit;
  final int availableCount;
  final int missingCount;
  final bool hasMissingEntries;
  final bool hasCorrectedEntries;
  final List<UnifiedApprovedSmsPortionResolution> portions;

  const UnifiedApprovedSmsResolution({
    required this.draftId,
    required this.entryIds,
    required this.hasAnyEntryReference,
    required this.isSplit,
    required this.availableCount,
    required this.missingCount,
    required this.hasMissingEntries,
    required this.hasCorrectedEntries,
    required this.portions,
  });
}

enum UnifiedDebtHistoryEntryKind {
  origin,
  repayment,
  nonCashSettlement,
  receivableExpenseOffset,
  writeOff,
}

class UnifiedDebtHistoryEntryResolution {
  final UnifiedDebtHistoryEntryKind kind;
  final String? allocationId;
  final int? allocatedCents;
  final String? settlementDate;
  final int? splitPortionIndex;
  final bool isNonCash;
  final bool isVoided;
  final String? originalEntryId;
  final String? resolvedEntryId;
  final bool available;
  final bool wasCorrected;
  final UnifiedTransactionViewModel? vm;

  const UnifiedDebtHistoryEntryResolution({
    required this.kind,
    this.allocationId,
    this.allocatedCents,
    this.settlementDate,
    this.splitPortionIndex,
    required this.isNonCash,
    required this.isVoided,
    required this.originalEntryId,
    required this.resolvedEntryId,
    required this.available,
    required this.wasCorrected,
    required this.vm,
  });
}

enum UnifiedSmsDraftLifecycleStatus {
  pending('pending', 'Pending · Not in balances'),
  notice('notice', 'Notice · Not in balances'),
  approved('approved', 'Approved'),
  dismissed('dismissed', 'Ignored · Not in balances');

  final String wireValue;
  final String label;
  const UnifiedSmsDraftLifecycleStatus(this.wireValue, this.label);
}

class UnifiedSmsDraftViewModel {
  final String draftId;
  final SmsProvider provider;
  final String providerDisplayName;
  final SmsDraftStatus draftStatus;
  final UnifiedSmsDraftLifecycleStatus lifecycleStatus;
  final String lifecycleLabel;
  final bool isPending;
  final bool isPostedToLedger;
  final SmsSuggestedTransactionType suggestedType;
  final SmsApprovalClassification effectiveClassification;
  final String typeLabel;
  final String title;
  final String description;
  final String? counterpartyName;
  final String? reviewedPartyId;
  final String? reviewedPartyName;
  final String? reviewedDueDate;
  final String? reviewedDebtId;
  final String? reviewedDebtLabel;
  final String occurrenceDate;
  final SmsDateSource dateSource;
  final bool isDateEstimated;
  final String? transactionReference;
  final String? receiptUrl;
  final String rawSmsText;
  final UnifiedFinancialDirection direction;
  final int principalCents;
  final int feeCents;
  final int totalOutflowCents;
  final int displayAmountCents;
  final String currencyCode;
  final bool isEtb;
  final String? primaryAccountId;
  final String? primaryAccountName;
  final String? destinationAccountId;
  final String? destinationAccountName;
  final String? accountsDisplayLabel;
  final String? categoryId;
  final String? categoryName;
  final String? feeCategoryId;
  final String? feeCategoryName;
  final bool hasAmountMismatch;
  final bool hasReviewedSplits;
  final int reviewedSplitCount;
  final SmsParseConfidence confidence;
  final bool isNonLedgerNotice;
  final String? parseNotes;
  final int? reportedBalanceCents;
  final bool canApprove;
  final UnifiedApprovedSmsResolution? approvedResolution;
  final String? resolvedEntryId;
  final UnifiedTransactionViewModel? resolvedTransaction;
  final bool hasMissingLinkedEntry;
  final bool hasCorrectedLinkedEntry;

  const UnifiedSmsDraftViewModel({
    required this.draftId,
    required this.provider,
    required this.providerDisplayName,
    required this.draftStatus,
    required this.lifecycleStatus,
    required this.lifecycleLabel,
    required this.isPending,
    required this.isPostedToLedger,
    required this.suggestedType,
    this.effectiveClassification = SmsApprovalClassification.unknown,
    required this.typeLabel,
    required this.title,
    required this.description,
    this.counterpartyName,
    this.reviewedPartyId,
    this.reviewedPartyName,
    this.reviewedDueDate,
    this.reviewedDebtId,
    this.reviewedDebtLabel,
    required this.occurrenceDate,
    required this.dateSource,
    required this.isDateEstimated,
    this.transactionReference,
    this.receiptUrl,
    required this.rawSmsText,
    required this.direction,
    required this.principalCents,
    required this.feeCents,
    required this.totalOutflowCents,
    required this.displayAmountCents,
    required this.currencyCode,
    required this.isEtb,
    this.primaryAccountId,
    this.primaryAccountName,
    this.destinationAccountId,
    this.destinationAccountName,
    this.accountsDisplayLabel,
    this.categoryId,
    this.categoryName,
    this.feeCategoryId,
    this.feeCategoryName,
    required this.hasAmountMismatch,
    required this.hasReviewedSplits,
    required this.reviewedSplitCount,
    required this.confidence,
    required this.isNonLedgerNotice,
    this.parseNotes,
    this.reportedBalanceCents,
    required this.canApprove,
    this.approvedResolution,
    this.resolvedEntryId,
    this.resolvedTransaction,
    required this.hasMissingLinkedEntry,
    required this.hasCorrectedLinkedEntry,
  });
}

class UnifiedDebtHistoryResolution {
  final String debtId;
  final UnifiedDebtHistoryEntryResolution origin;
  final List<UnifiedDebtHistoryEntryResolution> settlements;
  final UnifiedDebtHistoryEntryResolution? writeOff;
  final bool hasAnyInspectableEntry;

  const UnifiedDebtHistoryResolution({
    required this.debtId,
    required this.origin,
    required this.settlements,
    this.writeOff,
    required this.hasAnyInspectableEntry,
  });

  UnifiedDebtHistoryEntryResolution? settlementForAllocation(
    String allocationId,
  ) {
    for (final rec in settlements) {
      if (rec.allocationId == allocationId) return rec;
    }
    return null;
  }
}

class UnifiedTransactionViewModel {
  // Identity & Classification
  final String entryId;
  final EntryType rawEntryType;
  final UnifiedTransactionType transactionType;
  final String typeLabel;
  final String title;
  final String description;
  final String? legacyNote;
  final String occurrenceDate;
  final String accountMovementDate;
  final DateTime createdAt;

  // Amounts & Fees (strict integer minor units)
  final int amountCents;
  final int principalCents;
  final int feeCents;
  final int interestCents;
  final int totalOutflowCents;
  final int? personalExpenseCents;
  final int? receivableCents;
  final String? currencyCode;
  final bool isEtb;
  final bool isMixedCurrency;
  final List<UnifiedCurrencyLegSummary> mixedCurrencyLegSummaries;
  final EntryCurrencyStatus currencyStatus;
  final String? currencyStatusReason;
  final Set<String> touchedCurrencies;

  // Direction
  final UnifiedFinancialDirection direction;

  // Accounts
  final String? primaryAccountId;
  final String? primaryAccountName;
  final String? sourceAccountId;
  final String? sourceAccountName;
  final String? destinationAccountId;
  final String? destinationAccountName;
  final String? accountsDisplayLabel;
  final List<UnifiedAccountSummary> involvedAccounts;

  // Category
  final String? categoryId;
  final String? categoryName;
  final String? feeCategoryId;
  final String? feeCategoryName;

  // Counterparty & Debt
  final String? partyId;
  final String? counterpartyName;
  final String? counterpartyPhone;
  final String? debtId;
  final List<String> linkedDebtIds;
  final DebtType? debtType;
  final DebtStatus? debtStatus;
  final int? debtPrincipalCents;
  final int? debtOutstandingCents;
  final String? debtDueDate;
  final bool isUnassignedReceivable;
  final int? settlementAllocationCents;
  final bool isSettlement;

  // Commitment
  final String? commitmentId;
  final String? commitmentTitle;
  final CommitmentDirection? commitmentDirection;

  // Status, Lineage & Refund Tracking
  final UnifiedTransactionStatus status;
  final bool isVoided;
  final String? voidReason;
  final bool isSuperseded;
  final String? supersededByEntryId;
  final bool isCorrected;
  final String? correctedFromEntryId;
  final String rootOriginalEntryId;
  final List<String> correctionLineageIds;
  final bool isRefundEntry;
  final String? refundOriginEntryId;
  final int refundedCents;
  final int remainingRefundableCents;
  final bool isPartiallyRefunded;
  final bool isFullyRefunded;
  final bool isLegacyReadOnly;

  // SMS & Split Relationships
  final bool isSmsDerived;
  final bool isSplitPortion;
  final bool isManualSplit;
  final UnifiedSmsContext? smsContext;
  final UnifiedSplitGroupInfo? splitGroup;

  // Accounting Detail Lines (display-only)
  final List<UnifiedAccountingLine> accountingLines;

  // Existing Action Eligibility
  final bool canEdit;
  final String? editDisabledReason;
  final bool canRefund;
  final String? refundDisabledReason;
  final bool canVoid;
  final String? voidDisabledReason;
  final bool canRestore;
  final String? restoreDisabledReason;
  final bool canOpenInPeopleBalances;
  final bool canAssignPerson;
  final List<String> assignableDebtIds;
  final bool canSettle;
  final List<String> settleableDebtIds;
  final bool canEditDebtInfo;
  final List<String> editableDebtIds;

  const UnifiedTransactionViewModel({
    required this.entryId,
    required this.rawEntryType,
    required this.transactionType,
    required this.typeLabel,
    required this.title,
    required this.description,
    this.legacyNote,
    required this.occurrenceDate,
    required this.accountMovementDate,
    required this.createdAt,
    required this.amountCents,
    required this.principalCents,
    required this.feeCents,
    required this.interestCents,
    required this.totalOutflowCents,
    this.personalExpenseCents,
    this.receivableCents,
    this.currencyCode,
    required this.isEtb,
    required this.isMixedCurrency,
    required this.mixedCurrencyLegSummaries,
    required this.currencyStatus,
    this.currencyStatusReason,
    required this.touchedCurrencies,
    required this.direction,
    this.primaryAccountId,
    this.primaryAccountName,
    this.sourceAccountId,
    this.sourceAccountName,
    this.destinationAccountId,
    this.destinationAccountName,
    this.accountsDisplayLabel,
    required this.involvedAccounts,
    this.categoryId,
    this.categoryName,
    this.feeCategoryId,
    this.feeCategoryName,
    this.partyId,
    this.counterpartyName,
    this.counterpartyPhone,
    this.debtId,
    required this.linkedDebtIds,
    this.debtType,
    this.debtStatus,
    this.debtPrincipalCents,
    this.debtOutstandingCents,
    this.debtDueDate,
    required this.isUnassignedReceivable,
    this.settlementAllocationCents,
    required this.isSettlement,
    this.commitmentId,
    this.commitmentTitle,
    this.commitmentDirection,
    required this.status,
    required this.isVoided,
    this.voidReason,
    required this.isSuperseded,
    this.supersededByEntryId,
    required this.isCorrected,
    this.correctedFromEntryId,
    required this.rootOriginalEntryId,
    required this.correctionLineageIds,
    required this.isRefundEntry,
    this.refundOriginEntryId,
    required this.refundedCents,
    required this.remainingRefundableCents,
    required this.isPartiallyRefunded,
    required this.isFullyRefunded,
    required this.isLegacyReadOnly,
    required this.isSmsDerived,
    required this.isSplitPortion,
    required this.isManualSplit,
    this.smsContext,
    this.splitGroup,
    required this.accountingLines,
    required this.canEdit,
    this.editDisabledReason,
    required this.canRefund,
    this.refundDisabledReason,
    required this.canVoid,
    this.voidDisabledReason,
    required this.canRestore,
    this.restoreDisabledReason,
    required this.canOpenInPeopleBalances,
    required this.canAssignPerson,
    required this.assignableDebtIds,
    required this.canSettle,
    required this.settleableDebtIds,
    required this.canEditDebtInfo,
    required this.editableDebtIds,
  });

  /// Whether this transaction moves liquid cash, bank, or mobile-money
  /// accounts.
  ///
  /// Returns `false` for explicitly non-cash records, internal transfers, and
  /// [UnifiedTransactionType.thirdPartyPaidExpense] (which recognizes an
  /// expense and a payable without reducing the user's liquid assets).
  bool get affectsLiquidCash =>
      direction != UnifiedFinancialDirection.nonCash &&
      direction != UnifiedFinancialDirection.internalTransfer &&
      transactionType != UnifiedTransactionType.thirdPartyPaidExpense;

  /// Presentation-layer cash-movement polarity.
  ///
  /// Preserves [direction] for existing consumers and contracts while ensuring
  /// UI surfaces treat [UnifiedTransactionType.thirdPartyPaidExpense] as
  /// non-cash (unsigned, neutral color, excluded from liquid cash outflow).
  UnifiedFinancialDirection get displayDirection =>
      transactionType == UnifiedTransactionType.thirdPartyPaidExpense
          ? UnifiedFinancialDirection.nonCash
          : direction;
}

class _PresenterIndexes {
  final List<AccountModel> accounts;
  final List<JournalEntryModel> entries;
  final List<PostingModel> postings;
  final List<TransactionCategoryModel> categories;
  final List<PartyModel> parties;
  final List<DebtModel> debts;
  final List<SettlementAllocationModel> allocations;
  final List<CommitmentModel> commitments;
  final List<CommitmentSettlementModel> commitmentSettlements;
  final List<FinanceSmsDraftModel> smsDrafts;

  final Map<String, AccountModel> accountById;
  final Map<String, JournalEntryModel> entryById;
  final Map<String, List<PostingModel>> postingsByEntryId;
  final Map<String, PartyModel> partyById;
  final Map<String, DebtModel> debtById;
  final Map<String, List<DebtModel>> debtsByOriginEntryId;
  final Map<String, List<DebtModel>> debtsByWriteOffEntryId;
  final Map<String, List<SettlementAllocationModel>>
      allocationsBySettlementEntryId;
  final Map<String, List<SettlementAllocationModel>> allocationsByDebtId;
  final Map<String, CommitmentModel> commitmentById;
  final Map<String, CommitmentSettlementModel> commitmentSettlementByEntryId;
  final Map<String, CommitmentModel> commitmentBySettlementEntryId;
  final Map<String, FinanceSmsDraftModel> smsDraftById;
  final Map<String, FinanceSmsDraftModel> smsDraftByApprovedEntryId;
  final Map<String, List<JournalEntryModel>> replacementsByParentEntryId;
  final Map<String, List<JournalEntryModel>> activeRefundsByOriginEntryId;
  final Set<String> voidedEntryIds;

  _PresenterIndexes._({
    required this.accounts,
    required this.entries,
    required this.postings,
    required this.categories,
    required this.parties,
    required this.debts,
    required this.allocations,
    required this.commitments,
    required this.commitmentSettlements,
    required this.smsDrafts,
    required this.accountById,
    required this.entryById,
    required this.postingsByEntryId,
    required this.partyById,
    required this.debtById,
    required this.debtsByOriginEntryId,
    required this.debtsByWriteOffEntryId,
    required this.allocationsBySettlementEntryId,
    required this.allocationsByDebtId,
    required this.commitmentById,
    required this.commitmentSettlementByEntryId,
    required this.commitmentBySettlementEntryId,
    required this.smsDraftById,
    required this.smsDraftByApprovedEntryId,
    required this.replacementsByParentEntryId,
    required this.activeRefundsByOriginEntryId,
    required this.voidedEntryIds,
  });

  factory _PresenterIndexes.build({
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    required List<TransactionCategoryModel> categories,
    required List<PartyModel> parties,
    required List<DebtModel> debts,
    required List<SettlementAllocationModel> allocations,
    required List<CommitmentModel> commitments,
    required List<CommitmentSettlementModel> commitmentSettlements,
    required List<FinanceSmsDraftModel> smsDrafts,
  }) {
    final accountById = {for (final a in accounts) a.id: a};
    final entryById = {for (final e in entries) e.id: e};
    final partyById = {for (final p in parties) p.id: p};
    final debtById = {for (final d in debts) d.id: d};
    final commitmentById = {for (final c in commitments) c.id: c};
    final smsDraftById = {for (final d in smsDrafts) d.id: d};

    final postingsByEntryId = <String, List<PostingModel>>{};
    for (final p in postings) {
      postingsByEntryId.putIfAbsent(p.entryId, () => <PostingModel>[]).add(p);
    }

    final debtsByOriginEntryId = <String, List<DebtModel>>{};
    final debtsByWriteOffEntryId = <String, List<DebtModel>>{};
    for (final d in debts) {
      debtsByOriginEntryId
          .putIfAbsent(d.originEntryId, () => <DebtModel>[])
          .add(d);
      if (d.writeOffEntryId != null && d.writeOffEntryId!.isNotEmpty) {
        debtsByWriteOffEntryId
            .putIfAbsent(d.writeOffEntryId!, () => <DebtModel>[])
            .add(d);
      }
    }

    final allocationsBySettlementEntryId =
        <String, List<SettlementAllocationModel>>{};
    final allocationsByDebtId = <String, List<SettlementAllocationModel>>{};
    for (final a in allocations) {
      allocationsBySettlementEntryId
          .putIfAbsent(a.settlementEntryId, () => <SettlementAllocationModel>[])
          .add(a);
      allocationsByDebtId
          .putIfAbsent(a.debtId, () => <SettlementAllocationModel>[])
          .add(a);
    }

    final commitmentSettlementByEntryId = <String, CommitmentSettlementModel>{};
    for (final s in commitmentSettlements) {
      commitmentSettlementByEntryId.putIfAbsent(s.entryId, () => s);
    }
    final commitmentBySettlementEntryId = <String, CommitmentModel>{};
    for (final c in commitments) {
      if (c.settlementEntryId != null && c.settlementEntryId!.isNotEmpty) {
        commitmentBySettlementEntryId.putIfAbsent(
          c.settlementEntryId!,
          () => c,
        );
      }
    }

    final smsDraftByApprovedEntryId = <String, FinanceSmsDraftModel>{};
    for (final draft in smsDrafts) {
      for (final approvedId in draft.allApprovedEntryIds) {
        smsDraftByApprovedEntryId.putIfAbsent(approvedId, () => draft);
      }
    }

    final replacementsByParentEntryId = <String, List<JournalEntryModel>>{};
    final activeRefundsByOriginEntryId = <String, List<JournalEntryModel>>{};
    final voidedEntryIds = <String>{};
    for (final e in entries) {
      if (e.isVoided) {
        voidedEntryIds.add(e.id);
      }
      if (e.correctedFromEntryId != null &&
          e.correctedFromEntryId!.trim().isNotEmpty) {
        replacementsByParentEntryId
            .putIfAbsent(
              e.correctedFromEntryId!.trim(),
              () => <JournalEntryModel>[],
            )
            .add(e);
      }
      if (!e.isVoided) {
        final originId = DoubleEntryEngine.extractRefundOriginEntryId(e);
        if (originId != null) {
          activeRefundsByOriginEntryId
              .putIfAbsent(originId, () => <JournalEntryModel>[])
              .add(e);
        }
      }
    }

    return _PresenterIndexes._(
      accounts: accounts,
      entries: entries,
      postings: postings,
      categories: categories,
      parties: parties,
      debts: debts,
      allocations: allocations,
      commitments: commitments,
      commitmentSettlements: commitmentSettlements,
      smsDrafts: smsDrafts,
      accountById: accountById,
      entryById: entryById,
      postingsByEntryId: postingsByEntryId,
      partyById: partyById,
      debtById: debtById,
      debtsByOriginEntryId: debtsByOriginEntryId,
      debtsByWriteOffEntryId: debtsByWriteOffEntryId,
      allocationsBySettlementEntryId: allocationsBySettlementEntryId,
      allocationsByDebtId: allocationsByDebtId,
      commitmentById: commitmentById,
      commitmentSettlementByEntryId: commitmentSettlementByEntryId,
      commitmentBySettlementEntryId: commitmentBySettlementEntryId,
      smsDraftById: smsDraftById,
      smsDraftByApprovedEntryId: smsDraftByApprovedEntryId,
      replacementsByParentEntryId: replacementsByParentEntryId,
      activeRefundsByOriginEntryId: activeRefundsByOriginEntryId,
      voidedEntryIds: voidedEntryIds,
    );
  }
}

class UnifiedTransactionPresenter {
  /// Presents a single [JournalEntryModel] using the surrounding ledger & domain records.
  static UnifiedTransactionViewModel? presentEntry({
    required String entryId,
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    List<TransactionCategoryModel> categories = const [],
    List<PartyModel> parties = const [],
    List<DebtModel> debts = const [],
    List<SettlementAllocationModel> allocations = const [],
    List<CommitmentModel> commitments = const [],
    List<CommitmentSettlementModel> commitmentSettlements = const [],
    List<FinanceSmsDraftModel> smsDrafts = const [],
  }) {
    final idx = _PresenterIndexes.build(
      accounts: accounts,
      entries: entries,
      postings: postings,
      categories: categories,
      parties: parties,
      debts: debts,
      allocations: allocations,
      commitments: commitments,
      commitmentSettlements: commitmentSettlements,
      smsDrafts: smsDrafts,
    );
    final entry = idx.entryById[entryId];
    if (entry == null) return null;
    return _presentEntryWithIndexes(entry, idx);
  }

  /// Presents all entries in [entries] with shared pre-built indexes.
  static List<UnifiedTransactionViewModel> presentAll({
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    List<TransactionCategoryModel> categories = const [],
    List<PartyModel> parties = const [],
    List<DebtModel> debts = const [],
    List<SettlementAllocationModel> allocations = const [],
    List<CommitmentModel> commitments = const [],
    List<CommitmentSettlementModel> commitmentSettlements = const [],
    List<FinanceSmsDraftModel> smsDrafts = const [],
  }) {
    final idx = _PresenterIndexes.build(
      accounts: accounts,
      entries: entries,
      postings: postings,
      categories: categories,
      parties: parties,
      debts: debts,
      allocations: allocations,
      commitments: commitments,
      commitmentSettlements: commitmentSettlements,
      smsDrafts: smsDrafts,
    );
    return entries
        .map((e) => _presentEntryWithIndexes(e, idx))
        .toList(growable: false);
  }

  /// Resolves the resulting transaction(s) for a single approved [draft] using
  /// its existing approved entry ID list (`allApprovedEntryIds`) and active
  /// correction lineage (`correctedFromEntryId`). Never fabricates or
  /// substitutes unrelated entries when an entry ID is missing.
  static UnifiedApprovedSmsResolution resolveApprovedSmsDraft({
    required FinanceSmsDraftModel draft,
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    List<TransactionCategoryModel> categories = const [],
    List<PartyModel> parties = const [],
    List<DebtModel> debts = const [],
    List<SettlementAllocationModel> allocations = const [],
    List<CommitmentModel> commitments = const [],
    List<CommitmentSettlementModel> commitmentSettlements = const [],
    List<FinanceSmsDraftModel> smsDrafts = const [],
  }) {
    final effectiveDrafts = smsDrafts.any((d) => d.id == draft.id)
        ? smsDrafts
        : <FinanceSmsDraftModel>[...smsDrafts, draft];
    final idx = _PresenterIndexes.build(
      accounts: accounts,
      entries: entries,
      postings: postings,
      categories: categories,
      parties: parties,
      debts: debts,
      allocations: allocations,
      commitments: commitments,
      commitmentSettlements: commitmentSettlements,
      smsDrafts: effectiveDrafts,
    );
    return _resolveApprovedSmsDraftWithIndexes(draft, idx);
  }

  /// Batch-resolves approved SMS drafts with shared pre-built indexes.
  static Map<String, UnifiedApprovedSmsResolution> resolveApprovedSmsDrafts({
    required List<FinanceSmsDraftModel> drafts,
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    List<TransactionCategoryModel> categories = const [],
    List<PartyModel> parties = const [],
    List<DebtModel> debts = const [],
    List<SettlementAllocationModel> allocations = const [],
    List<CommitmentModel> commitments = const [],
    List<CommitmentSettlementModel> commitmentSettlements = const [],
    List<FinanceSmsDraftModel> smsDrafts = const [],
  }) {
    final mergedById = <String, FinanceSmsDraftModel>{
      for (final d in smsDrafts) d.id: d,
      for (final d in drafts) d.id: d,
    };
    final idx = _PresenterIndexes.build(
      accounts: accounts,
      entries: entries,
      postings: postings,
      categories: categories,
      parties: parties,
      debts: debts,
      allocations: allocations,
      commitments: commitments,
      commitmentSettlements: commitmentSettlements,
      smsDrafts: mergedById.values.toList(growable: false),
    );
    final result = <String, UnifiedApprovedSmsResolution>{};
    for (final draft in drafts) {
      result[draft.id] = _resolveApprovedSmsDraftWithIndexes(draft, idx);
    }
    return Map<String, UnifiedApprovedSmsResolution>.unmodifiable(result);
  }

  static UnifiedApprovedSmsResolution _resolveApprovedSmsDraftWithIndexes(
    FinanceSmsDraftModel draft,
    _PresenterIndexes idx,
  ) {
    final entryIds = draft.allApprovedEntryIds;
    final portions = <UnifiedApprovedSmsPortionResolution>[];
    var availableCount = 0;
    var missingCount = 0;
    var hasCorrectedEntries = false;

    for (var i = 0; i < entryIds.length; i++) {
      final origId = entryIds[i];
      final targetEntry = _resolveActiveReplacementOrSelf(origId, idx);
      if (targetEntry == null) {
        missingCount += 1;
        portions.add(
          UnifiedApprovedSmsPortionResolution(
            portionIndex: i,
            totalPortions: entryIds.length,
            originalEntryId: origId,
            resolvedEntryId: null,
            available: false,
            wasCorrected: false,
            vm: null,
          ),
        );
        continue;
      }

      final vm = _presentEntryWithIndexes(targetEntry, idx);
      final wasCorrected = targetEntry.id != origId || vm.isCorrected;
      if (wasCorrected) {
        hasCorrectedEntries = true;
      }
      availableCount += 1;
      portions.add(
        UnifiedApprovedSmsPortionResolution(
          portionIndex: i,
          totalPortions: entryIds.length,
          originalEntryId: origId,
          resolvedEntryId: vm.entryId,
          available: true,
          wasCorrected: wasCorrected,
          vm: vm,
        ),
      );
    }

    return UnifiedApprovedSmsResolution(
      draftId: draft.id,
      entryIds: List<String>.unmodifiable(entryIds),
      hasAnyEntryReference: entryIds.isNotEmpty,
      isSplit: entryIds.length > 1,
      availableCount: availableCount,
      missingCount: missingCount,
      hasMissingEntries: missingCount > 0,
      hasCorrectedEntries: hasCorrectedEntries,
      portions: List<UnifiedApprovedSmsPortionResolution>.unmodifiable(
        portions,
      ),
    );
  }

  /// Resolves reliable ledger entry references for [debt]'s original debt
  /// transaction, repayments / non-cash settlements, and write-off via active
  /// correction lineage (`correctedFromEntryId`). Never fabricates or substitutes
  /// unrelated entries when a reference is missing or orphaned.
  static UnifiedDebtHistoryResolution resolveDebtHistoryTransactions({
    required DebtModel debt,
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    List<TransactionCategoryModel> categories = const [],
    List<PartyModel> parties = const [],
    List<DebtModel> debts = const [],
    List<SettlementAllocationModel> allocations = const [],
    List<CommitmentModel> commitments = const [],
    List<CommitmentSettlementModel> commitmentSettlements = const [],
    List<FinanceSmsDraftModel> smsDrafts = const [],
  }) {
    final effectiveDebts =
        debts.any((d) => d.id == debt.id) ? debts : <DebtModel>[...debts, debt];
    final idx = _PresenterIndexes.build(
      accounts: accounts,
      entries: entries,
      postings: postings,
      categories: categories,
      parties: parties,
      debts: effectiveDebts,
      allocations: allocations,
      commitments: commitments,
      commitmentSettlements: commitmentSettlements,
      smsDrafts: smsDrafts,
    );
    return _resolveDebtHistoryWithIndexes(debt, idx);
  }

  static UnifiedDebtHistoryEntryResolution _resolveSingleDebtHistoryEntryRef(
    UnifiedDebtHistoryEntryKind kind,
    String? rawEntryId,
    _PresenterIndexes idx, {
    String? allocationId,
    int? allocatedCents,
    String? settlementDate,
    String? debtId,
  }) {
    final trimmed = rawEntryId?.trim();
    final cleanId = (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    if (cleanId == null) {
      return UnifiedDebtHistoryEntryResolution(
        kind: kind,
        allocationId: allocationId,
        allocatedCents: allocatedCents,
        settlementDate: settlementDate,
        isNonCash: kind == UnifiedDebtHistoryEntryKind.nonCashSettlement ||
            kind == UnifiedDebtHistoryEntryKind.receivableExpenseOffset,
        isVoided: false,
        originalEntryId: null,
        resolvedEntryId: null,
        available: false,
        wasCorrected: false,
        vm: null,
      );
    }

    final targetEntry = _resolveActiveReplacementOrSelf(cleanId, idx);
    if (targetEntry == null) {
      return UnifiedDebtHistoryEntryResolution(
        kind: kind,
        allocationId: allocationId,
        allocatedCents: allocatedCents,
        settlementDate: settlementDate,
        isNonCash: kind == UnifiedDebtHistoryEntryKind.nonCashSettlement ||
            kind == UnifiedDebtHistoryEntryKind.receivableExpenseOffset,
        isVoided: false,
        originalEntryId: cleanId,
        resolvedEntryId: null,
        available: false,
        wasCorrected: false,
        vm: null,
      );
    }

    final vm = _presentEntryWithIndexes(targetEntry, idx);
    final isReceivableExpenseOffset =
        kind != UnifiedDebtHistoryEntryKind.origin &&
            kind != UnifiedDebtHistoryEntryKind.writeOff &&
            vm.transactionType ==
                UnifiedTransactionType.receivableSettledExpense;
    final isEquityNonCash = kind != UnifiedDebtHistoryEntryKind.origin &&
        kind != UnifiedDebtHistoryEntryKind.writeOff &&
        vm.transactionType == UnifiedTransactionType.nonCashSettlement;
    final isNonCash = isReceivableExpenseOffset || isEquityNonCash;
    final effectiveKind = (kind == UnifiedDebtHistoryEntryKind.origin ||
            kind == UnifiedDebtHistoryEntryKind.writeOff)
        ? kind
        : (isReceivableExpenseOffset
            ? UnifiedDebtHistoryEntryKind.receivableExpenseOffset
            : (isEquityNonCash
                ? UnifiedDebtHistoryEntryKind.nonCashSettlement
                : UnifiedDebtHistoryEntryKind.repayment));
    final wasCorrected = targetEntry.id != cleanId || vm.isCorrected;
    int? splitPortionIndex;
    if (kind == UnifiedDebtHistoryEntryKind.origin &&
        debtId != null &&
        vm.transactionType == UnifiedTransactionType.manualSplitExpense &&
        vm.splitGroup?.kind == UnifiedSplitGroupKind.manualSplit) {
      for (final p in vm.splitGroup!.portions) {
        if (p.available && p.debtId == debtId) {
          splitPortionIndex = p.portionIndex;
          break;
        }
      }
    }

    return UnifiedDebtHistoryEntryResolution(
      kind: effectiveKind,
      allocationId: allocationId,
      allocatedCents: allocatedCents,
      settlementDate: settlementDate,
      splitPortionIndex: splitPortionIndex,
      isNonCash: isNonCash,
      isVoided: vm.isVoided,
      originalEntryId: cleanId,
      resolvedEntryId: vm.entryId,
      available: true,
      wasCorrected: wasCorrected,
      vm: vm,
    );
  }

  static UnifiedDebtHistoryResolution _resolveDebtHistoryWithIndexes(
    DebtModel debt,
    _PresenterIndexes idx,
  ) {
    final origin = _resolveSingleDebtHistoryEntryRef(
      UnifiedDebtHistoryEntryKind.origin,
      debt.originEntryId,
      idx,
      debtId: debt.id,
    );

    final debtAllocations = List<SettlementAllocationModel>.of(
      idx.allocationsByDebtId[debt.id] ?? const [],
    )..sort((a, b) {
        if (a.settlementDate != b.settlementDate) {
          return b.settlementDate.compareTo(a.settlementDate);
        }
        return b.id.compareTo(a.id);
      });

    final settlements = debtAllocations
        .map(
          (alloc) => _resolveSingleDebtHistoryEntryRef(
            UnifiedDebtHistoryEntryKind.repayment,
            alloc.settlementEntryId,
            idx,
            allocationId: alloc.id,
            allocatedCents: alloc.allocatedCents,
            settlementDate: alloc.settlementDate,
          ),
        )
        .toList(growable: false);

    final hasWriteOffContext =
        (debt.writeOffEntryId?.trim().isNotEmpty ?? false) ||
            debt.status == DebtStatus.writtenOff;
    final writeOff = hasWriteOffContext
        ? _resolveSingleDebtHistoryEntryRef(
            UnifiedDebtHistoryEntryKind.writeOff,
            debt.writeOffEntryId,
            idx,
          )
        : null;

    final hasAnyInspectableEntry = origin.available ||
        settlements.any((s) => s.available) ||
        (writeOff?.available ?? false);

    return UnifiedDebtHistoryResolution(
      debtId: debt.id,
      origin: origin,
      settlements: List<UnifiedDebtHistoryEntryResolution>.unmodifiable(
        settlements,
      ),
      writeOff: writeOff,
      hasAnyInspectableEntry: hasAnyInspectableEntry,
    );
  }

  static bool _isSystemAccountId(
    String accountId,
    Map<String, AccountModel> accountById,
  ) {
    if (SystemControlAccounts.isSystemControlId(accountId)) return true;
    return accountById[accountId]?.isSystem ?? false;
  }

  static bool _isExpenseAccountId(
    String accountId,
    Map<String, AccountModel> accountById,
  ) {
    if (accountId == SystemControlAccounts.expense) return true;
    return accountById[accountId]?.type == AccountType.expense;
  }

  static bool _isIncomeAccountId(
    String accountId,
    Map<String, AccountModel> accountById,
  ) {
    if (accountId == SystemControlAccounts.income) return true;
    return accountById[accountId]?.type == AccountType.income;
  }

  static bool _isReceivableAccountId(
    String accountId,
    Map<String, AccountModel> accountById,
  ) {
    if (accountId == SystemControlAccounts.receivable) return true;
    return accountById[accountId]?.subType == AccountSubType.receivable;
  }

  static bool _isPayableAccountId(
    String accountId,
    Map<String, AccountModel> accountById,
  ) {
    if (accountId == SystemControlAccounts.payable) return true;
    return accountById[accountId]?.subType == AccountSubType.payable;
  }

  static bool _isEquityAccountId(
    String accountId,
    Map<String, AccountModel> accountById,
  ) {
    if (accountId == SystemControlAccounts.equity) return true;
    final acc = accountById[accountId];
    return acc?.subType == AccountSubType.openingEquity ||
        acc?.type == AccountType.equity;
  }

  static bool _isLegacyClearingAccountId(
    String accountId,
    Map<String, AccountModel> accountById,
  ) {
    if (accountId == SystemControlAccounts.legacyOffset) return true;
    return accountById[accountId]?.subType == AccountSubType.legacyClearing;
  }

  static bool _isValidReceivableSettledExpenseStructure({
    required List<PostingModel> entryPostings,
    required List<PostingModel> nonSystemPostings,
    required List<SettlementAllocationModel> settlementAllocs,
    required Map<String, AccountModel> accountById,
    required Map<String, DebtModel> debtById,
  }) {
    if (nonSystemPostings.isNotEmpty) return false;
    if (entryPostings.length < 2) return false;
    if (settlementAllocs.isEmpty) return false;

    var expenseDebitTotal = 0;
    var receivableCreditTotal = 0;
    for (final p in entryPostings) {
      if (p.amountCents <= 0) return false;
      if (_isLegacyClearingAccountId(p.accountId, accountById)) return false;
      if (_isEquityAccountId(p.accountId, accountById)) return false;
      if (_isPayableAccountId(p.accountId, accountById)) return false;
      if (_isIncomeAccountId(p.accountId, accountById)) return false;

      final acc = accountById[p.accountId];
      final isNominalExpense = (acc == null || acc.type == AccountType.expense) &&
          (p.accountId == SystemControlAccounts.expense ||
              acc?.subType == AccountSubType.nominalExpense);
      if (isNominalExpense && !DoubleEntryEngine.isExpenseFeePosting(p)) {
        if (p.direction != PostingDirection.debit) return false;
        expenseDebitTotal += p.amountCents;
      } else if (_isReceivableAccountId(p.accountId, accountById)) {
        if (p.direction != PostingDirection.credit) return false;
        receivableCreditTotal += p.amountCents;
      } else {
        return false;
      }
    }
    if (expenseDebitTotal <= 0 || expenseDebitTotal != receivableCreditTotal) {
      return false;
    }

    final seenDebtIds = <String>{};
    String? expectedPartyId;
    var allocTotal = 0;
    for (final alloc in settlementAllocs) {
      if (alloc.allocatedCents <= 0) return false;
      final debt = debtById[alloc.debtId];
      if (debt == null || debt.debtType != DebtType.receivable) return false;
      if (!seenDebtIds.add(debt.id)) return false;
      final debtPartyId = debt.partyId;
      if (debtPartyId == null || debtPartyId.isEmpty) return false;
      if (expectedPartyId == null) {
        expectedPartyId = debtPartyId;
      } else if (expectedPartyId != debtPartyId) {
        return false;
      }
      allocTotal += alloc.allocatedCents;
    }
    return allocTotal == receivableCreditTotal;
  }

  static bool _isInterestPosting(
    PostingModel posting,
    Map<String, AccountModel> accountById,
  ) {
    if (DoubleEntryEngine.isExpenseFeePosting(posting)) return false;
    if (posting.categoryId == SystemControlAccounts.interestExpenseCategoryId ||
        posting.categoryId == SystemControlAccounts.interestIncomeCategoryId) {
      return true;
    }
    if (posting.id.endsWith('-dr-interest') ||
        posting.id.endsWith('-cr-interest')) {
      return true;
    }
    return (_isExpenseAccountId(posting.accountId, accountById) ||
            _isIncomeAccountId(posting.accountId, accountById)) &&
        posting.id.contains('-interest');
  }

  static ({
    String rootOriginalEntryId,
    List<String> correctionLineageIds,
    bool isCorrected,
    bool isSuperseded,
    String? supersededByEntryId,
  }) _resolveCorrectionLineage(
    JournalEntryModel entry,
    _PresenterIndexes idx,
  ) {
    final backwardIds = <String>[entry.id];
    final visited = <String>{entry.id};
    JournalEntryModel? cursor = entry;
    while (cursor?.correctedFromEntryId != null &&
        cursor!.correctedFromEntryId!.trim().isNotEmpty) {
      final parentId = cursor.correctedFromEntryId!.trim();
      if (visited.contains(parentId)) break;
      visited.add(parentId);
      backwardIds.add(parentId);
      cursor = idx.entryById[parentId];
    }
    final correctionLineageIds = backwardIds.reversed.toList(growable: false);
    final rootOriginalEntryId =
        correctionLineageIds.isNotEmpty ? correctionLineageIds.first : entry.id;
    final isCorrected = entry.correctedFromEntryId != null &&
        entry.correctedFromEntryId!.trim().isNotEmpty;

    String? supersededByEntryId;
    final queue = <String>[entry.id];
    final fwdVisited = <String>{entry.id};
    while (queue.isNotEmpty) {
      final currentId = queue.removeAt(0);
      final children = idx.replacementsByParentEntryId[currentId] ?? const [];
      JournalEntryModel? activeChild;
      for (final c in children) {
        if (!c.isVoided) {
          activeChild = c;
          break;
        }
      }
      if (activeChild != null) {
        supersededByEntryId = activeChild.id;
        break;
      }
      for (final child in children) {
        if (fwdVisited.add(child.id)) {
          queue.add(child.id);
        }
      }
    }

    return (
      rootOriginalEntryId: rootOriginalEntryId,
      correctionLineageIds: correctionLineageIds,
      isCorrected: isCorrected,
      isSuperseded: supersededByEntryId != null,
      supersededByEntryId: supersededByEntryId,
    );
  }

  static JournalEntryModel? _resolveActiveReplacementOrSelf(
    String originEntryId,
    _PresenterIndexes idx,
  ) {
    final origin = idx.entryById[originEntryId];
    if (origin == null) return null;
    final lineage = _resolveCorrectionLineage(origin, idx);
    if (lineage.supersededByEntryId != null) {
      return idx.entryById[lineage.supersededByEntryId!] ?? origin;
    }
    return origin;
  }

  static List<DebtModel> _resolveLineageLinkedDebts(
    List<String> lineageIdsNewestFirst,
    _PresenterIndexes idx,
  ) {
    for (final id in lineageIdsNewestFirst) {
      final found = idx.debtsByOriginEntryId[id];
      if (found != null && found.isNotEmpty) return found;
    }
    return const [];
  }

  static FinanceSmsDraftModel? _resolveLineageSmsDraft(
    List<String> lineageIdsNewestFirst,
    List<DebtModel> linkedDebts,
    _PresenterIndexes idx,
  ) {
    for (final id in lineageIdsNewestFirst) {
      final draft = idx.smsDraftByApprovedEntryId[id];
      if (draft != null) return draft;
    }
    for (final d in linkedDebts) {
      if ((d.sourceType == 'sms_split' ||
              d.sourceType == 'sms_lend' ||
              d.sourceType == 'sms_borrow') &&
          d.sourceRef != null) {
        final draft = idx.smsDraftById[d.sourceRef!];
        if (draft != null) return draft;
      }
    }
    return null;
  }

  static UnifiedTransactionStatus _resolveStatus(
    JournalEntryModel entry,
    bool isSuperseded,
    EntryCurrencyClassification currencyClass,
  ) {
    if (isSuperseded) return UnifiedTransactionStatus.superseded;
    if (entry.isVoided) return UnifiedTransactionStatus.voided;
    if (currencyClass.status == EntryCurrencyStatus.excludedNonEtb) {
      return UnifiedTransactionStatus.legacyNonEtb;
    }
    if (currencyClass.status == EntryCurrencyStatus.mixedOrAmbiguous) {
      return UnifiedTransactionStatus.needsCurrencyReview;
    }
    return UnifiedTransactionStatus.active;
  }

  static String? _resolveEffectiveCategoryName(
    List<TransactionCategoryModel> categories,
    String? categoryId,
  ) {
    if (categoryId == null || categoryId.trim().isEmpty) return null;
    final found =
        DoubleEntryEngine.findCategoryByIdOrAlias(categories, categoryId);
    if (found != null) return found.name;
    final resolved =
        DoubleEntryEngine.resolveCategoryDisplayName(categories, categoryId);
    return resolved == 'Uncategorized' ? categoryId.trim() : resolved;
  }

  static ({bool canVoid, String? voidDisabledReason}) _computeVoidEligibility(
    JournalEntryModel entry,
    List<PostingModel> entryPostings,
    EntryCurrencyClassification currencyClass,
    _PresenterIndexes idx,
  ) {
    if (entry.isVoided) {
      return (canVoid: false, voidDisabledReason: 'Entry is already voided.');
    }
    if (entryPostings
        .any((p) => _isLegacyClearingAccountId(p.accountId, idx.accountById))) {
      return (
        canVoid: false,
        voidDisabledReason:
            'Legacy clearing entries are read-only and cannot be voided.',
      );
    }
    if (!currencyClass.isEligibleEtb) {
      return (
        canVoid: false,
        voidDisabledReason:
            'Legacy non-ETB entries are read-only and cannot be voided.',
      );
    }
    if (entry.legacySourceTxId?.startsWith('open:') ?? false) {
      return (
        canVoid: false,
        voidDisabledReason:
            'Opening balance entries cannot be voided directly. Edit the account opening balance instead.',
      );
    }

    final originDebts = idx.debtsByOriginEntryId[entry.id] ?? const [];
    for (final debt in originDebts) {
      final debtAllocs = idx.allocationsByDebtId[debt.id] ?? const [];
      if (debtAllocs
          .any((a) => !idx.voidedEntryIds.contains(a.settlementEntryId))) {
        return (
          canVoid: false,
          voidDisabledReason:
              'Cannot void a debt-origin entry that has active settlements. Void the settlement entries first.',
        );
      }
      if (debt.writeOffEntryId != null &&
          !idx.voidedEntryIds.contains(debt.writeOffEntryId!)) {
        return (
          canVoid: false,
          voidDisabledReason:
              'Cannot void a debt-origin entry with an active write-off. Void the write-off entry first.',
        );
      }
    }

    final targetAllocs =
        idx.allocationsBySettlementEntryId[entry.id] ?? const [];
    for (final alloc in targetAllocs) {
      final debt = idx.debtById[alloc.debtId];
      if (debt?.writeOffEntryId != null &&
          !idx.voidedEntryIds.contains(debt!.writeOffEntryId!)) {
        return (
          canVoid: false,
          voidDisabledReason:
              'Cannot void a settlement while its debt has an active write-off. Void the write-off first.',
        );
      }
    }

    final activeRefunds =
        idx.activeRefundsByOriginEntryId[entry.id] ?? const [];
    if (activeRefunds.isNotEmpty) {
      return (
        canVoid: false,
        voidDisabledReason:
            'Cannot void an expense entry that has active refunds. Void the refund entries first.',
      );
    }

    return (canVoid: true, voidDisabledReason: null);
  }

  static ({bool canRestore, String? restoreDisabledReason})
      _computeRestoreEligibility({
    required JournalEntryModel entry,
    required List<PostingModel> entryPostings,
    required EntryCurrencyClassification currencyClass,
    required bool isSuperseded,
    required String? refundOriginEntryId,
    required _PresenterIndexes idx,
  }) {
    if (!entry.isVoided) {
      return (canRestore: false, restoreDisabledReason: null);
    }
    if (entryPostings
        .any((p) => _isLegacyClearingAccountId(p.accountId, idx.accountById))) {
      return (
        canRestore: false,
        restoreDisabledReason:
            'Legacy clearing offset entries are read-only and cannot be restored.',
      );
    }
    if (currencyClass.status != EntryCurrencyStatus.eligibleEtb) {
      return (
        canRestore: false,
        restoreDisabledReason:
            'Legacy non-ETB entries are read-only and cannot be restored.',
      );
    }
    if (isSuperseded) {
      return (
        canRestore: false,
        restoreDisabledReason:
            'Cannot restore an entry that has an active replacement. Void the replacement entry first.',
      );
    }
    if (entry.legacySourceTxId?.startsWith('open:') ?? false) {
      return (
        canRestore: false,
        restoreDisabledReason:
            'Opening balance entries cannot be restored directly. Edit the account opening balance instead.',
      );
    }
    if (entry.entryType == EntryType.writeOff) {
      return (
        canRestore: false,
        restoreDisabledReason:
            'Write-off entries cannot be restored directly. Record a new write-off from the debt record if needed.',
      );
    }
    final targetAllocs =
        idx.allocationsBySettlementEntryId[entry.id] ?? const [];
    for (final alloc in targetAllocs) {
      final debt = idx.debtById[alloc.debtId];
      if (debt == null) {
        return (
          canRestore: false,
          restoreDisabledReason:
              'Cannot restore settlement because its debt record no longer exists.',
        );
      }
      final origin = idx.entryById[debt.originEntryId];
      if (origin == null ||
          origin.isVoided ||
          debt.status == DebtStatus.voided) {
        return (
          canRestore: false,
          restoreDisabledReason:
              'Cannot restore settlement because the underlying debt origin is voided.',
        );
      }
      if (debt.writeOffEntryId != null &&
          !idx.voidedEntryIds.contains(debt.writeOffEntryId!)) {
        return (
          canRestore: false,
          restoreDisabledReason:
              'Cannot restore settlement while the debt has an active write-off.',
        );
      }
      final currentSettled = (idx.allocationsByDebtId[debt.id] ?? const [])
          .where((a) => !idx.voidedEntryIds.contains(a.settlementEntryId))
          .fold<int>(0, (sum, a) => sum + a.allocatedCents);
      if (currentSettled + alloc.allocatedCents > debt.principalCents) {
        return (
          canRestore: false,
          restoreDisabledReason:
              'Cannot restore settlement because total settled principal would exceed the debt principal.',
        );
      }
    }

    if (refundOriginEntryId != null) {
      final summary = DoubleEntryEngine.getExpenseRefundSummary(
        originalEntryId: refundOriginEntryId,
        entries: idx.entries,
        postings: idx.postings,
        accounts: idx.accounts,
        debts: idx.debts,
        allocations: idx.allocations,
      );
      if (!summary.eligible) {
        return (
          canRestore: false,
          restoreDisabledReason: summary.reason ??
              'Cannot restore refund because the original expense is no longer active or eligible.',
        );
      }
      final refundAmount = entryPostings
          .where(
            (p) =>
                p.direction == PostingDirection.credit &&
                _isExpenseAccountId(p.accountId, idx.accountById),
          )
          .fold<int>(0, (sum, p) => sum + p.amountCents);
      if (refundAmount > summary.remainingRefundableCents) {
        return (
          canRestore: false,
          restoreDisabledReason:
              'Cannot restore refund because total refunded amount would exceed the original expense.',
        );
      }
    }

    final cmSettlement = idx.commitmentSettlementByEntryId[entry.id];
    if (cmSettlement != null) {
      final cm = idx.commitmentById[cmSettlement.commitmentId];
      if (cm != null) {
        final settledCents = idx.commitmentSettlements
            .where(
              (s) =>
                  s.commitmentId == cm.id &&
                  !idx.voidedEntryIds.contains(s.entryId),
            )
            .fold<int>(0, (sum, s) => sum + s.amountCents);
        if (settledCents + cmSettlement.amountCents > cm.amountCents) {
          return (
            canRestore: false,
            restoreDisabledReason:
                'Cannot restore commitment installment because total settled amount would exceed the commitment amount.',
          );
        }
      }
    }

    return (canRestore: true, restoreDisabledReason: null);
  }

  static const Set<String> _genericTitles = {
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
  };

  static String _synthesizeMeaningfulTitle({
    required String resolvedTitleBase,
    required UnifiedTransactionType transactionType,
    required UnifiedFinancialDirection direction,
    String? counterpartyName,
    String? categoryName,
    String? primaryAccountName,
    String? destinationAccountName,
    String? commitmentTitle,
    required String typeLabel,
  }) {
    final trimmed = resolvedTitleBase.trim();
    final isGeneric =
        trimmed.isEmpty || _genericTitles.contains(trimmed.toLowerCase());
    if (!isGeneric) return trimmed;

    final namedCounterparty =
        (counterpartyName != null && counterpartyName.trim() != 'Unassigned')
            ? counterpartyName
            : null;

    return switch (transactionType) {
      UnifiedTransactionType.lend =>
        namedCounterparty != null ? 'Lent to $namedCounterparty' : 'Lent Money',
      UnifiedTransactionType.smsSplitReceivable => namedCounterparty != null
          ? 'Receivable from $namedCounterparty'
          : 'Shared payment receivable (Unassigned)',
      UnifiedTransactionType.borrow => namedCounterparty != null
          ? 'Borrowed from $namedCounterparty'
          : 'Borrowed Money',
      UnifiedTransactionType.thirdPartyPaidExpense =>
        (categoryName != null && namedCounterparty != null)
            ? '$categoryName (paid by $namedCounterparty)'
            : (namedCounterparty != null
                ? 'Paid by $namedCounterparty'
                : 'Third-Party Paid Expense'),
      UnifiedTransactionType.receivableSettledExpense =>
        (categoryName != null && namedCounterparty != null)
            ? '$categoryName (offset against $namedCounterparty)'
            : (namedCounterparty != null
                ? 'Expense offset against $namedCounterparty'
                : 'Receivable-Funded Expense'),
      UnifiedTransactionType.cashSettlement =>
        direction == UnifiedFinancialDirection.inflow
            ? (namedCounterparty != null
                ? 'Repayment from $namedCounterparty'
                : 'Repayment Received')
            : (namedCounterparty != null
                ? 'Repayment to $namedCounterparty'
                : 'Repayment Paid'),
      UnifiedTransactionType.nonCashSettlement => namedCounterparty != null
          ? 'Non-cash settlement with $namedCounterparty'
          : 'Non-Cash Settlement',
      UnifiedTransactionType.debtWriteOff => namedCounterparty != null
          ? 'Debt write-off ($namedCounterparty)'
          : 'Debt Write-Off',
      UnifiedTransactionType.openingDebt => namedCounterparty != null
          ? 'Opening balance ($namedCounterparty)'
          : 'Opening Debt',
      UnifiedTransactionType.openingBalance => primaryAccountName != null
          ? 'Opening balance ($primaryAccountName)'
          : 'Opening Balance',
      UnifiedTransactionType.smsSplitExpense => categoryName != null
          ? 'Personal portion ($categoryName)'
          : 'Personal portion of a shared payment',
      UnifiedTransactionType.smsSplitTransfer ||
      UnifiedTransactionType.transfer =>
        destinationAccountName != null
            ? 'Transfer to $destinationAccountName'
            : typeLabel,
      UnifiedTransactionType.expenseRefund =>
        categoryName != null ? 'Refund ($categoryName)' : 'Expense Refund',
      UnifiedTransactionType.commitmentPayment ||
      UnifiedTransactionType.commitmentReceipt =>
        commitmentTitle ?? typeLabel,
      UnifiedTransactionType.expense => categoryName ?? 'Expense',
      UnifiedTransactionType.income => categoryName ?? 'Income',
      _ => namedCounterparty ?? typeLabel,
    };
  }

  static List<UnifiedAccountingLine> _buildAccountingLines(
    List<PostingModel> entryPostings,
    EntryCurrencyClassification currencyClass,
    _PresenterIndexes idx,
  ) {
    final singleCurrency = currencyClass.touchedCurrencies.length == 1
        ? currencyClass.touchedCurrencies.first
        : null;
    final fallbackCurrency =
        (singleCurrency != null && singleCurrency != 'UNVERIFIED')
            ? singleCurrency
            : null;

    return List<UnifiedAccountingLine>.unmodifiable(
      entryPostings.map((p) {
        final acc = idx.accountById[p.accountId];
        final isSystem = _isSystemAccountId(p.accountId, idx.accountById);
        final currencyCode = isSystem
            ? (currencyClass.nativeCurrencyCode ?? fallbackCurrency)
            : acc?.currencyCode;
        final trimmedCat = p.categoryId?.trim();
        final trimmedNote = p.note?.trim();
        return UnifiedAccountingLine(
          postingId: p.id,
          accountId: p.accountId,
          accountName: acc?.name ?? p.accountId,
          direction: p.direction,
          amountCents: p.amountCents,
          currencyCode: currencyCode,
          categoryId:
              (trimmedCat != null && trimmedCat.isNotEmpty) ? trimmedCat : null,
          categoryName: (trimmedCat != null && trimmedCat.isNotEmpty)
              ? _resolveEffectiveCategoryName(idx.categories, trimmedCat)
              : null,
          note: (trimmedNote != null && trimmedNote.isNotEmpty)
              ? trimmedNote
              : null,
          isSystemAccount: isSystem,
          isFeePosting: DoubleEntryEngine.isExpenseFeePosting(p),
        );
      }),
    );
  }

  static List<UnifiedCurrencyLegSummary> _buildMixedCurrencyLegSummaries(
    List<PostingModel> entryPostings,
    EntryCurrencyClassification currencyClass,
    _PresenterIndexes idx,
  ) {
    if (currencyClass.touchedCurrencies.length <= 1) return const [];
    return List<UnifiedCurrencyLegSummary>.unmodifiable(
      entryPostings
          .where((p) => !_isSystemAccountId(p.accountId, idx.accountById))
          .map((p) {
        final acc = idx.accountById[p.accountId];
        return UnifiedCurrencyLegSummary(
          postingId: p.id,
          accountId: p.accountId,
          accountName: acc?.name ?? p.accountId,
          amountCents: p.amountCents,
          currencyCode: acc?.currencyCode ?? 'ETB',
        );
      }),
    );
  }

  static List<UnifiedAccountSummary> _buildInvolvedAccounts(
    List<PostingModel> entryPostings,
    Map<String, AccountModel> accountById,
  ) {
    final seen = <String>{};
    final nonSystem = <UnifiedAccountSummary>[];
    final systemFallback = <UnifiedAccountSummary>[];

    for (final p in entryPostings) {
      if (!seen.add(p.accountId)) continue;
      final acc = accountById[p.accountId];
      final isSys = _isSystemAccountId(p.accountId, accountById);
      final summary = UnifiedAccountSummary(
        id: p.accountId,
        name: acc?.name ?? p.accountId,
        currencyCode: acc?.currencyCode ?? 'ETB',
        isSystem: isSys,
      );
      if (isSys) {
        systemFallback.add(summary);
      } else {
        nonSystem.add(summary);
      }
    }

    return List<UnifiedAccountSummary>.unmodifiable(
      nonSystem.isNotEmpty ? nonSystem : systemFallback,
    );
  }

  static UnifiedTransactionViewModel _presentEntryWithIndexes(
    JournalEntryModel entry,
    _PresenterIndexes idx, {
    bool includeSmsSiblings = true,
  }) {
    final entryPostings = idx.postingsByEntryId[entry.id] ?? const [];

    final currencyClass = DoubleEntryEngine.classifyEntryCurrency(
      entry: entry,
      entryPostings: entryPostings,
      accountById: idx.accountById,
      debts: idx.debts,
      allocations: idx.allocations,
      allEntries: idx.entries,
      allPostings: idx.postings,
      ignoreVoidFlag: true,
    );

    final lineage = _resolveCorrectionLineage(entry, idx);
    final lineageNewestFirst =
        lineage.correctionLineageIds.reversed.toList(growable: false);
    final status = _resolveStatus(entry, lineage.isSuperseded, currencyClass);

    final originDebts = _resolveLineageLinkedDebts(lineageNewestFirst, idx);
    final writeOffDebts = idx.debtsByWriteOffEntryId[entry.id] ?? const [];
    final settlementAllocs =
        idx.allocationsBySettlementEntryId[entry.id] ?? const [];
    final settlementDebts = <DebtModel>[
      for (final a in settlementAllocs)
        if (idx.debtById[a.debtId] != null) idx.debtById[a.debtId]!,
    ];

    final resolvedSmsDraft =
        _resolveLineageSmsDraft(lineageNewestFirst, originDebts, idx);
    final approvedSmsEntryIds =
        resolvedSmsDraft?.allApprovedEntryIds ?? const [];
    final isSmsSplitDraft = resolvedSmsDraft != null &&
        (approvedSmsEntryIds.length > 1 ||
            (resolvedSmsDraft.reviewedSplitAllocations?.length ?? 0) > 1 ||
            originDebts.any(
              (d) =>
                  d.sourceType == 'sms_split' &&
                  d.sourceRef == resolvedSmsDraft.id,
            ));

    final smsContext = resolvedSmsDraft == null
        ? null
        : UnifiedSmsContext(
            draftId: resolvedSmsDraft.id,
            provider: resolvedSmsDraft.provider,
            providerDisplayName: resolvedSmsDraft.provider.displayName,
            transactionReference: resolvedSmsDraft.transactionReference,
            receiptUrl: resolvedSmsDraft.receiptUrl,
            counterpartyName: resolvedSmsDraft.counterpartyName,
            accountHint: resolvedSmsDraft.accountHint,
            rawSmsText: resolvedSmsDraft.rawSmsText.trim().isNotEmpty
                ? resolvedSmsDraft.rawSmsText.trim()
                : null,
            parsedPrincipalCents: resolvedSmsDraft.effectivePrincipalCents,
            parsedFeeCents: resolvedSmsDraft.effectiveFeeCents,
            parsedTotalCents: resolvedSmsDraft.smsOriginalDeductionCents,
            transactionDateIso: resolvedSmsDraft.transactionDateIso,
            isSplit: isSmsSplitDraft,
            approvedEntryIds: approvedSmsEntryIds,
          );

    CommitmentSettlementModel? commitmentSettlement;
    CommitmentModel? commitment;
    for (final id in lineageNewestFirst) {
      commitmentSettlement = idx.commitmentSettlementByEntryId[id];
      if (commitmentSettlement != null) {
        commitment = idx.commitmentById[commitmentSettlement.commitmentId];
        break;
      }
      final directCm = idx.commitmentBySettlementEntryId[id];
      if (directCm != null) {
        commitment = directCm;
        break;
      }
    }

    final nonSystemPostings = entryPostings
        .where((p) => !_isSystemAccountId(p.accountId, idx.accountById))
        .toList(growable: false);
    final accountMovementDate = nonSystemPostings.isNotEmpty
        ? nonSystemPostings.first.accountMovementDate
        : (entryPostings.isNotEmpty
            ? entryPostings.first.accountMovementDate
            : entry.occurrenceDate);

    final involvedAccounts =
        _buildInvolvedAccounts(entryPostings, idx.accountById);

    final feePostings = entryPostings
        .where(
          (p) =>
              p.direction == PostingDirection.debit &&
              _isExpenseAccountId(p.accountId, idx.accountById) &&
              DoubleEntryEngine.isExpenseFeePosting(p),
        )
        .toList(growable: false);
    final feeCentsFromPostings =
        feePostings.fold<int>(0, (s, p) => s + p.amountCents);
    String? rawFeeCategoryId;
    for (final p in feePostings) {
      if (p.categoryId != null && p.categoryId!.trim().isNotEmpty) {
        rawFeeCategoryId = p.categoryId!.trim();
        break;
      }
    }

    final legacyNote =
        DoubleEntryEngine.resolveUnambiguousHistoricalPostingNote(
      entryPostings,
    );
    final resolvedTitleBase =
        DoubleEntryEngine.resolveDescriptionPreservingLegacyNote(
      description: entry.description,
      legacyNote: legacyNote,
    );

    var transactionType = UnifiedTransactionType.unknown;
    var direction = UnifiedFinancialDirection.nonCash;
    var principalCents = 0;
    var feeCents = feeCentsFromPostings;
    var interestCents = 0;
    var totalOutflowCents = 0;
    var amountCents = 0;
    int? personalExpenseCents;
    int? receivableCents;

    String? primaryAccountId;
    String? sourceAccountId;
    String? destinationAccountId;
    String? accountsDisplayLabel;
    String? categoryId;
    String? feeCategoryId = feeCents > 0
        ? (rawFeeCategoryId ?? SystemControlAccounts.feeCategoryId)
        : null;

    List<DebtModel> activeLinkedDebts = const [];
    int? settlementAllocationCents;
    List<UnifiedSplitPortionSummary>? manualSplitPortions;

    final refundOriginEntryId =
        DoubleEntryEngine.extractRefundOriginEntryId(entry);
    final isRefund = refundOriginEntryId != null;

    if (entry.entryType == EntryType.writeOff) {
      transactionType = UnifiedTransactionType.debtWriteOff;
      direction = UnifiedFinancialDirection.nonCash;
      feeCents = 0;
      feeCategoryId = null;
      activeLinkedDebts = writeOffDebts;
      principalCents = entryPostings
          .where(
            (p) =>
                _isReceivableAccountId(p.accountId, idx.accountById) ||
                _isPayableAccountId(p.accountId, idx.accountById),
          )
          .fold<int>(0, (s, p) => s + p.amountCents);
      amountCents = principalCents;
    } else if (entry.entryType == EntryType.settlement) {
      activeLinkedDebts = settlementDebts;
      final allocSum =
          settlementAllocs.fold<int>(0, (s, a) => s + a.allocatedCents);
      final hasReceivableLeg = entryPostings
          .any((p) => _isReceivableAccountId(p.accountId, idx.accountById));
      final hasPayableLeg = entryPostings
          .any((p) => _isPayableAccountId(p.accountId, idx.accountById));
      final hasEquityLeg = entryPostings
          .any((p) => _isEquityAccountId(p.accountId, idx.accountById));

      final nonFeeExpenseDebits = entryPostings
          .where(
            (p) =>
                p.direction == PostingDirection.debit &&
                _isExpenseAccountId(p.accountId, idx.accountById) &&
                !DoubleEntryEngine.isExpenseFeePosting(p),
          )
          .toList(growable: false);

      final isReceivableSettledExpense =
          _isValidReceivableSettledExpenseStructure(
        entryPostings: entryPostings,
        nonSystemPostings: nonSystemPostings,
        settlementAllocs: settlementAllocs,
        accountById: idx.accountById,
        debtById: idx.debtById,
      );
      final isNonCash = !isReceivableSettledExpense &&
          nonSystemPostings.isEmpty &&
          hasEquityLeg &&
          (hasReceivableLeg || hasPayableLeg);

      if (isReceivableSettledExpense) {
        transactionType = UnifiedTransactionType.receivableSettledExpense;
        direction = UnifiedFinancialDirection.nonCash;
        feeCents = 0;
        feeCategoryId = null;
        final recSum = entryPostings
            .where(
              (p) =>
                  p.direction == PostingDirection.credit &&
                  _isReceivableAccountId(p.accountId, idx.accountById),
            )
            .fold<int>(0, (s, p) => s + p.amountCents);
        principalCents = allocSum > 0 ? allocSum : recSum;
        settlementAllocationCents = principalCents;
        amountCents = principalCents;
        totalOutflowCents = 0;
        for (final p in nonFeeExpenseDebits) {
          if (p.categoryId != null && p.categoryId!.trim().isNotEmpty) {
            categoryId = p.categoryId!.trim();
            break;
          }
        }
      } else if (isNonCash) {
        transactionType = UnifiedTransactionType.nonCashSettlement;
        direction = UnifiedFinancialDirection.nonCash;
        feeCents = 0;
        feeCategoryId = null;
        final debtControlSum = entryPostings
            .where(
              (p) =>
                  _isReceivableAccountId(p.accountId, idx.accountById) ||
                  _isPayableAccountId(p.accountId, idx.accountById),
            )
            .fold<int>(0, (s, p) => s + p.amountCents);
        principalCents = allocSum > 0 ? allocSum : debtControlSum;
        settlementAllocationCents = principalCents;
        amountCents = principalCents;
      } else {
        transactionType = UnifiedTransactionType.cashSettlement;
        final inferredPayable = (activeLinkedDebts.isNotEmpty &&
                activeLinkedDebts.first.debtType == DebtType.payable) ||
            (activeLinkedDebts.isEmpty && hasPayableLeg && !hasReceivableLeg);
        final debtControlSum = entryPostings
            .where(
              (p) => inferredPayable
                  ? (p.direction == PostingDirection.debit &&
                      _isPayableAccountId(p.accountId, idx.accountById))
                  : (p.direction == PostingDirection.credit &&
                      _isReceivableAccountId(p.accountId, idx.accountById)),
            )
            .fold<int>(0, (s, p) => s + p.amountCents);
        principalCents = allocSum > 0 ? allocSum : debtControlSum;
        settlementAllocationCents = principalCents;

        interestCents = entryPostings
            .where((p) => _isInterestPosting(p, idx.accountById))
            .fold<int>(0, (s, p) => s + p.amountCents);

        if (inferredPayable) {
          direction = UnifiedFinancialDirection.outflow;
          for (final p in nonSystemPostings) {
            if (p.direction == PostingDirection.credit) {
              sourceAccountId = p.accountId;
              break;
            }
          }
          primaryAccountId = sourceAccountId;
          totalOutflowCents = principalCents + interestCents + feeCents;
          amountCents = totalOutflowCents;
        } else {
          direction = UnifiedFinancialDirection.inflow;
          for (final p in nonSystemPostings) {
            if (p.direction == PostingDirection.debit) {
              destinationAccountId = p.accountId;
              break;
            }
          }
          primaryAccountId = destinationAccountId;
          totalOutflowCents = feeCents;
          amountCents = principalCents + interestCents;
        }
      }
    } else if (entry.entryType == EntryType.splitExpense) {
      transactionType = UnifiedTransactionType.manualSplitExpense;
      direction = UnifiedFinancialDirection.outflow;
      activeLinkedDebts = originDebts;

      final personalDebits = entryPostings
          .where(
            (p) =>
                p.direction == PostingDirection.debit &&
                _isExpenseAccountId(p.accountId, idx.accountById) &&
                !DoubleEntryEngine.isExpenseFeePosting(p),
          )
          .toList(growable: false);
      final receivableDebits = entryPostings
          .where(
            (p) =>
                p.direction == PostingDirection.debit &&
                _isReceivableAccountId(p.accountId, idx.accountById),
          )
          .toList(growable: false);
      for (final p in nonSystemPostings) {
        if (p.direction == PostingDirection.credit) {
          sourceAccountId = p.accountId;
          break;
        }
      }
      primaryAccountId = sourceAccountId;

      final personalSum =
          personalDebits.fold<int>(0, (s, p) => s + p.amountCents);
      final recSumFromDebts =
          activeLinkedDebts.fold<int>(0, (s, d) => s + d.principalCents);
      final recSum = recSumFromDebts > 0
          ? recSumFromDebts
          : receivableDebits.fold<int>(0, (s, p) => s + p.amountCents);

      personalExpenseCents = personalSum;
      receivableCents = recSum;
      principalCents = personalSum + recSum;
      totalOutflowCents = principalCents + feeCents;
      amountCents = totalOutflowCents;
      for (final p in personalDebits) {
        if (p.categoryId != null && p.categoryId!.trim().isNotEmpty) {
          categoryId = p.categoryId!.trim();
          break;
        }
      }

      final portions = <UnifiedSplitPortionSummary>[];
      var pIdx = 0;
      for (final p in personalDebits) {
        final catName = _resolveEffectiveCategoryName(
          idx.categories,
          p.categoryId,
        );
        final cleanNote = (p.note != null && p.note!.trim().isNotEmpty)
            ? p.note!.trim()
            : null;
        portions.add(
          UnifiedSplitPortionSummary(
            portionIndex: pIdx,
            entryId: entry.id,
            available: true,
            type: UnifiedTransactionType.expense,
            typeLabel: UnifiedTransactionType.expense.label,
            title: cleanNote ?? catName ?? 'Personal Expense',
            principalCents: p.amountCents,
            feeCents: 0,
            totalCents: p.amountCents,
            direction: UnifiedFinancialDirection.outflow,
            categoryId: p.categoryId,
            categoryName: catName,
            description: cleanNote,
            isUnassignedReceivable: false,
            status: status,
            isCurrentEntry: true,
          ),
        );
        pIdx += 1;
      }
      if (activeLinkedDebts.isNotEmpty) {
        for (final d in activeLinkedDebts) {
          final party = d.partyId != null ? idx.partyById[d.partyId!] : null;
          final cleanDesc =
              (d.description != null && d.description!.trim().isNotEmpty)
                  ? d.description!.trim()
                  : null;
          final cleanDueDate =
              (d.dueDate != null && d.dueDate!.trim().isNotEmpty)
                  ? d.dueDate!.trim()
                  : null;
          portions.add(
            UnifiedSplitPortionSummary(
              portionIndex: pIdx,
              entryId: entry.id,
              available: true,
              type: UnifiedTransactionType.lend,
              typeLabel: 'Receivable Portion',
              title: cleanDesc ?? party?.name ?? 'Receivable',
              principalCents: d.principalCents,
              feeCents: 0,
              totalCents: d.principalCents,
              direction: UnifiedFinancialDirection.outflow,
              partyId: d.partyId,
              partyName: party?.name,
              isUnassignedReceivable: d.isUnassignedReceivable,
              debtId: d.id,
              debtStatus: d.status,
              debtPrincipalCents: d.principalCents,
              debtOutstandingCents: d.outstandingCents,
              debtDueDate: cleanDueDate,
              description: cleanDesc,
              status: status,
              isCurrentEntry: true,
            ),
          );
          pIdx += 1;
        }
      } else {
        for (final p in receivableDebits) {
          final cleanNote = (p.note != null && p.note!.trim().isNotEmpty)
              ? p.note!.trim()
              : null;
          portions.add(
            UnifiedSplitPortionSummary(
              portionIndex: pIdx,
              entryId: entry.id,
              available: true,
              type: UnifiedTransactionType.lend,
              typeLabel: 'Receivable Portion',
              title: cleanNote ?? 'Receivable',
              principalCents: p.amountCents,
              feeCents: 0,
              totalCents: p.amountCents,
              direction: UnifiedFinancialDirection.outflow,
              description: cleanNote,
              isUnassignedReceivable: true,
              status: status,
              isCurrentEntry: true,
            ),
          );
          pIdx += 1;
        }
      }
      manualSplitPortions = portions;
    } else if (entry.entryType == EntryType.debtIssuance) {
      activeLinkedDebts = originDebts;
      final primaryDebt =
          activeLinkedDebts.isNotEmpty ? activeLinkedDebts.first : null;
      final hasReceivableLeg = entryPostings
          .any((p) => _isReceivableAccountId(p.accountId, idx.accountById));
      final hasPayableLeg = entryPostings
          .any((p) => _isPayableAccountId(p.accountId, idx.accountById));
      final hasEquityLeg = entryPostings
          .any((p) => _isEquityAccountId(p.accountId, idx.accountById));
      final nonFeeExpenseDebits = entryPostings
          .where(
            (p) =>
                p.direction == PostingDirection.debit &&
                _isExpenseAccountId(p.accountId, idx.accountById) &&
                !DoubleEntryEngine.isExpenseFeePosting(p),
          )
          .toList(growable: false);

      final isOpeningDebtEntry = primaryDebt?.sourceType == 'opening_balance' ||
          (nonSystemPostings.isEmpty &&
              hasEquityLeg &&
              (hasReceivableLeg || hasPayableLeg));

      if (isOpeningDebtEntry) {
        transactionType = UnifiedTransactionType.openingDebt;
        direction = UnifiedFinancialDirection.nonCash;
        feeCents = 0;
        feeCategoryId = null;
        final recOrPaySum = entryPostings
            .where(
              (p) =>
                  _isReceivableAccountId(p.accountId, idx.accountById) ||
                  _isPayableAccountId(p.accountId, idx.accountById),
            )
            .fold<int>(0, (s, p) => s + p.amountCents);
        principalCents = primaryDebt?.principalCents ?? recOrPaySum;
        amountCents = principalCents;
      } else if ((primaryDebt?.debtType == DebtType.payable ||
              (primaryDebt == null && hasPayableLeg)) &&
          nonSystemPostings.isEmpty &&
          nonFeeExpenseDebits.isNotEmpty) {
        transactionType = UnifiedTransactionType.thirdPartyPaidExpense;
        direction = UnifiedFinancialDirection.outflow;
        final expSum =
            nonFeeExpenseDebits.fold<int>(0, (s, p) => s + p.amountCents);
        principalCents = primaryDebt?.principalCents ?? expSum;
        totalOutflowCents = principalCents + feeCents;
        amountCents = totalOutflowCents;
        for (final p in nonFeeExpenseDebits) {
          if (p.categoryId != null && p.categoryId!.trim().isNotEmpty) {
            categoryId = p.categoryId!.trim();
            break;
          }
        }
      } else if (primaryDebt?.debtType == DebtType.payable ||
          (primaryDebt == null && hasPayableLeg)) {
        transactionType = UnifiedTransactionType.borrow;
        direction = UnifiedFinancialDirection.inflow;
        for (final p in nonSystemPostings) {
          if (p.direction == PostingDirection.debit) {
            destinationAccountId = p.accountId;
            break;
          }
        }
        primaryAccountId = destinationAccountId;
        final payableSum = entryPostings
            .where(
              (p) =>
                  p.direction == PostingDirection.credit &&
                  _isPayableAccountId(p.accountId, idx.accountById),
            )
            .fold<int>(0, (s, p) => s + p.amountCents);
        principalCents = primaryDebt?.principalCents ?? payableSum;
        totalOutflowCents = feeCents;
        amountCents = principalCents;
      } else {
        final isSmsReceivable =
            primaryDebt?.sourceType == 'sms_split' || isSmsSplitDraft;
        transactionType = isSmsReceivable
            ? UnifiedTransactionType.smsSplitReceivable
            : UnifiedTransactionType.lend;
        direction = UnifiedFinancialDirection.outflow;
        for (final p in nonSystemPostings) {
          if (p.direction == PostingDirection.credit) {
            sourceAccountId = p.accountId;
            break;
          }
        }
        primaryAccountId = sourceAccountId;
        final recDebitSum = entryPostings
            .where(
              (p) =>
                  p.direction == PostingDirection.debit &&
                  _isReceivableAccountId(p.accountId, idx.accountById),
            )
            .fold<int>(0, (s, p) => s + p.amountCents);
        principalCents = primaryDebt?.principalCents ?? recDebitSum;
        totalOutflowCents = principalCents + feeCents;
        amountCents = principalCents;
      }
    } else if (entry.entryType == EntryType.transfer) {
      final summary = DoubleEntryEngine.summarizeTransferEntry(
        entry: entry,
        postings: entryPostings,
        accounts: idx.accounts,
      );
      final endpoints = DoubleEntryEngine.resolveTransferDisplayEndpoints(
        postings: entryPostings,
        accounts: idx.accounts,
      );
      transactionType = isSmsSplitDraft
          ? UnifiedTransactionType.smsSplitTransfer
          : UnifiedTransactionType.transfer;
      direction = UnifiedFinancialDirection.internalTransfer;
      principalCents = summary.principalCents;
      feeCents = summary.feeCents;
      totalOutflowCents = summary.totalOutflowCents;
      amountCents = principalCents;
      sourceAccountId = summary.sourceAccountId ?? endpoints.sourceAccountId;
      destinationAccountId =
          summary.destinationAccountId ?? endpoints.destinationAccountId;
      primaryAccountId = sourceAccountId ?? destinationAccountId;
      if (endpoints.displayLabel.isNotEmpty) {
        accountsDisplayLabel = endpoints.displayLabel;
      }
      if (feeCents > 0) {
        feeCategoryId = (summary.feeCategoryId != null &&
                summary.feeCategoryId!.trim().isNotEmpty)
            ? summary.feeCategoryId!.trim()
            : SystemControlAccounts.feeCategoryId;
      }
    } else if (entry.entryType == EntryType.adjustment) {
      if (entry.legacySourceTxId?.startsWith('open:') ?? false) {
        transactionType = UnifiedTransactionType.openingBalance;
        direction = UnifiedFinancialDirection.nonCash;
        feeCents = 0;
        feeCategoryId = null;
        final accPosting = nonSystemPostings.isNotEmpty
            ? nonSystemPostings.first
            : (entryPostings.isNotEmpty ? entryPostings.first : null);
        primaryAccountId = accPosting?.accountId;
        principalCents = accPosting?.amountCents ?? 0;
        amountCents = principalCents;
      } else {
        transactionType = UnifiedTransactionType.adjustment;
        final debitNonSys = nonSystemPostings
            .where((p) => p.direction == PostingDirection.debit)
            .fold<int>(0, (s, p) => s + p.amountCents);
        final creditNonSys = nonSystemPostings
            .where((p) => p.direction == PostingDirection.credit)
            .fold<int>(0, (s, p) => s + p.amountCents);
        if (debitNonSys > creditNonSys) {
          direction = UnifiedFinancialDirection.inflow;
          for (final p in nonSystemPostings) {
            if (p.direction == PostingDirection.debit) {
              destinationAccountId = p.accountId;
              break;
            }
          }
          primaryAccountId = destinationAccountId;
          principalCents = debitNonSys - creditNonSys;
        } else if (creditNonSys > debitNonSys) {
          direction = UnifiedFinancialDirection.outflow;
          for (final p in nonSystemPostings) {
            if (p.direction == PostingDirection.credit) {
              sourceAccountId = p.accountId;
              break;
            }
          }
          primaryAccountId = sourceAccountId;
          final net = creditNonSys - debitNonSys - feeCents;
          principalCents = net > 0 ? net : 0;
          totalOutflowCents = principalCents + feeCents;
        } else {
          direction = UnifiedFinancialDirection.nonCash;
          primaryAccountId = nonSystemPostings.isNotEmpty
              ? nonSystemPostings.first.accountId
              : null;
          principalCents = entryPostings
              .where((p) => p.direction == PostingDirection.debit)
              .fold<int>(0, (s, p) => s + p.amountCents);
        }
        amountCents = principalCents;
      }
    } else {
      // EntryType.standard
      if (isRefund) {
        transactionType = UnifiedTransactionType.expenseRefund;
        direction = UnifiedFinancialDirection.inflow;
        feeCents = 0;
        feeCategoryId = null;
        final expCredits = entryPostings
            .where(
              (p) =>
                  p.direction == PostingDirection.credit &&
                  _isExpenseAccountId(p.accountId, idx.accountById),
            )
            .toList(growable: false);
        PostingModel? assetDebit;
        for (final p in nonSystemPostings) {
          if (p.direction == PostingDirection.debit) {
            assetDebit = p;
            break;
          }
        }
        destinationAccountId = assetDebit?.accountId;
        primaryAccountId = destinationAccountId;
        principalCents = expCredits.isNotEmpty
            ? expCredits.fold<int>(0, (s, p) => s + p.amountCents)
            : (assetDebit?.amountCents ?? 0);
        amountCents = principalCents;
        for (final p in expCredits) {
          if (p.categoryId != null && p.categoryId!.trim().isNotEmpty) {
            categoryId = p.categoryId!.trim();
            break;
          }
        }
      } else if (commitment != null || commitmentSettlement != null) {
        final hasIncomeCredits = entryPostings.any(
          (p) =>
              p.direction == PostingDirection.credit &&
              _isIncomeAccountId(p.accountId, idx.accountById),
        );
        final isCmInflow =
            commitment?.direction == CommitmentDirection.inflow ||
                (commitment == null && hasIncomeCredits);
        if (isCmInflow) {
          transactionType = UnifiedTransactionType.commitmentReceipt;
          direction = UnifiedFinancialDirection.inflow;
          feeCents = 0;
          feeCategoryId = null;
          final incCredits = entryPostings
              .where(
                (p) =>
                    p.direction == PostingDirection.credit &&
                    _isIncomeAccountId(p.accountId, idx.accountById),
              )
              .toList(growable: false);
          PostingModel? assetDebit;
          for (final p in nonSystemPostings) {
            if (p.direction == PostingDirection.debit) {
              assetDebit = p;
              break;
            }
          }
          destinationAccountId = assetDebit?.accountId;
          primaryAccountId = destinationAccountId;
          principalCents = incCredits.isNotEmpty
              ? incCredits.fold<int>(0, (s, p) => s + p.amountCents)
              : (commitmentSettlement?.amountCents ??
                  assetDebit?.amountCents ??
                  0);
          amountCents = principalCents;
          for (final p in incCredits) {
            if (p.categoryId != null && p.categoryId!.trim().isNotEmpty) {
              categoryId = p.categoryId!.trim();
              break;
            }
          }
          categoryId ??= commitment?.categoryId;
        } else {
          transactionType = UnifiedTransactionType.commitmentPayment;
          direction = UnifiedFinancialDirection.outflow;
          final directSummary = DoubleEntryEngine.summarizeDirectExpense(
            entry: entry,
            postings: entryPostings,
            accounts: idx.accounts,
          );
          if (directSummary.isDirectExpense) {
            principalCents = directSummary.principalCents;
            feeCents = directSummary.feeCents;
            totalOutflowCents = directSummary.totalOutflowCents;
            sourceAccountId = directSummary.paidAccountId;
            primaryAccountId = sourceAccountId;
            categoryId =
                directSummary.primaryCategoryId ?? commitment?.categoryId;
            if (feeCents > 0) {
              feeCategoryId = (directSummary.feeCategoryId != null &&
                      directSummary.feeCategoryId!.trim().isNotEmpty)
                  ? directSummary.feeCategoryId!.trim()
                  : SystemControlAccounts.feeCategoryId;
            }
          } else {
            PostingModel? assetCredit;
            for (final p in nonSystemPostings) {
              if (p.direction == PostingDirection.credit) {
                assetCredit = p;
                break;
              }
            }
            sourceAccountId = assetCredit?.accountId;
            primaryAccountId = sourceAccountId;
            principalCents = commitmentSettlement?.amountCents ??
                assetCredit?.amountCents ??
                0;
            totalOutflowCents = principalCents + feeCents;
            categoryId = commitment?.categoryId;
          }
          amountCents = totalOutflowCents;
        }
      } else {
        final directExp = DoubleEntryEngine.summarizeDirectExpense(
          entry: entry,
          postings: entryPostings,
          accounts: idx.accounts,
        );
        if (directExp.isDirectExpense) {
          transactionType = isSmsSplitDraft
              ? UnifiedTransactionType.smsSplitExpense
              : UnifiedTransactionType.expense;
          direction = UnifiedFinancialDirection.outflow;
          principalCents = directExp.principalCents;
          feeCents = directExp.feeCents;
          totalOutflowCents = directExp.totalOutflowCents;
          amountCents = totalOutflowCents;
          sourceAccountId = directExp.paidAccountId;
          primaryAccountId = sourceAccountId;
          categoryId = directExp.primaryCategoryId;
          if (feeCents > 0) {
            feeCategoryId = (directExp.feeCategoryId != null &&
                    directExp.feeCategoryId!.trim().isNotEmpty)
                ? directExp.feeCategoryId!.trim()
                : SystemControlAccounts.feeCategoryId;
          }
        } else {
          final incCredits = entryPostings
              .where(
                (p) =>
                    p.direction == PostingDirection.credit &&
                    _isIncomeAccountId(p.accountId, idx.accountById),
              )
              .toList(growable: false);
          final expDebits = entryPostings
              .where(
                (p) =>
                    p.direction == PostingDirection.debit &&
                    _isExpenseAccountId(p.accountId, idx.accountById) &&
                    !DoubleEntryEngine.isExpenseFeePosting(p),
              )
              .toList(growable: false);

          if (incCredits.isNotEmpty && expDebits.isEmpty) {
            transactionType = UnifiedTransactionType.income;
            direction = UnifiedFinancialDirection.inflow;
            feeCents = 0;
            feeCategoryId = null;
            for (final p in nonSystemPostings) {
              if (p.direction == PostingDirection.debit) {
                destinationAccountId = p.accountId;
                break;
              }
            }
            primaryAccountId = destinationAccountId;
            principalCents =
                incCredits.fold<int>(0, (s, p) => s + p.amountCents);
            amountCents = principalCents;
            for (final p in incCredits) {
              if (p.categoryId != null && p.categoryId!.trim().isNotEmpty) {
                categoryId = p.categoryId!.trim();
                break;
              }
            }
          } else if (expDebits.isNotEmpty) {
            transactionType = isSmsSplitDraft
                ? UnifiedTransactionType.smsSplitExpense
                : UnifiedTransactionType.expense;
            direction = UnifiedFinancialDirection.outflow;
            principalCents =
                expDebits.fold<int>(0, (s, p) => s + p.amountCents);
            totalOutflowCents = principalCents + feeCents;
            amountCents = totalOutflowCents;
            for (final p in nonSystemPostings) {
              if (p.direction == PostingDirection.credit) {
                sourceAccountId = p.accountId;
                break;
              }
            }
            primaryAccountId = sourceAccountId;
            for (final p in expDebits) {
              if (p.categoryId != null && p.categoryId!.trim().isNotEmpty) {
                categoryId = p.categoryId!.trim();
                break;
              }
            }
          } else {
            transactionType = UnifiedTransactionType.unknown;
            direction = UnifiedFinancialDirection.nonCash;
            principalCents = entryPostings
                .where((p) => p.direction == PostingDirection.debit)
                .fold<int>(0, (s, p) => s + p.amountCents);
            amountCents = principalCents;
            primaryAccountId = nonSystemPostings.isNotEmpty
                ? nonSystemPostings.first.accountId
                : null;
          }
        }
      }
    }

    // Account display names
    final primaryAccountName = primaryAccountId != null
        ? (idx.accountById[primaryAccountId]?.name ?? primaryAccountId)
        : null;
    final sourceAccountName = sourceAccountId != null
        ? (idx.accountById[sourceAccountId]?.name ?? sourceAccountId)
        : null;
    final destinationAccountName = destinationAccountId != null
        ? (idx.accountById[destinationAccountId]?.name ?? destinationAccountId)
        : null;

    if (accountsDisplayLabel == null) {
      if ((transactionType == UnifiedTransactionType.transfer ||
              transactionType == UnifiedTransactionType.smsSplitTransfer) &&
          sourceAccountName != null &&
          destinationAccountName != null) {
        accountsDisplayLabel = '$sourceAccountName → $destinationAccountName';
      } else if (primaryAccountName != null) {
        accountsDisplayLabel = primaryAccountName;
      } else if (involvedAccounts.isNotEmpty) {
        accountsDisplayLabel = involvedAccounts.map((a) => a.name).join(' · ');
      }
    }

    // Categories
    final categoryName =
        _resolveEffectiveCategoryName(idx.categories, categoryId);
    final feeCategoryName = feeCents > 0
        ? _resolveEffectiveCategoryName(idx.categories, feeCategoryId)
        : null;

    // Counterparty & Debt summary
    final linkedDebtIds =
        activeLinkedDebts.map((d) => d.id).toList(growable: false);
    final singleDebt =
        activeLinkedDebts.length == 1 ? activeLinkedDebts.first : null;
    final distinctPartyIds = <String>[];
    for (final d in activeLinkedDebts) {
      final pid = d.partyId?.trim();
      if (pid != null && pid.isNotEmpty && !distinctPartyIds.contains(pid)) {
        distinctPartyIds.add(pid);
      }
    }
    final hasUnassignedDebt =
        activeLinkedDebts.any((d) => d.isUnassignedReceivable);

    String? partyId;
    String? counterpartyName;
    String? counterpartyPhone;

    if (distinctPartyIds.length == 1 && !hasUnassignedDebt) {
      partyId = distinctPartyIds.first;
      final party = idx.partyById[partyId];
      counterpartyName = party?.name ?? partyId;
      counterpartyPhone = party?.phone;
    } else if (distinctPartyIds.isNotEmpty) {
      final names = distinctPartyIds
          .map((pid) => idx.partyById[pid]?.name ?? pid)
          .toList();
      if (hasUnassignedDebt) {
        names.add('Unassigned');
      }
      counterpartyName = names.join(', ');
    } else if (hasUnassignedDebt) {
      counterpartyName = 'Unassigned';
    }

    final int? debtPrincipalCents = activeLinkedDebts.isNotEmpty
        ? activeLinkedDebts.fold<int>(0, (s, d) => s + d.principalCents)
        : null;
    final int? debtOutstandingCents = activeLinkedDebts.isNotEmpty
        ? activeLinkedDebts.fold<int>(0, (s, d) => s + d.outstandingCents)
        : null;

    // Refund status on this entry
    final refundSummary = DoubleEntryEngine.getExpenseRefundSummary(
      originalEntryId: entry.id,
      entries: idx.entries,
      postings: idx.postings,
      accounts: idx.accounts,
      debts: idx.debts,
      allocations: idx.allocations,
    );
    final refundedCents =
        refundSummary.eligible ? refundSummary.refundedCents : 0;
    final remainingRefundableCents =
        refundSummary.eligible ? refundSummary.remainingRefundableCents : 0;
    final isPartiallyRefunded = refundSummary.eligible &&
        refundedCents > 0 &&
        remainingRefundableCents > 0;
    final isFullyRefunded = refundSummary.eligible &&
        refundedCents > 0 &&
        remainingRefundableCents == 0;

    // Action eligibility
    final editCheck = DoubleEntryEngine.canCorrectEntry(
      entry: entry,
      entries: idx.entries,
      postings: idx.postings,
      accounts: idx.accounts,
      debts: idx.debts,
      allocations: idx.allocations,
      commitmentSettlements: idx.commitmentSettlements,
    );
    final voidCheck =
        _computeVoidEligibility(entry, entryPostings, currencyClass, idx);
    final restoreCheck = _computeRestoreEligibility(
      entry: entry,
      entryPostings: entryPostings,
      currencyClass: currencyClass,
      isSuperseded: lineage.isSuperseded,
      refundOriginEntryId: refundOriginEntryId,
      idx: idx,
    );

    var canRefund = false;
    String? refundDisabledReason;
    if (refundSummary.eligible &&
        remainingRefundableCents > 0 &&
        !lineage.isSuperseded) {
      canRefund = true;
    } else if (refundSummary.eligible && remainingRefundableCents == 0) {
      refundDisabledReason = 'This expense has already been fully refunded.';
    } else {
      refundDisabledReason = refundSummary.reason;
    }

    final isEtbFlag = currencyClass.isEligibleEtb;
    final canOpenInPeopleBalances = activeLinkedDebts.isNotEmpty;
    final assignableDebtIds = (isEtbFlag &&
            !entry.isVoided &&
            !lineage.isSuperseded)
        ? List<String>.unmodifiable(
            activeLinkedDebts
                .where(
                  (d) =>
                      d.isUnassignedReceivable && d.status != DebtStatus.voided,
                )
                .map((d) => d.id),
          )
        : const <String>[];
    final settleableDebtIds = (isEtbFlag &&
            !entry.isVoided &&
            !lineage.isSuperseded)
        ? List<String>.unmodifiable(
            activeLinkedDebts
                .where(
                  (d) =>
                      d.status == DebtStatus.active && d.outstandingCents > 0,
                )
                .map((d) => d.id),
          )
        : const <String>[];
    final editableDebtIds =
        (isEtbFlag && !entry.isVoided && !lineage.isSuperseded)
            ? List<String>.unmodifiable(
                activeLinkedDebts
                    .where((d) => d.status != DebtStatus.voided)
                    .map((d) => d.id),
              )
            : const <String>[];
    final accountingLines =
        _buildAccountingLines(entryPostings, currencyClass, idx);
    final mixedCurrencyLegSummaries = _buildMixedCurrencyLegSummaries(
      entryPostings,
      currencyClass,
      idx,
    );

    // Split Group Resolution
    UnifiedSplitGroupInfo? splitGroup;
    if (transactionType == UnifiedTransactionType.manualSplitExpense &&
        manualSplitPortions != null) {
      final activePortionCount = status == UnifiedTransactionStatus.voided
          ? 0
          : manualSplitPortions.length;
      splitGroup = UnifiedSplitGroupInfo(
        groupId: entry.id,
        kind: UnifiedSplitGroupKind.manualSplit,
        portionIndex: 0,
        totalPortions: manualSplitPortions.length,
        activePortionCount: activePortionCount,
        totalPrincipalCents: principalCents,
        totalFeeCents: feeCents,
        totalOutflowCents: totalOutflowCents,
        hasUnavailableSiblings: false,
        portions: List<UnifiedSplitPortionSummary>.unmodifiable(
          manualSplitPortions,
        ),
      );
    } else if (includeSmsSiblings && isSmsSplitDraft) {
      final siblingIds = approvedSmsEntryIds.isNotEmpty
          ? approvedSmsEntryIds
          : <String>[lineage.rootOriginalEntryId];
      final portions = <UnifiedSplitPortionSummary>[];
      var currentPortionIdx = 0;
      var hasUnavailableSiblings = false;

      for (var i = 0; i < siblingIds.length; i++) {
        final origSiblingId = siblingIds[i];
        final matchesCurrent = origSiblingId == entry.id ||
            lineage.correctionLineageIds.contains(origSiblingId);
        final targetEntry = matchesCurrent
            ? entry
            : _resolveActiveReplacementOrSelf(origSiblingId, idx);

        if (matchesCurrent) {
          currentPortionIdx = i;
        }

        if (targetEntry == null) {
          hasUnavailableSiblings = true;
          portions.add(
            UnifiedSplitPortionSummary(
              portionIndex: i,
              entryId: origSiblingId,
              available: false,
              type: UnifiedTransactionType.unknown,
              typeLabel: UnifiedTransactionType.unknown.label,
              title: 'Unavailable portion',
              principalCents: 0,
              feeCents: 0,
              totalCents: 0,
              direction: UnifiedFinancialDirection.nonCash,
              isUnassignedReceivable: false,
              status: UnifiedTransactionStatus.active,
              isCurrentEntry: matchesCurrent,
            ),
          );
          continue;
        }

        final sibVm = matchesCurrent
            ? null
            : _presentEntryWithIndexes(
                targetEntry,
                idx,
                includeSmsSiblings: false,
              );

        final sibType = sibVm?.transactionType ?? transactionType;
        final sibTypeLabel = sibVm?.typeLabel ?? transactionType.label;
        final sibTitle = sibVm?.title ??
            (resolvedTitleBase.isNotEmpty
                ? resolvedTitleBase
                : transactionType.label);
        final sibPrincipal = sibVm?.principalCents ?? principalCents;
        final sibFee = sibVm?.feeCents ?? feeCents;
        final sibTotal = sibVm?.totalOutflowCents ?? totalOutflowCents;
        final sibDir = sibVm?.direction ?? direction;
        final sibCatId = sibVm?.categoryId ?? categoryId;
        final sibCatName = sibVm?.categoryName ?? categoryName;
        final sibPartyId = sibVm?.partyId ?? partyId;
        final sibPartyName = sibVm?.counterpartyName ?? counterpartyName;
        final sibUnassigned =
            sibVm?.isUnassignedReceivable ?? hasUnassignedDebt;
        final sibDestAccId =
            sibVm?.destinationAccountId ?? destinationAccountId;
        final sibDestAccName =
            sibVm?.destinationAccountName ?? destinationAccountName;
        final sibDebtId = sibVm?.debtId ?? singleDebt?.id;
        final sibDebtStatus = sibVm?.debtStatus ?? singleDebt?.status;
        final sibDebtPrincipal =
            sibVm?.debtPrincipalCents ?? debtPrincipalCents;
        final sibDebtOutstanding =
            sibVm?.debtOutstandingCents ?? debtOutstandingCents;
        final sibStatus = sibVm?.status ?? status;

        portions.add(
          UnifiedSplitPortionSummary(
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
          ),
        );
      }

      final activePortions = portions
          .where(
            (p) =>
                p.available &&
                p.status != UnifiedTransactionStatus.voided &&
                p.status != UnifiedTransactionStatus.superseded,
          )
          .toList(growable: false);
      final sumSource = activePortions.isNotEmpty
          ? activePortions
          : portions.where((p) => p.available).toList(growable: false);

      splitGroup = UnifiedSplitGroupInfo(
        groupId: resolvedSmsDraft.id,
        kind: UnifiedSplitGroupKind.smsSplit,
        portionIndex: currentPortionIdx,
        totalPortions: portions.length,
        activePortionCount: activePortions.length,
        totalPrincipalCents:
            sumSource.fold<int>(0, (s, p) => s + p.principalCents),
        totalFeeCents: sumSource.fold<int>(0, (s, p) => s + p.feeCents),
        totalOutflowCents: sumSource.fold<int>(0, (s, p) => s + p.totalCents),
        hasUnavailableSiblings: hasUnavailableSiblings,
        portions: List<UnifiedSplitPortionSummary>.unmodifiable(portions),
      );
    }

    final typeLabel = transactionType.label;
    final title = _synthesizeMeaningfulTitle(
      resolvedTitleBase: resolvedTitleBase,
      transactionType: transactionType,
      direction: direction,
      counterpartyName: counterpartyName,
      categoryName: categoryName,
      primaryAccountName: primaryAccountName,
      destinationAccountName: destinationAccountName,
      commitmentTitle: commitment?.title,
      typeLabel: typeLabel,
    );

    final isEtb = currencyClass.isEligibleEtb;
    final isMixedCurrency = currencyClass.touchedCurrencies.length > 1;
    final currencyCode = currencyClass.nativeCurrencyCode ??
        (isEtb
            ? 'ETB'
            : (currencyClass.touchedCurrencies.isNotEmpty
                ? currencyClass.touchedCurrencies.first
                : null));

    return UnifiedTransactionViewModel(
      entryId: entry.id,
      rawEntryType: entry.entryType,
      transactionType: transactionType,
      typeLabel: typeLabel,
      title: title,
      description: entry.description,
      legacyNote:
          (legacyNote != null && legacyNote != title) ? legacyNote : null,
      occurrenceDate: entry.occurrenceDate,
      accountMovementDate: accountMovementDate,
      createdAt: entry.createdAt,
      amountCents: amountCents,
      principalCents: principalCents,
      feeCents: feeCents,
      interestCents: interestCents,
      totalOutflowCents: totalOutflowCents,
      personalExpenseCents: personalExpenseCents,
      receivableCents: receivableCents,
      currencyCode: currencyCode,
      isEtb: isEtb,
      isMixedCurrency: isMixedCurrency,
      mixedCurrencyLegSummaries: mixedCurrencyLegSummaries,
      currencyStatus: currencyClass.status,
      currencyStatusReason: currencyClass.reason,
      touchedCurrencies: currencyClass.touchedCurrencies,
      direction: direction,
      primaryAccountId: primaryAccountId,
      primaryAccountName: primaryAccountName,
      sourceAccountId: sourceAccountId,
      sourceAccountName: sourceAccountName,
      destinationAccountId: destinationAccountId,
      destinationAccountName: destinationAccountName,
      accountsDisplayLabel: accountsDisplayLabel,
      involvedAccounts: involvedAccounts,
      categoryId: categoryId,
      categoryName: categoryName,
      feeCategoryId: feeCategoryId,
      feeCategoryName: feeCategoryName,
      partyId: partyId,
      counterpartyName: counterpartyName,
      counterpartyPhone: counterpartyPhone,
      debtId: singleDebt?.id,
      linkedDebtIds: linkedDebtIds,
      debtType: activeLinkedDebts.isNotEmpty
          ? activeLinkedDebts.first.debtType
          : null,
      debtStatus: singleDebt?.status,
      debtPrincipalCents: debtPrincipalCents,
      debtOutstandingCents: debtOutstandingCents,
      debtDueDate: singleDebt?.dueDate,
      isUnassignedReceivable: hasUnassignedDebt,
      settlementAllocationCents: settlementAllocationCents,
      isSettlement: transactionType == UnifiedTransactionType.cashSettlement ||
          transactionType == UnifiedTransactionType.nonCashSettlement ||
          transactionType == UnifiedTransactionType.receivableSettledExpense,
      commitmentId: commitment?.id,
      commitmentTitle: commitment?.title,
      commitmentDirection: commitment?.direction,
      status: status,
      isVoided: entry.isVoided,
      voidReason: entry.voidReason,
      isSuperseded: lineage.isSuperseded,
      supersededByEntryId: lineage.supersededByEntryId,
      isCorrected: lineage.isCorrected,
      correctedFromEntryId: entry.correctedFromEntryId,
      rootOriginalEntryId: lineage.rootOriginalEntryId,
      correctionLineageIds: lineage.correctionLineageIds,
      isRefundEntry: isRefund,
      refundOriginEntryId: refundOriginEntryId,
      refundedCents: refundedCents,
      remainingRefundableCents: remainingRefundableCents,
      isPartiallyRefunded: isPartiallyRefunded,
      isFullyRefunded: isFullyRefunded,
      isLegacyReadOnly: !isEtb,
      isSmsDerived: smsContext != null,
      isSplitPortion: splitGroup != null &&
          splitGroup.kind == UnifiedSplitGroupKind.smsSplit,
      isManualSplit:
          transactionType == UnifiedTransactionType.manualSplitExpense,
      smsContext: smsContext,
      splitGroup: splitGroup,
      accountingLines: accountingLines,
      canEdit: editCheck.ok,
      editDisabledReason: editCheck.error,
      canRefund: canRefund,
      refundDisabledReason: refundDisabledReason,
      canVoid: voidCheck.canVoid,
      voidDisabledReason: voidCheck.voidDisabledReason,
      canRestore: restoreCheck.canRestore,
      restoreDisabledReason: restoreCheck.restoreDisabledReason,
      canOpenInPeopleBalances: canOpenInPeopleBalances,
      canAssignPerson: assignableDebtIds.isNotEmpty,
      assignableDebtIds: assignableDebtIds,
      canSettle: settleableDebtIds.isNotEmpty,
      settleableDebtIds: settleableDebtIds,
      canEditDebtInfo: editableDebtIds.isNotEmpty,
      editableDebtIds: editableDebtIds,
    );
  }

  /// Builds a strict read-only inspection model for a single portion of a manual split
  /// transaction without creating synthetic entry IDs or independent financial actions.
  static UnifiedManualSplitPortionInspection? buildManualSplitPortionInspection(
    UnifiedTransactionViewModel? vm,
    int? portionIndex,
  ) {
    if (vm == null || portionIndex == null) return null;
    final split = vm.splitGroup;
    if (split == null || split.kind != UnifiedSplitGroupKind.manualSplit) {
      return null;
    }
    UnifiedSplitPortionSummary? portion;
    for (final candidate in split.portions) {
      if (candidate.portionIndex == portionIndex && candidate.available) {
        portion = candidate;
        break;
      }
    }
    if (portion == null) return null;

    final isReceivable = portion.type == UnifiedTransactionType.lend;
    final cleanPortionDesc =
        (portion.description != null && portion.description!.trim().isNotEmpty)
            ? portion.description!.trim()
            : null;
    final cleanCategoryName = (portion.categoryName != null &&
            portion.categoryName!.trim().isNotEmpty)
        ? portion.categoryName!.trim()
        : null;
    final cleanPartyName =
        (portion.partyName != null && portion.partyName!.trim().isNotEmpty)
            ? portion.partyName!.trim()
            : null;
    final cleanTitle = portion.title.trim().isNotEmpty
        ? portion.title.trim()
        : (isReceivable ? 'Receivable' : 'Personal Expense');
    final cleanParentDesc = vm.description.trim();
    final activePortionIndex = portion.portionIndex;
    final siblingPortions = List<UnifiedSplitPortionSummary>.unmodifiable(
      split.portions.map(
        (candidate) => UnifiedSplitPortionSummary(
          portionIndex: candidate.portionIndex,
          entryId: candidate.entryId,
          available: candidate.available,
          type: candidate.type,
          typeLabel: candidate.typeLabel,
          title: candidate.title,
          principalCents: candidate.principalCents,
          feeCents: candidate.feeCents,
          totalCents: candidate.totalCents,
          direction: candidate.direction,
          categoryId: candidate.categoryId,
          categoryName: candidate.categoryName,
          partyId: candidate.partyId,
          partyName: candidate.partyName,
          isUnassignedReceivable: candidate.isUnassignedReceivable,
          destinationAccountId: candidate.destinationAccountId,
          destinationAccountName: candidate.destinationAccountName,
          debtId: candidate.debtId,
          debtStatus: candidate.debtStatus,
          debtPrincipalCents: candidate.debtPrincipalCents,
          debtOutstandingCents: candidate.debtOutstandingCents,
          debtDueDate: candidate.debtDueDate,
          description: candidate.description,
          status: candidate.status,
          isCurrentEntry: candidate.portionIndex == activePortionIndex,
        ),
      ),
    );

    return UnifiedManualSplitPortionInspection(
      parentEntryId: vm.entryId,
      portionIndex: portion.portionIndex,
      portionNumber: portion.portionIndex + 1,
      totalPortions: split.totalPortions,
      allocationKind: isReceivable
          ? UnifiedManualSplitAllocationKind.receivable
          : UnifiedManualSplitAllocationKind.personalExpense,
      allocationTypeLabel: isReceivable
          ? 'Receivable allocation'
          : 'Personal expense allocation',
      title: cleanTitle,
      portionAmountCents: portion.principalCents,
      categoryId: portion.categoryId,
      categoryName: cleanCategoryName,
      partyId: portion.partyId,
      personDisplayLabel: isReceivable
          ? (cleanPartyName ??
              (portion.isUnassignedReceivable
                  ? 'Unassigned (To Identify)'
                  : 'Not specified'))
          : null,
      isUnassignedReceivable: portion.isUnassignedReceivable,
      debtId: portion.debtId,
      debtStatus: portion.debtStatus,
      debtPrincipalCents: portion.debtPrincipalCents,
      debtOutstandingCents: portion.debtOutstandingCents,
      debtDueDate: (portion.debtDueDate != null &&
              portion.debtDueDate!.trim().isNotEmpty)
          ? portion.debtDueDate!.trim()
          : null,
      canOpenInPeopleBalances: isReceivable &&
          (portion.debtId != null ||
              portion.partyId != null ||
              vm.canOpenInPeopleBalances),
      description: (cleanPortionDesc != null &&
              cleanPortionDesc != cleanCategoryName &&
              cleanPortionDesc != cleanPartyName)
          ? cleanPortionDesc
          : null,
      parentTitle: vm.title,
      parentDescription:
          (cleanParentDesc.isNotEmpty && cleanParentDesc != vm.title)
              ? cleanParentDesc
              : null,
      parentOccurrenceDate: vm.occurrenceDate,
      parentAccountLabel: vm.sourceAccountName ??
          vm.primaryAccountName ??
          vm.accountsDisplayLabel,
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
      siblingPortions: siblingPortions,
    );
  }

  /// Extracts first-class transaction feed items from a manual split transaction
  /// without fabricating separate journal entries or inflating ledger totals.
  static List<UnifiedManualSplitPortionFeedItem>
      buildManualSplitPortionFeedItems(UnifiedTransactionViewModel? vm) {
    if (vm == null ||
        vm.transactionType != UnifiedTransactionType.manualSplitExpense) {
      return const <UnifiedManualSplitPortionFeedItem>[];
    }
    final split = vm.splitGroup;
    if (split == null || split.kind != UnifiedSplitGroupKind.manualSplit) {
      return const <UnifiedManualSplitPortionFeedItem>[];
    }

    final accountId = vm.sourceAccountId ?? vm.primaryAccountId;
    final accountName = vm.sourceAccountName ??
        vm.primaryAccountName ??
        vm.accountsDisplayLabel;

    final items = <UnifiedManualSplitPortionFeedItem>[];
    for (final portion in split.portions) {
      if (!portion.available) continue;
      final isReceivable = portion.type == UnifiedTransactionType.lend;
      final portionNumber = portion.portionIndex + 1;
      final cleanTitle = portion.title.trim().isNotEmpty
          ? portion.title.trim()
          : (isReceivable ? 'Receivable' : 'Personal Expense');
      final cleanDesc = _trimOrNull(portion.description);
      final counterpartyName = _trimOrNull(portion.partyName) ??
          (portion.isUnassignedReceivable ? 'Unassigned person' : null);

      items.add(
        UnifiedManualSplitPortionFeedItem(
          key: '${vm.entryId}#portion-${portion.portionIndex}',
          parentEntryId: vm.entryId,
          portionIndex: portion.portionIndex,
          portionNumber: portionNumber,
          totalPortions: split.totalPortions,
          allocationKind: isReceivable
              ? UnifiedManualSplitAllocationKind.receivable
              : UnifiedManualSplitAllocationKind.personalExpense,
          transactionType: portion.type,
          typeLabel: isReceivable ? 'Receivable' : 'Expense',
          splitBadgeLabel: 'Split $portionNumber/${split.totalPortions}',
          title: cleanTitle,
          description: cleanDesc,
          occurrenceDate: vm.occurrenceDate,
          createdAt: vm.createdAt,
          amountCents: portion.principalCents,
          direction: UnifiedFinancialDirection.outflow,
          currencyCode: vm.currencyCode,
          isEtb: vm.isEtb,
          isLegacyReadOnly: vm.isLegacyReadOnly,
          primaryAccountId: accountId,
          primaryAccountName: accountName,
          categoryId: portion.categoryId,
          categoryName: portion.categoryName,
          partyId: portion.partyId,
          counterpartyName: counterpartyName,
          isUnassignedReceivable: portion.isUnassignedReceivable,
          debtId: portion.debtId,
          debtStatus: portion.debtStatus,
          debtOutstandingCents: portion.debtOutstandingCents,
          debtDueDate: portion.debtDueDate,
          parentTitle: vm.title,
          parentFeeCents: vm.feeCents,
          parentTotalOutflowCents: vm.totalOutflowCents,
          status: vm.status,
          isCorrected: vm.isCorrected,
          isVoided: vm.isVoided,
          isSuperseded: vm.isSuperseded,
          canOpenInPeopleBalances: isReceivable &&
              (portion.debtId != null ||
                  portion.partyId != null ||
                  vm.canOpenInPeopleBalances),
        ),
      );
    }
    return List<UnifiedManualSplitPortionFeedItem>.unmodifiable(items);
  }

  static bool matchesManualSplitPortionQuery(
    UnifiedManualSplitPortionFeedItem item,
    String query,
  ) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final fields = <String?>[
      item.title,
      item.description,
      item.typeLabel,
      item.splitBadgeLabel,
      item.parentTitle,
      item.categoryName,
      item.counterpartyName,
      item.primaryAccountName,
      item.isUnassignedReceivable ? 'unassigned' : null,
    ];
    for (final f in fields) {
      if (f != null && f.toLowerCase().contains(q)) {
        return true;
      }
    }
    return false;
  }

  static String _resolveSmsDraftTypeLabel(
    FinanceSmsDraftModel draft,
    UnifiedSmsDraftLifecycleStatus lifecycleStatus,
  ) {
    if (lifecycleStatus == UnifiedSmsDraftLifecycleStatus.notice ||
        draft.isNonLedgerNotice) {
      return 'Notice';
    }
    return switch (draft.effectiveClassification) {
      SmsApprovalClassification.expense => 'Expense',
      SmsApprovalClassification.income => 'Income',
      SmsApprovalClassification.transfer => 'Transfer',
      SmsApprovalClassification.lend => 'Lend money',
      SmsApprovalClassification.borrow => 'Borrow money',
      SmsApprovalClassification.repayDebt => 'Debt Repayment',
      SmsApprovalClassification.collectRepayment => 'Repayment Collection',
      SmsApprovalClassification.unknown => 'Needs Classification',
    };
  }

  static UnifiedFinancialDirection _resolveSmsDraftDirection(
    FinanceSmsDraftModel draft,
    UnifiedSmsDraftLifecycleStatus lifecycleStatus,
    int principalCents,
  ) {
    if (lifecycleStatus == UnifiedSmsDraftLifecycleStatus.notice ||
        draft.isNonLedgerNotice) {
      return UnifiedFinancialDirection.nonCash;
    }
    final classification = draft.effectiveClassification;
    if (classification == SmsApprovalClassification.transfer) {
      return UnifiedFinancialDirection.internalTransfer;
    }
    if (classification == SmsApprovalClassification.income ||
        classification == SmsApprovalClassification.borrow ||
        classification == SmsApprovalClassification.collectRepayment) {
      return UnifiedFinancialDirection.inflow;
    }
    if (classification == SmsApprovalClassification.expense ||
        classification == SmsApprovalClassification.lend ||
        classification == SmsApprovalClassification.repayDebt) {
      return UnifiedFinancialDirection.outflow;
    }
    if (principalCents <= 0) {
      return UnifiedFinancialDirection.nonCash;
    }
    if (draft.direction == SmsDirection.incoming) {
      return UnifiedFinancialDirection.inflow;
    }
    if (draft.direction == SmsDirection.outgoing) {
      return UnifiedFinancialDirection.outflow;
    }
    return UnifiedFinancialDirection.nonCash;
  }

  static String _formatDraftCurrencyCents(
    int cents,
    String currencyCode,
    bool isEtb,
  ) {
    final absCents = cents.abs();
    final whole = absCents ~/ 100;
    final frac = (absCents % 100).toString().padLeft(2, '0');
    final rawWhole = whole.toString();
    final wholeBuf = StringBuffer();
    for (var i = 0; i < rawWhole.length; i++) {
      final posFromEnd = rawWhole.length - i;
      if (i > 0 && posFromEnd % 3 == 0) {
        wholeBuf.write(',');
      }
      wholeBuf.write(rawWhole[i]);
    }
    final signPrefix = cents < 0 ? '-' : '';
    final base = '$signPrefix$wholeBuf.$frac';
    if (isEtb) return '$base ETB';
    final norm = DoubleEntryEngine.normalizeCurrencyCode(currencyCode);
    final tier = DoubleEntryEngine.classifyCurrencyCode(norm);
    if (tier == CurrencyValidationTier.verifiedNonEtb) {
      return '$base $norm';
    }
    return '$base (Unverified)';
  }

  /// Formats a draft amount with consistent direction sign matching
  /// transaction rows (`+X.XX ETB`, `-X.XX ETB`, `X.XX ETB`, or `Notice`).
  static String formatDraftSignedAmount(UnifiedSmsDraftViewModel vm) {
    if ((vm.isNonLedgerNotice ||
            vm.lifecycleStatus == UnifiedSmsDraftLifecycleStatus.notice) &&
        vm.displayAmountCents <= 0) {
      return 'Notice';
    }
    final base = _formatDraftCurrencyCents(
      vm.displayAmountCents,
      vm.currencyCode,
      vm.isEtb,
    );
    if (vm.direction == UnifiedFinancialDirection.inflow) return '+$base';
    if (vm.direction == UnifiedFinancialDirection.outflow) return '-$base';
    return base;
  }

  static String? _trimOrNull(String? value) {
    final t = value?.trim();
    return (t != null && t.isNotEmpty) ? t : null;
  }

  static UnifiedSmsDraftViewModel _presentSmsDraftWithIndexes(
    FinanceSmsDraftModel draft,
    _PresenterIndexes idx,
  ) {
    final providerDisplayName = draft.provider.displayName;
    final UnifiedSmsDraftLifecycleStatus lifecycleStatus;
    if (draft.status == SmsDraftStatus.approved) {
      lifecycleStatus = UnifiedSmsDraftLifecycleStatus.approved;
    } else if (draft.status == SmsDraftStatus.dismissed) {
      lifecycleStatus = UnifiedSmsDraftLifecycleStatus.dismissed;
    } else if (draft.status == SmsDraftStatus.unrecognized ||
        draft.isNonLedgerNotice) {
      lifecycleStatus = UnifiedSmsDraftLifecycleStatus.notice;
    } else {
      lifecycleStatus = UnifiedSmsDraftLifecycleStatus.pending;
    }

    final lifecycleLabel = lifecycleStatus.label;
    final isPending =
        lifecycleStatus == UnifiedSmsDraftLifecycleStatus.pending ||
            lifecycleStatus == UnifiedSmsDraftLifecycleStatus.notice;
    final normCurrency =
        DoubleEntryEngine.normalizeCurrencyCode(draft.currencyCode);
    final currencyCode = normCurrency.isNotEmpty ? normCurrency : 'ETB';
    final isEtb = DoubleEntryEngine.isEtb(currencyCode);

    final effectiveClassification = draft.effectiveClassification;
    var principalCents =
        draft.effectivePrincipalCents < 0 ? 0 : draft.effectivePrincipalCents;
    var feeCents = draft.effectiveFeeCents < 0 ? 0 : draft.effectiveFeeCents;
    var totalOutflowCents =
        (effectiveClassification == SmsApprovalClassification.borrow ||
                effectiveClassification ==
                    SmsApprovalClassification.collectRepayment)
            ? feeCents
            : principalCents + feeCents;
    var direction =
        _resolveSmsDraftDirection(draft, lifecycleStatus, principalCents);
    var typeLabel = _resolveSmsDraftTypeLabel(draft, lifecycleStatus);

    final reviewedPartyId = _trimOrNull(draft.reviewedPartyId);
    final reviewedPartyObj =
        reviewedPartyId != null ? idx.partyById[reviewedPartyId] : null;
    final reviewedDebtId = _trimOrNull(draft.reviewedDebtId);
    final reviewedDebtObj =
        reviewedDebtId != null ? idx.debtById[reviewedDebtId] : null;
    final reviewedDebtPartyId = _trimOrNull(reviewedDebtObj?.partyId);
    final reviewedDebtPartyObj =
        reviewedDebtPartyId != null ? idx.partyById[reviewedDebtPartyId] : null;
    final reviewedPartyName =
        ((reviewedPartyObj != null && !reviewedPartyObj.isArchived)
                ? _trimOrNull(reviewedPartyObj.name)
                : null) ??
            _trimOrNull(reviewedDebtPartyObj?.name) ??
            ((reviewedDebtObj != null &&
                    reviewedDebtObj.debtType == DebtType.receivable &&
                    reviewedDebtPartyId == null)
                ? 'Unassigned'
                : null);
    final reviewedDueDate = _trimOrNull(draft.reviewedDueDate);
    final reviewedDebtLabel = reviewedDebtObj != null
        ? <String>[
            if (_trimOrNull(reviewedDebtPartyObj?.name) != null)
              _trimOrNull(reviewedDebtPartyObj?.name)!
            else if (reviewedDebtObj.debtType == DebtType.receivable &&
                reviewedDebtPartyId == null)
              'Unassigned receivable',
            if (_trimOrNull(reviewedDebtObj.description) != null)
              _trimOrNull(reviewedDebtObj.description)!,
            'Remaining ${_formatDraftCurrencyCents(reviewedDebtObj.outstandingCents, currencyCode, isEtb)}',
          ].join(' · ')
        : null;

    var title = FinanceSmsParsers.buildConciseDraftHeadline(draft).trim();
    if (title.isEmpty) {
      title = '$providerDisplayName message';
    }
    var description = _trimOrNull(draft.reviewedDescription) ??
        FinanceSmsParsers.buildDefaultDraftDescription(draft);
    var counterpartyName = (effectiveClassification.isDebtClassification
            ? reviewedPartyName
            : null) ??
        _trimOrNull(draft.reviewedPayee) ??
        _trimOrNull(draft.counterpartyName);
    var occurrenceDate = _trimOrNull(draft.reviewedOccurrenceDateIso) ??
        FinanceSmsParsers.resolveDefaultDraftOccurrenceDate(draft)
            .toIsoString();
    final dateSource = draft.dateSource;

    final primaryAccount = draft.suggestedAccountId != null
        ? idx.accountById[draft.suggestedAccountId!]
        : null;
    var primaryAccountId = primaryAccount?.id;
    var primaryAccountName = primaryAccount?.name;

    String? destinationAccountId;
    String? destinationAccountName;
    if (effectiveClassification == SmsApprovalClassification.transfer) {
      final destIdCandidate = _trimOrNull(draft.reviewedDestinationAccountId) ??
          FinanceSmsParsers.suggestTransferDestinationAccount(
            draft,
            idx.accounts,
          );
      final destAcc =
          (destIdCandidate != null && destIdCandidate != primaryAccountId)
              ? idx.accountById[destIdCandidate]
              : null;
      destinationAccountId = destAcc?.id;
      destinationAccountName = destAcc?.name;
    }

    final cleanHint = _trimOrNull(draft.accountHint);
    var accountsDisplayLabel = effectiveClassification ==
            SmsApprovalClassification.transfer
        ? ((primaryAccountName != null || destinationAccountName != null)
            ? '${primaryAccountName ?? cleanHint ?? 'Select source'} → ${destinationAccountName ?? 'Select destination'}'
            : cleanHint)
        : (primaryAccountName ?? cleanHint);

    String? categoryId =
        (effectiveClassification != SmsApprovalClassification.transfer &&
                !effectiveClassification.isDebtClassification)
            ? _trimOrNull(draft.suggestedCategoryId)
            : null;
    String? categoryName = categoryId != null
        ? _resolveEffectiveCategoryName(idx.categories, categoryId)
        : null;
    String? feeCategoryId = feeCents > 0
        ? (_trimOrNull(draft.reviewedFeeCategoryId) ??
            SystemControlAccounts.feeCategoryId)
        : null;
    String? feeCategoryName = feeCategoryId != null
        ? _resolveEffectiveCategoryName(idx.categories, feeCategoryId)
        : null;

    UnifiedApprovedSmsResolution? approvedResolution;
    String? resolvedEntryId;
    UnifiedTransactionViewModel? resolvedTransaction;
    var hasMissingLinkedEntry = false;
    var hasCorrectedLinkedEntry = false;

    if (draft.status == SmsDraftStatus.approved) {
      approvedResolution = _resolveApprovedSmsDraftWithIndexes(draft, idx);
      UnifiedApprovedSmsPortionResolution? firstAvailable;
      for (final p in approvedResolution.portions) {
        if (p.available && p.resolvedEntryId != null && p.vm != null) {
          firstAvailable = p;
          break;
        }
      }
      resolvedEntryId = firstAvailable?.resolvedEntryId;
      resolvedTransaction = firstAvailable?.vm;
      hasMissingLinkedEntry = !approvedResolution.hasAnyEntryReference ||
          approvedResolution.hasMissingEntries ||
          approvedResolution.availableCount == 0;
      hasCorrectedLinkedEntry = approvedResolution.hasCorrectedEntries;

      if (!approvedResolution.isSplit && resolvedTransaction != null) {
        title = resolvedTransaction.title;
        if (resolvedTransaction.description.trim().isNotEmpty) {
          description = resolvedTransaction.description;
        }
        occurrenceDate = resolvedTransaction.occurrenceDate;
        direction = resolvedTransaction.direction;
        typeLabel = resolvedTransaction.typeLabel;
        principalCents = resolvedTransaction.principalCents;
        feeCents = resolvedTransaction.feeCents;
        totalOutflowCents = resolvedTransaction.totalOutflowCents;
        primaryAccountId =
            resolvedTransaction.primaryAccountId ?? primaryAccountId;
        primaryAccountName =
            resolvedTransaction.primaryAccountName ?? primaryAccountName;
        destinationAccountId =
            resolvedTransaction.destinationAccountId ?? destinationAccountId;
        destinationAccountName = resolvedTransaction.destinationAccountName ??
            destinationAccountName;
        accountsDisplayLabel =
            resolvedTransaction.accountsDisplayLabel ?? accountsDisplayLabel;
        categoryId = resolvedTransaction.categoryId;
        categoryName = resolvedTransaction.categoryName;
        feeCategoryId = resolvedTransaction.feeCategoryId;
        feeCategoryName = resolvedTransaction.feeCategoryName;
        counterpartyName =
            resolvedTransaction.counterpartyName ?? counterpartyName;
      }
    }

    final displayAmountCents = ((draft.isNonLedgerNotice ||
                lifecycleStatus == UnifiedSmsDraftLifecycleStatus.notice) &&
            principalCents <= 0)
        ? 0
        : (draft.status == SmsDraftStatus.approved &&
                !(approvedResolution?.isSplit ?? false) &&
                resolvedTransaction != null
            ? resolvedTransaction.amountCents
            : principalCents);

    final reviewedSplitCount =
        (effectiveClassification == SmsApprovalClassification.expense &&
                draft.reviewedSplitAllocations != null)
            ? draft.reviewedSplitAllocations!.length
            : 0;

    return UnifiedSmsDraftViewModel(
      draftId: draft.id,
      provider: draft.provider,
      providerDisplayName: providerDisplayName,
      draftStatus: draft.status,
      lifecycleStatus: lifecycleStatus,
      lifecycleLabel: lifecycleLabel,
      isPending: isPending,
      isPostedToLedger: draft.status == SmsDraftStatus.approved &&
          approvedResolution != null &&
          approvedResolution.availableCount > 0,
      suggestedType: draft.suggestedType,
      effectiveClassification: effectiveClassification,
      typeLabel: typeLabel,
      title: title,
      description: description,
      counterpartyName: counterpartyName,
      reviewedPartyId: reviewedPartyId,
      reviewedPartyName: reviewedPartyName,
      reviewedDueDate: reviewedDueDate,
      reviewedDebtId: reviewedDebtId,
      reviewedDebtLabel: reviewedDebtLabel,
      occurrenceDate: occurrenceDate,
      dateSource: dateSource,
      isDateEstimated: dateSource == SmsDateSource.importFallback,
      transactionReference: _trimOrNull(draft.transactionReference),
      receiptUrl: _trimOrNull(draft.receiptUrl),
      rawSmsText: draft.rawSmsText,
      direction: direction,
      principalCents: principalCents,
      feeCents: feeCents,
      totalOutflowCents: totalOutflowCents,
      displayAmountCents: displayAmountCents,
      currencyCode: currencyCode,
      isEtb: isEtb,
      primaryAccountId: primaryAccountId,
      primaryAccountName: primaryAccountName,
      destinationAccountId: destinationAccountId,
      destinationAccountName: destinationAccountName,
      accountsDisplayLabel: accountsDisplayLabel,
      categoryId: categoryId,
      categoryName: categoryName,
      feeCategoryId: feeCategoryId,
      feeCategoryName: feeCategoryName,
      hasAmountMismatch: draft.hasAmountMismatch,
      hasReviewedSplits: reviewedSplitCount > 0,
      reviewedSplitCount: reviewedSplitCount,
      confidence: draft.confidence,
      isNonLedgerNotice: draft.isNonLedgerNotice,
      parseNotes: _trimOrNull(draft.parseNotes),
      reportedBalanceCents: draft.reportedBalanceCents,
      canApprove: draft.canApprove,
      approvedResolution: approvedResolution,
      resolvedEntryId: resolvedEntryId,
      resolvedTransaction: resolvedTransaction,
      hasMissingLinkedEntry: hasMissingLinkedEntry,
      hasCorrectedLinkedEntry: hasCorrectedLinkedEntry,
    );
  }

  /// Presents a single [FinanceSmsDraftModel] as a first-class transaction
  /// view model without mutating ledger records or creating synthetic entries.
  static UnifiedSmsDraftViewModel presentSmsDraft({
    required FinanceSmsDraftModel draft,
    required List<AccountModel> accounts,
    List<JournalEntryModel> entries = const [],
    List<PostingModel> postings = const [],
    List<TransactionCategoryModel> categories = const [],
    List<PartyModel> parties = const [],
    List<DebtModel> debts = const [],
    List<SettlementAllocationModel> allocations = const [],
    List<CommitmentModel> commitments = const [],
    List<CommitmentSettlementModel> commitmentSettlements = const [],
    List<FinanceSmsDraftModel> smsDrafts = const [],
  }) {
    final effectiveDrafts = smsDrafts.any((d) => d.id == draft.id)
        ? smsDrafts
        : <FinanceSmsDraftModel>[...smsDrafts, draft];
    final idx = _PresenterIndexes.build(
      accounts: accounts,
      entries: entries,
      postings: postings,
      categories: categories,
      parties: parties,
      debts: debts,
      allocations: allocations,
      commitments: commitments,
      commitmentSettlements: commitmentSettlements,
      smsDrafts: effectiveDrafts,
    );
    return _presentSmsDraftWithIndexes(draft, idx);
  }

  /// Batch-presents [drafts] using shared pre-built presenter indexes.
  static List<UnifiedSmsDraftViewModel> presentSmsDrafts({
    required List<FinanceSmsDraftModel> drafts,
    required List<AccountModel> accounts,
    List<JournalEntryModel> entries = const [],
    List<PostingModel> postings = const [],
    List<TransactionCategoryModel> categories = const [],
    List<PartyModel> parties = const [],
    List<DebtModel> debts = const [],
    List<SettlementAllocationModel> allocations = const [],
    List<CommitmentModel> commitments = const [],
    List<CommitmentSettlementModel> commitmentSettlements = const [],
    List<FinanceSmsDraftModel> smsDrafts = const [],
  }) {
    final mergedById = <String, FinanceSmsDraftModel>{
      for (final d in smsDrafts) d.id: d,
      for (final d in drafts) d.id: d,
    };
    final idx = _PresenterIndexes.build(
      accounts: accounts,
      entries: entries,
      postings: postings,
      categories: categories,
      parties: parties,
      debts: debts,
      allocations: allocations,
      commitments: commitments,
      commitmentSettlements: commitmentSettlements,
      smsDrafts: mergedById.values.toList(growable: false),
    );
    return drafts
        .map((draft) => _presentSmsDraftWithIndexes(draft, idx))
        .toList(growable: false);
  }
}
