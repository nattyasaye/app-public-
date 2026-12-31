import 'dart:convert';

import '../../core/date/shared_date.dart';

/// Pure domain models for Finance SMS Drafts (Stage 5).
///
/// Invariants:
/// - Zero dependencies on Flutter widgets or Drift SQLite.
/// - SMS messages NEVER post automatically to the double-entry ledger.
/// - Amounts are strictly stored as integer minor units (1 ETB = 100 cents).
/// - `rawSmsText` is local-only and excluded from portable backups/exports.

enum SmsProvider {
  cbe('cbe', 'CBE'),
  telebirr('telebirr', 'Telebirr'),
  boa('boa', 'Bank of Abyssinia (BOA)'),
  unknown('unknown', 'Unknown');

  final String dbValue;
  final String displayName;
  const SmsProvider(this.dbValue, this.displayName);

  static SmsProvider fromDbValue(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'cbe':
        return SmsProvider.cbe;
      case 'telebirr':
        return SmsProvider.telebirr;
      case 'boa':
        return SmsProvider.boa;
      default:
        return SmsProvider.unknown;
    }
  }
}

enum SmsDirection {
  incoming('incoming'),
  outgoing('outgoing'),
  uncertain('uncertain');

  final String dbValue;
  const SmsDirection(this.dbValue);

  static SmsDirection fromDbValue(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'incoming':
        return SmsDirection.incoming;
      case 'outgoing':
        return SmsDirection.outgoing;
      default:
        return SmsDirection.uncertain;
    }
  }
}

enum SmsSuggestedTransactionType {
  expense('expense'),
  income('income'),
  transfer('transfer'),
  unknown('unknown');

  final String dbValue;
  const SmsSuggestedTransactionType(this.dbValue);

  static SmsSuggestedTransactionType fromDbValue(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'expense':
        return SmsSuggestedTransactionType.expense;
      case 'income':
        return SmsSuggestedTransactionType.income;
      case 'transfer':
        return SmsSuggestedTransactionType.transfer;
      default:
        return SmsSuggestedTransactionType.unknown;
    }
  }
}

enum SmsApprovalClassification {
  expense('expense', 'Expense'),
  income('income', 'Income'),
  transfer('transfer', 'Transfer'),
  lend('lend', 'Lend money'),
  borrow('borrow', 'Borrow money'),
  repayDebt('repay_debt', 'Pay back debt'),
  collectRepayment('collect_repayment', 'Collect repayment'),
  unknown('unknown', 'Needs Classification');

  final String dbValue;
  final String label;
  const SmsApprovalClassification(this.dbValue, this.label);

  bool get isNewDebtClassification =>
      this == SmsApprovalClassification.lend ||
      this == SmsApprovalClassification.borrow;

  bool get isSettlementClassification =>
      this == SmsApprovalClassification.repayDebt ||
      this == SmsApprovalClassification.collectRepayment;

  bool get isDebtClassification =>
      isNewDebtClassification || isSettlementClassification;

  SmsSuggestedTransactionType get baseSuggestedType {
    switch (this) {
      case SmsApprovalClassification.expense:
      case SmsApprovalClassification.lend:
      case SmsApprovalClassification.repayDebt:
        return SmsSuggestedTransactionType.expense;
      case SmsApprovalClassification.income:
      case SmsApprovalClassification.borrow:
      case SmsApprovalClassification.collectRepayment:
        return SmsSuggestedTransactionType.income;
      case SmsApprovalClassification.transfer:
        return SmsSuggestedTransactionType.transfer;
      case SmsApprovalClassification.unknown:
        return SmsSuggestedTransactionType.unknown;
    }
  }

  static SmsApprovalClassification fromSuggestedType(
    SmsSuggestedTransactionType type,
  ) {
    switch (type) {
      case SmsSuggestedTransactionType.expense:
        return SmsApprovalClassification.expense;
      case SmsSuggestedTransactionType.income:
        return SmsApprovalClassification.income;
      case SmsSuggestedTransactionType.transfer:
        return SmsApprovalClassification.transfer;
      case SmsSuggestedTransactionType.unknown:
        return SmsApprovalClassification.unknown;
    }
  }

