import 'double_entry_engine.dart';
import 'finance_sms_models.dart';
import 'finance_sms_parsers.dart';

/// Pure domain Stage 4 reconciliation & SMS draft clarity helpers.
///
/// Zero Flutter widget or Drift SQLite imports.
/// Never mutates ledger state or assumes SMS balances match ledger balances.
class AccountReconciliationSummary {
  final String accountId;
  final String accountName;
  final int recordedBalanceCents;
  final int? reportedBalanceCents;
  final int? differenceCents;
  final bool isDiscrepancy;
  final String? latestDraftId;
  final SmsDraftStatus? latestDraftStatus;
  final String? latestReportedAtLabel;
  final String? latestProviderLabel;
  final int pendingDraftCountForAccount;

  const AccountReconciliationSummary({
    required this.accountId,
    required this.accountName,
    required this.recordedBalanceCents,
    this.reportedBalanceCents,
    this.differenceCents,
    required this.isDiscrepancy,
    this.latestDraftId,
    this.latestDraftStatus,
    this.latestReportedAtLabel,
    this.latestProviderLabel,
    required this.pendingDraftCountForAccount,
  });
}

enum SmsDraftReviewSeverity {
  ready,
  info,
  actionRequired,
  warning,
  duplicateOrPair,
}

class SmsDraftReviewIssueSummary {
  final bool isUncertain;
  final bool canQuickApprove;
  final bool missingAccount;
  final bool missingDestination;
  final bool missingPerson;
  final bool missingDebt;
  final bool debtOverpayment;
  final bool uncertainTypeOrDirection;
  final bool amountMismatch;
  final bool estimatedDate;
  final bool nonLedgerNotice;
  final String? possiblePairOrDuplicateTitle;
  final bool isMatchedApprovedTransferCounterpart;
  final String? linkedApprovedDraftId;
  final String? linkedApprovedEntryId;
  final List<String> warnings;
  final SmsDraftReviewSeverity severity;
  final bool shouldAutoExpandEdit;
  final bool awaitingCounterpartMatch;
  final bool hasUncertainTransferCandidate;
  final String? uncertaintyReason;

  const SmsDraftReviewIssueSummary({
    required this.isUncertain,
    required this.canQuickApprove,
    required this.missingAccount,
    required this.missingDestination,
    this.missingPerson = false,
    this.missingDebt = false,
    this.debtOverpayment = false,
    required this.uncertainTypeOrDirection,
    required this.amountMismatch,
    required this.estimatedDate,
    required this.nonLedgerNotice,
    this.possiblePairOrDuplicateTitle,
    this.isMatchedApprovedTransferCounterpart = false,
    this.linkedApprovedDraftId,
    this.linkedApprovedEntryId,
    required this.warnings,
    required this.severity,
    this.shouldAutoExpandEdit = false,
    this.awaitingCounterpartMatch = false,
    this.hasUncertainTransferCandidate = false,
    this.uncertaintyReason,
  });
}

class MatchedApprovedTransferCounterpart {
  final FinanceSmsDraftModel approvedDraft;
  final String approvedEntryId;
  final String? sourceAccountId;
  final String? destinationAccountId;

  const MatchedApprovedTransferCounterpart({
    required this.approvedDraft,
    required this.approvedEntryId,
    this.sourceAccountId,
    this.destinationAccountId,
  });
}

class MatchedPendingTransferPair {
  final FinanceSmsDraftModel primaryDraft;
  final FinanceSmsDraftModel counterpartDraft;
  final String? sourceAccountId;
  final String? destinationAccountId;
  final Duration matchWindow;
  final int? matchedTimeDeltaSeconds;
  final String matchTimestampBasis;
  final bool usedReceiptTimestampFallback;
  final bool hasSharedTransactionReference;
  final String matchExplanation;

  const MatchedPendingTransferPair({
    required this.primaryDraft,
    required this.counterpartDraft,
    this.sourceAccountId,
    this.destinationAccountId,
    this.matchWindow =
        FinanceReconciliationHelper.defaultPendingTransferMatchWindow,
    this.matchedTimeDeltaSeconds,
    this.matchTimestampBasis = 'event',
    this.usedReceiptTimestampFallback = false,
    this.hasSharedTransactionReference = false,
    this.matchExplanation = 'Matched within 15 min',
  });
}

typedef SmsDraftEditOverride = ({
  SmsSuggestedTransactionType? finalType,
  String? accountId,
  String? destinationAccountId,
});

typedef MatchedPendingTransferPairsResult = ({
  List<MatchedPendingTransferPair> pairs,
  Set<String> pairedDraftIds,
});

typedef PendingSmsReviewPartition = ({
  MatchedPendingTransferPairsResult matchedPairs,
  Map<String, MatchedApprovedTransferCounterpart> linkedByDraftId,
  List<FinanceSmsDraftModel> linkedDrafts,
  List<FinanceSmsDraftModel> pendingSingles,
  int needsReviewCount,
});

class FinanceReconciliationHelper {
  /// Default time window for pairing two pending SMS messages belonging to one
  /// own-account transfer (15 minutes, within the 10–20 minute arrival range).
  static const Duration defaultPendingTransferMatchWindow =
      Duration(minutes: 15);

  /// Wider guard window used only to block duplicate posting against an
  /// already-approved transfer entry.
  static const Duration approvedTransferDuplicateGuardWindow =
      Duration(hours: 48);

  /// Maximum allowed gap between a message's own event and receipt timestamps
  /// when relying on receipt-to-receipt fallback for a missing-timestamp leg.
  static const Duration _maxSingleReceiptLagForFallback = Duration(minutes: 30);

  static DateTime _draftSortTimestamp(FinanceSmsDraftModel draft) {
    return (draft.transactionTimestampUtc ?? draft.receivedAtUtc).toUtc();
  }

  static bool _areDraftsWithin48Hours(
    FinanceSmsDraftModel a,
    FinanceSmsDraftModel b,
  ) {
    final diff =
        _draftSortTimestamp(a).difference(_draftSortTimestamp(b)).abs();
    return diff <= approvedTransferDuplicateGuardWindow;
  }

  static String _formatDeltaShort(int seconds) {
    final absSec = seconds.abs();
    if (absSec < 60) return '${absSec}s';
    final mins = absSec ~/ 60;
    final remSec = absSec % 60;
    if (remSec == 0) return '${mins}m';
    return '${mins}m ${remSec}s';
  }

  static bool _hasMatchingTransactionReference(
    FinanceSmsDraftModel a,
    FinanceSmsDraftModel b,
  ) {
    final refA = a.transactionReference?.trim().toLowerCase();
    final refB = b.transactionReference?.trim().toLowerCase();
    return refA != null && refA.isNotEmpty && refB != null && refA == refB;
  }

