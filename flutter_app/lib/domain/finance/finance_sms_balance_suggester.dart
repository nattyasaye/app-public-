import '../../core/date/shared_date.dart';
import 'double_entry_engine.dart';
import 'finance_sms_inbox_scanner.dart';
import 'finance_sms_models.dart';
import 'finance_sms_parsers.dart';

enum SmsOpeningBalanceSuggestionStatus {
  suggested,
  ambiguous,
  unavailable,
}

enum SmsBalanceSuggestionUnavailableReason {
  cashAccountManualOnly,
  unsupportedAccountType,
  unsupportedProvider,
  noMatchingSmsFound,
  noReliableBalanceFound,
  multipleAccountsFound,
  accountDigitsMismatch,
  alreadyTrackedByExistingAccount,
}

enum SmsOpeningBalanceDoubleCountingRisk {
  none,
  earlierSmsDraftsExist,
  laterSmsDraftsExist,
}

class SmsOpeningBalanceSuggestion {
  final int suggestedBalanceCents;
  final SmsProvider provider;
  final DateTime balanceTimestampUtc;
  final CalendarDate suggestedOpeningDate;
  final String? maskedAccountHint;
  final bool associationConfirmed;
  final bool isStale;
  final SmsOpeningBalanceDoubleCountingRisk doubleCountingRisk;
  final int earlierDraftCount;
  final int laterDraftCount;
  final String? doubleCountingExplanation;
  final String? sourceDraftId;
  final String? sourceReference;

  const SmsOpeningBalanceSuggestion({
    required this.suggestedBalanceCents,
    required this.provider,
    required this.balanceTimestampUtc,
    required this.suggestedOpeningDate,
    this.maskedAccountHint,
    required this.associationConfirmed,
    required this.isStale,
    required this.doubleCountingRisk,
    this.earlierDraftCount = 0,
    this.laterDraftCount = 0,
    this.doubleCountingExplanation,
    this.sourceDraftId,
    this.sourceReference,
  });
}

class SmsOpeningBalanceSuggestionResult {
  final SmsOpeningBalanceSuggestionStatus status;
  final SmsOpeningBalanceSuggestion? suggestion;
  final SmsBalanceSuggestionUnavailableReason? reason;
  final String? explanation;
  final List<String> detectedAccountHints;

  const SmsOpeningBalanceSuggestionResult.suggested(
    SmsOpeningBalanceSuggestion this.suggestion,
  )   : status = SmsOpeningBalanceSuggestionStatus.suggested,
        reason = null,
        explanation = null,
        detectedAccountHints = const <String>[];

  const SmsOpeningBalanceSuggestionResult.ambiguous({
    required SmsBalanceSuggestionUnavailableReason this.reason,
    required String this.explanation,
    this.detectedAccountHints = const <String>[],
  })  : status = SmsOpeningBalanceSuggestionStatus.ambiguous,
        suggestion = null;

  const SmsOpeningBalanceSuggestionResult.unavailable({
    required SmsBalanceSuggestionUnavailableReason this.reason,
    this.explanation,
  })  : status = SmsOpeningBalanceSuggestionStatus.unavailable,
        suggestion = null,
        detectedAccountHints = const <String>[];
}

class _BalanceCandidate {
  final SmsProvider provider;
  final int balanceCents;
  final DateTime timestampUtc;
  final String? maskedAccountHint;
  final String? trailingDigits;
  final String identityKey;
  final String fingerprint;
  final String? reference;
  final String? sourceDraftId;

  const _BalanceCandidate({
    required this.provider,
    required this.balanceCents,
    required this.timestampUtc,
    this.maskedAccountHint,
    this.trailingDigits,
    required this.identityKey,
    required this.fingerprint,
    this.reference,
    this.sourceDraftId,
  });
}

/// Pure-domain engine that inspects existing SMS drafts and optional read-only
/// device inbox messages to suggest a reliable opening balance when creating a
/// supported bank or mobile-money account.
///
/// Guarantees:
/// - Zero Flutter UI, SQLite, MethodChannel, or network imports.
/// - Cash accounts are strictly manual and never receive SMS suggestions.
/// - Never mistakes principal, fee, VAT, total debited, received amount,
///   previous balance, daily limit, or unrelated numbers for account balance.
/// - Never combines balances across distinct accounts or guesses when
///   ambiguous.
/// - Never mutates existing accounts, drafts, or ledger entries.
class FinanceSmsBalanceSuggester {
  const FinanceSmsBalanceSuggester._();

