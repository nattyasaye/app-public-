/// Pure-Dart canonical historical training-record extractor for Daywell Finance
/// (Stage 2B).
///
/// Architectural guarantees:
/// - Authoritative source is EXCLUSIVELY [JournalEntryModel] + [PostingModel].
/// - NEVER unions legacy [TransactionModel] mirror rows into training data
///   (only left-joins optional enrichment such as `payee`).
/// - Groups SMS split child entries by their originating SMS draft without
///   summing parent and child representations.
/// - Emits manual `splitExpense` records strictly per non-fee nominal posting
///   line (never using the parent entry total).
/// - Excludes transaction fee postings so fees are never treated as another
///   person's expense, payable, or receivable.
/// - Records every excluded or uncertain entry/posting with an explicit
///   [FinanceExtractionExclusionReason] instead of silently dropping it.
/// - Read-only and deterministic; zero Flutter, Drift, or `dart:io` imports.
library;

import '../../learning/learning_contracts.dart';
import '../../learning/learning_models.dart';
import '../../learning/text_tokenizer.dart';
import '../double_entry_engine.dart';
import '../finance_models.dart';
import '../finance_sms_models.dart';

/// Explicit reason why a ledger entry or posting line was excluded from
/// ordinary expense/income category training.
enum FinanceExtractionExclusionReason {
  voidedEntry('voided_entry'),
  supersededByCorrection('superseded_by_correction'),
  openingBalance('opening_balance'),
  feePostingExcluded('fee_posting_excluded'),
  transferNotOrdinaryExpense('transfer_not_ordinary_expense'),
  debtIssuanceNotOrdinaryExpense('debt_issuance_not_ordinary_expense'),
  settlementNotOrdinaryExpense('settlement_not_ordinary_expense'),
  adjustmentOrWriteOffExcluded('adjustment_or_write_off_excluded'),
  refundExcludedFromOrdinaryExpense('refund_excluded_from_ordinary_expense'),
  nonEtbOrUnverifiedCurrency('non_etb_or_unverified_currency'),
  missingCategoryLabel('missing_category_label'),
  ambiguousEntryStructure('ambiguous_entry_structure');

  final String wireValue;
  const FinanceExtractionExclusionReason(this.wireValue);
}

/// Source classification tag stored on emitted [CanonicalTrainingRecord.sourceKind].
enum FinanceCanonicalRecordKind {
  standardExpense('standard_expense'),
  standardIncome('standard_income'),
  manualSplitExpenseLine('manual_split_expense_line'),
  smsSplitExpenseLine('sms_split_expense_line');

  final String wireValue;
  const FinanceCanonicalRecordKind(this.wireValue);
}

/// Explicit audit record for any entry or posting excluded from training.
class ExcludedLedgerItem {
  final String entryId;
  final String? postingId;
  final String economicGroupId;
  final String occurrenceDateIso;
  final FinanceExtractionExclusionReason reason;
  final String detail;

  const ExcludedLedgerItem({
    required this.entryId,
    this.postingId,
    required this.economicGroupId,
    required this.occurrenceDateIso,
    required this.reason,
    required this.detail,
  });
}

/// Deterministic read-only output of [FinanceCanonicalTrainingExtractor.extract].
class FinanceCanonicalExtractionResult {
  final List<CanonicalTrainingRecord> trainingRecords;
  final List<ExcludedLedgerItem> excludedItems;
  final Map<String, List<String>> economicGroupEntryIds;
  final int ignoredMirrorRecordCount;
  final int unmatchedMirrorRecordCount;