  static bool _isOwnedVerifiedEtbAccount(
    String? accountId,
    List<AccountModel> accounts,
  ) {
    final trimmed = accountId?.trim();
    if (trimmed == null || trimmed.isEmpty) return false;
    if (accounts.isEmpty) return false;
    for (final acc in accounts) {
      if (acc.id == trimmed) {
        return DoubleEntryEngine.isActiveVerifiedEtbAccount(acc);
      }
    }
    return false;
  }

  static ({
    bool withinWindow,
    int? deltaSeconds,
    String basis,
    bool usedReceiptFallback,
    String? rejectionReason,
  }) _evaluateTransferTimeWindow(
    FinanceSmsDraftModel outDraft,
    FinanceSmsDraftModel inDraft,
    Duration matchWindow,
  ) {
    final outEvent = outDraft.transactionTimestampUtc?.toUtc();
    final inEvent = inDraft.transactionTimestampUtc?.toUtc();
    final outRecv = outDraft.receivedAtUtc.toUtc();
    final inRecv = inDraft.receivedAtUtc.toUtc();

    if (outEvent != null && inEvent != null) {
      final delta = outEvent.difference(inEvent).abs();
      return (
        withinWindow: delta <= matchWindow,
        deltaSeconds: delta.inSeconds,
        basis: 'event',
        usedReceiptFallback: false,
        rejectionReason: delta <= matchWindow ? null : 'outside_window',
      );
    }

    if (outEvent == null && inEvent == null) {
      if (outDraft.isDateEstimated || inDraft.isDateEstimated) {
        return (
          withinWindow: false,
          deltaSeconds: outRecv.difference(inRecv).abs().inSeconds,
          basis: 'receipt_fallback',
          usedReceiptFallback: true,
          rejectionReason: 'estimated_timestamp',
        );
      }
      final delta = outRecv.difference(inRecv).abs();
      return (
        withinWindow: delta <= matchWindow,
        deltaSeconds: delta.inSeconds,
        basis: 'receipt_fallback',
        usedReceiptFallback: true,
        rejectionReason: delta <= matchWindow ? null : 'outside_window',
      );
    }

    final missing = outEvent == null ? outDraft : inDraft;
    final present = outEvent == null ? inDraft : outDraft;
    final presentEvent = present.transactionTimestampUtc!.toUtc();
    final presentRecv = present.receivedAtUtc.toUtc();
    final missingRecv = missing.receivedAtUtc.toUtc();

    if (missing.isDateEstimated) {
      return (
        withinWindow: false,
        deltaSeconds: missingRecv.difference(presentEvent).abs().inSeconds,
        basis: 'mixed_receipt_to_event',
        usedReceiptFallback: true,
        rejectionReason: 'estimated_timestamp',
      );
    }

    final deltaToEvent = missingRecv.difference(presentEvent).abs();
    if (deltaToEvent <= matchWindow) {
      return (
        withinWindow: true,
        deltaSeconds: deltaToEvent.inSeconds,
        basis: 'mixed_receipt_to_event',
        usedReceiptFallback: true,
        rejectionReason: null,
      );
    }

    final deltaRecvToRecv = missingRecv.difference(presentRecv).abs();
    final presentLag = presentRecv.difference(presentEvent).abs();
    if (deltaRecvToRecv <= matchWindow &&
        presentLag <= _maxSingleReceiptLagForFallback) {
      return (
        withinWindow: true,
        deltaSeconds: deltaRecvToRecv.inSeconds,
        basis: 'mixed_receipt_to_receipt',
        usedReceiptFallback: true,
        rejectionReason: null,
      );
    }

    return (
      withinWindow: false,
      deltaSeconds: deltaToEvent.inSeconds,
      basis: 'mixed_receipt_to_event',
      usedReceiptFallback: true,
      rejectionReason: presentLag > _maxSingleReceiptLagForFallback
          ? 'inconsistent_timestamp'
          : 'outside_window',
    );
  }

  static String _buildMatchExplanation({
    required Duration matchWindow,
    required int? deltaSeconds,
    required bool usedReceiptFallback,
    required bool hasSharedRef,
  }) {
    final mins = matchWindow.inMinutes;
    final base = 'Matched within $mins min';
    if (hasSharedRef) {
      return '$base · shared ref';
    }
    if (usedReceiptFallback) {
      if (deltaSeconds != null) {
        return '$base · receipt time (${_formatDeltaShort(deltaSeconds)} apart)';
      }
      return '$base · receipt time fallback';
    }
    if (deltaSeconds != null) {
      return '$base · ${_formatDeltaShort(deltaSeconds)} apart';
    }
    return base;
  }

  static bool _textMentionsCrossProvider({
    required FinanceSmsDraftModel outDraft,
    required FinanceSmsDraftModel inDraft,
  }) {
    if (outDraft.provider == inDraft.provider) return false;
    final outCp =
        '${outDraft.counterpartyName ?? ''} ${outDraft.counterpartyHint ?? ''}';
    final inCp =
        '${inDraft.counterpartyName ?? ''} ${inDraft.counterpartyHint ?? ''}';
    return FinanceSmsParsers.textMentionsProviderInstitution(
          outCp,
          inDraft.provider,
        ) ||
        FinanceSmsParsers.textMentionsProviderInstitution(
          inCp,
          outDraft.provider,
        );
  }

  static bool _matchesAccount(
    FinanceSmsDraftModel draft,
    AccountModel account,
  ) {
    if (draft.suggestedAccountId == account.id) return true;
    if (draft.suggestedAccountId != null &&
        draft.suggestedAccountId!.trim().isNotEmpty) {
      return false;
    }
    final hint = draft.accountHint?.trim().toLowerCase();
    if (hint == null || hint.isEmpty) return false;
    return account.name.trim().toLowerCase().contains(hint);
  }

  /// Resolves initial primary/source account strictly from unambiguous draft
  /// association. NEVER falls back silently to `eligibleAccounts.first`.
  static String? resolveSafeDraftAccountSelection(
    FinanceSmsDraftModel draft,
    List<AccountModel> eligibleAccounts,
  ) {
    final suggested = draft.suggestedAccountId;
    if (suggested == null || suggested.trim().isEmpty) return null;
    return eligibleAccounts.any((a) => a.id == suggested) ? suggested : null;
  }

  /// Resolves initial transfer destination strictly from saved review edit or
  /// unambiguous provider/account cue; never picks an arbitrary fallback account
  /// and never matches source.
  static String? resolveSafeTransferDestinationSelection({
    required FinanceSmsDraftModel draft,
    required String? sourceAccountId,
    required List<AccountModel> accounts,
    required List<AccountModel> transferableAccounts,
  }) {
    bool isValidDest(String? id) {
      if (id == null || id.trim().isEmpty) return false;
      if (id == sourceAccountId) return false;
      return transferableAccounts.any((a) => a.id == id);
    }

    if (isValidDest(draft.reviewedDestinationAccountId)) {
      return draft.reviewedDestinationAccountId;
    }
    final suggested = FinanceSmsParsers.suggestTransferDestinationAccount(
      draft.copyWith(
        suggestedAccountId: sourceAccountId,
        clearSuggestedAccountId:
            sourceAccountId == null || sourceAccountId.trim().isEmpty,
      ),
      accounts,
    );
    return isValidDest(suggested) ? suggested : null;
  }