  static const Duration defaultStaleThreshold = Duration(days: 14);

  static final List<RegExp> _explicitCurrentBalancePatterns = <RegExp>[
    // "Your current/available/remaining/new/updated/closing balance is ETB 1,234.56"
    RegExp(
      r'(?<!previous\s)(?<!old\s)(?<!opening\s)(?<!prior\s)(?<!starting\s)(?<!initial\s)(?<!minimum\s)(?<!min\s)(?<!insufficient\s)(?:your\s+)?(?:current|available|remaining|new|updated|closing)\s+(?:(?:e-money|telebirr)\s+)?(?:account\s+)?balance\s*(?:is|:|=)\s*(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)(?:\s*ETB)?',
      caseSensitive: false,
    ),
    // "Your E-Money Account balance is ETB 1,234.56" / "Telebirr balance: ETB 500.00"
    RegExp(
      r'(?<!previous\s)(?<!old\s)(?<!opening\s)(?<!prior\s)(?:(?:your\s+)?(?:e-money|telebirr)\s+(?:account\s+)?balance)\s*(?:is|:|=)\s*(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)(?:\s*ETB)?',
      caseSensitive: false,
    ),
    // "Balance after (this) transaction is ETB 1,234.56"
    RegExp(
      r'\bbalance\s+after\s+(?:this\s+)?(?:transaction|txn|payment|transfer|debit|credit)\s*(?:is|:|=)\s*(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)(?:\s*ETB)?',
      caseSensitive: false,
    ),
    // "Your balance is ETB 1,234.56" (strictly excludes previous/old/opening/min/insufficient)
    RegExp(
      r'(?<!previous\s)(?<!old\s)(?<!opening\s)(?<!prior\s)(?<!starting\s)(?<!initial\s)(?<!minimum\s)(?<!min\s)(?<!insufficient\s)(?<!daily\s)\byour\s+balance\s*(?:is|:|=)\s*(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)(?:\s*ETB)?',
      caseSensitive: false,
    ),
  ];

  static final RegExp _disallowedPrefixBeforeMatch = RegExp(
    r'\b(?:previous|old|opening|prior|starting|initial|minimum|min\.?|insufficient|daily\s+limit|credit\s+limit|transaction\s+limit|transfer\s+limit|limit)\s+$',
    caseSensitive: false,
  );

  /// Extracts a single reliable post-transaction account balance in integer
  /// ETB cents from [rawSmsText], or returns `null` when missing, non-balance,
  /// or ambiguous (conflicting balance values inside one SMS).
  static int? extractReliableBalanceCents(String rawSmsText) {
    final trimmed = rawSmsText.trim();
    if (trimmed.isEmpty) return null;

    final foundValues = <int>{};
    for (final pattern in _explicitCurrentBalancePatterns) {
      for (final match in pattern.allMatches(trimmed)) {
        final rawAmount = match.group(1);
        if (rawAmount == null || rawAmount.trim().isEmpty) continue;

        final beforeStart = match.start > 32 ? match.start - 32 : 0;
        final prefix = trimmed.substring(beforeStart, match.start);
        if (_disallowedPrefixBeforeMatch.hasMatch(prefix)) continue;

        final matchedText = match.group(0) ?? '';
        if (RegExp(
          r'\b(?:previous|old|opening|prior|starting|initial|minimum|insufficient|limit)\b',
          caseSensitive: false,
        ).hasMatch(matchedText)) {
          continue;
        }

        final cents = FinanceSmsParsers.parseSmsAmountToCents(rawAmount);
        if (cents == null || cents < 0) continue;
        foundValues.add(cents);
      }
    }

    if (foundValues.length != 1) {
      return null;
    }
    return foundValues.first;
  }

  /// Infers the supported SMS provider from the account name and subtype.
  /// Returns `null` for unsupported institutions or cash/vault/credit kinds.
  static SmsProvider? detectTargetProvider({
    required String accountName,
    required AccountSubType accountSubType,
  }) {
    final lower = accountName.trim().toLowerCase();
    if (lower.isEmpty) return null;

    if (accountSubType == AccountSubType.mobileMoney) {
      if (lower.contains('telebirr') || lower.contains('e-money')) {
        return SmsProvider.telebirr;
      }
      return null;
    }

    if (accountSubType == AccountSubType.bank) {
      final mentionsCbe = (RegExp(r'\bcbe\b').hasMatch(lower) &&
              !lower.contains('cbebirr') &&
              !lower.contains('cbe birr')) ||
          lower.contains('commercial bank');
      final mentionsBoa =
          RegExp(r'\bboa\b').hasMatch(lower) || lower.contains('abyssinia');
      final mentionsTelebirr = lower.contains('telebirr');
      final matches = <SmsProvider>{
        if (mentionsCbe) SmsProvider.cbe,
        if (mentionsBoa) SmsProvider.boa,
        if (mentionsTelebirr) SmsProvider.telebirr,
      };
      if (matches.length == 1) {
        final provider = matches.first;
        if (provider == SmsProvider.cbe || provider == SmsProvider.boa) {
          return provider;
        }
      }
      return null;
    }

    return null;
  }