  FinanceCanonicalExtractionResult({
    required List<CanonicalTrainingRecord> trainingRecords,
    required List<ExcludedLedgerItem> excludedItems,
    required Map<String, List<String>> economicGroupEntryIds,
    required this.ignoredMirrorRecordCount,
    required this.unmatchedMirrorRecordCount,
  })  : trainingRecords =
            List<CanonicalTrainingRecord>.unmodifiable(trainingRecords),
        excludedItems = List<ExcludedLedgerItem>.unmodifiable(excludedItems),
        economicGroupEntryIds = Map<String, List<String>>.unmodifiable(
          economicGroupEntryIds.map(
            (key, ids) => MapEntry<String, List<String>>(
              key,
              List<String>.unmodifiable(ids),
            ),
          ),
        );
}

/// Extracts canonical, deduplicated category training records strictly from the
/// authoritative double-entry ledger.
class FinanceCanonicalTrainingExtractor {
  const FinanceCanonicalTrainingExtractor._();

  static const Set<String> _systemPostingNotes = <String>{
    'Bank / transaction fee',
    'Transfer service fee',
    'Opening balance',
    'Opening equity offset',
  };

  static FinanceCanonicalExtractionResult extract({
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    required List<AccountModel> accounts,
    List<TransactionModel> legacyMirrorTransactions =
        const <TransactionModel>[],
    List<DebtModel> debts = const <DebtModel>[],
    List<SettlementAllocationModel> allocations =
        const <SettlementAllocationModel>[],
    List<FinanceSmsDraftModel> smsDrafts = const <FinanceSmsDraftModel>[],
    ILearningTextTokenizer tokenizer = const LearningTextTokenizer(),
  }) {
    final accountById = <String, AccountModel>{
      for (final a in accounts) a.id: a,
    };

    // Index postings deterministically per entryId.
    final postingsByEntryId = <String, List<PostingModel>>{};
    for (final posting in postings) {
      postingsByEntryId
          .putIfAbsent(posting.entryId, () => <PostingModel>[])
          .add(posting);
    }
    for (final list in postingsByEntryId.values) {
      list.sort((a, b) => a.id.compareTo(b.id));
    }

    // Legacy mirror table is indexed ONLY for optional left-join enrichment
    // (never unioned into the training record set).
    final mirrorById = <String, TransactionModel>{
      for (final tx in legacyMirrorTransactions) tx.id: tx,
    };

    // Index optional Debt & SMS draft enrichments.
    final debtByOriginEntryId = <String, DebtModel>{
      for (final debt in debts) debt.originEntryId: debt,
    };
    final smsDraftByEntryId = <String, FinanceSmsDraftModel>{};
    for (final draft in smsDrafts) {
      final approvedId = draft.approvedEntryId?.trim();
      if (approvedId != null && approvedId.isNotEmpty) {
        smsDraftByEntryId[approvedId] = draft;
      }
      final splitIds = draft.approvedEntryIds;
      if (splitIds != null) {
        for (final rawId in splitIds) {
          final id = rawId.trim();
          if (id.isNotEmpty) {
            smsDraftByEntryId[id] = draft;
          }
        }
      }
    }

    // Identify entries superseded by a newer correction chain entry.
    final supersededEntryIds = <String>{
      for (final entry in entries)
        if (entry.correctedFromEntryId != null &&
            entry.correctedFromEntryId!.trim().isNotEmpty)
          entry.correctedFromEntryId!.trim(),
    };

    // Deterministic entry order.
    final sortedEntries = List<JournalEntryModel>.from(entries)
      ..sort((a, b) {
        final dateCmp = a.occurrenceDate.compareTo(b.occurrenceDate);
        if (dateCmp != 0) return dateCmp;
        final createdCmp = a.createdAt.compareTo(b.createdAt);
        if (createdCmp != 0) return createdCmp;
        return a.id.compareTo(b.id);
      });

    final matchedMirrorIds = <String>{};
    final trainingRecords = <CanonicalTrainingRecord>[];
    final excludedItems = <ExcludedLedgerItem>[];
    final economicGroupEntryIds = <String, List<String>>{};

    for (final entry in sortedEntries) {
      final entryPostings =
          postingsByEntryId[entry.id] ?? const <PostingModel>[];
      final smsDraft = smsDraftByEntryId[entry.id];
      final isSmsSplit = smsDraft != null &&
          smsDraft.approvedEntryIds != null &&
          smsDraft.approvedEntryIds!.length > 1;
      final economicGroupId =
          smsDraft != null ? 'sms:${smsDraft.id}' : 'entry:${entry.id}';

      economicGroupEntryIds
          .putIfAbsent(economicGroupId, () => <String>[])
          .add(entry.id);

      final legacyId = entry.legacySourceTxId?.trim();
      final mirrorTx =
          legacyId != null && legacyId.isNotEmpty ? mirrorById[legacyId] : null;
      if (mirrorTx != null) {
        matchedMirrorIds.add(mirrorTx.id);
      }

      // 1. Voided entries are never eligible for active training.
      if (entry.isVoided) {
        excludedItems.add(
          ExcludedLedgerItem(
            entryId: entry.id,
            economicGroupId: economicGroupId,
            occurrenceDateIso: entry.occurrenceDate,
            reason: FinanceExtractionExclusionReason.voidedEntry,
            detail: 'Voided journal entry excluded from training.',
          ),
        );
        continue;
      }

      // 2. Superseded original entries in a correction chain are excluded so
      //    only the replacement entry represents the economic event.
      if (supersededEntryIds.contains(entry.id)) {
        excludedItems.add(
          ExcludedLedgerItem(
            entryId: entry.id,
            economicGroupId: economicGroupId,
            occurrenceDateIso: entry.occurrenceDate,
            reason: FinanceExtractionExclusionReason.supersededByCorrection,
            detail:
                'Original entry superseded by a newer correctedFromEntryId chain entry.',
          ),
        );
        continue;
      }

      // 3. Opening balances are equity setup, not spending/income habits.
      if (_isOpeningBalanceEntry(entry, entryPostings, accountById)) {
        excludedItems.add(
          ExcludedLedgerItem(
            entryId: entry.id,
            economicGroupId: economicGroupId,
            occurrenceDateIso: entry.occurrenceDate,
            reason: FinanceExtractionExclusionReason.openingBalance,
            detail: 'Opening balance entry excluded from category training.',
          ),
        );
        continue;
      }

      // 4. Refunds adjust prior expenses rather than representing new expenses.
      if (DoubleEntryEngine.isRefundEntry(entry)) {
        excludedItems.add(
          ExcludedLedgerItem(
            entryId: entry.id,
            economicGroupId: economicGroupId,
            occurrenceDateIso: entry.occurrenceDate,
            reason: FinanceExtractionExclusionReason
                .refundExcludedFromOrdinaryExpense,
            detail:
                'Expense refund entry excluded from ordinary category training.',
          ),
        );
        continue;
      }

      // 5. Enforce ETB currency isolation for first-release training safety.
      final currencyCls = DoubleEntryEngine.classifyEntryCurrency(
        entry: entry,
        entryPostings: entryPostings,
        accountById: accountById,
        debts: debts,
        allocations: allocations,
        allEntries: entries,
        allPostings: postings,
      );
      if (!currencyCls.isEligibleEtb) {
        excludedItems.add(
          ExcludedLedgerItem(
            entryId: entry.id,
            economicGroupId: economicGroupId,
            occurrenceDateIso: entry.occurrenceDate,
            reason: FinanceExtractionExclusionReason.nonEtbOrUnverifiedCurrency,
            detail:
                'Non-ETB or unverified currency entry excluded from ETB training.',
          ),
        );
        continue;
      }

      // 6. Explicitly exclude non-ordinary-expense/income entry types while
      //    still recording attached fee postings as excluded fee lines.
      if (entry.entryType == EntryType.transfer) {
        _recordFeeExclusions(
          entry: entry,
          entryPostings: entryPostings,
          economicGroupId: economicGroupId,
          excludedItems: excludedItems,
        );
        excludedItems.add(
          ExcludedLedgerItem(
            entryId: entry.id,
            economicGroupId: economicGroupId,
            occurrenceDateIso: entry.occurrenceDate,
            reason: FinanceExtractionExclusionReason.transferNotOrdinaryExpense,
            detail:
                'Own-account transfer excluded from ordinary expense/income category training.',
          ),
        );
        continue;
      }
      if (entry.entryType == EntryType.debtIssuance) {
        _recordFeeExclusions(
          entry: entry,
          entryPostings: entryPostings,
          economicGroupId: economicGroupId,
          excludedItems: excludedItems,
        );
        excludedItems.add(
          ExcludedLedgerItem(
            entryId: entry.id,
            economicGroupId: economicGroupId,
            occurrenceDateIso: entry.occurrenceDate,
            reason:
                FinanceExtractionExclusionReason.debtIssuanceNotOrdinaryExpense,
            detail:
                'Lending/borrowing issuance excluded from ordinary expense/income category training.',
          ),
        );
        continue;
      }
      if (entry.entryType == EntryType.settlement) {
        _recordFeeExclusions(
          entry: entry,
          entryPostings: entryPostings,
          economicGroupId: economicGroupId,
          excludedItems: excludedItems,
        );
        excludedItems.add(
          ExcludedLedgerItem(
            entryId: entry.id,
            economicGroupId: economicGroupId,
            occurrenceDateIso: entry.occurrenceDate,
            reason:
                FinanceExtractionExclusionReason.settlementNotOrdinaryExpense,
            detail:
                'Debt repayment/collection excluded from ordinary expense/income category training.',
          ),
        );
        continue;
      }
      if (entry.entryType == EntryType.adjustment ||
          entry.entryType == EntryType.writeOff) {
        excludedItems.add(
          ExcludedLedgerItem(
            entryId: entry.id,
            economicGroupId: economicGroupId,
            occurrenceDateIso: entry.occurrenceDate,
            reason:
                FinanceExtractionExclusionReason.adjustmentOrWriteOffExcluded,
            detail:
                'Adjustment or write-off entry excluded from category training.',
          ),
        );
        continue;
      }

      // 7. Standard & manual splitExpense entries: emit strictly per non-fee
      //    nominal posting line (never duplicating parent total + child lines).
      final sourceAccountSubType = _resolveSourceAccountSubType(
        entryPostings,
        accountById,
      );
      final dayOfWeek = _weekdayFromIso(entry.occurrenceDate);
      final optionalDebt = debtByOriginEntryId[entry.id];
      final hasNonFeeNominalLine = entryPostings.any(
        (p) =>
            _isNominalExpenseDebit(p, accountById) &&
            !_isFeePosting(p, hasSiblingNominal: true),
      );

      var emittedForEntry = 0;
      var sawFeeOnlyForEntry = false;

      for (final posting in entryPostings) {
        if (_isReceivableOrPayablePosting(posting, accountById)) {
          // Manual split receivable shares belong to debt tracking, never to
          // category expense training (and never carry transaction fees).
          excludedItems.add(
            ExcludedLedgerItem(
              entryId: entry.id,
              postingId: posting.id,
              economicGroupId: economicGroupId,
              occurrenceDateIso: entry.occurrenceDate,
              reason: FinanceExtractionExclusionReason
                  .debtIssuanceNotOrdinaryExpense,
              detail:
                  'Receivable/payable split line excluded from ordinary category training.',
            ),
          );
          continue;
        }

        final isNominalExpense = _isNominalExpenseDebit(posting, accountById);
        final isNominalIncome = _isNominalIncomeCredit(posting, accountById);
        if (!isNominalExpense && !isNominalIncome) continue;

        if (_isFeePosting(posting, hasSiblingNominal: hasNonFeeNominalLine)) {
          sawFeeOnlyForEntry = true;
          excludedItems.add(
            ExcludedLedgerItem(
              entryId: entry.id,
              postingId: posting.id,
              economicGroupId: economicGroupId,
              occurrenceDateIso: entry.occurrenceDate,
              reason: FinanceExtractionExclusionReason.feePostingExcluded,
              detail:
                  'Transaction fee posting excluded so fees never bias merchant categories or party debts.',
            ),
          );
          continue;
        }

        final labelId = posting.categoryId?.trim();
        if (labelId == null || labelId.isEmpty) {
          excludedItems.add(
            ExcludedLedgerItem(
              entryId: entry.id,
              postingId: posting.id,
              economicGroupId: economicGroupId,
              occurrenceDateIso: entry.occurrenceDate,
              reason: FinanceExtractionExclusionReason.missingCategoryLabel,
              detail: 'Nominal posting has no categoryId label.',
            ),
          );
          continue;
        }

        final direction = isNominalExpense ? 'outgoing' : 'incoming';
        final sourceKind = entry.entryType == EntryType.splitExpense
            ? FinanceCanonicalRecordKind.manualSplitExpenseLine.wireValue
            : isSmsSplit
                ? FinanceCanonicalRecordKind.smsSplitExpenseLine.wireValue
                : isNominalExpense
                    ? FinanceCanonicalRecordKind.standardExpense.wireValue
                    : FinanceCanonicalRecordKind.standardIncome.wireValue;

        // Combine only safe non-raw descriptive signals (never full rawSmsText).
        final postingNote = posting.note?.trim();
        final mirrorPayee = mirrorTx?.payee?.trim();
        final draftCounterparty = smsDraft?.counterpartyName?.trim();
        final debtDescription = optionalDebt?.description?.trim();
        final textParts = <String>[
          entry.description,
          if (postingNote != null &&
              postingNote.isNotEmpty &&
              !_systemPostingNotes.contains(postingNote))
            postingNote,
          if (mirrorPayee != null && mirrorPayee.isNotEmpty) mirrorPayee,
          if (draftCounterparty != null && draftCounterparty.isNotEmpty)
            draftCounterparty,
          if (debtDescription != null && debtDescription.isNotEmpty)
            debtDescription,
        ];

        final featureVector = tokenizer.extractFeatureVector(
          text: textParts.join(' '),
          amountCents: posting.amountCents,
          provider: smsDraft?.provider.dbValue ?? 'manual',
          direction: direction,
          dayOfWeek: dayOfWeek,
          accountSubType: sourceAccountSubType,
        );

        trainingRecords.add(
          CanonicalTrainingRecord(
            economicGroupId: economicGroupId,
            recordId: 'posting:${posting.id}',
            domain: LearningDomain.finance,
            labelId: labelId,
            occurrenceDateIso: entry.occurrenceDate,
            createdAtUtc: entry.createdAt,
            amountCents: posting.amountCents,
            direction: direction,
            isFeeExcluded: false,
            isVoidedOrSuperseded: false,
            correctedFromRecordId: entry.correctedFromEntryId,
            sourceKind: sourceKind,
            featureVector: featureVector,
            epistemicState: LearningEpistemicState.confirmedHistorical,
          ),
        );
        emittedForEntry++;
      }

      if (emittedForEntry == 0 && !sawFeeOnlyForEntry) {
        final hasMissingLabel = excludedItems.any(
          (item) =>
              item.entryId == entry.id &&
              (item.reason ==
                      FinanceExtractionExclusionReason.missingCategoryLabel ||
                  item.reason ==
                      FinanceExtractionExclusionReason
                          .debtIssuanceNotOrdinaryExpense),
        );
        if (!hasMissingLabel) {
          excludedItems.add(
            ExcludedLedgerItem(
              entryId: entry.id,
              economicGroupId: economicGroupId,
              occurrenceDateIso: entry.occurrenceDate,
              reason: FinanceExtractionExclusionReason.ambiguousEntryStructure,
              detail:
                  'Entry yielded no eligible nominal expense or income posting lines.',
            ),
          );
        }
      }
    }

    final unmatchedMirrorCount = legacyMirrorTransactions
        .where((tx) => !matchedMirrorIds.contains(tx.id))
        .length;

    return FinanceCanonicalExtractionResult(
      trainingRecords: trainingRecords,
      excludedItems: excludedItems,
      economicGroupEntryIds: economicGroupEntryIds,
      ignoredMirrorRecordCount: matchedMirrorIds.length,
      unmatchedMirrorRecordCount: unmatchedMirrorCount,
    );
  }

