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
  final bool uncertainTypeOrDirection;
  final bool amountMismatch;
  final bool estimatedDate;
  final bool nonLedgerNotice;
  final String? possiblePairOrDuplicateTitle;
  final List<String> warnings;
  final SmsDraftReviewSeverity severity;
  final bool shouldAutoExpandEdit;

  const SmsDraftReviewIssueSummary({
    required this.isUncertain,
    required this.canQuickApprove,
    required this.missingAccount,
    required this.missingDestination,
    required this.uncertainTypeOrDirection,
    required this.amountMismatch,
    required this.estimatedDate,
    required this.nonLedgerNotice,
    this.possiblePairOrDuplicateTitle,
    required this.warnings,
    required this.severity,
    this.shouldAutoExpandEdit = false,
  });
}

class MatchedPendingTransferPair {
  final FinanceSmsDraftModel primaryDraft;
  final FinanceSmsDraftModel counterpartDraft;
  final String? sourceAccountId;
  final String? destinationAccountId;

  const MatchedPendingTransferPair({
    required this.primaryDraft,
    required this.counterpartDraft,
    this.sourceAccountId,
    this.destinationAccountId,
  });
}

class FinanceReconciliationHelper {
  static DateTime _draftSortTimestamp(FinanceSmsDraftModel draft) {
    return (draft.transactionTimestampUtc ?? draft.receivedAtUtc).toUtc();
  }