  static SmsApprovalClassification fromDbValue(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'expense':
        return SmsApprovalClassification.expense;
      case 'income':
        return SmsApprovalClassification.income;
      case 'transfer':
        return SmsApprovalClassification.transfer;
      case 'lend':
        return SmsApprovalClassification.lend;
      case 'borrow':
        return SmsApprovalClassification.borrow;
      case 'repay_debt':
        return SmsApprovalClassification.repayDebt;
      case 'collect_repayment':
        return SmsApprovalClassification.collectRepayment;
      default:
        return SmsApprovalClassification.unknown;
    }
  }

  static List<SmsApprovalClassification> allowedForDirection(
    SmsDirection direction,
  ) {
    switch (direction) {
      case SmsDirection.outgoing:
        return const [
          SmsApprovalClassification.expense,
          SmsApprovalClassification.transfer,
          SmsApprovalClassification.lend,
          SmsApprovalClassification.repayDebt,
        ];
      case SmsDirection.incoming:
        return const [
          SmsApprovalClassification.income,
          SmsApprovalClassification.transfer,
          SmsApprovalClassification.borrow,
          SmsApprovalClassification.collectRepayment,
        ];
      case SmsDirection.uncertain:
        return const [
          SmsApprovalClassification.expense,
          SmsApprovalClassification.income,
          SmsApprovalClassification.transfer,
          SmsApprovalClassification.lend,
          SmsApprovalClassification.borrow,
          SmsApprovalClassification.repayDebt,
          SmsApprovalClassification.collectRepayment,
        ];
    }
  }

  bool isAllowedForDirection(SmsDirection direction) {
    if (this == SmsApprovalClassification.unknown) return false;
    return allowedForDirection(direction).contains(this);
  }
}

enum SmsDraftStatus {
  needsReview('needs_review'),
  approved('approved'),
  dismissed('dismissed'),
  unrecognized('unrecognized');

  final String dbValue;
  const SmsDraftStatus(this.dbValue);

  static SmsDraftStatus fromDbValue(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'needs_review':
        return SmsDraftStatus.needsReview;
      case 'approved':
        return SmsDraftStatus.approved;
      case 'dismissed':
        return SmsDraftStatus.dismissed;
      default:
        return SmsDraftStatus.unrecognized;
    }
  }
}

enum SmsParseConfidence {
  high('high'),
  medium('medium'),
  low('low'),
  unrecognized('unrecognized');

  final String dbValue;
  const SmsParseConfidence(this.dbValue);

  static SmsParseConfidence fromDbValue(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'high':
        return SmsParseConfidence.high;
      case 'medium':
        return SmsParseConfidence.medium;
      case 'low':
        return SmsParseConfidence.low;
      default:
        return SmsParseConfidence.unrecognized;
    }
  }
}

enum SmsDateSource {
  smsBody('sms_body'),
  smsTimestamp('sms_timestamp'),
  importFallback('import_fallback');

  final String dbValue;
  const SmsDateSource(this.dbValue);
}

enum SmsSplitAllocationType {
  personalExpense('personal_expense'),
  receivable('receivable'),
  transfer('transfer');

  final String dbValue;
  const SmsSplitAllocationType(this.dbValue);

  static SmsSplitAllocationType fromDbValue(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'receivable':
        return SmsSplitAllocationType.receivable;
      case 'transfer':
        return SmsSplitAllocationType.transfer;
      default:
        return SmsSplitAllocationType.personalExpense;
    }
  }
}

class SmsSplitAllocationModel {
  final String id;
  final SmsSplitAllocationType type;
  final int amountCents;
  final String? occurrenceDate;
  final String? categoryId;
  final String? partyId;
  final String? dueDate;
  final String? destinationAccountId;
  final String? description;
  final bool feeAssigned;

  const SmsSplitAllocationModel({
    required this.id,
    required this.type,
    required this.amountCents,
    this.occurrenceDate,
    this.categoryId,
    this.partyId,
    this.dueDate,
    this.destinationAccountId,
    this.description,
    this.feeAssigned = false,
  });