  static String? _extractTrailingDigitsFromText(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final tokenMatches = RegExp(r'\d{3,}')
        .allMatches(raw)
        .map((m) => m.group(0)!)
        .toList(growable: false);
    if (tokenMatches.isEmpty) return null;
    final last = tokenMatches.last;
    return last.length >= 4 ? last.substring(last.length - 4) : last;
  }

  static String? _extractOwnAccountHintFromSms({
    required SmsProvider provider,
    required String rawSmsText,
    String? fallbackHint,
  }) {
    if (provider == SmsProvider.telebirr) {
      final telebirrOwn = RegExp(
        r'(?:to|on)\s+your\s+(?:telebirr|e-money)(?:\s+account)?\s+([0-9*xX]{6,})',
        caseSensitive: false,
      ).firstMatch(rawSmsText);
      if (telebirrOwn != null) {
        return FinanceSmsParsers.maskAccountOrPhoneHint(telebirrOwn.group(1));
      }
      if (fallbackHint != null &&
          fallbackHint.trim().isNotEmpty &&
          fallbackHint.trim().toLowerCase() != 'telebirr') {
        return fallbackHint.trim();
      }
      return null;
    }

    final patterns = <RegExp>[
      RegExp(
        r'your\s+account\s+([0-9*xX]{4,})',
        caseSensitive: false,
      ),
      RegExp(
        r'from\s+account\s+([0-9*xX]{4,})\s+to\s+',
        caseSensitive: false,
      ),
      RegExp(
        r'to\s+your\s+account\s+([0-9*xX]{4,})',
        caseSensitive: false,
      ),
    ];
    for (final re in patterns) {
      final match = re.firstMatch(rawSmsText);
      if (match != null) {
        final masked = FinanceSmsParsers.maskAccountOrPhoneHint(match.group(1));
        if (masked != null && masked.isNotEmpty) return masked;
      }
    }
    if (fallbackHint != null && fallbackHint.trim().isNotEmpty) {
      return fallbackHint.trim();
    }
    return null;
  }

  static String _buildIdentityKey({
    required SmsProvider provider,
    required String? maskedAccountHint,
    required String? trailingDigits,
  }) {
    if (trailingDigits != null && trailingDigits.isNotEmpty) {
      return '${provider.dbValue}:digits:$trailingDigits';
    }
    if (maskedAccountHint != null && maskedAccountHint.trim().isNotEmpty) {
      return '${provider.dbValue}:hint:${maskedAccountHint.trim().toLowerCase()}';
    }
    return '${provider.dbValue}:default';
  }

  static bool _matchesDigitFilter(
      String? candidateDigits, String filterDigits) {
    if (candidateDigits == null || candidateDigits.isEmpty) return false;
    return candidateDigits.endsWith(filterDigits) ||
        filterDigits.endsWith(candidateDigits);
  }

  /// Collects existing account digit hints (and generic provider ownership)
  /// so creating a second account of the same provider doesn't mistakenly
  /// reuse the first account's balance.
  static ({Set<String> claimedDigits, bool hasUntaggedSameProviderAccount})
      _inspectExistingProviderAccounts({
    required SmsProvider provider,
    required List<AccountModel> existingAccounts,
  }) {
    final claimedDigits = <String>{};
    var hasUntagged = false;
    for (final acc in existingAccounts) {
      if (acc.isSystem || acc.isArchived) continue;
      final accProvider = detectTargetProvider(
        accountName: acc.name,
        accountSubType: acc.subType,
      );
      if (accProvider != provider) continue;
      final digits = _extractTrailingDigitsFromText(acc.name);
      if (digits != null) {
        claimedDigits.add(digits);
      } else {
        hasUntagged = true;
      }
    }
    return (
      claimedDigits: claimedDigits,
      hasUntaggedSameProviderAccount: hasUntagged,
    );
  }