  static bool _isOpeningBalanceEntry(
    JournalEntryModel entry,
    List<PostingModel> entryPostings,
    Map<String, AccountModel> accountById,
  ) {
    if (entry.legacySourceTxId?.startsWith('open:') ?? false) return true;
    for (final p in entryPostings) {
      if (p.accountId == SystemControlAccounts.equity) return true;
      final acc = accountById[p.accountId];
      if (acc != null && acc.subType == AccountSubType.openingEquity) {
        return true;
      }
    }
    return false;
  }

  static bool _isFeePosting(
    PostingModel posting, {
    required bool hasSiblingNominal,
  }) {
    if (DoubleEntryEngine.isExpenseFeePosting(posting)) return true;
    if (hasSiblingNominal &&
        posting.categoryId == SystemControlAccounts.feeCategoryId) {
      return true;
    }
    return false;
  }

  static void _recordFeeExclusions({
    required JournalEntryModel entry,
    required List<PostingModel> entryPostings,
    required String economicGroupId,
    required List<ExcludedLedgerItem> excludedItems,
  }) {
    for (final p in entryPostings) {
      if (DoubleEntryEngine.isExpenseFeePosting(p) ||
          p.categoryId == SystemControlAccounts.feeCategoryId) {
        excludedItems.add(
          ExcludedLedgerItem(
            entryId: entry.id,
            postingId: p.id,
            economicGroupId: economicGroupId,
            occurrenceDateIso: entry.occurrenceDate,
            reason: FinanceExtractionExclusionReason.feePostingExcluded,
            detail:
                'Attached transaction fee kept separate from transfer/debt/settlement principal.',
          ),
        );
      }
    }
  }