  SmsSplitAllocationModel copyWith({
    String? id,
    SmsSplitAllocationType? type,
    int? amountCents,
    String? occurrenceDate,
    bool clearOccurrenceDate = false,
    String? categoryId,
    bool clearCategoryId = false,
    String? partyId,
    bool clearPartyId = false,
    String? dueDate,
    bool clearDueDate = false,
    String? destinationAccountId,
    bool clearDestinationAccountId = false,
    String? description,
    bool clearDescription = false,
    bool? feeAssigned,
  }) {
    return SmsSplitAllocationModel(
      id: id ?? this.id,
      type: type ?? this.type,
      amountCents: amountCents ?? this.amountCents,
      occurrenceDate:
          clearOccurrenceDate ? null : (occurrenceDate ?? this.occurrenceDate),
      categoryId: clearCategoryId ? null : (categoryId ?? this.categoryId),
      partyId: clearPartyId ? null : (partyId ?? this.partyId),
      dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
      destinationAccountId: clearDestinationAccountId
          ? null
          : (destinationAccountId ?? this.destinationAccountId),
      description: clearDescription ? null : (description ?? this.description),
      feeAssigned: feeAssigned ?? this.feeAssigned,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'type': type.dbValue,
        'amountCents': amountCents,
        if (occurrenceDate != null && occurrenceDate!.trim().isNotEmpty)
          'occurrenceDate': occurrenceDate!.trim(),
        if (categoryId != null && categoryId!.trim().isNotEmpty)
          'categoryId': categoryId!.trim(),
        if (partyId != null && partyId!.trim().isNotEmpty)
          'partyId': partyId!.trim(),
        if (dueDate != null && dueDate!.trim().isNotEmpty)
          'dueDate': dueDate!.trim(),
        if (destinationAccountId != null &&
            destinationAccountId!.trim().isNotEmpty)
          'destinationAccountId': destinationAccountId!.trim(),
        if (description != null && description!.trim().isNotEmpty)
          'description': description!.trim(),
        if (feeAssigned) 'feeAssigned': true,
      };

  factory SmsSplitAllocationModel.fromJson(Map<String, dynamic> json) {
    final rawAmount = json['amountCents'];
    final int parsedAmount = rawAmount is int
        ? rawAmount
        : int.tryParse(rawAmount?.toString() ?? '') ?? 0;
    return SmsSplitAllocationModel(
      id: (json['id']?.toString().trim().isNotEmpty ?? false)
          ? json['id'].toString().trim()
          : 'alloc-0',
      type: SmsSplitAllocationType.fromDbValue(json['type']?.toString()),
      amountCents: parsedAmount,
      occurrenceDate: _optTrimmed(json['occurrenceDate']),
      categoryId: _optTrimmed(json['categoryId']),
      partyId: _optTrimmed(json['partyId']),
      dueDate: _optTrimmed(json['dueDate']),
      destinationAccountId: _optTrimmed(json['destinationAccountId']),
      description: _optTrimmed(json['description']),
      feeAssigned: json['feeAssigned'] == true,
    );
  }

  static String? _optTrimmed(Object? raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    return s.isEmpty ? null : s;
  }

  static String encodeListJson(List<SmsSplitAllocationModel> items) {
    return jsonEncode(items.map((e) => e.toJson()).toList());
  }

  static List<SmsSplitAllocationModel>? decodeListJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final out = <SmsSplitAllocationModel>[];
      for (final item in decoded) {
        if (item is Map) {
          out.add(
            SmsSplitAllocationModel.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
      return out.isEmpty ? null : out;
    } catch (_) {
      return null;
    }
  }
}

class SmsDebtAllocationModel {
  final String debtId;
  final int allocatedCents;

  const SmsDebtAllocationModel({
    required this.debtId,
    required this.allocatedCents,
  });

  Map<String, dynamic> toJson() => {
        'debtId': debtId,
        'allocatedCents': allocatedCents,
      };

  factory SmsDebtAllocationModel.fromJson(Map<String, dynamic> json) {
    final rawCents = json['allocatedCents'];
    final cents = rawCents is int
        ? rawCents
        : (rawCents is num ? rawCents.toInt() : int.tryParse('$rawCents') ?? 0);
    return SmsDebtAllocationModel(
      debtId: (json['debtId'] ?? '').toString().trim(),
      allocatedCents: cents,
    );
  }

  static String encodeListJson(List<SmsDebtAllocationModel> items) {
    return jsonEncode(items.map((e) => e.toJson()).toList());
  }

  static List<SmsDebtAllocationModel>? decodeListJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final out = <SmsDebtAllocationModel>[];
      for (final item in decoded) {
        if (item is Map) {
          final parsed = SmsDebtAllocationModel.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (parsed.debtId.isNotEmpty && parsed.allocatedCents > 0) {
            out.add(parsed);
          }
        }
      }
      return out.isEmpty ? null : out;
    } catch (_) {
      return null;
    }
  }
}

enum SmsFeeBasis {
  includedInSmsTotal('included_in_sms_total'),
  chargedOnTop('charged_on_top'),
  ambiguous('ambiguous');

  final String dbValue;
  const SmsFeeBasis(this.dbValue);
}

class SmsSplitValidationResult {
  final bool isValid;
  final int originalCents;
  final int allocatedCents;
  final int remainingCents;
  final int personalPrincipalCents;
  final int receivablePrincipalCents;
  final int transferPrincipalCents;
  final int feeCents;
  final int totalPersonalExpenseCents;
  final int feeAssignedCount;
  final bool isFeeAssignmentValid;
  final List<String> errors;

  const SmsSplitValidationResult({
    required this.isValid,
    required this.originalCents,
    required this.allocatedCents,
    required this.remainingCents,
    this.personalPrincipalCents = 0,
    this.receivablePrincipalCents = 0,
    this.transferPrincipalCents = 0,
    this.feeCents = 0,
    this.totalPersonalExpenseCents = 0,
    this.feeAssignedCount = 0,
    this.isFeeAssignmentValid = true,
    required this.errors,
  });
}