  static bool _isDraftForProviderAndIdentity({
    required FinanceSmsDraftModel draft,
    required SmsProvider provider,
    required String? targetTrailingDigits,
  }) {
    if (draft.status == SmsDraftStatus.dismissed) return false;
    if (draft.provider != provider) return false;
    if (targetTrailingDigits == null) return true;
    final draftHint = _extractOwnAccountHintFromSms(
      provider: provider,
      rawSmsText: draft.rawSmsText,
      fallbackHint: draft.accountHint,
    );
    final draftDigits = _extractTrailingDigitsFromText(draftHint);
    if (draftDigits == null) return true;
    return _matchesDigitFilter(draftDigits, targetTrailingDigits);
  }

  /// Evaluates available SMS drafts and optional read-only raw inbox messages
  /// to compute a safe opening balance suggestion for a NEW account.
  ///
  /// Never modifies accounts, drafts, or ledger entries.
  static SmsOpeningBalanceSuggestionResult suggestForNewAccount({
    required String accountName,
    required AccountSubType accountSubType,
    required List<AccountModel> existingAccounts,
    required List<FinanceSmsDraftModel> smsDrafts,
    List<SmsInboxMessage> rawInboxMessages = const <SmsInboxMessage>[],
    Map<String, SmsProvider> senderAliases = const <String, SmsProvider>{},
    required DateTime nowUtc,
    Duration staleThreshold = defaultStaleThreshold,
  }) {
    // Cash accounts are strictly manual and NEVER receive SMS suggestions.
    if (accountSubType == AccountSubType.cash) {
      return const SmsOpeningBalanceSuggestionResult.unavailable(
        reason: SmsBalanceSuggestionUnavailableReason.cashAccountManualOnly,
        explanation: 'Cash accounts always use manual balance entry.',
      );
    }

    if (accountSubType != AccountSubType.bank &&
        accountSubType != AccountSubType.mobileMoney) {
      return const SmsOpeningBalanceSuggestionResult.unavailable(
        reason: SmsBalanceSuggestionUnavailableReason.unsupportedAccountType,
      );
    }

    final targetProvider = detectTargetProvider(
      accountName: accountName,
      accountSubType: accountSubType,
    );
    if (targetProvider == null) {
      return const SmsOpeningBalanceSuggestionResult.unavailable(
        reason: SmsBalanceSuggestionUnavailableReason.unsupportedProvider,
      );
    }

    final requestedDigits = _extractTrailingDigitsFromText(accountName);
    final candidates = <_BalanceCandidate>[];
    final seenFingerprints = <String>{};
    final seenRefs = <String>{};
    var sawProviderMessage = false;

    void addCandidateFromSource({
      required SmsProvider provider,
      required String rawBody,
      required DateTime fallbackTimestampUtc,
      DateTime? explicitTimestampUtc,
      String? accountHint,
      String? reference,
      String? fingerprint,
      String? sourceDraftId,
    }) {
      if (provider != targetProvider) return;
      sawProviderMessage = true;

      if (FinanceSmsInboxScanner.isFailedOrDeclinedSms(rawBody)) return;

      final balanceCents = extractReliableBalanceCents(rawBody);
      if (balanceCents == null) return;

      final fp = (fingerprint != null && fingerprint.trim().isNotEmpty)
          ? fingerprint.trim()
          : FinanceSmsParsers.computeSmsFingerprint(rawBody.trim());
      if (seenFingerprints.contains(fp)) return;

      final cleanRef = reference?.trim().toLowerCase();
      final refKey = (cleanRef != null && cleanRef.isNotEmpty)
          ? '${provider.dbValue}:$cleanRef'
          : null;
      if (refKey != null && seenRefs.contains(refKey)) return;

      final ownHint = _extractOwnAccountHintFromSms(
        provider: provider,
        rawSmsText: rawBody,
        fallbackHint: accountHint,
      );
      final trailingDigits = _extractTrailingDigitsFromText(ownHint);
      final explicitDt = explicitTimestampUtc ??
          FinanceSmsParsers.extractExplicitSmsBodyDateTime(rawBody)
              ?.timestampUtc;
      final effectiveTs = (explicitDt ?? fallbackTimestampUtc).toUtc();

      seenFingerprints.add(fp);
      if (refKey != null) seenRefs.add(refKey);

      candidates.add(
        _BalanceCandidate(
          provider: provider,
          balanceCents: balanceCents,
          timestampUtc: effectiveTs,
          maskedAccountHint: ownHint,
          trailingDigits: trailingDigits,
          identityKey: _buildIdentityKey(
            provider: provider,
            maskedAccountHint: ownHint,
            trailingDigits: trailingDigits,
          ),
          fingerprint: fp,
          reference:
              reference?.trim().isEmpty == true ? null : reference?.trim(),
          sourceDraftId: sourceDraftId,
        ),
      );
    }

    // 1. Inspect persisted non-dismissed SMS drafts first (preserves draft IDs).
    for (final draft in smsDrafts) {
      if (draft.status == SmsDraftStatus.dismissed) continue;
      addCandidateFromSource(
        provider: draft.provider,
        rawBody: draft.rawSmsText,
        fallbackTimestampUtc: draft.receivedAtUtc,
        explicitTimestampUtc: draft.transactionTimestampUtc,
        accountHint: draft.accountHint,
        reference: draft.transactionReference,
        fingerprint: draft.fingerprint,
        sourceDraftId: draft.id,
      );
    }

    // 2. Inspect optional read-only raw inbox SMS messages (never persists).
    for (final msg in rawInboxMessages) {
      final identification =
          FinanceSmsInboxScanner.identifyTargetSenderAndProvider(
        msg.senderAddress,
        msg.body,
        userAliases: senderAliases,
      );
      if (!identification.isTargetFinancialMessage ||
          identification.provider != targetProvider) {
        continue;
      }
      final receipt = FinanceSmsParsers.extractReceiptUrlAndRef(msg.body);
      addCandidateFromSource(
        provider: targetProvider,
        rawBody: msg.body,
        fallbackTimestampUtc: msg.receivedAtUtc,
        reference: receipt.queryRef,
      );
    }

    if (candidates.isEmpty) {
      return SmsOpeningBalanceSuggestionResult.unavailable(
        reason: sawProviderMessage
            ? SmsBalanceSuggestionUnavailableReason.noReliableBalanceFound
            : SmsBalanceSuggestionUnavailableReason.noMatchingSmsFound,
        explanation: sawProviderMessage
            ? 'No recent ${targetProvider.displayName} SMS contained a clear remaining balance. Enter the starting balance manually.'
            : null,
      );
    }

    final existingOwnership = _inspectExistingProviderAccounts(
      provider: targetProvider,
      existingAccounts: existingAccounts,
    );

    List<_BalanceCandidate> scopedCandidates;
    var associationConfirmed = false;

    if (requestedDigits != null) {
      final digitMatches = candidates
          .where((c) => _matchesDigitFilter(c.trailingDigits, requestedDigits))
          .toList(growable: false);
      if (digitMatches.isEmpty) {
        return SmsOpeningBalanceSuggestionResult.unavailable(
          reason: SmsBalanceSuggestionUnavailableReason.accountDigitsMismatch,
          explanation:
              'No ${targetProvider.displayName} SMS balance matched digits "$requestedDigits". Enter the starting balance manually.',
        );
      }
      scopedCandidates = digitMatches;
      associationConfirmed = true;
    } else {
      // Group by distinct account identity so balances from multiple accounts
      // of the same provider are NEVER mixed or guessed.
      final byIdentity = <String, List<_BalanceCandidate>>{};
      for (final c in candidates) {
        byIdentity
            .putIfAbsent(c.identityKey, () => <_BalanceCandidate>[])
            .add(c);
      }

      // Exclude identities already claimed by an existing active account.
      final unclaimedEntries = byIdentity.entries.where((entry) {
        final sample = entry.value.first;
        if (sample.trailingDigits != null &&
            existingOwnership.claimedDigits.any(
              (claimed) => _matchesDigitFilter(sample.trailingDigits, claimed),
            )) {
          return false;
        }
        return true;
      }).toList(growable: false);

      if (unclaimedEntries.isEmpty) {
        return SmsOpeningBalanceSuggestionResult.unavailable(
          reason: SmsBalanceSuggestionUnavailableReason
              .alreadyTrackedByExistingAccount,
          explanation:
              'Detected ${targetProvider.displayName} SMS balances appear to belong to an existing account. Add the last 4 digits if this is a separate account, or enter the balance manually.',
        );
      }

      if (unclaimedEntries.length > 1) {
        final hints = unclaimedEntries
            .map((e) =>
                e.value.first.maskedAccountHint ?? e.value.first.trailingDigits)
            .whereType<String>()
            .toSet()
            .toList()
          ..sort();
        return SmsOpeningBalanceSuggestionResult.ambiguous(
          reason: SmsBalanceSuggestionUnavailableReason.multipleAccountsFound,
          explanation:
              'Found ${targetProvider.displayName} SMS balances for multiple accounts. Add the last 4 digits to the account name or enter the balance manually.',
          detectedAccountHints: List<String>.unmodifiable(hints),
        );
      }

      // Single unclaimed identity remains — still guard if an existing
      // untagged account of the same provider already exists without digits!
      final soleEntry = unclaimedEntries.first;
      if (existingOwnership.hasUntaggedSameProviderAccount &&
          soleEntry.value.first.trailingDigits == null) {
        return SmsOpeningBalanceSuggestionResult.unavailable(
          reason: SmsBalanceSuggestionUnavailableReason
              .alreadyTrackedByExistingAccount,
          explanation:
              'Another ${targetProvider.displayName} account already exists without account digits. Enter this starting balance manually to avoid mixing accounts.',
        );
      }

      scopedCandidates = soleEntry.value;
      associationConfirmed = soleEntry.value.first.trailingDigits != null ||
          targetProvider == SmsProvider.telebirr;
    }

    // Check latest timestamp; if two distinct balances share the exact same
    // identity and exact same latest timestamp, leave blank (ambiguous).
    scopedCandidates.sort((a, b) => b.timestampUtc.compareTo(a.timestampUtc));
    final latest = scopedCandidates.first;
    final conflictingAtLatest = scopedCandidates.where(
      (c) =>
          c.timestampUtc.isAtSameMomentAs(latest.timestampUtc) &&
          c.balanceCents != latest.balanceCents,
    );
    if (conflictingAtLatest.isNotEmpty) {
      return SmsOpeningBalanceSuggestionResult.ambiguous(
        reason: SmsBalanceSuggestionUnavailableReason.multipleAccountsFound,
        explanation:
            'Two ${targetProvider.displayName} SMS messages at the same timestamp reported different balances. Enter the balance manually.',
      );
    }

    final isStale =
        nowUtc.toUtc().difference(latest.timestampUtc) >= staleThreshold;
    final suggestedOpeningDate = CalendarDate.fromUtcInstantInEthiopia(
      latest.timestampUtc,
    );

    // Double-counting cut-off analysis against existing non-dismissed drafts.
    var earlierDraftCount = 0;
    var laterDraftCount = 0;
    for (final draft in smsDrafts) {
      if (!_isDraftForProviderAndIdentity(
        draft: draft,
        provider: targetProvider,
        targetTrailingDigits: latest.trailingDigits ?? requestedDigits,
      )) {
        continue;
      }
      final draftTs =
          (draft.transactionTimestampUtc ?? draft.receivedAtUtc).toUtc();
      if (draftTs.isAfter(latest.timestampUtc)) {
        laterDraftCount++;
      } else {
        earlierDraftCount++;
      }
    }

    final SmsOpeningBalanceDoubleCountingRisk risk;
    final String? explanation;
    if (earlierDraftCount > 0) {
      risk = SmsOpeningBalanceDoubleCountingRisk.earlierSmsDraftsExist;
      final noun = earlierDraftCount == 1 ? 'SMS draft' : 'SMS drafts';
      explanation =
          'This balance already reflects $earlierDraftCount earlier $noun up to ${suggestedOpeningDate.toIsoString()}. Skip or dismiss earlier drafts to avoid double-counting; only approve activity after this SMS.';
    } else if (laterDraftCount > 0) {
      risk = SmsOpeningBalanceDoubleCountingRisk.laterSmsDraftsExist;
      final noun = laterDraftCount == 1 ? 'SMS draft' : 'SMS drafts';
      explanation =
          '$laterDraftCount newer $noun arrived after this balance SMS and can be reviewed separately without double-counting.';
    } else {
      risk = SmsOpeningBalanceDoubleCountingRisk.none;
      explanation = null;
    }

    return SmsOpeningBalanceSuggestionResult.suggested(
      SmsOpeningBalanceSuggestion(
        suggestedBalanceCents: latest.balanceCents,
        provider: targetProvider,
        balanceTimestampUtc: latest.timestampUtc,
        suggestedOpeningDate: suggestedOpeningDate,
        maskedAccountHint: latest.maskedAccountHint,
        associationConfirmed: associationConfirmed,
        isStale: isStale,
        doubleCountingRisk: risk,
        earlierDraftCount: earlierDraftCount,
        laterDraftCount: laterDraftCount,
        doubleCountingExplanation: explanation,
        sourceDraftId: latest.sourceDraftId,
        sourceReference: latest.reference,
      ),
    );
  }
}
