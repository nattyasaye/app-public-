import 'double_entry_engine.dart';
import 'finance_sms_models.dart';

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
  });
}

class FinanceReconciliationHelper {
  static DateTime _draftSortTimestamp(FinanceSmsDraftModel draft) {
    return (draft.transactionTimestampUtc ?? draft.receivedAtUtc).toUtc();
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
                d.status != SmsDraftStatus.dismissed &&
                _matchesAccount(d, acc),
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
          (a, b) =>
              _draftSortTimestamp(b).compareTo(_draftSortTimestamp(a)),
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
      final draftTime = _draftSortTimestamp(draft);
      for (final other in allDrafts) {
        if (other.id == draft.id ||
            other.status == SmsDraftStatus.dismissed ||
            other.isNonLedgerNotice) {
          continue;
        }
        if (other.principalCents != draft.principalCents) continue;
        final otherTime = _draftSortTimestamp(other);
        if (draftTime.difference(otherTime).abs() > const Duration(hours: 48)) {
          continue;
        }
        final oppositeDir =
            (draft.direction == SmsDirection.outgoing &&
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
    );
  }
}