class FinanceSmsDraftModel {
  final String id;
  final SmsProvider provider;
  final String fingerprint;
  final String? transactionReference;
  final String? receiptUrl;
  final SmsSuggestedTransactionType suggestedType;
  final SmsDirection direction;
  final int principalCents;
  final int serviceFeeCents;
  final int vatCents;
  final int otherChargesCents;
  final int? totalAmountCents;
  final bool hasAmountMismatch;
  final String currencyCode;
  final String? accountHint;
  final String? counterpartyName;
  final String? counterpartyHint;
  final int? reportedBalanceCents;
  final DateTime? transactionTimestampUtc;
  final String? transactionDateIso;
  final DateTime receivedAtUtc;
  final bool isDateEstimated;
  final SmsParseConfidence confidence;
  final SmsDraftStatus status;
  final bool isNonLedgerNotice;
  final String? parseNotes;
  final String? suggestedAccountId;
  final String? suggestedCategoryId;
  final SmsApprovalClassification? reviewedClassification;
  final String? reviewedPartyId;
  final String? reviewedDueDate;
  final String? reviewedDebtId;
  final String? reviewedDebtAllocationStrategy;
  final List<SmsDebtAllocationModel>? reviewedManualDebtAllocations;
  final String? reviewedDestinationAccountId;
  final String? reviewedFeeCategoryId;
  final String? reviewedOccurrenceDateIso;
  final String? reviewedDescription;
  final String? reviewedPayee;
  final List<SmsSplitAllocationModel>? reviewedSplitAllocations;
  final int? reviewedPrincipalCents;
  final int? reviewedFeeCents;
  final String? approvedEntryId;
  final List<String>? approvedEntryIds;
  final bool hasUserReviewEdit;
  final bool hasUserAccountEdit;
  final String rawSmsText;
  final DateTime createdAt;
  final DateTime updatedAt;