  /// Updates transfer destination cleanly when source account changes, clearing
  /// any invalid self-transfer collision instead of keeping a stale/hidden value.
  static String? resolveTransferDestinationOnSourceChange({
    required FinanceSmsDraftModel draft,
    required String? nextSourceAccountId,
    required String? currentDestinationAccountId,
    required List<AccountModel> accounts,
    required List<AccountModel> transferableAccounts,
  }) {
    bool isValidDest(String? id) {
      if (id == null || id.trim().isEmpty) return false;
      if (id == nextSourceAccountId) return false;
      return transferableAccounts.any((a) => a.id == id);
    }

    if (isValidDest(currentDestinationAccountId)) {
      return currentDestinationAccountId;
    }
    final suggested = FinanceSmsParsers.suggestTransferDestinationAccount(
      draft.copyWith(
        suggestedAccountId: nextSourceAccountId,
        clearSuggestedAccountId:
            nextSourceAccountId == null || nextSourceAccountId.trim().isEmpty,
      ),
      accounts,
    );
    return isValidDest(suggested) ? suggested : null;
  }

  static bool _hasExplicitProviderOrAccountCorrespondence({
    required FinanceSmsDraftModel outDraft,
    required FinanceSmsDraftModel inDraft,
    required SmsSuggestedTransactionType outEffectiveType,
    required String? outSrcId,
    required String? outDstId,
    required String? inAccId,
    required List<AccountModel> accounts,
    bool requireBothAccountsVerified = false,
  }) {
    if (outSrcId != null &&
        inAccId != null &&
        outSrcId.isNotEmpty &&
        outSrcId == inAccId) {
      return false;
    }

    if (requireBothAccountsVerified) {
      if (!_isOwnedVerifiedEtbAccount(outSrcId, accounts) ||
          !_isOwnedVerifiedEtbAccount(inAccId, accounts)) {
        return false;
      }
      if (outSrcId == inAccId) return false;
    }

    if (outEffectiveType == SmsSuggestedTransactionType.transfer &&
        outDstId != null &&
        outDstId.isNotEmpty) {
      if (inAccId != null && inAccId.isNotEmpty) {
        return outDstId == inAccId;
      }
      return !requireBothAccountsVerified &&
          outDraft.provider != inDraft.provider;
    }

    final suggestedDestFromOut =
        FinanceSmsParsers.suggestTransferDestinationAccount(
      outDraft.copyWith(
        suggestedAccountId: outSrcId,
        clearSuggestedAccountId: outSrcId == null || outSrcId.trim().isEmpty,
      ),
      accounts,
    );
    if (suggestedDestFromOut != null &&
        inAccId != null &&
        suggestedDestFromOut == inAccId) {
      return true;
    }

    final suggestedSourceFromIn =
        FinanceSmsParsers.suggestTransferDestinationAccount(
      inDraft.copyWith(
        suggestedAccountId: inAccId,
        clearSuggestedAccountId: inAccId == null || inAccId.trim().isEmpty,
      ),
      accounts,
    );
    if (suggestedSourceFromIn != null &&
        outSrcId != null &&
        suggestedSourceFromIn == outSrcId) {
      return true;
    }

    if (outDraft.provider != inDraft.provider &&
        outSrcId != null &&
        outSrcId.isNotEmpty &&
        inAccId != null &&
        inAccId.isNotEmpty &&
        outSrcId != inAccId) {
      if (outEffectiveType == SmsSuggestedTransactionType.transfer ||
          outDraft.suggestedType == SmsSuggestedTransactionType.transfer) {
        return true;
      }
      if (_hasMatchingTransactionReference(outDraft, inDraft)) {
        return true;
      }
      if (_textMentionsCrossProvider(outDraft: outDraft, inDraft: inDraft)) {
        return true;
      }
    }

    return false;
  }