  static bool _areDraftsWithin48Hours(
    FinanceSmsDraftModel a,
    FinanceSmsDraftModel b,
  ) {
    final diff = _draftSortTimestamp(a).difference(_draftSortTimestamp(b)).abs();
    return diff <= const Duration(hours: 48);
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
  }) {
    if (outSrcId != null &&
        inAccId != null &&
        outSrcId.isNotEmpty &&
        outSrcId == inAccId) {
      return false;
    }

    if (outEffectiveType == SmsSuggestedTransactionType.transfer &&
        outDstId != null &&
        outDstId.isNotEmpty) {
      if (inAccId != null && inAccId.isNotEmpty) {
        return outDstId == inAccId;
      }
      return outDraft.provider != inDraft.provider;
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
      final inLabel = inDraft.provider.displayName.toLowerCase();
      final outLabel = outDraft.provider.displayName.toLowerCase();
      final outCp =
          '${outDraft.counterpartyName ?? ''} ${outDraft.counterpartyHint ?? ''}'
              .toLowerCase();
      final inCp =
          '${inDraft.counterpartyName ?? ''} ${inDraft.counterpartyHint ?? ''}'
              .toLowerCase();
      if (outCp.contains(inLabel) ||
          outCp.contains(inDraft.provider.dbValue) ||
          inCp.contains(outLabel) ||
          inCp.contains(outDraft.provider.dbValue)) {
        return true;
      }
    }

    return false;
  }

  /// Groups genuinely matched pending transfer pairs 1-to-1 within the existing
  /// 48h window without grouping unrelated equal-amount expenses/incomes or
  /// ambiguous multi-candidate matches.
  static ({
    List<MatchedPendingTransferPair> pairs,
    Set<String> pairedDraftIds,
  }) buildMatchedPendingTransferPairs({
    required List<FinanceSmsDraftModel> drafts,
    required List<AccountModel> accounts,
    Map<
            String,
            ({
              SmsSuggestedTransactionType? finalType,
              String? accountId,
              String? destinationAccountId,
            })>
        editOverrides = const {},
  }) {
    final pendingEligible = drafts
        .where(
          (d) =>
              d.status == SmsDraftStatus.needsReview &&
              !d.isNonLedgerNotice &&
              d.principalCents > 0,
        )
        .toList(growable: false);
    final outgoing = pendingEligible
        .where((d) => d.direction == SmsDirection.outgoing)
        .toList(growable: false);
    final incoming = pendingEligible
        .where((d) => d.direction == SmsDirection.incoming)
        .toList(growable: false);

    SmsSuggestedTransactionType effectiveTypeOf(FinanceSmsDraftModel d) =>
        editOverrides[d.id]?.finalType ?? d.suggestedType;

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

    for (final outDraft in outgoing) {
      final outType = effectiveTypeOf(outDraft);
      final outSrcId = effectiveAccountOf(outDraft);
      final outDstId = effectiveDestOf(outDraft);
      for (final inDraft in incoming) {
        if (outDraft.id == inDraft.id) continue;
        if (outDraft.principalCents != inDraft.principalCents) continue;
        if (!_areDraftsWithin48Hours(outDraft, inDraft)) continue;
        final inAccId = effectiveAccountOf(inDraft);
        if (!_hasExplicitProviderOrAccountCorrespondence(
          outDraft: outDraft,
          inDraft: inDraft,
          outEffectiveType: outType,
          outSrcId: outSrcId,
          outDstId: outDstId,
          inAccId: inAccId,
          accounts: accounts,
        )) {
          continue;
        }
        candidatesForOut.putIfAbsent(outDraft.id, () => []).add(inDraft);
        candidatesForIn.putIfAbsent(inDraft.id, () => []).add(outDraft);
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
      final rawDestId = effectiveDestOf(outDraft) ?? effectiveAccountOf(inDraft);
      final destId =
          (rawDestId != null && rawDestId != srcId) ? rawDestId : null;

      pairedDraftIds.add(outDraft.id);
      pairedDraftIds.add(inDraft.id);
      pairs.add(
        MatchedPendingTransferPair(
          primaryDraft: outDraft,
          counterpartDraft: inDraft,
          sourceAccountId: srcId,
          destinationAccountId: destId,
        ),
      );
    }

    return (
      pairs: List<MatchedPendingTransferPair>.unmodifiable(pairs),
      pairedDraftIds: Set<String>.unmodifiable(pairedDraftIds),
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

  static SmsDraftReviewIssueSummary classifyDraftIssues({
    required FinanceSmsDraftModel draft,
    required List<FinanceSmsDraftModel> allDrafts,
    SmsSuggestedTransactionType? selectedType,
    String? selectedAccountId,
    String? selectedDestinationAccountId,
  }) {
    final effectiveType = selectedType ?? draft.suggestedType;
    final effectiveAccountId = selectedAccountId ?? draft.suggestedAccountId;
    final effectiveDestId = selectedDestinationAccountId;

    final warnings = <String>[];
    final nonLedgerNotice = draft.isNonLedgerNotice;
    final uncertainTypeOrDirection =
        effectiveType == SmsSuggestedTransactionType.unknown ||
            draft.direction == SmsDirection.uncertain;
    final missingAccount = !nonLedgerNotice &&
        (effectiveAccountId == null || effectiveAccountId.trim().isEmpty);
    final missingDestination = !nonLedgerNotice &&
        effectiveType == SmsSuggestedTransactionType.transfer &&
        (effectiveDestId == null ||
            effectiveDestId.trim().isEmpty ||
            effectiveDestId == effectiveAccountId);
    final amountMismatch = draft.hasAmountMismatch;
    final estimatedDate = draft.isDateEstimated ||
        draft.dateSource == SmsDateSource.importFallback;

    if (nonLedgerNotice) {
      warnings.add(
        'Card authorization or lock notice — not a settled transaction.',
      );
    }
    if (uncertainTypeOrDirection) {
      warnings.add(
        'Transaction type or direction is unclear. Choose Expense, Income, or Transfer.',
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

    final isMatchedCompleteTransfer = !nonLedgerNotice &&
        effectiveType == SmsSuggestedTransactionType.transfer &&
        !missingAccount &&
        !missingDestination &&
        !uncertainTypeOrDirection;

    String? possiblePair;
    if (!nonLedgerNotice && draft.principalCents > 0) {
      for (final other in allDrafts) {
        if (other.id == draft.id ||
            other.status == SmsDraftStatus.dismissed ||
            other.isNonLedgerNotice) {
          continue;
        }
        if (other.principalCents != draft.principalCents) continue;
        if (!_areDraftsWithin48Hours(draft, other)) {
          continue;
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
          if (oppositeDir) {
            possiblePair = other.status == SmsDraftStatus.approved
                ? 'Possible transfer pair with an already-approved ${other.provider.displayName} draft. Ignore this draft if the transfer is already recorded.'
                : 'Possible transfer pair with a ${other.provider.displayName} draft (${other.status.dbValue.replaceAll('_', ' ')}). Verify to avoid double counting.';
          } else {
            possiblePair =
                'Similar ${other.provider.displayName} draft with the same amount exists nearby. Check for duplicates.';
          }
          warnings.add(possiblePair);
          break;
        }
      }
    }

    final isUncertain = nonLedgerNotice ||
        uncertainTypeOrDirection ||
        missingAccount ||
        missingDestination ||
        amountMismatch ||
        estimatedDate ||
        draft.confidence == SmsParseConfidence.low ||
        draft.confidence == SmsParseConfidence.unrecognized ||
        possiblePair != null;

    final canQuickApprove = (draft.status == SmsDraftStatus.needsReview ||
            draft.status == SmsDraftStatus.unrecognized) &&
        !nonLedgerNotice &&
        effectiveType != SmsSuggestedTransactionType.unknown &&
        draft.principalCents > 0 &&
        !missingAccount &&
        !missingDestination;

    final SmsDraftReviewSeverity severity = possiblePair != null
        ? SmsDraftReviewSeverity.duplicateOrPair
        : (missingAccount || missingDestination || uncertainTypeOrDirection)
            ? SmsDraftReviewSeverity.actionRequired
            : (amountMismatch || draft.confidence == SmsParseConfidence.low)
                ? SmsDraftReviewSeverity.warning
                : (nonLedgerNotice || estimatedDate)
                    ? SmsDraftReviewSeverity.info
                    : SmsDraftReviewSeverity.ready;

    return SmsDraftReviewIssueSummary(
      isUncertain: isUncertain,
      canQuickApprove: canQuickApprove,
      missingAccount: missingAccount,
      missingDestination: missingDestination,
      uncertainTypeOrDirection: uncertainTypeOrDirection,
      amountMismatch: amountMismatch,
      estimatedDate: estimatedDate,
      nonLedgerNotice: nonLedgerNotice,
      possiblePairOrDuplicateTitle: possiblePair,
      warnings: warnings,
      severity: severity,
      shouldAutoExpandEdit: false,
    );
  }
}