  FinanceSmsDraftModel({
    required this.id,
    required this.provider,
    required this.fingerprint,
    this.transactionReference,
    this.receiptUrl,
    required this.suggestedType,
    required this.direction,
    required this.principalCents,
    this.serviceFeeCents = 0,
    this.vatCents = 0,
    this.otherChargesCents = 0,
    this.totalAmountCents,
    this.hasAmountMismatch = false,
    this.currencyCode = 'ETB',
    this.accountHint,
    this.counterpartyName,
    this.counterpartyHint,
    this.reportedBalanceCents,
    DateTime? transactionTimestampUtc,
    this.transactionDateIso,
    required DateTime receivedAtUtc,
    this.isDateEstimated = false,
    required this.confidence,
    required this.status,
    this.isNonLedgerNotice = false,
    this.parseNotes,
    this.suggestedAccountId,
    this.suggestedCategoryId,
    this.reviewedClassification,
    this.reviewedPartyId,
    this.reviewedDueDate,
    this.reviewedDebtId,
    this.reviewedDebtAllocationStrategy,
    this.reviewedManualDebtAllocations,
    this.reviewedDestinationAccountId,
    this.reviewedFeeCategoryId,
    this.reviewedOccurrenceDateIso,
    this.reviewedDescription,
    this.reviewedPayee,
    this.reviewedSplitAllocations,
    this.reviewedPrincipalCents,
    this.reviewedFeeCents,
    this.approvedEntryId,
    this.approvedEntryIds,
    this.hasUserReviewEdit = false,
    this.hasUserAccountEdit = false,
    required this.rawSmsText,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : transactionTimestampUtc = transactionTimestampUtc?.toUtc(),
        receivedAtUtc = receivedAtUtc.toUtc(),
        createdAt = (createdAt ?? EthiopiaClock.nowUtc()).toUtc(),
        updatedAt = (updatedAt ?? EthiopiaClock.nowUtc()).toUtc();

  int get totalFeesCents => serviceFeeCents + vatCents + otherChargesCents;

  int get effectivePrincipalCents =>
      (reviewedPrincipalCents != null && reviewedPrincipalCents! > 0)
          ? reviewedPrincipalCents!
          : principalCents;

  int get effectiveFeeCents =>
      (reviewedFeeCents != null && reviewedFeeCents! >= 0)
          ? reviewedFeeCents!
          : totalFeesCents;

  int get effectiveTotalOutflowCents =>
      effectivePrincipalCents + effectiveFeeCents;

  int get smsOriginalDeductionCents =>
      (totalAmountCents != null && totalAmountCents! > 0)
          ? totalAmountCents!
          : (principalCents + totalFeesCents);

  SmsApprovalClassification get effectiveClassification {
    final reviewed = reviewedClassification;
    if (reviewed != null &&
        reviewed != SmsApprovalClassification.unknown &&
        reviewed.isAllowedForDirection(direction)) {
      return reviewed;
    }
    return SmsApprovalClassification.fromSuggestedType(suggestedType);
  }

  bool get isDebtClassification => effectiveClassification.isDebtClassification;

  bool get isClassificationValidForDirection =>
      effectiveClassification.isAllowedForDirection(direction);

  /// Returns `true` only when a user has explicitly saved review metadata on
  /// this draft (never inferred from `updatedAt != createdAt`, which automatic
  /// parser repairs also update).
  bool get hasExplicitUserReviewEdit =>
      hasUserReviewEdit ||
      hasUserAccountEdit ||
      (reviewedClassification != null &&
          reviewedClassification != SmsApprovalClassification.unknown) ||
      (reviewedPartyId != null && reviewedPartyId!.trim().isNotEmpty) ||
      (reviewedDueDate != null && reviewedDueDate!.trim().isNotEmpty) ||
      (reviewedDebtId != null && reviewedDebtId!.trim().isNotEmpty) ||
      (reviewedDebtAllocationStrategy != null &&
          reviewedDebtAllocationStrategy!.trim().isNotEmpty) ||
      (reviewedManualDebtAllocations != null &&
          reviewedManualDebtAllocations!.isNotEmpty) ||
      (reviewedDestinationAccountId != null &&
          reviewedDestinationAccountId!.trim().isNotEmpty) ||
      (reviewedFeeCategoryId != null &&
          reviewedFeeCategoryId!.trim().isNotEmpty) ||
      (reviewedOccurrenceDateIso != null &&
          reviewedOccurrenceDateIso!.trim().isNotEmpty) ||
      (reviewedDescription != null &&
          reviewedDescription!.trim().isNotEmpty) ||
      (reviewedPayee != null && reviewedPayee!.trim().isNotEmpty) ||
      (reviewedSplitAllocations != null &&
          reviewedSplitAllocations!.isNotEmpty) ||
      reviewedPrincipalCents != null ||
      reviewedFeeCents != null;

  SmsDateSource get dateSource {
    if (transactionDateIso != null &&
        CalendarDate.tryParse(transactionDateIso) != null) {
      return SmsDateSource.smsBody;
    }
    return isDateEstimated
        ? SmsDateSource.importFallback
        : SmsDateSource.smsTimestamp;
  }

  bool get canApprove =>
      status == SmsDraftStatus.needsReview &&
      !isNonLedgerNotice &&
      suggestedType != SmsSuggestedTransactionType.unknown &&
      effectivePrincipalCents > 0;

  List<String> get allApprovedEntryIds {
    final ids = <String>[];
    if (approvedEntryIds != null) {
      for (final raw in approvedEntryIds!) {
        final t = raw.trim();
        if (t.isNotEmpty && !ids.contains(t)) ids.add(t);
      }
    }
    if (ids.isEmpty &&
        approvedEntryId != null &&
        approvedEntryId!.trim().isNotEmpty) {
      ids.add(approvedEntryId!.trim());
    }
    return List<String>.unmodifiable(ids);
  }

  FinanceSmsDraftModel copyWith({
    SmsProvider? provider,
    String? transactionReference,
    String? receiptUrl,
    SmsDraftStatus? status,
    SmsSuggestedTransactionType? suggestedType,
    SmsDirection? direction,
    int? principalCents,
    int? serviceFeeCents,
    int? vatCents,
    int? otherChargesCents,
    int? totalAmountCents,
    bool? hasAmountMismatch,
    String? accountHint,
    String? counterpartyName,
    String? counterpartyHint,
    int? reportedBalanceCents,
    DateTime? transactionTimestampUtc,
    bool clearTransactionTimestampUtc = false,
    String? transactionDateIso,
    bool clearTransactionDateIso = false,
    bool? isDateEstimated,
    SmsParseConfidence? confidence,
    String? suggestedAccountId,
    bool clearSuggestedAccountId = false,
    String? suggestedCategoryId,
    bool clearSuggestedCategoryId = false,
    SmsApprovalClassification? reviewedClassification,
    bool clearReviewedClassification = false,
    String? reviewedPartyId,
    bool clearReviewedPartyId = false,
    String? reviewedDueDate,
    bool clearReviewedDueDate = false,
    String? reviewedDebtId,
    bool clearReviewedDebtId = false,
    String? reviewedDebtAllocationStrategy,
    bool clearReviewedDebtAllocationStrategy = false,
    List<SmsDebtAllocationModel>? reviewedManualDebtAllocations,
    bool clearReviewedManualDebtAllocations = false,
    String? reviewedDestinationAccountId,
    bool clearReviewedDestinationAccountId = false,
    String? reviewedFeeCategoryId,
    bool clearReviewedFeeCategoryId = false,
    String? reviewedOccurrenceDateIso,
    bool clearReviewedOccurrenceDateIso = false,
    String? reviewedDescription,
    bool clearReviewedDescription = false,
    String? reviewedPayee,
    bool clearReviewedPayee = false,
    List<SmsSplitAllocationModel>? reviewedSplitAllocations,
    bool clearReviewedSplitAllocations = false,
    int? reviewedPrincipalCents,
    bool clearReviewedPrincipalCents = false,
    int? reviewedFeeCents,
    bool clearReviewedFeeCents = false,
    String? approvedEntryId,
    List<String>? approvedEntryIds,
    bool? hasUserReviewEdit,
    bool? hasUserAccountEdit,
    String? parseNotes,
    bool clearParseNotes = false,
    DateTime? updatedAt,
  }) {
    return FinanceSmsDraftModel(
      id: id,
      provider: provider ?? this.provider,
      fingerprint: fingerprint,
      transactionReference: transactionReference ?? this.transactionReference,
      receiptUrl: receiptUrl ?? this.receiptUrl,
      suggestedType: suggestedType ?? this.suggestedType,
      direction: direction ?? this.direction,
      principalCents: principalCents ?? this.principalCents,
      serviceFeeCents: serviceFeeCents ?? this.serviceFeeCents,
      vatCents: vatCents ?? this.vatCents,
      otherChargesCents: otherChargesCents ?? this.otherChargesCents,
      totalAmountCents: totalAmountCents ?? this.totalAmountCents,
      hasAmountMismatch: hasAmountMismatch ?? this.hasAmountMismatch,
      currencyCode: currencyCode,
      accountHint: accountHint ?? this.accountHint,
      counterpartyName: counterpartyName ?? this.counterpartyName,
      counterpartyHint: counterpartyHint ?? this.counterpartyHint,
      reportedBalanceCents: reportedBalanceCents ?? this.reportedBalanceCents,
      transactionTimestampUtc: clearTransactionTimestampUtc
          ? null
          : (transactionTimestampUtc ?? this.transactionTimestampUtc),
      transactionDateIso: clearTransactionDateIso
          ? null
          : (transactionDateIso ?? this.transactionDateIso),
      receivedAtUtc: receivedAtUtc,
      isDateEstimated: isDateEstimated ?? this.isDateEstimated,
      confidence: confidence ?? this.confidence,
      status: status ?? this.status,
      isNonLedgerNotice: isNonLedgerNotice,
      parseNotes: clearParseNotes ? null : (parseNotes ?? this.parseNotes),
      suggestedAccountId: clearSuggestedAccountId
          ? null
          : (suggestedAccountId ?? this.suggestedAccountId),
      suggestedCategoryId: clearSuggestedCategoryId
          ? null
          : (suggestedCategoryId ?? this.suggestedCategoryId),
      reviewedClassification: clearReviewedClassification
          ? null
          : (reviewedClassification ?? this.reviewedClassification),
      reviewedPartyId: clearReviewedPartyId
          ? null
          : (reviewedPartyId ?? this.reviewedPartyId),
      reviewedDueDate: clearReviewedDueDate
          ? null
          : (reviewedDueDate ?? this.reviewedDueDate),
      reviewedDebtId:
          clearReviewedDebtId ? null : (reviewedDebtId ?? this.reviewedDebtId),
      reviewedDebtAllocationStrategy: clearReviewedDebtAllocationStrategy
          ? null
          : (reviewedDebtAllocationStrategy ??
              this.reviewedDebtAllocationStrategy),
      reviewedManualDebtAllocations: clearReviewedManualDebtAllocations
          ? null
          : (reviewedManualDebtAllocations ??
              this.reviewedManualDebtAllocations),
      reviewedDestinationAccountId: clearReviewedDestinationAccountId
          ? null
          : (reviewedDestinationAccountId ?? this.reviewedDestinationAccountId),
      reviewedFeeCategoryId: clearReviewedFeeCategoryId
          ? null
          : (reviewedFeeCategoryId ?? this.reviewedFeeCategoryId),
      reviewedOccurrenceDateIso: clearReviewedOccurrenceDateIso
          ? null
          : (reviewedOccurrenceDateIso ?? this.reviewedOccurrenceDateIso),
      reviewedDescription: clearReviewedDescription
          ? null
          : (reviewedDescription ?? this.reviewedDescription),
      reviewedPayee:
          clearReviewedPayee ? null : (reviewedPayee ?? this.reviewedPayee),
      reviewedSplitAllocations: clearReviewedSplitAllocations
          ? null
          : (reviewedSplitAllocations ?? this.reviewedSplitAllocations),
      reviewedPrincipalCents: clearReviewedPrincipalCents
          ? null
          : (reviewedPrincipalCents ?? this.reviewedPrincipalCents),
      reviewedFeeCents: clearReviewedFeeCents
          ? null
          : (reviewedFeeCents ?? this.reviewedFeeCents),
      approvedEntryId: approvedEntryId ?? this.approvedEntryId,
      approvedEntryIds: approvedEntryIds ?? this.approvedEntryIds,
      hasUserReviewEdit: hasUserReviewEdit ?? this.hasUserReviewEdit,
      hasUserAccountEdit: hasUserAccountEdit ?? this.hasUserAccountEdit,
      rawSmsText: rawSmsText,
      createdAt: createdAt,
      updatedAt: updatedAt ?? EthiopiaClock.nowUtc(),
    );
  }
}

class SmsParseOutcome {
  final bool isIgnoredNonTransactional;
  final SmsProvider? provider;
  final String? ignoreReason;
  final FinanceSmsDraftModel? draft;

  const SmsParseOutcome.draft(FinanceSmsDraftModel this.draft, {this.provider})
      : isIgnoredNonTransactional = false,
        ignoreReason = null;

  const SmsParseOutcome.ignored({
    this.provider,
    required this.ignoreReason,
  })  : isIgnoredNonTransactional = true,
        draft = null;
}

class SmsDeduplicationResult {
  final bool isDuplicate;
  final FinanceSmsDraftModel? existingDraft;
  final String? matchedBy; // 'provider_reference' | 'fingerprint'

  const SmsDeduplicationResult({
    required this.isDuplicate,
    this.existingDraft,
    this.matchedBy,
  });
}

class SmsImportBatchResult {
  final int importedCount;
  final int unrecognizedCount;
  final int duplicateCount;
  final int ignoredCount;
  final List<FinanceSmsDraftModel> importedDrafts;
  final List<String> ignoredReasons;

  const SmsImportBatchResult({
    required this.importedCount,
    required this.unrecognizedCount,
    required this.duplicateCount,
    required this.ignoredCount,
    this.importedDrafts = const <FinanceSmsDraftModel>[],
    this.ignoredReasons = const <String>[],
  });
}

enum SmsScanTrigger {
  manual('manual'),
  appInit('app_init'),
  appResume('app_resume'),
  foregroundCatchUp('foreground_catch_up'),
  backgroundWorker('background_worker'),
  permissionGrant('permission_grant'),
  incomingBroadcast('incoming_broadcast');

  final String dbValue;
  const SmsScanTrigger(this.dbValue);
}

enum SmsSyncStatus {
  idle('idle'),
  syncing('syncing'),
  ok('ok'),
  permissionDenied('permission_denied'),
  permissionRevoked('permission_revoked'),
  failed('failed'),
  interrupted('interrupted'),
  behind('behind');

  final String dbValue;
  const SmsSyncStatus(this.dbValue);

  static SmsSyncStatus fromDbValue(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'syncing':
        return SmsSyncStatus.syncing;
      case 'ok':
        return SmsSyncStatus.ok;
      case 'permission_denied':
        return SmsSyncStatus.permissionDenied;
      case 'permission_revoked':
        return SmsSyncStatus.permissionRevoked;
      case 'failed':
        return SmsSyncStatus.failed;
      case 'interrupted':
        return SmsSyncStatus.interrupted;
      case 'behind':
        return SmsSyncStatus.behind;
      case 'idle':
      default:
        return SmsSyncStatus.idle;
    }
  }
}

class SmsSyncHealthEvaluation {
  final SmsSyncStatus status;
  final bool shouldNotify;
  final String? notificationReason;
  final String? userMessage;
  final bool isPermissionRevoked;
  final bool isBehind;
  final bool isOlderHistoryPossiblyMissing;