  /// Groups genuinely matched pending transfer pairs 1-to-1 within [matchWindow]
  /// (default 15 minutes) without grouping unrelated equal-amount
  /// expenses/incomes, unconfirmed ownership pairs, or ambiguous multi-candidate
  /// matches. Supports either SMS arrival order.
  static MatchedPendingTransferPairsResult buildMatchedPendingTransferPairs({
    required List<FinanceSmsDraftModel> drafts,
    required List<AccountModel> accounts,
    Map<String, SmsDraftEditOverride> editOverrides = const {},
    Map<String, SmsApprovalClassification> classificationOverrides = const {},
    Duration matchWindow = defaultPendingTransferMatchWindow,
  }) {
    SmsApprovalClassification effectiveClassOf(FinanceSmsDraftModel d) {
      final clsOv = classificationOverrides[d.id];
      if (clsOv != null && clsOv != SmsApprovalClassification.unknown) {
        return clsOv;
      }
      final typeOv = editOverrides[d.id]?.finalType;
      if (typeOv != null && typeOv != SmsSuggestedTransactionType.unknown) {
        return SmsApprovalClassification.fromSuggestedType(typeOv);
      }
      return d.effectiveClassification;
    }

    final pendingEligible = drafts
        .where(
          (d) =>
              d.status == SmsDraftStatus.needsReview &&
              !d.isNonLedgerNotice &&
              d.effectivePrincipalCents > 0 &&
              !effectiveClassOf(d).isDebtClassification,
        )
        .toList(growable: false);
    final outgoing = pendingEligible
        .where((d) => d.direction == SmsDirection.outgoing)
        .toList(growable: false);
    final incoming = pendingEligible
        .where((d) => d.direction == SmsDirection.incoming)
        .toList(growable: false);

    SmsSuggestedTransactionType effectiveTypeOf(FinanceSmsDraftModel d) =>
        editOverrides[d.id]?.finalType ??
        d.effectiveClassification.baseSuggestedType;

    String? effectiveAccountOf(FinanceSmsDraftModel d) {
      final ov = editOverrides[d.id];
      if (ov != null && ov.accountId != null) {
        final trimmed = ov.accountId!.trim();
        return trimmed.isEmpty ? null : trimmed;
      }
      return d.suggestedAccountId;
    }

    String? effectiveDestOf(FinanceSmsDraftModel d) {
      final ov = editOverrides[d.id];
      if (ov != null && ov.destinationAccountId != null) {
        final trimmed = ov.destinationAccountId!.trim();
        return trimmed.isEmpty ? null : trimmed;
      }
      return d.reviewedDestinationAccountId;
    }

    final candidatesForOut = <String, List<FinanceSmsDraftModel>>{};
    final candidatesForIn = <String, List<FinanceSmsDraftModel>>{};
    final timeEvalByPair = <String,
        ({
      bool withinWindow,
      int? deltaSeconds,
      String basis,
      bool usedReceiptFallback,
      String? rejectionReason,
    })>{};

    for (final outDraft in outgoing) {
      final outType = effectiveTypeOf(outDraft);
      final outSrcId = effectiveAccountOf(outDraft);
      final outDstId = effectiveDestOf(outDraft);
      for (final inDraft in incoming) {
        if (outDraft.id == inDraft.id) continue;
        if (outDraft.effectivePrincipalCents !=
            inDraft.effectivePrincipalCents) {
          continue;
        }
        final timeEval =
            _evaluateTransferTimeWindow(outDraft, inDraft, matchWindow);
        if (!timeEval.withinWindow) continue;
        final inAccId = effectiveAccountOf(inDraft);
        if (!_hasExplicitProviderOrAccountCorrespondence(
          outDraft: outDraft,
          inDraft: inDraft,
          outEffectiveType: outType,
          outSrcId: outSrcId,
          outDstId: outDstId,
          inAccId: inAccId,
          accounts: accounts,
          requireBothAccountsVerified: true,
        )) {
          continue;
        }
        candidatesForOut.putIfAbsent(outDraft.id, () => []).add(inDraft);
        candidatesForIn.putIfAbsent(inDraft.id, () => []).add(outDraft);
        timeEvalByPair['${outDraft.id}|${inDraft.id}'] = timeEval;
      }
    }

    final pairs = <MatchedPendingTransferPair>[];
    final pairedDraftIds = <String>{};

    for (final outDraft in outgoing) {
      final inMatches = candidatesForOut[outDraft.id] ?? const [];
      if (inMatches.length != 1) continue;
      final inDraft = inMatches.first;
      final outMatches = candidatesForIn[inDraft.id] ?? const [];
      if (outMatches.length != 1) continue;
      if (pairedDraftIds.contains(outDraft.id) ||
          pairedDraftIds.contains(inDraft.id)) {
        continue;
      }

      final srcId = effectiveAccountOf(outDraft);
      final rawDestId =
          effectiveDestOf(outDraft) ?? effectiveAccountOf(inDraft);
      final destId =
          (rawDestId != null && rawDestId != srcId) ? rawDestId : null;
      final timeEval = timeEvalByPair['${outDraft.id}|${inDraft.id}']!;
      final hasSharedRef = _hasMatchingTransactionReference(outDraft, inDraft);

      pairedDraftIds.add(outDraft.id);
      pairedDraftIds.add(inDraft.id);
      pairs.add(
        MatchedPendingTransferPair(
          primaryDraft: outDraft,
          counterpartDraft: inDraft,
          sourceAccountId: srcId,
          destinationAccountId: destId,
          matchWindow: matchWindow,
          matchedTimeDeltaSeconds: timeEval.deltaSeconds,
          matchTimestampBasis: timeEval.basis,
          usedReceiptTimestampFallback: timeEval.usedReceiptFallback,
          hasSharedTransactionReference: hasSharedRef,
          matchExplanation: _buildMatchExplanation(
            matchWindow: matchWindow,
            deltaSeconds: timeEval.deltaSeconds,
            usedReceiptFallback: timeEval.usedReceiptFallback,
            hasSharedRef: hasSharedRef,
          ),
        ),
      );
    }

    return (
      pairs: List<MatchedPendingTransferPair>.unmodifiable(pairs),
      pairedDraftIds: Set<String>.unmodifiable(pairedDraftIds),
    );
  }

  /// Authoritative partition of actionable pending SMS review items used by
  /// Finance counts, the Transactions banner, and the canonical SMS Inbox.
  ///
  /// Excludes non-`needsReview` drafts (`approved`, `dismissed`,
  /// `unrecognized`), non-ledger notices (`isNonLedgerNotice`), and
  /// already-linked approved transfer counterparts. Counts each matched pending
  /// transfer pair as exactly one review item.
  static PendingSmsReviewPartition partitionPendingSmsReviewItems({
    required List<FinanceSmsDraftModel> drafts,
    required List<AccountModel> accounts,
    List<JournalEntryModel>? entries,
    List<PostingModel>? postings,
    Map<String, SmsDraftEditOverride> editOverrides = const {},
    Map<String, SmsApprovalClassification> classificationOverrides = const {},
    Duration matchWindow = defaultPendingTransferMatchWindow,
  }) {
    final matchedPairs = buildMatchedPendingTransferPairs(
      drafts: drafts,
      accounts: accounts,
      editOverrides: editOverrides,
      classificationOverrides: classificationOverrides,
      matchWindow: matchWindow,
    );

    final linkedByDraftId = <String, MatchedApprovedTransferCounterpart>{};
    final linkedDrafts = <FinanceSmsDraftModel>[];
    final pendingSingles = <FinanceSmsDraftModel>[];

    for (final d in drafts) {
      if (d.status != SmsDraftStatus.needsReview ||
          d.isNonLedgerNotice ||
          matchedPairs.pairedDraftIds.contains(d.id)) {
        continue;
      }
      final linked = findMatchedApprovedTransferCounterpart(
        draft: d,
        allDrafts: drafts,
        accounts: accounts,
        entries: entries,
        postings: postings,
      );
      if (linked != null) {
        linkedByDraftId[d.id] = linked;
        linkedDrafts.add(d);
      } else {
        pendingSingles.add(d);
      }
    }

    return (
      matchedPairs: matchedPairs,
      linkedByDraftId:
          Map<String, MatchedApprovedTransferCounterpart>.unmodifiable(
        linkedByDraftId,
      ),
      linkedDrafts: List<FinanceSmsDraftModel>.unmodifiable(linkedDrafts),
      pendingSingles: List<FinanceSmsDraftModel>.unmodifiable(pendingSingles),
      needsReviewCount: matchedPairs.pairs.length + pendingSingles.length,
    );
  }

  static List<AccountReconciliationSummary> buildAccountSummaries({
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    required List<FinanceSmsDraftModel> smsDrafts,
  }) {
    final activeEtb = accounts.where(
      (a) =>
          !a.isSystem &&
          !a.isArchived &&
          DoubleEntryEngine.isEtb(a.currencyCode),
    );

    return activeEtb.map((acc) {
      final recordedCents = DoubleEntryEngine.calculateAccountBalance(
        account: acc,
        postings: postings,
        entries: entries,
      );
      final matchingDrafts = smsDrafts
          .where(
            (d) =>
                d.status != SmsDraftStatus.dismissed && _matchesAccount(d, acc),
          )
          .toList();
      final pendingCount = matchingDrafts
          .where(
            (d) =>
                d.status == SmsDraftStatus.needsReview ||
                d.status == SmsDraftStatus.unrecognized,
          )
          .length;
      final withBalance = matchingDrafts
          .where((d) => d.reportedBalanceCents != null)
          .toList()
        ..sort(
          (a, b) => _draftSortTimestamp(b).compareTo(_draftSortTimestamp(a)),
        );

      if (withBalance.isEmpty) {
        return AccountReconciliationSummary(
          accountId: acc.id,
          accountName: acc.name,
          recordedBalanceCents: recordedCents,
          isDiscrepancy: false,
          pendingDraftCountForAccount: pendingCount,
        );
      }

      final latest = withBalance.first;
      final reported = latest.reportedBalanceCents!;
      final diff = reported - recordedCents;

      return AccountReconciliationSummary(
        accountId: acc.id,
        accountName: acc.name,
        recordedBalanceCents: recordedCents,
        reportedBalanceCents: reported,
        differenceCents: diff,
        isDiscrepancy: diff != 0,
        latestDraftId: latest.id,
        latestDraftStatus: latest.status,
        latestReportedAtLabel: latest.transactionDateIso ??
            latest.receivedAtUtc.toIso8601String().substring(0, 10),
        latestProviderLabel: latest.provider.displayName,
        pendingDraftCountForAccount: pendingCount,
      );
    }).toList();
  }