  static bool _isNominalExpenseDebit(
    PostingModel posting,
    Map<String, AccountModel> accountById,
  ) {
    if (posting.direction != PostingDirection.debit) return false;
    if (posting.accountId == SystemControlAccounts.expense) return true;
    final acc = accountById[posting.accountId];
    return acc != null && acc.subType == AccountSubType.nominalExpense;
  }

  static bool _isNominalIncomeCredit(
    PostingModel posting,
    Map<String, AccountModel> accountById,
  ) {
    if (posting.direction != PostingDirection.credit) return false;
    if (posting.accountId == SystemControlAccounts.income) return true;
    final acc = accountById[posting.accountId];
    return acc != null && acc.subType == AccountSubType.nominalIncome;
  }

  static bool _isReceivableOrPayablePosting(
    PostingModel posting,
    Map<String, AccountModel> accountById,
  ) {
    if (posting.accountId == SystemControlAccounts.receivable ||
        posting.accountId == SystemControlAccounts.payable) {
      return true;
    }
    final acc = accountById[posting.accountId];
    if (acc == null) return false;
    return acc.subType == AccountSubType.receivable ||
        acc.subType == AccountSubType.payable;
  }

  static String? _resolveSourceAccountSubType(
    List<PostingModel> entryPostings,
    Map<String, AccountModel> accountById,
  ) {
    for (final p in entryPostings) {
      final acc = accountById[p.accountId];
      if (acc != null && !acc.isSystem && !acc.subType.isSystemControl) {
        return acc.subType.dbValue;
      }
    }
    return null;
  }

  static int? _weekdayFromIso(String dateIso) {
    final parts = dateIso.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime.utc(y, m, d).weekday;
  }
}