  const SmsSyncHealthEvaluation({
    required this.status,
    this.shouldNotify = false,
    this.notificationReason,
    this.userMessage,
    this.isPermissionRevoked = false,
    this.isBehind = false,
    this.isOlderHistoryPossiblyMissing = false,
  });
}

class SmsInboxMessage {
  final String deviceMessageId;
  final String senderAddress;
  final String body;
  final DateTime receivedAtUtc;

  SmsInboxMessage({
    required this.deviceMessageId,
    required this.senderAddress,
    required this.body,
    required DateTime receivedAtUtc,
  }) : receivedAtUtc = receivedAtUtc.toUtc();
}

class SmsSenderIdentification {
  final bool isTargetFinancialMessage;
  final SmsProvider? provider;
  // 'sender_alias' | 'canonical_sender' | 'message_body'
  final String? matchedBy;
  final String? rejectReason;

  const SmsSenderIdentification.accepted({
    required SmsProvider this.provider,
    required String this.matchedBy,
  })  : isTargetFinancialMessage = true,
        rejectReason = null;

  const SmsSenderIdentification.rejected(String this.rejectReason)
      : isTargetFinancialMessage = false,
        provider = null,
        matchedBy = null;
}

class SmsScanCheckpointState {
  final DateTime? syncBaselineUtc;
  final DateTime? lastProcessedReceivedAtUtc;
  final DateTime? lastScanAttemptUtc;
  final DateTime? lastSuccessUtc;
  final bool permissionAsked;
  final bool permissionPreviouslyGranted;
  final bool dailyScanEnabled;
  final Map<String, SmsProvider> senderAliases;
  final SmsSyncStatus syncStatus;
  final bool scanInProgress;
  final int consecutiveFailureCount;
  final String? lastErrorSummary;
  final bool olderHistoryLimited;
  final DateTime? earliestScannedMessageUtc;
  final bool hasBacklogRemaining;