  static ({String? sourceAccountId, String? destinationAccountId})
      _extractTransferAccountsFromPostings(
    String entryId,
    List<PostingModel> postings,
  ) {
    String? srcId;
    String? dstId;
    for (final p in postings) {
      if (p.entryId != entryId) continue;
      if (dstId == null &&
          p.direction == PostingDirection.debit &&
          p.categoryId == null &&
          p.accountId != SystemControlAccounts.expense &&
          !p.id.endsWith('-dr-fee')) {
        dstId = p.accountId;
      } else if (srcId == null &&
          p.direction == PostingDirection.credit &&
          p.accountId != SystemControlAccounts.expense) {
        srcId = p.accountId;
      }
    }
    return (sourceAccountId: srcId, destinationAccountId: dstId);
  }

  /// Checks whether a pending (`needsReview`) SMS draft is the unapproved
  /// counterpart of an already-approved transfer draft within 48 hours.
  ///
  /// When [entries] is supplied, requires the linked transfer [JournalEntryModel]
  /// to exist and remain non-voided (`!isVoided` and `EntryType.transfer`).
  /// When [postings] is supplied, verifies actual transfer source/destination accounts.
  static MatchedApprovedTransferCounterpart?
      findMatchedApprovedTransferCounterpart({
    required FinanceSmsDraftModel draft,
    required List<FinanceSmsDraftModel> allDrafts,
    List<AccountModel> accounts = const [],
    List<JournalEntryModel>? entries,
    List<PostingModel>? postings,
    String? selectedAccountId,
  }) {
    if (draft.status != SmsDraftStatus.needsReview ||
        draft.isNonLedgerNotice ||
        draft.isDebtClassification ||
        draft.effectivePrincipalCents <= 0 ||
        (draft.direction != SmsDirection.incoming &&
            draft.direction != SmsDirection.outgoing)) {
      return null;
    }

    for (final other in allDrafts) {
      if (other.id == draft.id) continue;
      if (other.status != SmsDraftStatus.approved || other.isNonLedgerNotice) {
        continue;
      }
      if (other.suggestedType != SmsSuggestedTransactionType.transfer) continue;
      final otherEntryIds = other.allApprovedEntryIds;
      final approvedEntryId =
          otherEntryIds.isNotEmpty ? otherEntryIds.first : '';
      if (approvedEntryId.isEmpty) continue;
      if (other.effectivePrincipalCents != draft.effectivePrincipalCents) {
        continue;
      }
      if (!_areDraftsWithin48Hours(draft, other)) continue;

      final oppositeDirection = (other.direction == SmsDirection.outgoing &&
              draft.direction == SmsDirection.incoming) ||
          (other.direction == SmsDirection.incoming &&
              draft.direction == SmsDirection.outgoing);
      if (!oppositeDirection) continue;

      if (entries != null) {
        JournalEntryModel? linkedEntry;
        for (final e in entries) {
          if (e.id == approvedEntryId) {
            linkedEntry = e;
            break;
          }
        }
        if (linkedEntry == null ||
            linkedEntry.isVoided ||
            linkedEntry.entryType != EntryType.transfer) {
          continue;
        }
      }

      final postingAccounts = postings != null
          ? _extractTransferAccountsFromPostings(approvedEntryId, postings)
          : null;

      final candidateAccountIds = <String>{};
      final suggestedAcc = draft.suggestedAccountId?.trim();
      if (suggestedAcc != null && suggestedAcc.isNotEmpty) {
        candidateAccountIds.add(suggestedAcc);
      }
      final selectedAcc = selectedAccountId?.trim();
      if (selectedAcc != null && selectedAcc.isNotEmpty) {
        candidateAccountIds.add(selectedAcc);
      }

      bool matchesWithTargetAcc(String? targetAccId) {
        if (other.direction == SmsDirection.outgoing) {
          final srcId =
              postingAccounts?.sourceAccountId ?? other.suggestedAccountId;
          final dstId = postingAccounts?.destinationAccountId ??
              other.reviewedDestinationAccountId;
          if (srcId != null && targetAccId != null && srcId == targetAccId) {
            return false;
          }
          if (targetAccId == null && dstId != null && accounts.isNotEmpty) {
            for (final acc in accounts) {
              if (acc.id == dstId && acc.subType.isSavingsVault) {
                return false;
              }
            }
          }
          return _hasExplicitProviderOrAccountCorrespondence(
            outDraft: other,
            inDraft: draft,
            outEffectiveType: SmsSuggestedTransactionType.transfer,
            outSrcId: srcId,
            outDstId: dstId,
            inAccId: targetAccId,
            accounts: accounts,
          );
        }

        final srcId = postingAccounts?.sourceAccountId;
        final dstId =
            postingAccounts?.destinationAccountId ?? other.suggestedAccountId;
        if (dstId != null && targetAccId != null && dstId == targetAccId) {
          return false;
        }
        if (srcId != null && targetAccId != null) {
          return srcId == targetAccId;
        }
        return _hasExplicitProviderOrAccountCorrespondence(
          outDraft: draft,
          inDraft: other,
          outEffectiveType: SmsSuggestedTransactionType.transfer,
          outSrcId: targetAccId,
          outDstId: dstId,
          inAccId: other.suggestedAccountId,
          accounts: accounts,
        );
      }

      final matched = candidateAccountIds.isNotEmpty
          ? candidateAccountIds.any(matchesWithTargetAcc)
          : matchesWithTargetAcc(null);

      if (matched) {
        return MatchedApprovedTransferCounterpart(
          approvedDraft: other,
          approvedEntryId: approvedEntryId,
          sourceAccountId:
              postingAccounts?.sourceAccountId ?? other.suggestedAccountId,
          destinationAccountId: postingAccounts?.destinationAccountId ??
              other.reviewedDestinationAccountId,
        );
      }
    }

    return null;
  }

  static String _formatCents(int cents) {
    final whole = cents ~/ 100;
    final frac = (cents % 100).toString().padLeft(2, '0');
    return '$whole.$frac';
  }

  static SmsDraftReviewIssueSummary classifyDraftIssues({
    required FinanceSmsDraftModel draft,
    required List<FinanceSmsDraftModel> allDrafts,
    SmsSuggestedTransactionType? selectedType,
    SmsApprovalClassification? selectedClassification,
    String? selectedAccountId,
    String? selectedDestinationAccountId,
    String? selectedPartyId,
    String? selectedDebtId,
    bool hasMultiLoanAllocation = false,
    int? selectedPrincipalCentsOverride,
    List<AccountModel> accounts = const [],
    List<PartyModel> parties = const [],
    List<DebtModel> debts = const [],
    List<JournalEntryModel>? entries,
    List<PostingModel>? postings,
    DateTime? nowUtc,
    Duration transferMatchWindow = defaultPendingTransferMatchWindow,
  }) {
    final effectiveClassification = selectedClassification ??
        (selectedType != null
            ? SmsApprovalClassification.fromSuggestedType(selectedType)
            : draft.effectiveClassification);
    final effectiveType =
        selectedType ?? effectiveClassification.baseSuggestedType;
    final effectiveAccountId = selectedAccountId ?? draft.suggestedAccountId;
    final effectiveDestId = selectedDestinationAccountId;
    final effectivePartyId = (selectedPartyId ?? draft.reviewedPartyId)?.trim();
    final effectiveDebtId = (selectedDebtId ?? draft.reviewedDebtId)?.trim();
    final effectivePrincipal =
        selectedPrincipalCentsOverride ?? draft.effectivePrincipalCents;

    final warnings = <String>[];
    final nonLedgerNotice = draft.isNonLedgerNotice;
    final uncertainTypeOrDirection =
        effectiveClassification == SmsApprovalClassification.unknown ||
            draft.direction == SmsDirection.uncertain ||
            !effectiveClassification.isAllowedForDirection(draft.direction);
    final missingAccount = !nonLedgerNotice &&
        (effectiveAccountId == null || effectiveAccountId.trim().isEmpty);
    final missingDestination = !nonLedgerNotice &&
        effectiveClassification == SmsApprovalClassification.transfer &&
        (effectiveDestId == null ||
            effectiveDestId.trim().isEmpty ||
            effectiveDestId == effectiveAccountId);
    var missingPerson = false;
    if (!nonLedgerNotice && effectiveClassification.isNewDebtClassification) {
      if (effectivePartyId == null || effectivePartyId.isEmpty) {
        missingPerson = true;
      } else if (parties.isNotEmpty) {
        final hasActiveParty = parties.any(
          (p) => p.id == effectivePartyId && !p.isArchived,
        );
        if (!hasActiveParty) {
          missingPerson = true;
        }
      }
    }
    var missingDebt = false;
    var debtOverpayment = false;
    DebtModel? selectedDebtObj;
    if (!nonLedgerNotice &&
        effectiveClassification.isSettlementClassification) {
      if (hasMultiLoanAllocation &&
          effectivePartyId != null &&
          effectivePartyId.isNotEmpty) {
        final expectedType =
            effectiveClassification == SmsApprovalClassification.repayDebt
                ? DebtType.payable
                : DebtType.receivable;
        final eligibleClassifications =
            (entries != null && postings != null && accounts.isNotEmpty)
                ? DoubleEntryEngine.classifyAllEntries(
                    entries: entries,
                    postings: postings,
                    accounts: accounts,
                  )
                : null;
        var totalOutstanding = 0;
        var eligibleCount = 0;
        for (final d in debts) {
          if (d.partyId == effectivePartyId &&
              d.debtType == expectedType &&
              d.status == DebtStatus.active &&
              d.outstandingCents > 0 &&
              DoubleEntryEngine.isEtb(d.currencyCode) &&
              (eligibleClassifications == null ||
                  (eligibleClassifications[d.originEntryId]?.isEligibleEtb ??
                      false))) {
            eligibleCount += 1;
            totalOutstanding += d.outstandingCents;
          }
        }
        if (debts.isNotEmpty && eligibleCount == 0) {
          missingDebt = true;
        } else if (debts.isNotEmpty && effectivePrincipal > totalOutstanding) {
          debtOverpayment = true;
        }
      } else if (effectiveDebtId == null || effectiveDebtId.isEmpty) {
        missingDebt = true;
      } else if (debts.isNotEmpty) {
        for (final d in debts) {
          if (d.id == effectiveDebtId) {
            selectedDebtObj = d;
            break;
          }
        }
        final expectedType =
            effectiveClassification == SmsApprovalClassification.repayDebt
                ? DebtType.payable
                : DebtType.receivable;
        final isEtbEligible = selectedDebtObj != null &&
            DoubleEntryEngine.isEtb(selectedDebtObj.currencyCode) &&
            (entries == null ||
                postings == null ||
                accounts.isEmpty ||
                (DoubleEntryEngine.classifyAllEntries(
                      entries: entries,
                      postings: postings,
                      accounts: accounts,
                    )[selectedDebtObj.originEntryId]
                        ?.isEligibleEtb ??
                    false));
        if (selectedDebtObj == null ||
            selectedDebtObj.status != DebtStatus.active ||
            selectedDebtObj.outstandingCents <= 0 ||
            selectedDebtObj.debtType != expectedType ||
            !isEtbEligible) {
          missingDebt = true;
        } else if (effectivePrincipal > selectedDebtObj.outstandingCents) {
          debtOverpayment = true;
        }
      }
    }
    final hasReviewedFeeOrPrincipal =
        draft.reviewedFeeCents != null || draft.reviewedPrincipalCents != null;
    final amountMismatchResolvedByReview = hasReviewedFeeOrPrincipal &&
        (draft.totalAmountCents == null ||
            draft.effectivePrincipalCents + draft.effectiveFeeCents ==
                draft.totalAmountCents);
    final amountMismatch =
        draft.hasAmountMismatch && !amountMismatchResolvedByReview;
    final estimatedDate = draft.isDateEstimated ||
        draft.dateSource == SmsDateSource.importFallback;

    if (nonLedgerNotice) {
      warnings.add(
        'Card authorization or lock notice — not a settled transaction.',
      );
    }
    if (uncertainTypeOrDirection) {
      warnings.add(
        'Transaction type or direction is unclear. Choose an allowed classification before approving.',
      );
    }
    if (missingAccount) {
      warnings.add(
        'No matching account found. Select an account before approving.',
      );
    }
    if (missingDestination) {
      warnings.add(
        'Select a different destination account for this transfer.',
      );
    }
    if (missingPerson) {
      warnings.add(
        effectiveClassification == SmsApprovalClassification.lend
            ? 'Select or create the person receiving the money before approving.'
            : 'Select or create the person or organization you borrowed from before approving.',
      );
    }
    if (missingDebt) {
      warnings.add(
        effectiveClassification == SmsApprovalClassification.repayDebt
            ? 'Select the existing payable debt you are repaying before approving.'
            : 'Select the existing receivable debt you are collecting before approving.',
      );
    }
    if (debtOverpayment && selectedDebtObj != null) {
      warnings.add(
        'Settlement amount (${_formatCents(effectivePrincipal)} ETB) exceeds the remaining debt balance (${_formatCents(selectedDebtObj.outstandingCents)} ETB). Resolve the excess before approving.',
      );
    }
    if (amountMismatch) {
      warnings.add(
        'SMS total does not match principal + fees. Verify amounts carefully.',
      );
    }
    if (estimatedDate) {
      warnings.add(
        'Date was estimated from import time. Confirm the transaction date.',
      );
    }

    final matchedApprovedTransfer = effectiveClassification.isDebtClassification
        ? null
        : findMatchedApprovedTransferCounterpart(
            draft: draft,
            allDrafts: allDrafts,
            accounts: accounts,
            entries: entries,
            postings: postings,
            selectedAccountId: effectiveAccountId,
          );

    final isMatchedCompleteTransfer = !nonLedgerNotice &&
        effectiveType == SmsSuggestedTransactionType.transfer &&
        !missingAccount &&
        !missingDestination &&
        !uncertainTypeOrDirection;

    String? possiblePair;
    var isMatchedApprovedTransferCounterpart = false;
    String? linkedApprovedDraftId;
    String? linkedApprovedEntryId;

    if (matchedApprovedTransfer != null) {
      isMatchedApprovedTransferCounterpart = true;
      linkedApprovedDraftId = matchedApprovedTransfer.approvedDraft.id;
      linkedApprovedEntryId = matchedApprovedTransfer.approvedEntryId;
      final approvedProvider =
          matchedApprovedTransfer.approvedDraft.provider.displayName;
      final approvedId = matchedApprovedTransfer.approvedEntryId;
      possiblePair =
          'Already recorded by an already-approved $approvedProvider transfer ($approvedId). Ignore this alert to remove it from Inbox without posting a duplicate.';
      warnings.add(possiblePair);
    } else if (!nonLedgerNotice && draft.effectivePrincipalCents > 0) {
      for (final other in allDrafts) {
        if (other.id == draft.id ||
            other.status == SmsDraftStatus.dismissed ||
            other.isNonLedgerNotice) {
          continue;
        }
        if (other.effectivePrincipalCents != draft.effectivePrincipalCents) {
          continue;
        }
        if (!_areDraftsWithin48Hours(draft, other)) {
          continue;
        }
        final otherEntryIds = other.allApprovedEntryIds;
        if (other.status == SmsDraftStatus.approved &&
            otherEntryIds.isNotEmpty &&
            entries != null) {
          var hasActiveEntry = false;
          for (final eid in otherEntryIds) {
            for (final e in entries) {
              if (e.id == eid && !e.isVoided) {
                hasActiveEntry = true;
                break;
              }
            }
            if (hasActiveEntry) break;
          }
          if (!hasActiveEntry) continue;
        }
        final oppositeDir = (draft.direction == SmsDirection.outgoing &&
                other.direction == SmsDirection.incoming) ||
            (draft.direction == SmsDirection.incoming &&
                other.direction == SmsDirection.outgoing);
        final sameProvider = draft.provider == other.provider;

        if (oppositeDir &&
            isMatchedCompleteTransfer &&
            other.status != SmsDraftStatus.approved) {
          final otherAcc = other.suggestedAccountId;
          final matchesCounterpartAccount =
              (otherAcc != null && otherAcc.trim().isNotEmpty)
                  ? (draft.direction == SmsDirection.outgoing
                      ? otherAcc == effectiveDestId
                      : otherAcc == effectiveAccountId)
                  : !sameProvider;
          if (matchesCounterpartAccount) {
            continue;
          }
        }

        if (oppositeDir || sameProvider) {
          final otherProvider = other.provider.displayName;
          final otherStatus = other.status.dbValue.replaceAll('_', ' ');
          if (oppositeDir) {
            possiblePair = other.status == SmsDraftStatus.approved
                ? 'Possible transfer pair with an already-approved $otherProvider draft. Ignore this draft if the transfer is already recorded.'
                : 'Possible transfer pair with a $otherProvider draft ($otherStatus). Verify to avoid double counting.';
          } else {
            possiblePair =
                'Similar $otherProvider draft with the same amount exists nearby. Check for duplicates.';
          }
          warnings.add(possiblePair);
          break;
        }
      }
    }

    var awaitingCounterpartMatch = false;
    final isCbeOutgoingLeg = draft.provider == SmsProvider.cbe &&
        draft.direction == SmsDirection.outgoing;
    final isTelebirrIncomingFromCbeLeg =
        draft.provider == SmsProvider.telebirr &&
            draft.direction == SmsDirection.incoming &&
            FinanceSmsParsers.textMentionsProviderInstitution(
              '${draft.counterpartyName ?? ''} ${draft.counterpartyHint ?? ''}',
              SmsProvider.cbe,
            );
    if (nowUtc != null &&
        !nonLedgerNotice &&
        draft.status == SmsDraftStatus.needsReview &&
        (isCbeOutgoingLeg || isTelebirrIncomingFromCbeLeg) &&
        !draft.isDateEstimated &&
        !isMatchedApprovedTransferCounterpart &&
        !effectiveClassification.isDebtClassification) {
      final refTs = _draftSortTimestamp(draft);
      final age = nowUtc.toUtc().difference(refTs);
      if (age >= const Duration(minutes: -2) && age <= transferMatchWindow) {
        final hasAnyPendingCounterpart = allDrafts.any(
          (other) =>
              other.id != draft.id &&
              other.status == SmsDraftStatus.needsReview &&
              !other.isNonLedgerNotice &&
              other.effectivePrincipalCents == effectivePrincipal &&
              (isCbeOutgoingLeg
                  ? (other.provider == SmsProvider.telebirr &&
                      other.direction == SmsDirection.incoming)
                  : (other.provider == SmsProvider.cbe &&
                      other.direction == SmsDirection.outgoing)),
        );
        if (!hasAnyPendingCounterpart) {
          awaitingCounterpartMatch = true;
          warnings.add(
            isCbeOutgoingLeg
                ? 'Waiting up to ${transferMatchWindow.inMinutes} min for a matching Telebirr credit SMS before treating this as a standalone debit.'
                : 'Waiting up to ${transferMatchWindow.inMinutes} min for a matching CBE debit SMS before treating this as a standalone credit.',
          );
        }
      }
    }

    var hasUncertainTransferCandidate = false;
    String? uncertaintyReason;
    if (!nonLedgerNotice &&
        !isMatchedApprovedTransferCounterpart &&
        draft.status == SmsDraftStatus.needsReview &&
        !effectiveClassification.isDebtClassification &&
        (draft.direction == SmsDirection.outgoing ||
            draft.direction == SmsDirection.incoming)) {
      final sameAmtInWindow = <FinanceSmsDraftModel>[];
      FinanceSmsDraftModel? unconfirmedOwnershipCandidate;
      FinanceSmsDraftModel? windowOrTimestampCandidate;
      FinanceSmsDraftModel? diffAmountNearbyCandidate;

      for (final other in allDrafts) {
        if (other.id == draft.id ||
            other.status != SmsDraftStatus.needsReview ||
            other.isNonLedgerNotice ||
            other.isDebtClassification) {
          continue;
        }
        final oppositeDir = (draft.direction == SmsDirection.outgoing &&
                other.direction == SmsDirection.incoming) ||
            (draft.direction == SmsDirection.incoming &&
                other.direction == SmsDirection.outgoing);
        if (!oppositeDir) continue;

        final outDraft =
            draft.direction == SmsDirection.outgoing ? draft : other;
        final inDraft =
            draft.direction == SmsDirection.incoming ? draft : other;
        final isCbeTelebirrPair = (outDraft.provider == SmsProvider.cbe &&
                inDraft.provider == SmsProvider.telebirr) ||
            (outDraft.provider == SmsProvider.telebirr &&
                inDraft.provider == SmsProvider.cbe);
        final mentionsInstitution = _textMentionsCrossProvider(
          outDraft: outDraft,
          inDraft: inDraft,
        );
        final sameAmount =
            other.effectivePrincipalCents == draft.effectivePrincipalCents;
        final timeEval =
            _evaluateTransferTimeWindow(outDraft, inDraft, transferMatchWindow);
        final outAcc = draft.direction == SmsDirection.outgoing
            ? effectiveAccountId
            : other.suggestedAccountId;
        final inAcc = draft.direction == SmsDirection.incoming
            ? effectiveAccountId
            : other.suggestedAccountId;
        final bothOwned = _isOwnedVerifiedEtbAccount(outAcc, accounts) &&
            _isOwnedVerifiedEtbAccount(inAcc, accounts) &&
            outAcc != inAcc;

        if (sameAmount && (isCbeTelebirrPair || mentionsInstitution)) {
          if (timeEval.withinWindow) {
            sameAmtInWindow.add(other);
            if (!bothOwned && accounts.isNotEmpty) {
              unconfirmedOwnershipCandidate ??= other;
            }
          } else if (_areDraftsWithin48Hours(draft, other) ||
              timeEval.rejectionReason == 'estimated_timestamp' ||
              timeEval.rejectionReason == 'inconsistent_timestamp') {
            windowOrTimestampCandidate ??= other;
          }
        } else if (!sameAmount && isCbeTelebirrPair && timeEval.withinWindow) {
          diffAmountNearbyCandidate ??= other;
        }
      }

      if (sameAmtInWindow.length > 1) {
        hasUncertainTransferCandidate = true;
        uncertaintyReason =
            'Multiple possible matching SMS alerts found within ${transferMatchWindow.inMinutes} min. Review manually before approving.';
      } else if (unconfirmedOwnershipCandidate != null) {
        hasUncertainTransferCandidate = true;
        uncertaintyReason =
            'Matching ${unconfirmedOwnershipCandidate.provider.displayName} alert found, but both accounts must be confirmed as yours before linking as a transfer.';
      } else if (windowOrTimestampCandidate != null) {
        hasUncertainTransferCandidate = true;
        uncertaintyReason =
            'Possible ${windowOrTimestampCandidate.provider.displayName} counterpart found, but timestamps are estimated or outside the ${transferMatchWindow.inMinutes}-min match window.';
      } else if (diffAmountNearbyCandidate != null) {
        hasUncertainTransferCandidate = true;
        uncertaintyReason =
            'Nearby ${diffAmountNearbyCandidate.provider.displayName} alert has a different amount (${_formatCents(diffAmountNearbyCandidate.effectivePrincipalCents)} ETB). Verify manually before approving as a transfer.';
      }

      if (uncertaintyReason != null && !warnings.contains(uncertaintyReason)) {
        warnings.add(uncertaintyReason);
      }
    }

    final isUncertain = nonLedgerNotice ||
        uncertainTypeOrDirection ||
        missingAccount ||
        missingDestination ||
        missingPerson ||
        missingDebt ||
        debtOverpayment ||
        amountMismatch ||
        estimatedDate ||
        hasUncertainTransferCandidate ||
        draft.confidence == SmsParseConfidence.low ||
        draft.confidence == SmsParseConfidence.unrecognized ||
        possiblePair != null;

    final canQuickApprove = (draft.status == SmsDraftStatus.needsReview ||
            draft.status == SmsDraftStatus.unrecognized) &&
        !nonLedgerNotice &&
        !isMatchedApprovedTransferCounterpart &&
        !amountMismatch &&
        effectiveClassification != SmsApprovalClassification.unknown &&
        effectiveClassification.isAllowedForDirection(draft.direction) &&
        effectivePrincipal > 0 &&
        !missingAccount &&
        !missingDestination &&
        !missingPerson &&
        !missingDebt &&
        !debtOverpayment;

    final SmsDraftReviewSeverity severity = possiblePair != null
        ? SmsDraftReviewSeverity.duplicateOrPair
        : (missingAccount ||
                missingDestination ||
                missingPerson ||
                missingDebt ||
                debtOverpayment ||
                uncertainTypeOrDirection)
            ? SmsDraftReviewSeverity.actionRequired
            : (amountMismatch || draft.confidence == SmsParseConfidence.low)
                ? SmsDraftReviewSeverity.warning
                : (nonLedgerNotice ||
                        estimatedDate ||
                        awaitingCounterpartMatch ||
                        hasUncertainTransferCandidate)
                    ? SmsDraftReviewSeverity.info
                    : SmsDraftReviewSeverity.ready;

    return SmsDraftReviewIssueSummary(
      isUncertain: isUncertain,
      canQuickApprove: canQuickApprove,
      missingAccount: missingAccount,
      missingDestination: missingDestination,
      missingPerson: missingPerson,
      missingDebt: missingDebt,
      debtOverpayment: debtOverpayment,
      uncertainTypeOrDirection: uncertainTypeOrDirection,
      amountMismatch: amountMismatch,
      estimatedDate: estimatedDate,
      nonLedgerNotice: nonLedgerNotice,
      possiblePairOrDuplicateTitle: possiblePair,
      isMatchedApprovedTransferCounterpart:
          isMatchedApprovedTransferCounterpart,
      linkedApprovedDraftId: linkedApprovedDraftId,
      linkedApprovedEntryId: linkedApprovedEntryId,
      warnings: warnings,
      severity: severity,
      shouldAutoExpandEdit: false,
      awaitingCounterpartMatch: awaitingCounterpartMatch,
      hasUncertainTransferCandidate: hasUncertainTransferCandidate,
      uncertaintyReason: uncertaintyReason,
    );
  }
}