  const SmsScanCheckpointState({
    this.syncBaselineUtc,
    this.lastProcessedReceivedAtUtc,
    this.lastScanAttemptUtc,
    this.lastSuccessUtc,
    this.permissionAsked = false,
    this.permissionPreviouslyGranted = false,
    this.dailyScanEnabled = true,
    this.senderAliases = const <String, SmsProvider>{},
    this.syncStatus = SmsSyncStatus.idle,
    this.scanInProgress = false,
    this.consecutiveFailureCount = 0,
    this.lastErrorSummary,
    this.olderHistoryLimited = false,
    this.earliestScannedMessageUtc,
    this.hasBacklogRemaining = false,
  });

  SmsScanCheckpointState copyWith({
    DateTime? syncBaselineUtc,
    bool clearSyncBaselineUtc = false,
    DateTime? lastProcessedReceivedAtUtc,
    bool clearLastProcessedReceivedAtUtc = false,
    DateTime? lastScanAttemptUtc,
    bool clearLastScanAttemptUtc = false,
    DateTime? lastSuccessUtc,
    bool clearLastSuccessUtc = false,
    bool? permissionAsked,
    bool? permissionPreviouslyGranted,
    bool? dailyScanEnabled,
    Map<String, SmsProvider>? senderAliases,
    SmsSyncStatus? syncStatus,
    bool? scanInProgress,
    int? consecutiveFailureCount,
    String? lastErrorSummary,
    bool clearLastErrorSummary = false,
    bool? olderHistoryLimited,
    DateTime? earliestScannedMessageUtc,
    bool clearEarliestScannedMessageUtc = false,
    bool? hasBacklogRemaining,
  }) {
    return SmsScanCheckpointState(
      syncBaselineUtc: clearSyncBaselineUtc
          ? null
          : (syncBaselineUtc ?? this.syncBaselineUtc),
      lastProcessedReceivedAtUtc: clearLastProcessedReceivedAtUtc
          ? null
          : (lastProcessedReceivedAtUtc ?? this.lastProcessedReceivedAtUtc),
      lastScanAttemptUtc: clearLastScanAttemptUtc
          ? null
          : (lastScanAttemptUtc ?? this.lastScanAttemptUtc),
      lastSuccessUtc:
          clearLastSuccessUtc ? null : (lastSuccessUtc ?? this.lastSuccessUtc),
      permissionAsked: permissionAsked ?? this.permissionAsked,
      permissionPreviouslyGranted:
          permissionPreviouslyGranted ?? this.permissionPreviouslyGranted,
      dailyScanEnabled: dailyScanEnabled ?? this.dailyScanEnabled,
      senderAliases: senderAliases ?? this.senderAliases,
      syncStatus: syncStatus ?? this.syncStatus,
      scanInProgress: scanInProgress ?? this.scanInProgress,
      consecutiveFailureCount:
          consecutiveFailureCount ?? this.consecutiveFailureCount,
      lastErrorSummary: clearLastErrorSummary
          ? null
          : (lastErrorSummary ?? this.lastErrorSummary),
      olderHistoryLimited: olderHistoryLimited ?? this.olderHistoryLimited,
      earliestScannedMessageUtc: clearEarliestScannedMessageUtc
          ? null
          : (earliestScannedMessageUtc ?? this.earliestScannedMessageUtc),
      hasBacklogRemaining: hasBacklogRemaining ?? this.hasBacklogRemaining,
    );
  }
}

class SmsInboxScanResult {
  final SmsScanTrigger trigger;
  final bool executed;
  final bool skippedBecauseLocked;
  final bool skippedBecausePermission;
  final bool skippedBecauseFresh;
  final int scannedMessageCount;
  final int importedCount;
  final int unrecognizedCount;
  final int duplicateCount;
  final int ignoredCount;
  final DateTime? syncBaselineUtc;
  final DateTime? windowStartUtc;
  final DateTime? checkpointBeforeUtc;
  final DateTime? checkpointAfterUtc;
  final bool hasMoreBacklog;
  final bool olderHistoryLimited;
  final bool recoveredFromInterruption;
  final SmsSyncStatus syncStatus;
  final String? errorMessage;

  const SmsInboxScanResult({
    required this.trigger,
    this.executed = true,
    this.skippedBecauseLocked = false,
    this.skippedBecausePermission = false,
    this.skippedBecauseFresh = false,
    this.scannedMessageCount = 0,
    this.importedCount = 0,
    this.unrecognizedCount = 0,
    this.duplicateCount = 0,
    this.ignoredCount = 0,
    this.syncBaselineUtc,
    this.windowStartUtc,
    this.checkpointBeforeUtc,
    this.checkpointAfterUtc,
    this.hasMoreBacklog = false,
    this.olderHistoryLimited = false,
    this.recoveredFromInterruption = false,
    this.syncStatus = SmsSyncStatus.idle,
    this.errorMessage,
  });
}
