import '../../core/crypto/sha256_digest.dart';
import '../../core/date/shared_date.dart';
import 'double_entry_engine.dart';
import 'finance_models.dart';
import 'finance_sms_models.dart';

/// Pure Dart SMS Draft Parsers & Deduplication Engine (Stage 5).
///
/// Zero Flutter UI, SQLite, or network imports.
/// SMS messages NEVER create ledger postings automatically.
class FinanceSmsParsers {
  FinanceSmsParsers._();

  /// Synchronous pure-Dart RFC 6234 SHA-256 matching Web `sha256HexSync`.
  static String sha256HexSync(String input) => Sha256Digest.utf8Hex(input);

  static String normalizeSmsTextForFingerprint(String rawSmsText) {
    return rawSmsText.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  }

  static String computeSmsFingerprint(String rawSmsText) {
    return sha256HexSync(normalizeSmsTextForFingerprint(rawSmsText));
  }

  /// Decodes common HTML numeric/named entities (e.g. `&#x31;`, `&#42;`,
  /// `&amp;`, `&nbsp;`) and non-breaking spaces in a parsing copy while
  /// leaving `rawSmsText` untouched as supporting evidence.
  static String _decodeHtmlEntitiesForParsing(String input) {
    if (!input.contains('&') && !input.contains('\u00A0')) return input;
    final decoded = input.replaceAllMapped(
      RegExp(
        r'&(?:#x([0-9a-fA-F]+)|#(\d+)|(amp|lt|gt|quot|apos|nbsp));',
        caseSensitive: false,
      ),
      (m) {
        final hex = m.group(1);
        if (hex != null) {
          final code = int.tryParse(hex, radix: 16);
          if (code != null && code > 0 && code <= 0x10FFFF) {
            return String.fromCharCode(code);
          }
          return m.group(0)!;
        }
        final dec = m.group(2);
        if (dec != null) {
          final code = int.tryParse(dec);
          if (code != null && code > 0 && code <= 0x10FFFF) {
            return String.fromCharCode(code);
          }
          return m.group(0)!;
        }
        switch (m.group(3)!.toLowerCase()) {
          case 'amp':
            return '&';
          case 'lt':
            return '<';
          case 'gt':
            return '>';
          case 'quot':
            return '"';
          case 'apos':
            return "'";
          case 'nbsp':
            return ' ';
          default:
            return m.group(0)!;
        }
      },
    );
    return decoded.replaceAll('\u00A0', ' ');
  }

  /// Parses `"1,234.56"` -> `123456` using pure integer arithmetic.
  static int? parseSmsAmountToCents(String rawAmount) {
    final cleaned = rawAmount.replaceAll(',', '').trim();
    final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(cleaned);
    if (match == null) return null;
    final whole = int.tryParse(match.group(1)!);
    if (whole == null) return null;
    final fracRaw = match.group(2) ?? '';
    final frac = int.tryParse(fracRaw.padRight(2, '0'));
    if (frac == null) return null;
    return whole * 100 + frac;
  }

  static String? maskAccountOrPhoneHint(String? rawHint) {
    if (rawHint == null) return null;
    final trimmed = rawHint.trim().replaceAll(RegExp(r'[.,;:]+$'), '');
    if (trimmed.isEmpty) return null;
    final compact = trimmed.replaceAll(RegExp(r'\s+'), '');
    if (compact.contains('*')) {
      final trailing = RegExp(r'\*+([0-9]+)$').firstMatch(compact)?.group(1);
      if (trailing != null && trailing.isNotEmpty) {
        final visible = trailing.length > 4
            ? trailing.substring(trailing.length - 4)
            : trailing;
        return '****$visible';
      }
      return compact;
    }
    final digitsOnly = compact.replaceAll(RegExp(r'\D'), '');
    if (digitsOnly.length >= 4) {
      return '****${digitsOnly.substring(digitsOnly.length - 4)}';
    }
    if (digitsOnly.length >= 2) {
      return '****$digitsOnly';
    }
    return trimmed;
  }

  /// Parses `DD/MM/YYYY HH:MM(:SS)?`, `DD-MM-YYYY HH:MM(:SS)?`,
  /// `YYYY-MM-DD HH:MM(:SS)?`, or `YYYY/MM/DD HH:MM(:SS)?` under
  /// Africa/Addis_Ababa (UTC+3, no DST).
  static ({String dateIso, DateTime timestampUtc})? parseAddisAbabaDateTime(
    String rawDateTime,
  ) {
    final trimmed = rawDateTime.trim();
    final dmyMatch = RegExp(
      r'^(\d{2})[/-](\d{2})[/-](\d{4})[T\s]+(\d{2}):(\d{2})(?::(\d{2}))?$',
    ).firstMatch(trimmed);
    if (dmyMatch != null) {
      final parsed = _buildValidatedAddisDateTime(
        int.parse(dmyMatch.group(3)!),
        int.parse(dmyMatch.group(2)!),
        int.parse(dmyMatch.group(1)!),
        hour: int.parse(dmyMatch.group(4)!),
        minute: int.parse(dmyMatch.group(5)!),
        second: dmyMatch.group(6) != null ? int.parse(dmyMatch.group(6)!) : 0,
      );
      if (parsed?.timestampUtc != null) {
        return (dateIso: parsed!.dateIso, timestampUtc: parsed.timestampUtc!);
      }
      return null;
    }

    final ymdMatch = RegExp(
      r'^(\d{4})[/-](\d{2})[/-](\d{2})[T\s]+(\d{2}):(\d{2})(?::(\d{2}))?$',
    ).firstMatch(trimmed);
    if (ymdMatch != null) {
      final parsed = _buildValidatedAddisDateTime(
        int.parse(ymdMatch.group(1)!),
        int.parse(ymdMatch.group(2)!),
        int.parse(ymdMatch.group(3)!),
        hour: int.parse(ymdMatch.group(4)!),
        minute: int.parse(ymdMatch.group(5)!),
        second: ymdMatch.group(6) != null ? int.parse(ymdMatch.group(6)!) : 0,
      );
      if (parsed?.timestampUtc != null) {
        return (dateIso: parsed!.dateIso, timestampUtc: parsed.timestampUtc!);
      }
      return null;
    }

    return null;
  }

  static ({String dateIso, DateTime? timestampUtc})?
      _buildValidatedAddisDateTime(
    int year,
    int month,
    int day, {
    int? hour,
    int? minute,
    int? second,
  }) {
    if (year < 2000 ||
        year > 2100 ||
        month < 1 ||
        month > 12 ||
        day < 1 ||
        day > 31) {
      return null;
    }
    final checkDate = DateTime.utc(year, month, day);
    if (checkDate.year != year ||
        checkDate.month != month ||
        checkDate.day != day) {
      return null;
    }
    final dateIso =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
    if (hour == null || minute == null) {
      return (dateIso: dateIso, timestampUtc: null);
    }
    final sec = second ?? 0;
    if (hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59 ||
        sec < 0 ||
        sec > 59) {
      return null;
    }
    final utc = DateTime.utc(year, month, day, hour - 3, minute, sec);
    return (dateIso: dateIso, timestampUtc: utc);
  }

  /// Extracts an explicit transaction date/time from an SMS body (CBE, BOA, or
  /// Telebirr) under Africa/Addis_Ababa (UTC+3), stripping receipt URLs first.
  static ({String dateIso, DateTime? timestampUtc})?
      extractExplicitSmsBodyDateTime(String rawSmsText) {
    final sanitized = rawSmsText.replaceAll(
      RegExp(r'''https?://[^\s"'<>]+''', caseSensitive: false),
      ' ',
    );

    final dmyTime = RegExp(
      r'\b(\d{2})[/-](\d{2})[/-](\d{4})[T\s]+(\d{2}):(\d{2})(?::(\d{2}))?\b',
    ).firstMatch(sanitized);
    if (dmyTime != null) {
      final parsed = _buildValidatedAddisDateTime(
        int.parse(dmyTime.group(3)!),
        int.parse(dmyTime.group(2)!),
        int.parse(dmyTime.group(1)!),
        hour: int.parse(dmyTime.group(4)!),
        minute: int.parse(dmyTime.group(5)!),
        second: dmyTime.group(6) != null ? int.parse(dmyTime.group(6)!) : 0,
      );
      if (parsed != null) return parsed;
    }

    final ymdTime = RegExp(
      r'\b(\d{4})[/-](\d{2})[/-](\d{2})[T\s]+(\d{2}):(\d{2})(?::(\d{2}))?\b',
    ).firstMatch(sanitized);
    if (ymdTime != null) {
      final parsed = _buildValidatedAddisDateTime(
        int.parse(ymdTime.group(1)!),
        int.parse(ymdTime.group(2)!),
        int.parse(ymdTime.group(3)!),
        hour: int.parse(ymdTime.group(4)!),
        minute: int.parse(ymdTime.group(5)!),
        second: ymdTime.group(6) != null ? int.parse(ymdTime.group(6)!) : 0,
      );
      if (parsed != null) return parsed;
    }

    final contextDmy = RegExp(
      r'\b(?:on|date|txn\s*date|transaction\s*date)\s*[:-]?\s*(\d{2})[/-](\d{2})[/-](\d{4})\b',
      caseSensitive: false,
    ).firstMatch(sanitized);
    if (contextDmy != null) {
      final parsed = _buildValidatedAddisDateTime(
        int.parse(contextDmy.group(3)!),
        int.parse(contextDmy.group(2)!),
        int.parse(contextDmy.group(1)!),
      );
      if (parsed != null) return parsed;
    }

    final contextYmd = RegExp(
      r'\b(?:on|date|txn\s*date|transaction\s*date)\s*[:-]?\s*(\d{4})[/-](\d{2})[/-](\d{2})\b',
      caseSensitive: false,
    ).firstMatch(sanitized);
    if (contextYmd != null) {
      final parsed = _buildValidatedAddisDateTime(
        int.parse(contextYmd.group(1)!),
        int.parse(contextYmd.group(2)!),
        int.parse(contextYmd.group(3)!),
      );
      if (parsed != null) return parsed;
    }

    return null;
  }

  /// Offline receipt URL and reference extractor (never performs network calls).
  static ({String? receiptUrl, String? queryRef}) extractReceiptUrlAndRef(
    String rawSmsText,
  ) {
    final urlMatch = RegExp(r'''(https?://[^\s"'<>]+)''', caseSensitive: false)
        .firstMatch(rawSmsText);
    if (urlMatch == null) return (receiptUrl: null, queryRef: null);
    final receiptUrl =
        urlMatch.group(1)!.replaceAll(RegExp(r'[.,;\)\]]+$'), '');
    final queryMatch = RegExp(
      r'[?&](?:trx|id|ref)=([A-Za-z0-9._-]+)',
      caseSensitive: false,
    ).firstMatch(receiptUrl);
    if (queryMatch != null) {
      return (receiptUrl: receiptUrl, queryRef: queryMatch.group(1));
    }
    final pathMatch = RegExp(
      r'/receipt/([A-Za-z0-9._-]+)',
      caseSensitive: false,
    ).firstMatch(receiptUrl);
    return (receiptUrl: receiptUrl, queryRef: pathMatch?.group(1));
  }

  static String _buildDeterministicDraftId(
    SmsProvider provider,
    String fingerprint,
    String? ref,
  ) {
    final seed = ref != null && ref.isNotEmpty
        ? '${provider.dbValue}:$ref:$fingerprint'
        : fingerprint;
    final hash = sha256HexSync(seed);
    return 'sms-draft-${provider.dbValue}-${hash.substring(0, 16)}';
  }

  static String? _cleanCounterpartyName(String? raw) {
    if (raw == null) return null;
    final cleaned = raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[.,;]+$'), '')
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static String? _extractTrailingDigitsHint(String? rawHint) {
    if (rawHint == null || rawHint.isEmpty) return null;
    final digits = rawHint.replaceAll(RegExp(r'\D'), '');
    if (digits.length >= 4) return digits.substring(digits.length - 4);
    if (digits.length >= 2) return digits;
    return null;
  }

  static final RegExp _explicitAccountMarkerWordRe = RegExp(
    r'(?:acct|account|acc|no\.?|num|number|end(?:ing)?|id|last|phone|tel|mob(?:ile)?)\s*[:#\-]?\s*$',
    caseSensitive: false,
  );

  static bool _isLikelyDisplayYearToken(String accountName, Match match) {
    final token = match.group(0)!;
    if (token.length != 4) return false;
    final parsed = int.tryParse(token);
    if (parsed == null || parsed < 2000 || parsed > 2099) return false;

    final start = match.start;
    final end = match.end;
    final before = accountName.substring(0, start);
    final after = accountName.substring(end);

    // Explicitly wrapped in parentheses like "Telebirr (2026)" counts as an
    // intentional account suffix rather than a display-name label year.
    if (before.endsWith('(') && after.startsWith(')')) {
      return false;
    }

    // Preceded by masking/number punctuation (*, x/X, #, ..) -> real suffix.
    final trimmedBefore = before.trimRight();
    if (trimmedBefore.isNotEmpty) {
      final lastChar = trimmedBefore[trimmedBefore.length - 1];
      if (lastChar == '*' ||
          lastChar == 'x' ||
          lastChar == 'X' ||
          lastChar == '#') {
        return false;
      }
      if (trimmedBefore.endsWith('..')) {
        return false;
      }
    }

    // Preceded by an explicit account/number keyword -> real suffix.
    if (_explicitAccountMarkerWordRe.hasMatch(before)) {
      return false;
    }

    return true;
  }

  /// Extracts digit tokens from [accountName] that represent plausible
  /// account-number or phone-number evidence, excluding bare unmarked calendar
  /// years such as `"Telebirr 2026"` so display-name labels do not cause false
  /// conflicts against real SMS account hints.
  static List<String> _extractAccountNumberDigitTokens(String accountName) {
    final tokens = <String>[];
    for (final match in RegExp(r'\d{3,}').allMatches(accountName)) {
      if (_isLikelyDisplayYearToken(accountName, match)) continue;
      tokens.add(match.group(0)!);
    }
    return tokens;
  }

  static bool _hasConflictingAccountDigits(
    String accountName,
    String trailingDigits,
  ) {
    final tokens = _extractAccountNumberDigitTokens(accountName);
    if (tokens.isEmpty) return false;
    return !tokens.any(
      (token) =>
          token.endsWith(trailingDigits) || trailingDigits.endsWith(token),
    );
  }

  static String? suggestEtbAccountForProvider(
    SmsProvider provider,
    List<AccountModel> accounts, {
    String? accountHint,
  }) {
    final spendable = accounts.where((a) {
      if (!DoubleEntryEngine.isActiveVerifiedEtbAccount(a)) return false;
      return (a.type == AccountType.asset &&
              !a.subType.isSavingsVault &&
              a.subType != AccountSubType.receivable) ||
          (a.type == AccountType.liability &&
              a.subType == AccountSubType.creditCard);
    }).toList(growable: false);
    if (spendable.isEmpty) return null;

    final keywords = switch (provider) {
      SmsProvider.cbe => const <String>['cbe', 'commercial bank'],
      SmsProvider.boa => const <String>['boa', 'abyssinia'],
      SmsProvider.telebirr => const <String>['telebirr'],
      SmsProvider.unknown => const <String>[],
    };

    final matches = spendable.where((acc) {
      final lower = acc.name.toLowerCase();
      return keywords.any(lower.contains);
    }).toList(growable: false);
    final trailingDigits = _extractTrailingDigitsHint(accountHint);
    if (matches.length == 1 &&
        (trailingDigits == null ||
            !_hasConflictingAccountDigits(
              matches.first.name,
              trailingDigits,
            ))) {
      return matches.first.id;
    }

    if (trailingDigits != null) {
      final pool = matches.isNotEmpty ? matches : spendable;
      final digitMatches = pool
          .where((acc) => acc.name.contains(trailingDigits))
          .toList(growable: false);
      if (digitMatches.length == 1) return digitMatches.first.id;
    }

    if (provider == SmsProvider.telebirr) {
      final mobileAccounts = spendable
          .where((a) => a.subType == AccountSubType.mobileMoney)
          .toList(growable: false);
      if (mobileAccounts.length == 1 &&
          (trailingDigits == null ||
              !_hasConflictingAccountDigits(
                mobileAccounts.first.name,
                trailingDigits,
              ))) {
        return mobileAccounts.first.id;
      }
    }

    return null;
  }

  static String? suggestTransferDestinationAccount(
    FinanceSmsDraftModel draft,
    List<AccountModel> accounts,
  ) {
    final transferable = accounts.where((a) {
      if (!DoubleEntryEngine.isActiveVerifiedEtbAccount(a)) return false;
      if (draft.suggestedAccountId != null &&
          a.id == draft.suggestedAccountId) {
        return false;
      }
      return (a.type == AccountType.asset &&
              a.subType != AccountSubType.receivable) ||
          (a.type == AccountType.liability &&
              a.subType == AccountSubType.creditCard);
    }).toList(growable: false);
    if (transferable.isEmpty) return null;

    final trailingDigits = _extractTrailingDigitsHint(draft.counterpartyHint);
    if (trailingDigits != null) {
      final digitMatches = transferable
          .where((acc) => acc.name.contains(trailingDigits))
          .toList(growable: false);
      if (digitMatches.length == 1) return digitMatches.first.id;
    }

    final cpLower = draft.counterpartyName?.trim().toLowerCase();
    if (cpLower != null && cpLower.isNotEmpty) {
      final nameMatches = transferable.where((acc) {
        final accLower = acc.name.trim().toLowerCase();
        return accLower == cpLower ||
            cpLower.contains(accLower) ||
            accLower.contains(cpLower);
      }).toList(growable: false);
      if (nameMatches.length == 1) return nameMatches.first.id;
    }

    return null;
  }

  static String? suggestCategoryForDraft(
    SmsSuggestedTransactionType suggestedType,
    List<TransactionCategoryModel> categories,
  ) {
    final active =
        categories.where((c) => !c.isArchived).toList(growable: false);
    if (suggestedType == SmsSuggestedTransactionType.expense) {
      return active.where((c) => c.id == 'cat-other-exp').firstOrNull?.id ??
          active.where((c) => c.type == 'expense').firstOrNull?.id ??
          'cat-other-exp';
    }
    if (suggestedType == SmsSuggestedTransactionType.income) {
      return active.where((c) => c.id == 'cat-other-inc').firstOrNull?.id ??
          active.where((c) => c.type == 'income').firstOrNull?.id ??
          'cat-other-inc';
    }
    return null;
  }

  /// Returns `true` when free-form counterparty/sender text explicitly mentions
  /// [provider]'s canonical brand or full Ethiopian institution name.
  static bool textMentionsProviderInstitution(
    String text,
    SmsProvider provider,
  ) {
    final lower = text.toLowerCase();
    if (lower.trim().isEmpty) return false;
    switch (provider) {
      case SmsProvider.cbe:
        return lower.contains('commercial bank of ethiopia') ||
            lower.contains('commercial bank') ||
            RegExp(r'\bcbe\b', caseSensitive: false).hasMatch(lower);
      case SmsProvider.telebirr:
        return lower.contains('telebirr') ||
            lower.contains('ethio telecom') ||
            lower.contains('ethiotelecom') ||
            lower.contains('e-money');
      case SmsProvider.boa:
        return lower.contains('bank of abyssinia') ||
            lower.contains('abyssinia') ||
            RegExp(r'\bboa\b', caseSensitive: false).hasMatch(lower);
      case SmsProvider.unknown:
        return false;
    }
  }

  /// Returns a provider only when explicit brand names, official domains, or
  /// unambiguous provider-specific syntax cues match [rawSmsText].
  /// Generic phrases shared across Ethiopian banks (e.g. "was debited with ETB")
  /// return `null` here so an explicit inbox sender or user alias isn't overridden.
  static SmsProvider? detectStrongProviderCue(String rawSmsText) {
    final parseText = _decodeHtmlEntitiesForParsing(rawSmsText);
    final lower = parseText.toLowerCase();
    // 1. Exclusive receipt domains and provider-only syntax cues take
    // precedence over counterparty brand mentions (e.g. CBE transferring "to
    // Telebirr" or Telebirr receiving "from Commercial Bank of Ethiopia").
    if (lower.contains('transactioninfo.ethiotelecom.et') ||
        lower.contains('e-money account') ||
        lower.contains('your transaction number is')) {
      return SmsProvider.telebirr;
    }
    if (lower.contains('cs.bankofabyssinia.com') ||
        (lower.contains('is locked from your account') &&
            lower.contains('pos transaction'))) {
      return SmsProvider.boa;
    }
    if (lower.contains('apps.cbe.com.et') ||
        lower.contains('disaster recovery') ||
        RegExp(
          r'you have (?:successfully )?transferred etb\s+[0-9,.]+\s+from\s+(?:account\s+)?[0-9*xX]+',
          caseSensitive: false,
        ).hasMatch(parseText) ||
        RegExp(
          r'you have received etb\s+[0-9,.]+\s+from account\s+[0-9*xX]+',
          caseSensitive: false,
        ).hasMatch(parseText)) {
      return SmsProvider.cbe;
    }

    // 2. Fallback brand-name cues when no exclusive domain/syntax matched.
    if (lower.contains('telebirr')) {
      return SmsProvider.telebirr;
    }
    if (lower.contains('bank of abyssinia')) {
      return SmsProvider.boa;
    }
    if (lower.contains('commercial bank of ethiopia') ||
        lower.contains('banking with cbe')) {
      return SmsProvider.cbe;
    }
    return null;
  }

  static SmsProvider? detectSmsProvider(
    String rawSmsText, {
    SmsProvider? providerHint,
  }) {
    final parseText = _decodeHtmlEntitiesForParsing(rawSmsText);
    final strongCue = detectStrongProviderCue(parseText);
    if (strongCue != null) {
      return strongCue;
    }
    if (providerHint != null && providerHint != SmsProvider.unknown) {
      return providerHint;
    }
    final lower = parseText.toLowerCase();
    if (lower.contains('dear customer') &&
        (lower.contains('has been debited with etb') ||
            lower.contains('has been credited with etb') ||
            lower.contains('was debited with etb') ||
            lower.contains('was credited with etb'))) {
      return SmsProvider.cbe;
    }
    if ((lower.contains('has been debited with etb') ||
            lower.contains('has been credited with etb') ||
            lower.contains('was debited with etb') ||
            lower.contains('was credited with etb')) &&
        RegExp(
          r'\b(?:ref(?:erence)?(?:\s*no\.?)?|trx)\s*[:#]?\s*FT[A-Za-z0-9_-]{4,}',
          caseSensitive: false,
        ).hasMatch(parseText)) {
      return SmsProvider.cbe;
    }
    if (lower.contains('dear customer') &&
        RegExp(
          r'\byou\s+have\s+(?:successfully\s+)?transferred\s+etb\s+[0-9,]+(?:\.[0-9]{1,2})?\s+to\s+',
          caseSensitive: false,
        ).hasMatch(parseText) &&
        (lower.contains('current balance') ||
            RegExp(
              r'\b(?:ref(?:erence)?(?:\s*no\.?)?|trx)\s*[:#]?\s*FT[A-Za-z0-9_-]{4,}',
              caseSensitive: false,
            ).hasMatch(parseText))) {
      return SmsProvider.cbe;
    }
    if (RegExp(
      r'\bhas\s+been\s+credited\s+with\s+etb\s+[0-9,.]+\s+from\b',
      caseSensitive: false,
    ).hasMatch(parseText)) {
      return SmsProvider.cbe;
    }
    if (lower.contains('was debited with etb') ||
        lower.contains('was credited with etb') ||
        lower.contains('has been debited with etb') ||
        lower.contains('has been credited with etb')) {
      return SmsProvider.boa;
    }
    return null;
  }

  static const List<String> _nonTransactionalNoiseMarkers = <String>[
    'pin or password is incorrect',
    'pin is incorrect',
    'invalid pin',
    'incorrect pin',
    'wrong pin',
    'wrong password',
    'pin locked',
    'pin blocked',
    'failed login',
    'password will expire',
    'never share your pin',
    'never share your password',
    'do not share your otp',
    'verification code',
    'one time password',
    'otp is',
    'security alert',
    'security tip',
    'download our',
    'special offer',
    'win a',
    'happy holiday',
    'promotion',
  ];

  static bool _hasCompletedTransactionMarker(String rawSmsText) {
    final parseText = _decodeHtmlEntitiesForParsing(rawSmsText);
    return RegExp(
          r'was (?:debited|credited) with etb',
          caseSensitive: false,
        ).hasMatch(parseText) ||
        RegExp(
          r'you have successfully transferred etb',
          caseSensitive: false,
        ).hasMatch(parseText) ||
        RegExp(
          r'you have (?:transferred|paid|received) etb',
          caseSensitive: false,
        ).hasMatch(parseText) ||
        RegExp(
          r'\b(?:a\s+)?debit\s+(?:transaction|alert)\s+of\s+(?:ETB\s*[0-9,]+(?:\.[0-9]{1,2})?|[0-9,]+(?:\.[0-9]{1,2})?\s*ETB)\s+(?:has\s+|was\s+)?occurred\s+on\s+your\s+account\b',
          caseSensitive: false,
        ).hasMatch(parseText) ||
        (RegExp(
              r'is locked from your account',
              caseSensitive: false,
            ).hasMatch(parseText) &&
            RegExp(r'pos transaction', caseSensitive: false)
                .hasMatch(parseText));
  }

  static bool _matchesNonTransactionalNoise(String rawSmsText) {
    if (_hasCompletedTransactionMarker(rawSmsText)) return false;
    final lower = rawSmsText.toLowerCase();
    return _nonTransactionalNoiseMarkers.any(lower.contains);
  }

  static String? _nonTransactionalIgnoreReason(
    SmsProvider provider,
    String rawSmsText,
  ) {
    if (_matchesNonTransactionalNoise(rawSmsText)) {
      return 'Ignored non-transactional ${provider.displayName} security/promotional notice.';
    }
    return null;
  }

  // --------------------------------------------------------------------------
  // 1. Bank of Abyssinia (BOA) Parser
  // --------------------------------------------------------------------------

  static SmsParseOutcome parseBoaSms(
    String rawSmsText, {
    required DateTime receivedAtUtc,
    bool isReceivedAtEstimated = false,
    List<AccountModel> accounts = const [],
    List<TransactionCategoryModel> categories = const [],
  }) {
    final trimmed = rawSmsText.trim();
    final ignoreReason =
        _nonTransactionalIgnoreReason(SmsProvider.boa, trimmed);
    if (ignoreReason != null) {
      return SmsParseOutcome.ignored(
        provider: SmsProvider.boa,
        ignoreReason: ignoreReason,
      );
    }

    final fingerprint = computeSmsFingerprint(trimmed);
    final receipt = extractReceiptUrlAndRef(trimmed);
    final explicitDt = extractExplicitSmsBodyDateTime(trimmed);
    final isDateEstimated = explicitDt == null && isReceivedAtEstimated;
    final nowUtc = receivedAtUtc.toUtc();

    // POS Locked / Authorization notice — MUST NOT create a normal expense draft
    if (RegExp(r'is\s+locked\s+from\s+your\s+account', caseSensitive: false)
            .hasMatch(trimmed) ||
        RegExp(r'pos\s+transaction', caseSensitive: false).hasMatch(trimmed)) {
      final posMatch = RegExp(
        r'ETB\s+([0-9,]+(?:\.[0-9]{1,2})?)\s+is\s+locked\s+from\s+your\s+account\s+([0-9*xX]+).*?due\s+to\s+pos\s+transaction(?:\s+at\s+([^.\n]+))?(?:\.\s*your\s+available\s+balance\s+is\s+ETB\s+([0-9,]+(?:\.[0-9]{1,2})?))?',
        caseSensitive: false,
        dotAll: true,
      ).firstMatch(trimmed);

      final lockedAmount = posMatch?.group(1) != null
          ? (parseSmsAmountToCents(posMatch!.group(1)!) ?? 0)
          : 0;
      final availRaw = posMatch?.group(4) ??
          RegExp(
            r'available\s+balance(?:\s+is|:)\s*ETB\s+([0-9,]+(?:\.[0-9]{1,2})?)',
            caseSensitive: false,
          ).firstMatch(trimmed)?.group(1);
      final reportedBalance =
          availRaw != null ? parseSmsAmountToCents(availRaw) : null;
      final accountHint = maskAccountOrPhoneHint(posMatch?.group(2));
      final matchedAccountId = suggestEtbAccountForProvider(
        SmsProvider.boa,
        accounts,
        accountHint: accountHint,
      );

      return SmsParseOutcome.draft(
        FinanceSmsDraftModel(
          id: _buildDeterministicDraftId(
            SmsProvider.boa,
            fingerprint,
            receipt.queryRef,
          ),
          provider: SmsProvider.boa,
          fingerprint: fingerprint,
          transactionReference: receipt.queryRef,
          receiptUrl: receipt.receiptUrl,
          suggestedType: SmsSuggestedTransactionType.unknown,
          direction: SmsDirection.uncertain,
          principalCents: lockedAmount,
          accountHint: accountHint,
          counterpartyName: _cleanCounterpartyName(posMatch?.group(3)),
          reportedBalanceCents: reportedBalance,
          transactionTimestampUtc: explicitDt?.timestampUtc,
          transactionDateIso: explicitDt?.dateIso,
          receivedAtUtc: nowUtc,
          isDateEstimated: isDateEstimated,
          confidence: SmsParseConfidence.unrecognized,
          status: SmsDraftStatus.unrecognized,
          isNonLedgerNotice: true,
          parseNotes:
              'POS authorization lock notice — informational only; not a completed debit and cannot be posted as an expense.',
          suggestedAccountId: matchedAccountId,
          rawSmsText: trimmed,
          createdAt: nowUtc,
          updatedAt: nowUtc,
        ),
        provider: SmsProvider.boa,
      );
    }

    // BOA Debit
    final debitMatch = RegExp(
      r'your\s+account\s+([0-9*xX]+)\s+(?:was|has\s+been)\s+debited\s+with\s+ETB\s+([0-9,]+(?:\.[0-9]{1,2})?)(?:\s+(?:for|to|at|by)\s+([^.\n]+?))?(?=\s+(?:including|with\s+(?:the\s+)?total|(?:transfer|service)\s+(?:charge|fee)|VAT|Disaster\s+Recovery)|\.(?:\s|$)|,\s|https?:|$)',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(trimmed);

    if (debitMatch != null) {
      final accountHint = maskAccountOrPhoneHint(debitMatch.group(1));
      final matchedAccountId = suggestEtbAccountForProvider(
        SmsProvider.boa,
        accounts,
        accountHint: accountHint,
      );
      final headlineCents = parseSmsAmountToCents(debitMatch.group(2)!);
      final counterpartyName = _cleanCounterpartyName(debitMatch.group(3));
      final balanceRaw = RegExp(
        r'available\s+balance(?:\s+is|:)\s*ETB\s+([0-9,]+(?:\.[0-9]{1,2})?)',
        caseSensitive: false,
      ).firstMatch(trimmed)?.group(1);
      final reportedBalance =
          balanceRaw != null ? parseSmsAmountToCents(balanceRaw) : null;

      if (headlineCents == null || headlineCents <= 0) {
        return SmsParseOutcome.draft(
          FinanceSmsDraftModel(
            id: _buildDeterministicDraftId(
              SmsProvider.boa,
              fingerprint,
              receipt.queryRef,
            ),
            provider: SmsProvider.boa,
            fingerprint: fingerprint,
            transactionReference: receipt.queryRef,
            receiptUrl: receipt.receiptUrl,
            suggestedType: SmsSuggestedTransactionType.unknown,
            direction: SmsDirection.outgoing,
            principalCents: 0,
            accountHint: accountHint,
            transactionTimestampUtc: explicitDt?.timestampUtc,
            transactionDateIso: explicitDt?.dateIso,
            receivedAtUtc: nowUtc,
            isDateEstimated: isDateEstimated,
            confidence: SmsParseConfidence.unrecognized,
            status: SmsDraftStatus.unrecognized,
            isNonLedgerNotice: true,
            parseNotes:
                'BOA debit message could not parse a positive ETB amount.',
            rawSmsText: trimmed,
            createdAt: nowUtc,
            updatedAt: nowUtc,
          ),
          provider: SmsProvider.boa,
        );
      }

      final debitTotals = _resolveDebitFeesAndPrincipal(trimmed, headlineCents);

      return SmsParseOutcome.draft(
        FinanceSmsDraftModel(
          id: _buildDeterministicDraftId(
            SmsProvider.boa,
            fingerprint,
            receipt.queryRef,
          ),
          provider: SmsProvider.boa,
          fingerprint: fingerprint,
          transactionReference: receipt.queryRef,
          receiptUrl: receipt.receiptUrl,
          suggestedType: SmsSuggestedTransactionType.expense,
          direction: SmsDirection.outgoing,
          principalCents: debitTotals.principalCents,
          serviceFeeCents: debitTotals.serviceFeeCents,
          vatCents: debitTotals.vatCents,
          otherChargesCents: debitTotals.otherChargesCents,
          totalAmountCents: debitTotals.totalAmountCents,
          hasAmountMismatch: debitTotals.hasAmountMismatch,
          accountHint: accountHint,
          counterpartyName: counterpartyName,
          reportedBalanceCents: reportedBalance,
          transactionTimestampUtc: explicitDt?.timestampUtc,
          transactionDateIso: explicitDt?.dateIso,
          receivedAtUtc: nowUtc,
          isDateEstimated: isDateEstimated,
          confidence: debitTotals.hasAmountMismatch
              ? SmsParseConfidence.medium
              : (receipt.queryRef != null || reportedBalance != null)
                  ? SmsParseConfidence.high
                  : SmsParseConfidence.medium,
          status: SmsDraftStatus.needsReview,
          isNonLedgerNotice: false,
          parseNotes: debitTotals.mismatchNote,
          suggestedAccountId: matchedAccountId,
          suggestedCategoryId: suggestCategoryForDraft(
            SmsSuggestedTransactionType.expense,
            categories,
          ),
          rawSmsText: trimmed,
          createdAt: nowUtc,
          updatedAt: nowUtc,
        ),
        provider: SmsProvider.boa,
      );
    }

    // BOA Credit
    final creditMatch = RegExp(
      r'your\s+account\s+([0-9*xX]+)\s+was\s+credited\s+with\s+ETB\s+([0-9,]+(?:\.[0-9]{1,2})?)(?:\s+by\s+([^.\n]+?))?(?=\.(?:\s|$)|,\s|https?:|$)',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(trimmed);

    if (creditMatch != null) {
      final accountHint = maskAccountOrPhoneHint(creditMatch.group(1));
      final matchedAccountId = suggestEtbAccountForProvider(
        SmsProvider.boa,
        accounts,
        accountHint: accountHint,
      );
      final principalCents = parseSmsAmountToCents(creditMatch.group(2)!);
      final counterpartyName = _cleanCounterpartyName(creditMatch.group(3));
      final balanceRaw = RegExp(
        r'available\s+balance(?:\s+is|:)\s*ETB\s+([0-9,]+(?:\.[0-9]{1,2})?)',
        caseSensitive: false,
      ).firstMatch(trimmed)?.group(1);
      final reportedBalance =
          balanceRaw != null ? parseSmsAmountToCents(balanceRaw) : null;

      if (principalCents == null || principalCents <= 0) {
        return SmsParseOutcome.draft(
          FinanceSmsDraftModel(
            id: _buildDeterministicDraftId(
              SmsProvider.boa,
              fingerprint,
              receipt.queryRef,
            ),
            provider: SmsProvider.boa,
            fingerprint: fingerprint,
            transactionReference: receipt.queryRef,
            receiptUrl: receipt.receiptUrl,
            suggestedType: SmsSuggestedTransactionType.unknown,
            direction: SmsDirection.incoming,
            principalCents: 0,
            accountHint: accountHint,
            transactionTimestampUtc: explicitDt?.timestampUtc,
            transactionDateIso: explicitDt?.dateIso,
            receivedAtUtc: nowUtc,
            isDateEstimated: isDateEstimated,
            confidence: SmsParseConfidence.unrecognized,
            status: SmsDraftStatus.unrecognized,
            isNonLedgerNotice: true,
            parseNotes:
                'BOA credit message could not parse a positive ETB amount.',
            rawSmsText: trimmed,
            createdAt: nowUtc,
            updatedAt: nowUtc,
          ),
          provider: SmsProvider.boa,
        );
      }

      return SmsParseOutcome.draft(
        FinanceSmsDraftModel(
          id: _buildDeterministicDraftId(
            SmsProvider.boa,
            fingerprint,
            receipt.queryRef,
          ),
          provider: SmsProvider.boa,
          fingerprint: fingerprint,
          transactionReference: receipt.queryRef,
          receiptUrl: receipt.receiptUrl,
          suggestedType: SmsSuggestedTransactionType.income,
          direction: SmsDirection.incoming,
          principalCents: principalCents,
          totalAmountCents: principalCents,
          accountHint: accountHint,
          counterpartyName: counterpartyName,
          reportedBalanceCents: reportedBalance,
          transactionTimestampUtc: explicitDt?.timestampUtc,
          transactionDateIso: explicitDt?.dateIso,
          receivedAtUtc: nowUtc,
          isDateEstimated: isDateEstimated,
          confidence: (receipt.queryRef != null || reportedBalance != null)
              ? SmsParseConfidence.high
              : SmsParseConfidence.medium,
          status: SmsDraftStatus.needsReview,
          isNonLedgerNotice: false,
          suggestedAccountId: matchedAccountId,
          suggestedCategoryId: suggestCategoryForDraft(
            SmsSuggestedTransactionType.income,
            categories,
          ),
          rawSmsText: trimmed,
          createdAt: nowUtc,
          updatedAt: nowUtc,
        ),
        provider: SmsProvider.boa,
      );
    }

    return SmsParseOutcome.draft(
      FinanceSmsDraftModel(
        id: _buildDeterministicDraftId(
          SmsProvider.boa,
          fingerprint,
          receipt.queryRef,
        ),
        provider: SmsProvider.boa,
        fingerprint: fingerprint,
        transactionReference: receipt.queryRef,
        receiptUrl: receipt.receiptUrl,
        suggestedType: SmsSuggestedTransactionType.unknown,
        direction: SmsDirection.uncertain,
        principalCents: 0,
        transactionTimestampUtc: explicitDt?.timestampUtc,
        transactionDateIso: explicitDt?.dateIso,
        receivedAtUtc: nowUtc,
        isDateEstimated: isDateEstimated,
        confidence: SmsParseConfidence.unrecognized,
        status: SmsDraftStatus.unrecognized,
        isNonLedgerNotice: true,
        parseNotes:
            'Unrecognized Bank of Abyssinia message format; saved for review without posting.',
        rawSmsText: trimmed,
        createdAt: nowUtc,
        updatedAt: nowUtc,
      ),
      provider: SmsProvider.boa,
    );
  }

  // --------------------------------------------------------------------------
  // 2. Commercial Bank of Ethiopia (CBE) Parser
  // --------------------------------------------------------------------------

  static final RegExp _cbeDebitVerbAmountRe = RegExp(
    r'\s+(?:was|has\s+been|is)\s+debited\s+(?:with|by)\s+ETB\s*([0-9,]+(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  static final RegExp _cbeDebitOccurredPhraseRe = RegExp(
    r'\b(?:a\s+)?debit\s+(?:transaction|alert)\s+of\s+(?:ETB\s*([0-9,]+(?:\.[0-9]{1,2})?)|([0-9,]+(?:\.[0-9]{1,2})?)\s*ETB)\s+(?:has\s+|was\s+)?occurred\s+on\s+your\s+account\s+',
    caseSensitive: false,
  );

  static final RegExp _cbeDebitCounterpartyRe = RegExp(
    r'^\s+(?:for|to|at|by)\s+([^.\n]+?)(?=\s+(?:including|incl\.?|inclusive\s+of|with\s+(?:(?:the|a)\s+)?total|for\s+a\s+total|total\s+(?:debit|debited|paid|deducted|amount(?:\s+(?:paid|deducted|debited))?)|(?:transfer|service)\s+(?:charge|fee)|S\.?\s*charge|VAT|Disaster\s+Recovery|on\s+(?:\d{2}[/-]\d{2}[/-]\d{4}|\d{4}[/-]\d{2}[/-]\d{2}))|\.(?:\s|$)|,\s|https?:|$)',
    caseSensitive: false,
    dotAll: true,
  );

  static const int _maxCbeAccountTokenLength = 64;

  static bool _isCbeAccountTokenChar(int cu) =>
      (cu >= 0x30 && cu <= 0x39) || cu == 0x2A || cu == 0x78 || cu == 0x58;

  static bool _isHorizontalSpace(int cu) => cu == 0x20 || cu == 0x09;

  static bool _isWhitespace(int cu) =>
      cu == 0x20 || cu == 0x09 || cu == 0x0A || cu == 0x0D;

  static bool _isAsciiLetter(int cu) =>
      (cu >= 0x41 && cu <= 0x5A) || (cu >= 0x61 && cu <= 0x7A);

  static bool _isAsciiWordChar(int cu) =>
      _isAsciiLetter(cu) || (cu >= 0x30 && cu <= 0x39) || cu == 0x5F;

  /// Validates and compacts a bounded CBE account token (digits, `*`, `x`/`X`,
  /// and optional horizontal spacing). Rejects empty, oversized, or non-mask
  /// tokens in strict linear time.
  static String? _normalizeAndValidateCbeAccountToken(String rawToken) {
    final trimmed = rawToken.trim();
    if (trimmed.isEmpty) return null;
    final buf = StringBuffer();
    var hasDigitOrStar = false;
    for (var i = 0; i < trimmed.length; i++) {
      final cu = trimmed.codeUnitAt(i);
      if (_isHorizontalSpace(cu)) continue;
      if (!_isCbeAccountTokenChar(cu)) return null;
      if (buf.length >= _maxCbeAccountTokenLength) return null;
      if ((cu >= 0x30 && cu <= 0x39) || cu == 0x2A) {
        hasDigitOrStar = true;
      }
      buf.writeCharCode(cu);
    }
    if (buf.isEmpty || !hasDigitOrStar) return null;
    return buf.toString();
  }

  /// Checks case-insensitively that [text] immediately before [endIndex] ends
  /// with [wordsReversed] separated by whitespace on a word boundary.
  static bool _endsWithWordsBefore(
    String text,
    int endIndex,
    List<String> wordsReversed,
  ) {
    var pos = endIndex;
    for (final expectedWord in wordsReversed) {
      final wsEnd = pos;
      while (pos > 0 && _isWhitespace(text.codeUnitAt(pos - 1))) {
        pos--;
      }
      if (pos == wsEnd) return false;
      final wordEnd = pos;
      while (pos > 0 && _isAsciiLetter(text.codeUnitAt(pos - 1))) {
        pos--;
      }
      if (wordEnd - pos != expectedWord.length) return false;
      final actual = text.substring(pos, wordEnd).toLowerCase();
      if (actual != expectedWord) return false;
    }
    if (pos > 0 && _isAsciiWordChar(text.codeUnitAt(pos - 1))) {
      return false;
    }
    return true;
  }

  /// Staged, linear-time CBE debit alert matcher supporting both
  /// `"your account <TOKEN> was/has been/is debited with/by ETB <AMT>"` and
  /// `"[a] debit transaction/alert of ETB <AMT> [has/was] occurred on your account <TOKEN>"`.
  static ({
    String accountToken,
    String rawHeadlineAmount,
    String? rawCounterparty,
  })? _extractCbeDebitAccountMatch(String parseText) {
    // Stage 1A: "your account <TOKEN> was/has been/is debited with/by ETB <AMT>"
    for (final verbMatch in _cbeDebitVerbAmountRe.allMatches(parseText)) {
      var scanStart = verbMatch.start;
      while (scanStart > 0) {
        final cu = parseText.codeUnitAt(scanStart - 1);
        if (_isCbeAccountTokenChar(cu) || _isHorizontalSpace(cu)) {
          scanStart--;
        } else {
          break;
        }
      }
      final rawSlice = parseText.substring(scanStart, verbMatch.start);
      final rawToken = rawSlice.trim();
      final normalized = _normalizeAndValidateCbeAccountToken(rawToken);
      if (normalized == null) continue;
      final leadingOffset = rawSlice.indexOf(rawToken);
      final tokenStart = scanStart + leadingOffset;
      if (!_endsWithWordsBefore(
        parseText,
        tokenStart,
        const <String>['account', 'your'],
      )) {
        continue;
      }
      final tail = parseText.substring(verbMatch.end);
      final cpMatch = _cbeDebitCounterpartyRe.firstMatch(tail);
      return (
        accountToken: normalized,
        rawHeadlineAmount: verbMatch.group(1)!,
        rawCounterparty: cpMatch?.group(1),
      );
    }

    // Stage 1B: "A debit transaction/alert of ETB <AMT> [has/was] occurred on your account <TOKEN>"
    for (final phraseMatch in _cbeDebitOccurredPhraseRe.allMatches(parseText)) {
      var idx = phraseMatch.end;
      final len = parseText.length;
      while (idx < len) {
        final cu = parseText.codeUnitAt(idx);
        if (_isCbeAccountTokenChar(cu) || _isHorizontalSpace(cu)) {
          idx++;
        } else {
          break;
        }
      }
      var tokenEnd = idx;
      while (tokenEnd > phraseMatch.end &&
          _isHorizontalSpace(parseText.codeUnitAt(tokenEnd - 1))) {
        tokenEnd--;
      }
      if (tokenEnd == idx &&
          idx < len &&
          _isAsciiWordChar(parseText.codeUnitAt(idx))) {
        continue;
      }
      final rawToken = parseText.substring(phraseMatch.end, tokenEnd);
      final normalized = _normalizeAndValidateCbeAccountToken(rawToken);
      if (normalized == null) continue;
      final tail = parseText.substring(tokenEnd);
      final cpMatch = _cbeDebitCounterpartyRe.firstMatch(tail);
      return (
        accountToken: normalized,
        rawHeadlineAmount: phraseMatch.group(1) ?? phraseMatch.group(2)!,
        rawCounterparty: cpMatch?.group(1),
      );
    }

    return null;
  }

  static final RegExp _telebirrTxRefClauseRe = RegExp(
    r'(?:(?:your\s+transaction\s+number\s+is|by\s+(?:transaction\s+(?:number|no\.?|id)|txn\s+(?:number|no\.?|id)))(?:[:#]\s*|\s+)|(?:transaction\s+(?:number|no\.?|id)|txn\s+(?:number|no\.?|id))\s*(?:is(?:\s*[:#]\s*|\s+)|[:#]\s*))([A-Za-z0-9_-]+)',
    caseSensitive: false,
  );

  static final RegExp _telebirrPlausibleRefRe =
      RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{5,39}$');

  static final RegExp _pureDateTokenRe = RegExp(
    r'^(?:\d{4}[-/]\d{2}[-/]\d{2}|\d{2}[-/]\d{2}[-/]\d{4})$',
  );

  static bool _isPlausibleTelebirrRef(String? rawToken) {
    if (rawToken == null) return false;
    final trimmed = rawToken.trim();
    if (!_telebirrPlausibleRefRe.hasMatch(trimmed)) return false;
    if (_pureDateTokenRe.hasMatch(trimmed)) return false;
    // Reject ordinary prose/error words (e.g. "failed", "missing", "error").
    return RegExp(r'\d').hasMatch(trimmed);
  }

  static String? _extractPlausibleTelebirrRef(String parseText) {
    for (final match in _telebirrTxRefClauseRe.allMatches(parseText)) {
      final candidate = match.group(1);
      if (_isPlausibleTelebirrRef(candidate)) {
        return candidate!.trim();
      }
    }
    return null;
  }

  static SmsParseOutcome parseCbeSms(
    String rawSmsText, {
    required DateTime receivedAtUtc,
    bool isReceivedAtEstimated = false,
    List<AccountModel> accounts = const [],
    List<TransactionCategoryModel> categories = const [],
  }) {
    final trimmed = rawSmsText.trim();
    final ignoreReason =
        _nonTransactionalIgnoreReason(SmsProvider.cbe, trimmed);
    if (ignoreReason != null) {
      return SmsParseOutcome.ignored(
        provider: SmsProvider.cbe,
        ignoreReason: ignoreReason,
      );
    }

    final parseText = _decodeHtmlEntitiesForParsing(trimmed);
    final fingerprint = computeSmsFingerprint(trimmed);
    final receipt = extractReceiptUrlAndRef(parseText);
    final explicitDt = extractExplicitSmsBodyDateTime(parseText);
    final isDateEstimated = explicitDt == null && isReceivedAtEstimated;
    final refTokenMatch = RegExp(
      r'(?:ref(?:erence)?(?:\s*no\.?)?|trx)\s*[:#]?\s*([A-Za-z0-9_-]{6,})',
      caseSensitive: false,
    ).firstMatch(parseText);
    final txRef = receipt.queryRef ?? refTokenMatch?.group(1);
    final nowUtc = receivedAtUtc.toUtc();

    // CBE Outgoing
    final outgoingMatch = RegExp(
      r'you\s+have\s+(?:successfully\s+)?transferred\s+ETB\s+([0-9,]+(?:\.[0-9]{1,2})?)\s+from\s+(?:account\s+)?([0-9*xX]+)\s+to\s+(?:account\s+|(telebirr)\s+)?([0-9*xX]+)(?:\s*\(([^)]+)\))?',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(parseText);

    if (outgoingMatch != null) {
      final headlineCents = parseSmsAmountToCents(outgoingMatch.group(1)!);
      final accountHint = maskAccountOrPhoneHint(outgoingMatch.group(2));
      final matchedAccountId = suggestEtbAccountForProvider(
        SmsProvider.cbe,
        accounts,
        accountHint: accountHint,
      );
      final counterpartyHint = maskAccountOrPhoneHint(outgoingMatch.group(4));
      final counterpartyName = _cleanCounterpartyName(
        outgoingMatch.group(5) ?? outgoingMatch.group(3),
      );

      if (headlineCents == null || headlineCents <= 0) {
        return SmsParseOutcome.draft(
          FinanceSmsDraftModel(
            id: _buildDeterministicDraftId(SmsProvider.cbe, fingerprint, txRef),
            provider: SmsProvider.cbe,
            fingerprint: fingerprint,
            transactionReference: txRef,
            receiptUrl: receipt.receiptUrl,
            suggestedType: SmsSuggestedTransactionType.unknown,
            direction: SmsDirection.outgoing,
            principalCents: 0,
            accountHint: accountHint,
            transactionTimestampUtc: explicitDt?.timestampUtc,
            transactionDateIso: explicitDt?.dateIso,
            receivedAtUtc: nowUtc,
            isDateEstimated: isDateEstimated,
            confidence: SmsParseConfidence.unrecognized,
            status: SmsDraftStatus.unrecognized,
            isNonLedgerNotice: true,
            parseNotes:
                'CBE outgoing message could not parse a positive principal ETB amount.',
            rawSmsText: trimmed,
            createdAt: nowUtc,
            updatedAt: nowUtc,
          ),
          provider: SmsProvider.cbe,
        );
      }

      final balanceRaw = RegExp(
        r'(?:your\s+current\s+balance|available\s+balance)\s*(?:is|:)\s*(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)',
        caseSensitive: false,
      ).firstMatch(parseText)?.group(1);

      final debitTotals =
          _resolveDebitFeesAndPrincipal(parseText, headlineCents);
      final principalCents = debitTotals.principalCents;
      final serviceFeeCents = debitTotals.serviceFeeCents;
      final vatCents = debitTotals.vatCents;
      final otherChargesCents = debitTotals.otherChargesCents;
      final hasAmountMismatch = debitTotals.hasAmountMismatch;
      final totalAmountCents = debitTotals.totalAmountCents;
      final reportedBalance =
          balanceRaw != null ? parseSmsAmountToCents(balanceRaw) : null;

      final probeDraft = FinanceSmsDraftModel(
        id: '',
        provider: SmsProvider.cbe,
        fingerprint: fingerprint,
        suggestedType: SmsSuggestedTransactionType.transfer,
        direction: SmsDirection.outgoing,
        principalCents: principalCents,
        serviceFeeCents: serviceFeeCents,
        vatCents: vatCents,
        otherChargesCents: otherChargesCents,
        hasAmountMismatch: hasAmountMismatch,
        counterpartyName: counterpartyName,
        counterpartyHint: counterpartyHint,
        suggestedAccountId: matchedAccountId,
        receivedAtUtc: nowUtc,
        confidence: SmsParseConfidence.high,
        status: SmsDraftStatus.needsReview,
        rawSmsText: trimmed,
      );
      final matchedDestinationId = accounts.isNotEmpty
          ? suggestTransferDestinationAccount(probeDraft, accounts)
          : null;

      final suggestedType = matchedDestinationId != null
          ? SmsSuggestedTransactionType.transfer
          : SmsSuggestedTransactionType.expense;

      final notes = <String>[];
      if (debitTotals.mismatchNote != null) {
        notes.add(debitTotals.mismatchNote!);
      }
      notes.add(
        'Outgoing CBE transfer can be approved as an Expense or an Internal Transfer.',
      );

      final suggestedCategoryId =
          suggestedType == SmsSuggestedTransactionType.expense
              ? suggestCategoryForDraft(suggestedType, categories)
              : null;

      return SmsParseOutcome.draft(
        FinanceSmsDraftModel(
          id: _buildDeterministicDraftId(SmsProvider.cbe, fingerprint, txRef),
          provider: SmsProvider.cbe,
          fingerprint: fingerprint,
          transactionReference: txRef,
          receiptUrl: receipt.receiptUrl,
          suggestedType: suggestedType,
          direction: SmsDirection.outgoing,
          principalCents: principalCents,
          serviceFeeCents: serviceFeeCents,
          vatCents: vatCents,
          otherChargesCents: otherChargesCents,
          totalAmountCents: totalAmountCents,
          hasAmountMismatch: hasAmountMismatch,
          accountHint: accountHint,
          counterpartyName: counterpartyName,
          counterpartyHint: counterpartyHint,
          reportedBalanceCents: reportedBalance,
          transactionTimestampUtc: explicitDt?.timestampUtc,
          transactionDateIso: explicitDt?.dateIso,
          receivedAtUtc: nowUtc,
          isDateEstimated: isDateEstimated,
          confidence: hasAmountMismatch
              ? SmsParseConfidence.medium
              : SmsParseConfidence.high,
          status: SmsDraftStatus.needsReview,
          isNonLedgerNotice: false,
          parseNotes: notes.join(' '),
          suggestedAccountId: matchedAccountId,
          suggestedCategoryId: suggestedCategoryId,
          rawSmsText: trimmed,
          createdAt: nowUtc,
          updatedAt: nowUtc,
        ),
        provider: SmsProvider.cbe,
      );
    }

    // CBE Incoming
    final incomingMatch = RegExp(
      r'you\s+have\s+received\s+ETB\s+([0-9,]+(?:\.[0-9]{1,2})?)\s+from\s+account\s+([0-9*xX]+)(?:\s*\(([^)]+)\))?\s+to\s+your\s+account\s+([0-9*xX]+)',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(parseText);

    if (incomingMatch != null) {
      final principalCents = parseSmsAmountToCents(incomingMatch.group(1)!);
      final counterpartyHint = maskAccountOrPhoneHint(incomingMatch.group(2));
      final counterpartyName = _cleanCounterpartyName(incomingMatch.group(3));
      final accountHint = maskAccountOrPhoneHint(incomingMatch.group(4));
      final matchedAccountId = suggestEtbAccountForProvider(
        SmsProvider.cbe,
        accounts,
        accountHint: accountHint,
      );
      final balanceRaw = RegExp(
        r'(?:your\s+current\s+balance|available\s+balance)\s*(?:is|:)\s*(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)',
        caseSensitive: false,
      ).firstMatch(trimmed)?.group(1);
      final reportedBalance =
          balanceRaw != null ? parseSmsAmountToCents(balanceRaw) : null;

      if (principalCents == null || principalCents <= 0) {
        return SmsParseOutcome.draft(
          FinanceSmsDraftModel(
            id: _buildDeterministicDraftId(SmsProvider.cbe, fingerprint, txRef),
            provider: SmsProvider.cbe,
            fingerprint: fingerprint,
            transactionReference: txRef,
            receiptUrl: receipt.receiptUrl,
            suggestedType: SmsSuggestedTransactionType.unknown,
            direction: SmsDirection.incoming,
            principalCents: 0,
            accountHint: accountHint,
            transactionTimestampUtc: explicitDt?.timestampUtc,
            transactionDateIso: explicitDt?.dateIso,
            receivedAtUtc: nowUtc,
            isDateEstimated: isDateEstimated,
            confidence: SmsParseConfidence.unrecognized,
            status: SmsDraftStatus.unrecognized,
            isNonLedgerNotice: true,
            parseNotes:
                'CBE incoming message could not parse a positive ETB amount.',
            rawSmsText: trimmed,
            createdAt: nowUtc,
            updatedAt: nowUtc,
          ),
          provider: SmsProvider.cbe,
        );
      }

      return SmsParseOutcome.draft(
        FinanceSmsDraftModel(
          id: _buildDeterministicDraftId(SmsProvider.cbe, fingerprint, txRef),
          provider: SmsProvider.cbe,
          fingerprint: fingerprint,
          transactionReference: txRef,
          receiptUrl: receipt.receiptUrl,
          suggestedType: SmsSuggestedTransactionType.income,
          direction: SmsDirection.incoming,
          principalCents: principalCents,
          totalAmountCents: principalCents,
          accountHint: accountHint,
          counterpartyName: counterpartyName,
          counterpartyHint: counterpartyHint,
          reportedBalanceCents: reportedBalance,
          transactionTimestampUtc: explicitDt?.timestampUtc,
          transactionDateIso: explicitDt?.dateIso,
          receivedAtUtc: nowUtc,
          isDateEstimated: isDateEstimated,
          confidence: SmsParseConfidence.high,
          status: SmsDraftStatus.needsReview,
          isNonLedgerNotice: false,
          suggestedAccountId: matchedAccountId,
          suggestedCategoryId: suggestCategoryForDraft(
            SmsSuggestedTransactionType.income,
            categories,
          ),
          rawSmsText: trimmed,
          createdAt: nowUtc,
          updatedAt: nowUtc,
        ),
        provider: SmsProvider.cbe,
      );
    }

    // CBE Account Debit alert ("Your account ... was/has been/is debited with/by ETB ..."
    // or "A debit transaction of ETB ... has occurred on your account ...")
    // Uses staged linear-time token scanning to avoid nested-quantifier
    // backtracking on malformed or adversarial inputs.
    final cbeDebitMatch = _extractCbeDebitAccountMatch(parseText);

    if (cbeDebitMatch != null) {
      final rawAccountToken = cbeDebitMatch.accountToken;
      final rawHeadlineAmount = cbeDebitMatch.rawHeadlineAmount;
      final rawCounterparty = cbeDebitMatch.rawCounterparty;

      final accountHint = maskAccountOrPhoneHint(rawAccountToken);
      final matchedAccountId = suggestEtbAccountForProvider(
        SmsProvider.cbe,
        accounts,
        accountHint: accountHint,
      );
      final headlineCents = parseSmsAmountToCents(rawHeadlineAmount);
      final counterpartyName = _cleanCounterpartyName(rawCounterparty);
      final balanceRaw = RegExp(
        r'(?:(?:your\s+)?(?:current|available|remaining)(?:\s+account)?\s+balance)(?:\s+is|:)\s*(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)(?:\s*ETB)?',
        caseSensitive: false,
      ).firstMatch(parseText)?.group(1);
      final reportedBalance =
          balanceRaw != null ? parseSmsAmountToCents(balanceRaw) : null;

      if (headlineCents == null || headlineCents <= 0) {
        return SmsParseOutcome.draft(
          FinanceSmsDraftModel(
            id: _buildDeterministicDraftId(SmsProvider.cbe, fingerprint, txRef),
            provider: SmsProvider.cbe,
            fingerprint: fingerprint,
            transactionReference: txRef,
            receiptUrl: receipt.receiptUrl,
            suggestedType: SmsSuggestedTransactionType.unknown,
            direction: SmsDirection.outgoing,
            principalCents: 0,
            accountHint: accountHint,
            transactionTimestampUtc: explicitDt?.timestampUtc,
            transactionDateIso: explicitDt?.dateIso,
            receivedAtUtc: nowUtc,
            isDateEstimated: isDateEstimated,
            confidence: SmsParseConfidence.unrecognized,
            status: SmsDraftStatus.unrecognized,
            isNonLedgerNotice: true,
            parseNotes:
                'CBE debit message could not parse a positive ETB amount.',
            rawSmsText: trimmed,
            createdAt: nowUtc,
            updatedAt: nowUtc,
          ),
          provider: SmsProvider.cbe,
        );
      }

      final debitTotals =
          _resolveDebitFeesAndPrincipal(parseText, headlineCents);

      return SmsParseOutcome.draft(
        FinanceSmsDraftModel(
          id: _buildDeterministicDraftId(SmsProvider.cbe, fingerprint, txRef),
          provider: SmsProvider.cbe,
          fingerprint: fingerprint,
          transactionReference: txRef,
          receiptUrl: receipt.receiptUrl,
          suggestedType: SmsSuggestedTransactionType.expense,
          direction: SmsDirection.outgoing,
          principalCents: debitTotals.principalCents,
          serviceFeeCents: debitTotals.serviceFeeCents,
          vatCents: debitTotals.vatCents,
          otherChargesCents: debitTotals.otherChargesCents,
          totalAmountCents: debitTotals.totalAmountCents,
          hasAmountMismatch: debitTotals.hasAmountMismatch,
          accountHint: accountHint,
          counterpartyName: counterpartyName,
          reportedBalanceCents: reportedBalance,
          transactionTimestampUtc: explicitDt?.timestampUtc,
          transactionDateIso: explicitDt?.dateIso,
          receivedAtUtc: nowUtc,
          isDateEstimated: isDateEstimated,
          confidence: debitTotals.hasAmountMismatch
              ? SmsParseConfidence.medium
              : (txRef != null || reportedBalance != null)
                  ? SmsParseConfidence.high
                  : SmsParseConfidence.medium,
          status: SmsDraftStatus.needsReview,
          isNonLedgerNotice: false,
          parseNotes: debitTotals.mismatchNote,
          suggestedAccountId: matchedAccountId,
          suggestedCategoryId: suggestCategoryForDraft(
            SmsSuggestedTransactionType.expense,
            categories,
          ),
          rawSmsText: trimmed,
          createdAt: nowUtc,
          updatedAt: nowUtc,
        ),
        provider: SmsProvider.cbe,
      );
    }

    // CBE Account Credit alert ("Your account ... was/has been credited with ETB ...")
    final creditAccountMatch = RegExp(
      r'your\s+account\s+([0-9*xX]+)\s+(?:was|has\s+been)\s+credited\s+with\s+ETB\s+([0-9,]+(?:\.[0-9]{1,2})?)(?:\s+(?:by|from)\s+([^.\n]+?))?(?=\.(?:\s|$)|,\s|https?:|$)',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(trimmed);

    if (creditAccountMatch != null) {
      final accountHint = maskAccountOrPhoneHint(creditAccountMatch.group(1));
      final matchedAccountId = suggestEtbAccountForProvider(
        SmsProvider.cbe,
        accounts,
        accountHint: accountHint,
      );
      final principalCents =
          parseSmsAmountToCents(creditAccountMatch.group(2)!);
      final counterpartyName =
          _cleanCounterpartyName(creditAccountMatch.group(3));
      final balanceRaw = RegExp(
        r'(?:(?:your\s+)?current\s+balance|available\s+balance)(?:\s+is|:)\s*ETB\s+([0-9,]+(?:\.[0-9]{1,2})?)',
        caseSensitive: false,
      ).firstMatch(trimmed)?.group(1);
      final reportedBalance =
          balanceRaw != null ? parseSmsAmountToCents(balanceRaw) : null;

      if (principalCents == null || principalCents <= 0) {
        return SmsParseOutcome.draft(
          FinanceSmsDraftModel(
            id: _buildDeterministicDraftId(SmsProvider.cbe, fingerprint, txRef),
            provider: SmsProvider.cbe,
            fingerprint: fingerprint,
            transactionReference: txRef,
            receiptUrl: receipt.receiptUrl,
            suggestedType: SmsSuggestedTransactionType.unknown,
            direction: SmsDirection.incoming,
            principalCents: 0,
            accountHint: accountHint,
            transactionTimestampUtc: explicitDt?.timestampUtc,
            transactionDateIso: explicitDt?.dateIso,
            receivedAtUtc: nowUtc,
            isDateEstimated: isDateEstimated,
            confidence: SmsParseConfidence.unrecognized,
            status: SmsDraftStatus.unrecognized,
            isNonLedgerNotice: true,
            parseNotes:
                'CBE credit message could not parse a positive ETB amount.',
            rawSmsText: trimmed,
            createdAt: nowUtc,
            updatedAt: nowUtc,
          ),
          provider: SmsProvider.cbe,
        );
      }

      return SmsParseOutcome.draft(
        FinanceSmsDraftModel(
          id: _buildDeterministicDraftId(SmsProvider.cbe, fingerprint, txRef),
          provider: SmsProvider.cbe,
          fingerprint: fingerprint,
          transactionReference: txRef,
          receiptUrl: receipt.receiptUrl,
          suggestedType: SmsSuggestedTransactionType.income,
          direction: SmsDirection.incoming,
          principalCents: principalCents,
          totalAmountCents: principalCents,
          accountHint: accountHint,
          counterpartyName: counterpartyName,
          reportedBalanceCents: reportedBalance,
          transactionTimestampUtc: explicitDt?.timestampUtc,
          transactionDateIso: explicitDt?.dateIso,
          receivedAtUtc: nowUtc,
          isDateEstimated: isDateEstimated,
          confidence: (txRef != null || reportedBalance != null)
              ? SmsParseConfidence.high
              : SmsParseConfidence.medium,
          status: SmsDraftStatus.needsReview,
          isNonLedgerNotice: false,
          suggestedAccountId: matchedAccountId,
          suggestedCategoryId: suggestCategoryForDraft(
            SmsSuggestedTransactionType.income,
            categories,
          ),
          rawSmsText: trimmed,
          createdAt: nowUtc,
          updatedAt: nowUtc,
        ),
        provider: SmsProvider.cbe,
      );
    }

    // CBE direct-recipient transfer ("You have transferred ETB ... to <payee> on <date>")
    final merchantTransferMatch = RegExp(
      r'you\s+have\s+(?:successfully\s+)?transferred\s+ETB\s*([0-9,]+(?:\.[0-9]{1,2})?)\s+to\s+(.+?)\s+on\s+((?:\d{2}[/-]\d{2}[/-]\d{4}|\d{4}[/-]\d{2}[/-]\d{2})[T\s]+\d{2}:\d{2}(?::\d{2})?)',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(trimmed);

    if (merchantTransferMatch != null) {
      final headlineCents =
          parseSmsAmountToCents(merchantTransferMatch.group(1)!);
      final counterpartyName =
          _cleanCounterpartyName(merchantTransferMatch.group(2));
      final parsedDt =
          parseAddisAbabaDateTime(merchantTransferMatch.group(3)!) ??
              explicitDt;
      final balanceRaw = RegExp(
        r'(?:(?:your\s+)?(?:current|available|remaining)(?:\s+account)?\s+balance)(?:\s+is|:)\s*(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)(?:\s*ETB)?',
        caseSensitive: false,
      ).firstMatch(trimmed)?.group(1);
      final reportedBalance =
          balanceRaw != null ? parseSmsAmountToCents(balanceRaw) : null;
      final matchedAccountId = suggestEtbAccountForProvider(
        SmsProvider.cbe,
        accounts,
      );

      if (headlineCents != null && headlineCents > 0) {
        final debitTotals =
            _resolveDebitFeesAndPrincipal(trimmed, headlineCents);
        return SmsParseOutcome.draft(
          FinanceSmsDraftModel(
            id: _buildDeterministicDraftId(SmsProvider.cbe, fingerprint, txRef),
            provider: SmsProvider.cbe,
            fingerprint: fingerprint,
            transactionReference: txRef,
            receiptUrl: receipt.receiptUrl,
            suggestedType: SmsSuggestedTransactionType.expense,
            direction: SmsDirection.outgoing,
            principalCents: debitTotals.principalCents,
            serviceFeeCents: debitTotals.serviceFeeCents,
            vatCents: debitTotals.vatCents,
            otherChargesCents: debitTotals.otherChargesCents,
            totalAmountCents: debitTotals.totalAmountCents,
            hasAmountMismatch: debitTotals.hasAmountMismatch,
            counterpartyName: counterpartyName,
            reportedBalanceCents: reportedBalance,
            transactionTimestampUtc: parsedDt?.timestampUtc,
            transactionDateIso: parsedDt?.dateIso,
            receivedAtUtc: nowUtc,
            isDateEstimated: parsedDt == null && isReceivedAtEstimated,
            confidence: debitTotals.hasAmountMismatch
                ? SmsParseConfidence.medium
                : (txRef != null || reportedBalance != null)
                    ? SmsParseConfidence.high
                    : SmsParseConfidence.medium,
            status: SmsDraftStatus.needsReview,
            isNonLedgerNotice: false,
            parseNotes: debitTotals.mismatchNote,
            suggestedAccountId: matchedAccountId,
            suggestedCategoryId: suggestCategoryForDraft(
              SmsSuggestedTransactionType.expense,
              categories,
            ),
            rawSmsText: trimmed,
            createdAt: nowUtc,
            updatedAt: nowUtc,
          ),
          provider: SmsProvider.cbe,
        );
      }
    }

    return SmsParseOutcome.draft(
      FinanceSmsDraftModel(
        id: _buildDeterministicDraftId(SmsProvider.cbe, fingerprint, txRef),
        provider: SmsProvider.cbe,
        fingerprint: fingerprint,
        transactionReference: txRef,
        receiptUrl: receipt.receiptUrl,
        suggestedType: SmsSuggestedTransactionType.unknown,
        direction: SmsDirection.uncertain,
        principalCents: 0,
        transactionTimestampUtc: explicitDt?.timestampUtc,
        transactionDateIso: explicitDt?.dateIso,
        receivedAtUtc: nowUtc,
        isDateEstimated: isDateEstimated,
        confidence: SmsParseConfidence.unrecognized,
        status: SmsDraftStatus.unrecognized,
        isNonLedgerNotice: true,
        parseNotes:
            'Unrecognized CBE message format; saved for review without posting.',
        rawSmsText: trimmed,
        createdAt: nowUtc,
        updatedAt: nowUtc,
      ),
      provider: SmsProvider.cbe,
    );
  }

  // --------------------------------------------------------------------------
  // 3. Telebirr Parser
  // --------------------------------------------------------------------------

  static SmsParseOutcome parseTelebirrSms(
    String rawSmsText, {
    required DateTime receivedAtUtc,
    bool isReceivedAtEstimated = false,
    List<AccountModel> accounts = const [],
    List<TransactionCategoryModel> categories = const [],
  }) {
    final trimmed = rawSmsText.trim();
    final ignoreReason =
        _nonTransactionalIgnoreReason(SmsProvider.telebirr, trimmed);
    if (ignoreReason != null) {
      return SmsParseOutcome.ignored(
        provider: SmsProvider.telebirr,
        ignoreReason: ignoreReason,
      );
    }

    final parseText = _decodeHtmlEntitiesForParsing(trimmed);
    final fingerprint = computeSmsFingerprint(trimmed);
    final receipt = extractReceiptUrlAndRef(parseText);
    final txRef = _extractPlausibleTelebirrRef(parseText) ?? receipt.queryRef;
    final nowUtc = receivedAtUtc.toUtc();
    final matchedAccountId =
        suggestEtbAccountForProvider(SmsProvider.telebirr, accounts);

    // Telebirr Outgoing (supports DD/MM/YYYY and YYYY-MM-DD/YYYY/MM/DD timestamps)
    final outgoingMatch = RegExp(
      r'you\s+have\s+(?:transferred|paid)\s+ETB\s*([0-9,]+(?:\.[0-9]{1,2})?)(?:\s+(?:including|incl\.?|inclusive\s+of)\s+(?:a\s+)?(?:(?:service|transfer)\s+)?(?:charge|fee)(?:\s+of)?\s+(?:ETB\s*)?[0-9,]+(?:\.[0-9]{1,2})?(?:\s*ETB)?)?\s+to\s+(?:(.+?)\s*\(([^)]+)\)|(.+?))\s+on\s+((?:\d{2}[/-]\d{2}[/-]\d{4}|\d{4}[/-]\d{2}[/-]\d{2})[T\s]+\d{2}:\d{2}(?::\d{2})?)',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(parseText);

    if (outgoingMatch != null) {
      final headlineCents = parseSmsAmountToCents(outgoingMatch.group(1)!);
      final counterpartyName = _cleanCounterpartyName(
        outgoingMatch.group(2) ?? outgoingMatch.group(4),
      );
      final counterpartyHint = maskAccountOrPhoneHint(outgoingMatch.group(3));
      final parsedDt = parseAddisAbabaDateTime(outgoingMatch.group(5)!) ??
          extractExplicitSmsBodyDateTime(trimmed);
      final isDateEstimated = parsedDt == null && isReceivedAtEstimated;

      if (headlineCents == null || headlineCents <= 0) {
        return SmsParseOutcome.draft(
          FinanceSmsDraftModel(
            id: _buildDeterministicDraftId(
              SmsProvider.telebirr,
              fingerprint,
              txRef,
            ),
            provider: SmsProvider.telebirr,
            fingerprint: fingerprint,
            transactionReference: txRef,
            receiptUrl: receipt.receiptUrl,
            suggestedType: SmsSuggestedTransactionType.unknown,
            direction: SmsDirection.outgoing,
            principalCents: 0,
            accountHint: 'Telebirr',
            transactionTimestampUtc: parsedDt?.timestampUtc,
            transactionDateIso: parsedDt?.dateIso,
            receivedAtUtc: nowUtc,
            isDateEstimated: isDateEstimated,
            confidence: SmsParseConfidence.unrecognized,
            status: SmsDraftStatus.unrecognized,
            isNonLedgerNotice: true,
            parseNotes:
                'Telebirr outgoing message could not parse a positive principal ETB amount.',
            rawSmsText: rawSmsText,
            createdAt: nowUtc,
            updatedAt: nowUtc,
          ),
          provider: SmsProvider.telebirr,
        );
      }

      final balanceRaw = RegExp(
        r'(?:(?:your\s+)?(?:current|available|remaining)\s+(?:(?:E-Money|Telebirr)(?:\s+Account)?\s+)?balance|(?:E-Money|Telebirr)(?:\s+Account)?\s+balance)\s*(?::|is)\s*(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)(?:\s*ETB)?',
        caseSensitive: false,
      ).firstMatch(trimmed)?.group(1);
      final debitTotals = _resolveDebitFeesAndPrincipal(trimmed, headlineCents);
      final reportedBalance =
          balanceRaw != null ? parseSmsAmountToCents(balanceRaw) : null;

      return SmsParseOutcome.draft(
        FinanceSmsDraftModel(
          id: _buildDeterministicDraftId(
            SmsProvider.telebirr,
            fingerprint,
            txRef,
          ),
          provider: SmsProvider.telebirr,
          fingerprint: fingerprint,
          transactionReference: txRef,
          receiptUrl: receipt.receiptUrl,
          suggestedType: SmsSuggestedTransactionType.expense,
          direction: SmsDirection.outgoing,
          principalCents: debitTotals.principalCents,
          serviceFeeCents: debitTotals.serviceFeeCents,
          vatCents: debitTotals.vatCents,
          otherChargesCents: debitTotals.otherChargesCents,
          totalAmountCents: debitTotals.totalAmountCents,
          hasAmountMismatch: debitTotals.hasAmountMismatch,
          accountHint: 'Telebirr',
          counterpartyName: counterpartyName,
          counterpartyHint: counterpartyHint,
          reportedBalanceCents: reportedBalance,
          transactionTimestampUtc: parsedDt?.timestampUtc,
          transactionDateIso: parsedDt?.dateIso,
          receivedAtUtc: nowUtc,
          isDateEstimated: isDateEstimated,
          confidence: debitTotals.hasAmountMismatch
              ? SmsParseConfidence.medium
              : (txRef != null && parsedDt != null)
                  ? SmsParseConfidence.high
                  : SmsParseConfidence.medium,
          status: SmsDraftStatus.needsReview,
          isNonLedgerNotice: false,
          parseNotes: debitTotals.mismatchNote,
          suggestedAccountId: matchedAccountId,
          suggestedCategoryId: suggestCategoryForDraft(
            SmsSuggestedTransactionType.expense,
            categories,
          ),
          rawSmsText: rawSmsText,
          createdAt: nowUtc,
          updatedAt: nowUtc,
        ),
        provider: SmsProvider.telebirr,
      );
    }

    // Telebirr Purchase (sender 127): anchored "You have paid ETB <amt> for ..."
    // with optional leading "Dear ..." greeting (e.g. "Dear Name\n\n...").
    // Excludes recipient phone numbers from extracted fields and learning.
    const leadingGreeting = r'(?:dear\s+[^\r\n.!?:,]+(?:[,:]\s*|\s*\r?\n\s*))?';
    final purchaseMatch = RegExp(
          r'^'
          '$leadingGreeting'
          r'you\s+have\s+paid\s+ETB\s*([0-9,]+(?:\.[0-9]{1,2})?)\s+for\s+(?:package\s+)?(.+?)\s+purchase\s+made\s+for\s+(?:(?:\+?251|0)?\s*[\d*][\d*\s-]{5,}|\[[^\]]+\])\s+on\s+((?:\d{2}[/-]\d{2}[/-]\d{4}|\d{4}[/-]\d{2}[/-]\d{2})(?:[T\s]+\d{2}:\d{2}(?::\d{2})?)?)',
          caseSensitive: false,
          dotAll: true,
        ).firstMatch(trimmed) ??
        RegExp(
          r'^'
          '$leadingGreeting'
          r'you\s+have\s+paid\s+ETB\s*([0-9,]+(?:\.[0-9]{1,2})?)\s+for\s+(?:package\s+)?(.+?)\s+purchase\s+on\s+((?:\d{2}[/-]\d{2}[/-]\d{4}|\d{4}[/-]\d{2}[/-]\d{2})(?:[T\s]+\d{2}:\d{2}(?::\d{2})?)?)',
          caseSensitive: false,
          dotAll: true,
        ).firstMatch(trimmed);

    if (purchaseMatch != null) {
      final headlineCents = parseSmsAmountToCents(purchaseMatch.group(1)!);
      final description = _cleanCounterpartyName(purchaseMatch.group(2));
      final parsedDt = parseAddisAbabaDateTime(purchaseMatch.group(3)!) ??
          extractExplicitSmsBodyDateTime(trimmed);
      final isDateEstimated = parsedDt == null && isReceivedAtEstimated;

      if (headlineCents == null || headlineCents <= 0) {
        return SmsParseOutcome.draft(
          FinanceSmsDraftModel(
            id: _buildDeterministicDraftId(
              SmsProvider.telebirr,
              fingerprint,
              txRef,
            ),
            provider: SmsProvider.telebirr,
            fingerprint: fingerprint,
            transactionReference: txRef,
            receiptUrl: receipt.receiptUrl,
            suggestedType: SmsSuggestedTransactionType.unknown,
            direction: SmsDirection.outgoing,
            principalCents: 0,
            accountHint: 'Telebirr',
            transactionTimestampUtc: parsedDt?.timestampUtc,
            transactionDateIso: parsedDt?.dateIso,
            receivedAtUtc: nowUtc,
            isDateEstimated: isDateEstimated,
            confidence: SmsParseConfidence.unrecognized,
            status: SmsDraftStatus.unrecognized,
            isNonLedgerNotice: true,
            parseNotes:
                'Telebirr outgoing message could not parse a positive principal ETB amount.',
            rawSmsText: rawSmsText,
            createdAt: nowUtc,
            updatedAt: nowUtc,
          ),
          provider: SmsProvider.telebirr,
        );
      }

      if (description != null) {
        final balanceRaw = RegExp(
          r'(?:(?:your\s+)?(?:current|available|remaining)\s+(?:(?:E-Money|Telebirr)(?:\s+Account)?\s+)?balance|(?:E-Money|Telebirr)(?:\s+Account)?\s+balance)\s*(?::|is)\s*(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)(?:\s*ETB)?',
          caseSensitive: false,
        ).firstMatch(trimmed)?.group(1);
        final debitTotals = _resolveDebitFeesAndPrincipal(
          trimmed,
          headlineCents,
        );
        final reportedBalance =
            balanceRaw != null ? parseSmsAmountToCents(balanceRaw) : null;

        return SmsParseOutcome.draft(
          FinanceSmsDraftModel(
            id: _buildDeterministicDraftId(
              SmsProvider.telebirr,
              fingerprint,
              txRef,
            ),
            provider: SmsProvider.telebirr,
            fingerprint: fingerprint,
            transactionReference: txRef,
            receiptUrl: receipt.receiptUrl,
            suggestedType: SmsSuggestedTransactionType.expense,
            direction: SmsDirection.outgoing,
            principalCents: debitTotals.principalCents,
            serviceFeeCents: debitTotals.serviceFeeCents,
            vatCents: debitTotals.vatCents,
            otherChargesCents: debitTotals.otherChargesCents,
            totalAmountCents: debitTotals.totalAmountCents,
            hasAmountMismatch: debitTotals.hasAmountMismatch,
            accountHint: 'Telebirr',
            counterpartyName: description,
            counterpartyHint: null,
            reportedBalanceCents: reportedBalance,
            transactionTimestampUtc: parsedDt?.timestampUtc,
            transactionDateIso: parsedDt?.dateIso,
            receivedAtUtc: nowUtc,
            isDateEstimated: isDateEstimated,
            confidence: debitTotals.hasAmountMismatch
                ? SmsParseConfidence.medium
                : (txRef != null && parsedDt != null)
                    ? SmsParseConfidence.high
                    : SmsParseConfidence.medium,
            status: SmsDraftStatus.needsReview,
            isNonLedgerNotice: false,
            parseNotes: debitTotals.mismatchNote,
            suggestedAccountId: matchedAccountId,
            suggestedCategoryId: suggestCategoryForDraft(
              SmsSuggestedTransactionType.expense,
              categories,
            ),
            rawSmsText: rawSmsText,
            createdAt: nowUtc,
            updatedAt: nowUtc,
          ),
          provider: SmsProvider.telebirr,
        );
      }
    }

    // Telebirr Incoming (supports both clause orders:
    // 1) "You have received ETB <amt> from <sender> [to your telebirr account] on <date>"
    // 2) "You have received ETB <amt> [by transaction number <ref>] on <date> from <sender> [to your telebirr Account <acct> [- <owner>]]")
    final incomingMatch = RegExp(
      r'you\s+have\s+received\s+ETB\s*([0-9,]+(?:\.[0-9]{1,2})?)\s+from\s+(?:(.+?)\s*\(([^)]+)\)|(.+?))(?:\s+to\s+your\s+(?:telebirr|e-money)(?:\s+account)?)?\s+on\s+((?:\d{2}[/-]\d{2}[/-]\d{4}|\d{4}[/-]\d{2}[/-]\d{2})[T\s]+\d{2}:\d{2}(?::\d{2})?)',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(parseText);

    final incomingRefDateFirstMatch = incomingMatch != null
        ? null
        : RegExp(
            r'you\s+have\s+received\s+(?:ETB\s*([0-9,]+(?:\.[0-9]{1,2})?)|([0-9,]+(?:\.[0-9]{1,2})?)\s*ETB)\s+(?:by\s+(?:transaction\s+(?:number|no\.?|id)|txn\s+(?:number|no\.?|id))\s+([A-Za-z0-9_-]+)\s+)?on\s+((?:\d{2}[/-]\d{2}[/-]\d{4}|\d{4}[/-]\d{2}[/-]\d{2})[T\s]+\d{2}:\d{2}(?::\d{2})?)\s+from\s+(?:(.+?)\s*\(([^)]+)\)|(.+?))(?=\s+to\s+your\s+(?:telebirr|e-money)|\.(?:\s|$)|\r?\n\s*(?:your\s+(?:current|available|remaining)|thank\s+you|ethio\s*telecom|https?:)|$)',
            caseSensitive: false,
            dotAll: true,
          ).firstMatch(parseText);

    if (incomingMatch != null || incomingRefDateFirstMatch != null) {
      final rawIncomingAmount = incomingMatch != null
          ? incomingMatch.group(1)!
          : (incomingRefDateFirstMatch!.group(1) ??
              incomingRefDateFirstMatch.group(2)!);
      final rawIncomingCounterparty = incomingMatch != null
          ? (incomingMatch.group(2) ?? incomingMatch.group(4))
          : (incomingRefDateFirstMatch!.group(5) ??
              incomingRefDateFirstMatch.group(7));
      final rawIncomingCounterpartyHint = incomingMatch != null
          ? incomingMatch.group(3)
          : incomingRefDateFirstMatch!.group(6);
      final rawIncomingDate = incomingMatch != null
          ? incomingMatch.group(5)!
          : incomingRefDateFirstMatch!.group(4)!;
      final incomingRefCandidate = _isPlausibleTelebirrRef(
        incomingRefDateFirstMatch?.group(3),
      )
          ? incomingRefDateFirstMatch!.group(3)!.trim()
          : null;
      final effectiveIncomingRef = txRef ?? incomingRefCandidate;

      final destTelebirrAccountMatch = RegExp(
        r'to\s+your\s+(?:telebirr|e-money)(?:\s+account)?\s+([0-9*xX]{4,})(?:\s*[-–—]\s*([^.\r\n]+))?',
        caseSensitive: false,
      ).firstMatch(parseText);
      final rawDestTelebirrAccount = destTelebirrAccountMatch?.group(1);
      final incomingAccountHint =
          maskAccountOrPhoneHint(rawDestTelebirrAccount) ?? 'Telebirr';
      final incomingMatchedAccountId = suggestEtbAccountForProvider(
        SmsProvider.telebirr,
        accounts,
        accountHint:
            rawDestTelebirrAccount != null ? incomingAccountHint : null,
      );

      final principalCents = parseSmsAmountToCents(rawIncomingAmount);
      final counterpartyName = _cleanCounterpartyName(rawIncomingCounterparty);
      final counterpartyHint =
          maskAccountOrPhoneHint(rawIncomingCounterpartyHint);
      final parsedDt = parseAddisAbabaDateTime(rawIncomingDate) ??
          extractExplicitSmsBodyDateTime(parseText);
      final isDateEstimated = parsedDt == null && isReceivedAtEstimated;
      final balanceRaw = RegExp(
        r'(?:(?:your\s+)?(?:current|available|remaining)\s+(?:(?:E-Money|Telebirr)(?:\s+Account)?\s+)?balance|(?:E-Money|Telebirr)(?:\s+Account)?\s+balance)\s*(?::|is)\s*(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)(?:\s*ETB)?',
        caseSensitive: false,
      ).firstMatch(parseText)?.group(1);
      final reportedBalance =
          balanceRaw != null ? parseSmsAmountToCents(balanceRaw) : null;

      if (principalCents == null || principalCents <= 0) {
        return SmsParseOutcome.draft(
          FinanceSmsDraftModel(
            id: _buildDeterministicDraftId(
              SmsProvider.telebirr,
              fingerprint,
              effectiveIncomingRef,
            ),
            provider: SmsProvider.telebirr,
            fingerprint: fingerprint,
            transactionReference: effectiveIncomingRef,
            receiptUrl: receipt.receiptUrl,
            suggestedType: SmsSuggestedTransactionType.unknown,
            direction: SmsDirection.incoming,
            principalCents: 0,
            accountHint: incomingAccountHint,
            transactionTimestampUtc: parsedDt?.timestampUtc,
            transactionDateIso: parsedDt?.dateIso,
            receivedAtUtc: nowUtc,
            isDateEstimated: isDateEstimated,
            confidence: SmsParseConfidence.unrecognized,
            status: SmsDraftStatus.unrecognized,
            isNonLedgerNotice: true,
            parseNotes:
                'Telebirr incoming message could not parse a positive ETB amount.',
            rawSmsText: rawSmsText,
            createdAt: nowUtc,
            updatedAt: nowUtc,
          ),
          provider: SmsProvider.telebirr,
        );
      }

      return SmsParseOutcome.draft(
        FinanceSmsDraftModel(
          id: _buildDeterministicDraftId(
            SmsProvider.telebirr,
            fingerprint,
            effectiveIncomingRef,
          ),
          provider: SmsProvider.telebirr,
          fingerprint: fingerprint,
          transactionReference: effectiveIncomingRef,
          receiptUrl: receipt.receiptUrl,
          suggestedType: SmsSuggestedTransactionType.income,
          direction: SmsDirection.incoming,
          principalCents: principalCents,
          totalAmountCents: principalCents,
          accountHint: incomingAccountHint,
          counterpartyName: counterpartyName,
          counterpartyHint: counterpartyHint,
          reportedBalanceCents: reportedBalance,
          transactionTimestampUtc: parsedDt?.timestampUtc,
          transactionDateIso: parsedDt?.dateIso,
          receivedAtUtc: nowUtc,
          isDateEstimated: isDateEstimated,
          confidence: (effectiveIncomingRef != null && parsedDt != null)
              ? SmsParseConfidence.high
              : SmsParseConfidence.medium,
          status: SmsDraftStatus.needsReview,
          isNonLedgerNotice: false,
          suggestedAccountId: incomingMatchedAccountId,
          suggestedCategoryId: suggestCategoryForDraft(
            SmsSuggestedTransactionType.income,
            categories,
          ),
          rawSmsText: rawSmsText,
          createdAt: nowUtc,
          updatedAt: nowUtc,
        ),
        provider: SmsProvider.telebirr,
      );
    }

    final fallbackExplicitDt = extractExplicitSmsBodyDateTime(trimmed);
    return SmsParseOutcome.draft(
      FinanceSmsDraftModel(
        id: _buildDeterministicDraftId(
          SmsProvider.telebirr,
          fingerprint,
          txRef,
        ),
        provider: SmsProvider.telebirr,
        fingerprint: fingerprint,
        transactionReference: txRef,
        receiptUrl: receipt.receiptUrl,
        suggestedType: SmsSuggestedTransactionType.unknown,
        direction: SmsDirection.uncertain,
        principalCents: 0,
        accountHint: 'Telebirr',
        transactionTimestampUtc: fallbackExplicitDt?.timestampUtc,
        transactionDateIso: fallbackExplicitDt?.dateIso,
        receivedAtUtc: nowUtc,
        isDateEstimated: fallbackExplicitDt == null && isReceivedAtEstimated,
        confidence: SmsParseConfidence.unrecognized,
        status: SmsDraftStatus.unrecognized,
        isNonLedgerNotice: true,
        parseNotes:
            'Unrecognized Telebirr message format; saved for review without posting.',
        rawSmsText: rawSmsText,
        createdAt: nowUtc,
        updatedAt: nowUtc,
      ),
      provider: SmsProvider.telebirr,
    );
  }

  // --------------------------------------------------------------------------
  // Orchestrator & Deduplication
  // --------------------------------------------------------------------------

  static SmsParseOutcome parseFinancialSmsMessage(
    String rawSmsText, {
    SmsProvider? providerHint,
    DateTime? receivedAtUtc,
    bool? isReceivedAtEstimated,
    List<AccountModel> accounts = const [],
    List<TransactionCategoryModel> categories = const [],
  }) {
    final trimmed = rawSmsText.trim();
    if (trimmed.isEmpty) {
      return const SmsParseOutcome.ignored(ignoreReason: 'Empty SMS message.');
    }

    final effectiveEstimated = isReceivedAtEstimated ?? (receivedAtUtc == null);
    final effectiveReceivedAt =
        (receivedAtUtc ?? EthiopiaClock.nowUtc()).toUtc();
    final detected = detectSmsProvider(trimmed, providerHint: providerHint);

    if (detected == null || detected == SmsProvider.unknown) {
      if (_matchesNonTransactionalNoise(trimmed)) {
        return const SmsParseOutcome.ignored(
          ignoreReason: 'Ignored non-transactional security/PIN/OTP message.',
        );
      }
      final fingerprint = computeSmsFingerprint(trimmed);
      final receipt = extractReceiptUrlAndRef(trimmed);
      final explicitDt = extractExplicitSmsBodyDateTime(trimmed);
      return SmsParseOutcome.draft(
        FinanceSmsDraftModel(
          id: _buildDeterministicDraftId(
            SmsProvider.unknown,
            fingerprint,
            receipt.queryRef,
          ),
          provider: SmsProvider.unknown,
          fingerprint: fingerprint,
          transactionReference: receipt.queryRef,
          receiptUrl: receipt.receiptUrl,
          suggestedType: SmsSuggestedTransactionType.unknown,
          direction: SmsDirection.uncertain,
          principalCents: 0,
          transactionTimestampUtc: explicitDt?.timestampUtc,
          transactionDateIso: explicitDt?.dateIso,
          receivedAtUtc: effectiveReceivedAt,
          isDateEstimated: explicitDt == null && effectiveEstimated,
          confidence: SmsParseConfidence.unrecognized,
          status: SmsDraftStatus.unrecognized,
          isNonLedgerNotice: true,
          parseNotes:
              'Unable to identify provider (CBE, Telebirr, or BOA). Select a provider or verify message text.',
          rawSmsText: trimmed,
          createdAt: effectiveReceivedAt,
          updatedAt: effectiveReceivedAt,
        ),
        provider: SmsProvider.unknown,
      );
    }

    switch (detected) {
      case SmsProvider.boa:
        return parseBoaSms(
          trimmed,
          receivedAtUtc: effectiveReceivedAt,
          isReceivedAtEstimated: effectiveEstimated,
          accounts: accounts,
          categories: categories,
        );
      case SmsProvider.cbe:
        return parseCbeSms(
          trimmed,
          receivedAtUtc: effectiveReceivedAt,
          isReceivedAtEstimated: effectiveEstimated,
          accounts: accounts,
          categories: categories,
        );
      case SmsProvider.telebirr:
        return parseTelebirrSms(
          rawSmsText,
          receivedAtUtc: effectiveReceivedAt,
          isReceivedAtEstimated: effectiveEstimated,
          accounts: accounts,
          categories: categories,
        );
      case SmsProvider.unknown:
        return const SmsParseOutcome.ignored(
          ignoreReason: 'Unknown SMS provider.',
        );
    }
  }

  static SmsDeduplicationResult findDuplicateDraft(
    FinanceSmsDraftModel candidate,
    List<FinanceSmsDraftModel> existingDrafts,
  ) {
    final candidateRef = candidate.transactionReference?.trim().toLowerCase();
    if (candidateRef != null && candidateRef.isNotEmpty) {
      for (final existing in existingDrafts) {
        if (existing.provider == candidate.provider &&
            existing.transactionReference?.trim().toLowerCase() ==
                candidateRef) {
          return SmsDeduplicationResult(
            isDuplicate: true,
            existingDraft: existing,
            matchedBy: 'provider_reference',
          );
        }
      }
    }

    for (final existing in existingDrafts) {
      if (existing.fingerprint == candidate.fingerprint) {
        return SmsDeduplicationResult(
          isDuplicate: true,
          existingDraft: existing,
          matchedBy: 'fingerprint',
        );
      }
    }

    return const SmsDeduplicationResult(isDuplicate: false);
  }

  static String buildDefaultDraftDescription(FinanceSmsDraftModel draft) {
    final providerLabel = draft.provider.displayName;
    final refPart = draft.provider != SmsProvider.telebirr &&
            draft.transactionReference != null &&
            draft.transactionReference!.isNotEmpty
        ? ' (${draft.transactionReference})'
        : '';
    if (draft.counterpartyName != null && draft.counterpartyName!.isNotEmpty) {
      if (draft.direction == SmsDirection.incoming) {
        return '$providerLabel from ${draft.counterpartyName}$refPart';
      }
      return '$providerLabel to ${draft.counterpartyName}$refPart';
    }
    if (draft.direction == SmsDirection.incoming) {
      return '$providerLabel credit$refPart';
    }
    if (draft.direction == SmsDirection.outgoing) {
      return '$providerLabel debit$refPart';
    }
    return '$providerLabel SMS$refPart';
  }

  static CalendarDate resolveDefaultDraftOccurrenceDate(
    FinanceSmsDraftModel draft,
  ) {
    final explicit = draft.transactionDateIso != null
        ? CalendarDate.tryParse(draft.transactionDateIso)
        : null;
    if (explicit != null) return explicit;
    final addis = draft.receivedAtUtc.toUtc().add(const Duration(hours: 3));
    return CalendarDate(year: addis.year, month: addis.month, day: addis.day);
  }

  static final RegExp _feeInclusiveCueRe = RegExp(
    r'(?:(?:including|incl\.?|inclusive\s+of)\s+(?:a\s+)?(?:(?:service|transfer)\s+)?(?:charge|fee)|(?:service|transfer)\s+(?:charge|fee)\s+included)',
    caseSensitive: false,
  );

  static final RegExp _explicitTotalRe = RegExp(
    r'(?:(?:with|for)\s+(?:(?:the|a)\s+)?total(?:\s+(?:paid|deducted|debited|debit|amount(?:\s+(?:paid|deducted|debited))?))?|(?:the\s+)?total(?:\s+(?:paid|deducted|debited|debit|amount(?:\s+(?:paid|deducted|debited))?))?)(?:\s*(?::|is|of)\s*|\s+)(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  static final RegExp _outgoingHeadlineRe = RegExp(
    r'(?:(?:was|has\s+been|is)\s+debited\s+(?:with|by)|(?:have\s+(?:successfully\s+)?)?(?:transferred|paid)|(?:a\s+)?debit\s+(?:transaction|alert)\s+of)\s+(?:ETB\s*([0-9,]+(?:\.[0-9]{1,2})?)|([0-9,]+(?:\.[0-9]{1,2})?)\s*ETB)',
    caseSensitive: false,
  );

  static bool hasSmsFeeInclusiveCue(String rawSmsText) => _feeInclusiveCueRe
      .hasMatch(_decodeHtmlEntitiesForParsing(rawSmsText.trim()));

  static int? extractExplicitSmsReportedTotalCents(String rawSmsText) {
    final raw = _explicitTotalRe
        .firstMatch(_decodeHtmlEntitiesForParsing(rawSmsText.trim()))
        ?.group(1);
    return raw != null ? parseSmsAmountToCents(raw) : null;
  }

  static int? extractOutgoingSmsHeadlineCents(String rawSmsText) {
    final match = _outgoingHeadlineRe.firstMatch(
      _decodeHtmlEntitiesForParsing(rawSmsText.trim()),
    );
    final raw = match?.group(1) ?? match?.group(2);
    return raw != null ? parseSmsAmountToCents(raw) : null;
  }

  static final RegExp _looseReportedTotalRe = RegExp(
    r'(?:the\s+)?total\s+(?:paid|deducted|debited|debit|amount(?:\s+(?:paid|deducted|debited))?)\s*(?:(?::|is|of)\s*)?(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  static int resolveFeeIncludedBaseCents(FinanceSmsDraftModel draft) {
    final parsedFees = draft.totalFeesCents;
    final explicitTotal =
        extractExplicitSmsReportedTotalCents(draft.rawSmsText);
    final hasCue = hasSmsFeeInclusiveCue(draft.rawSmsText);
    final headlineCents = extractOutgoingSmsHeadlineCents(draft.rawSmsText);
    final looseTotalRaw =
        _looseReportedTotalRe.firstMatch(draft.rawSmsText.trim())?.group(1);
    final looseTotalCents =
        looseTotalRaw != null ? parseSmsAmountToCents(looseTotalRaw) : null;
    if (headlineCents != null &&
        looseTotalCents != null &&
        looseTotalCents == headlineCents) {
      return headlineCents;
    }
    if (parsedFees > 0 &&
        explicitTotal == null &&
        !hasCue &&
        headlineCents != null &&
        headlineCents == draft.principalCents &&
        draft.totalAmountCents == draft.principalCents + parsedFees) {
      return draft.principalCents;
    }
    return draft.smsOriginalDeductionCents;
  }

  static bool wasParsedFeeIncluded(FinanceSmsDraftModel draft) {
    final parsedFees = draft.totalFeesCents;
    if (parsedFees <= 0 || draft.principalCents <= 0) return false;
    if (hasSmsFeeInclusiveCue(draft.rawSmsText)) return true;
    final explicitTotal =
        extractExplicitSmsReportedTotalCents(draft.rawSmsText);
    final headlineCents = extractOutgoingSmsHeadlineCents(draft.rawSmsText);
    return explicitTotal != null &&
        headlineCents != null &&
        explicitTotal == headlineCents &&
        draft.principalCents == headlineCents - parsedFees;
  }

  /// Classifies whether the source SMS explicitly states if bank fees are
  /// included inside the SMS total, charged on top, or ambiguous.
  static SmsFeeBasis classifySourceSmsFeeBasis(FinanceSmsDraftModel draft) {
    if (draft.direction == SmsDirection.incoming) {
      return SmsFeeBasis.chargedOnTop;
    }
    final parsedFees = draft.totalFeesCents;
    if (parsedFees <= 0) {
      return SmsFeeBasis.ambiguous;
    }
    if (wasParsedFeeIncluded(draft)) {
      return SmsFeeBasis.includedInSmsTotal;
    }
    final explicitTotal =
        extractExplicitSmsReportedTotalCents(draft.rawSmsText);
    if (explicitTotal != null &&
        explicitTotal == draft.principalCents + parsedFees) {
      return SmsFeeBasis.chargedOnTop;
    }
    return SmsFeeBasis.ambiguous;
  }

  static bool shouldInitialFeeIncludedInSmsAmount(FinanceSmsDraftModel draft) {
    final effectiveFee = draft.effectiveFeeCents;
    final effectivePrincipal = draft.effectivePrincipalCents;
    final baseTotal = resolveFeeIncludedBaseCents(draft);
    if (draft.reviewedPrincipalCents != null ||
        draft.reviewedFeeCents != null) {
      return effectivePrincipal + effectiveFee == baseTotal &&
          (effectivePrincipal < draft.principalCents ||
              wasParsedFeeIncluded(draft));
    }
    return wasParsedFeeIncluded(draft);
  }

  static ({
    int principalCents,
    int serviceFeeCents,
    int vatCents,
    int otherChargesCents,
    int totalAmountCents,
    bool hasAmountMismatch,
    String? mismatchNote,
  }) _resolveDebitFeesAndPrincipal(String trimmed, int headlineCents) {
    final serviceChargeRaw = RegExp(
      r'(?:the\s+)?(?:(?:transfer|service)\s+(?:charge|fee)|S\.?\s*charge)(?:\s+amount)?(?:\s*:\s*|\s+(?:(?:is|of)\s+)?)(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    ).firstMatch(trimmed)?.group(1);
    final vatRaw = RegExp(
      r'(?:\d+(?:\.\d+)?%\s+)?VAT(?:\s*\(\s*\d+(?:\.\d+)?%\s*\))?(?:\s+on\s+(?:the\s+)?(?:service|transfer)\s+(?:charge|fee))?(?:\s*(?::|is|of)\s*|\s+)(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    ).firstMatch(trimmed)?.group(1);
    final disasterRaw = RegExp(
      r'Disaster\s+Recovery(?:\s+(?:Fund|Fee|Charge|Levy))?(?:\s*\(\s*\d+(?:\.\d+)?%\s*\))?(?:\s*(?::|is|of)\s*|\s+)(?:ETB\s*)?([0-9,]+(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    ).firstMatch(trimmed)?.group(1);
    final totalRaw = _explicitTotalRe.firstMatch(trimmed)?.group(1);
    final hasFeeInclusiveCue = _feeInclusiveCueRe.hasMatch(trimmed);

    final serviceFeeCents = serviceChargeRaw != null
        ? (parseSmsAmountToCents(serviceChargeRaw) ?? 0)
        : 0;
    final vatCents = vatRaw != null ? (parseSmsAmountToCents(vatRaw) ?? 0) : 0;
    final otherChargesCents =
        disasterRaw != null ? (parseSmsAmountToCents(disasterRaw) ?? 0) : 0;
    final feeTotalCents = serviceFeeCents + vatCents + otherChargesCents;
    final reportedTotal =
        totalRaw != null ? parseSmsAmountToCents(totalRaw) : null;

    final isFeeIncludedInHeadline = feeTotalCents > 0 &&
        headlineCents > feeTotalCents &&
        (hasFeeInclusiveCue || reportedTotal == headlineCents);

    final principalCents =
        isFeeIncludedInHeadline ? headlineCents - feeTotalCents : headlineCents;
    final computedTotal = principalCents + feeTotalCents;
    final hasAmountMismatch =
        reportedTotal != null && reportedTotal != computedTotal;
    final totalAmountCents = reportedTotal ?? computedTotal;
    final mismatchNote = hasAmountMismatch
        ? 'Amount mismatch: principal + fees (${(computedTotal / 100).toStringAsFixed(2)} ETB) differs from reported total (${(reportedTotal / 100).toStringAsFixed(2)} ETB). Verify before approving.'
        : null;

    return (
      principalCents: principalCents,
      serviceFeeCents: serviceFeeCents,
      vatCents: vatCents,
      otherChargesCents: otherChargesCents,
      totalAmountCents: totalAmountCents,
      hasAmountMismatch: hasAmountMismatch,
      mismatchNote: mismatchNote,
    );
  }

  static ({
    int principalCents,
    int feeCents,
    int totalOutflowCents,
    bool valid,
    String? error,
    bool differsFromSmsTotal,
    int smsTotalCents,
  }) resolveReviewedFeeAndPrincipal({
    required FinanceSmsDraftModel draft,
    int? reviewedFeeCents,
    int? reviewedPrincipalCents,
    bool feeIncludedInSmsAmount = false,
    bool feeModeExplicitlyChosen = true,
  }) {
    final feeCents = reviewedFeeCents ?? draft.effectiveFeeCents;
    final smsTotalCents = resolveFeeIncludedBaseCents(draft);
    if (feeCents < 0) {
      return (
        principalCents: reviewedPrincipalCents ?? draft.effectivePrincipalCents,
        feeCents: 0,
        totalOutflowCents:
            reviewedPrincipalCents ?? draft.effectivePrincipalCents,
        valid: false,
        error: 'Transfer fee cannot be negative.',
        differsFromSmsTotal: false,
        smsTotalCents: smsTotalCents,
      );
    }

    if (!feeModeExplicitlyChosen &&
        feeCents > 0 &&
        draft.direction != SmsDirection.incoming) {
      final fallbackPrincipal =
          reviewedPrincipalCents ?? draft.effectivePrincipalCents;
      return (
        principalCents: fallbackPrincipal,
        feeCents: feeCents,
        totalOutflowCents: smsTotalCents,
        valid: false,
        error:
            'Confirm whether the ETB ${_formatCentsFixed(feeCents)} fee is included in the SMS total (ETB ${_formatCentsFixed(smsTotalCents)}) or charged on top.',
        differsFromSmsTotal: false,
        smsTotalCents: smsTotalCents,
      );
    }

    if (reviewedPrincipalCents != null) {
      if (reviewedPrincipalCents <= 0) {
        return (
          principalCents: draft.effectivePrincipalCents,
          feeCents: feeCents,
          totalOutflowCents: draft.effectivePrincipalCents + feeCents,
          valid: false,
          error: 'Enter a valid amount greater than zero in ETB.',
          differsFromSmsTotal: false,
          smsTotalCents: smsTotalCents,
        );
      }
      final totalOutflowCents = reviewedPrincipalCents + feeCents;
      return (
        principalCents: reviewedPrincipalCents,
        feeCents: feeCents,
        totalOutflowCents: totalOutflowCents,
        valid: true,
        error: null,
        differsFromSmsTotal: totalOutflowCents != smsTotalCents,
        smsTotalCents: smsTotalCents,
      );
    }

    if (feeIncludedInSmsAmount) {
      if (smsTotalCents <= feeCents) {
        return (
          principalCents: 0,
          feeCents: feeCents,
          totalOutflowCents: smsTotalCents,
          valid: false,
          error:
              'Transfer fee must be less than the original SMS bank deduction.',
          differsFromSmsTotal: false,
          smsTotalCents: smsTotalCents,
        );
      }
      final principalCents = smsTotalCents - feeCents;
      return (
        principalCents: principalCents,
        feeCents: feeCents,
        totalOutflowCents: smsTotalCents,
        valid: true,
        error: null,
        differsFromSmsTotal: false,
        smsTotalCents: smsTotalCents,
      );
    }

    final principalCents = draft.principalCents;
    final totalOutflowCents = principalCents + feeCents;
    return (
      principalCents: principalCents,
      feeCents: feeCents,
      totalOutflowCents: totalOutflowCents,
      valid: principalCents > 0,
      error: principalCents <= 0
          ? 'Draft principal amount must be greater than zero ETB.'
          : null,
      differsFromSmsTotal: totalOutflowCents != smsTotalCents,
      smsTotalCents: smsTotalCents,
    );
  }

  static String? validateDraftApproval({
    required FinanceSmsDraftModel draft,
    required SmsSuggestedTransactionType finalType,
    SmsApprovalClassification? finalClassification,
    required String accountId,
    String? destinationAccountId,
    String? partyId,
    List<PartyModel>? parties,
    String? dueDate,
    String? debtId,
    List<DebtModel>? debts,
    List<AccountModel>? accounts,
    List<JournalEntryModel>? entries,
    List<PostingModel>? postings,
    bool hasSplitAllocations = false,
    bool hasMultiLoanAllocation = false,
    int? principalCentsOverride,
    int? feeCentsOverride,
  }) {
    if (draft.status == SmsDraftStatus.approved) {
      return 'This SMS draft has already been approved and posted to the ledger.';
    }
    if (draft.status == SmsDraftStatus.dismissed) {
      return 'Dismissed SMS drafts cannot be approved directly.';
    }
    final resolvedClass = finalClassification ??
        SmsApprovalClassification.fromSuggestedType(finalType);
    if (draft.status == SmsDraftStatus.unrecognized ||
        draft.isNonLedgerNotice ||
        finalType == SmsSuggestedTransactionType.unknown ||
        resolvedClass == SmsApprovalClassification.unknown) {
      return draft.parseNotes ??
          'Informational or unrecognized SMS notices cannot be posted automatically.';
    }
    if (!resolvedClass.isAllowedForDirection(draft.direction)) {
      if (draft.direction == SmsDirection.outgoing) {
        return 'Outgoing SMS messages can only be approved as Ordinary expense, Transfer, Lend money, or Pay back debt.';
      }
      if (draft.direction == SmsDirection.incoming) {
        return 'Incoming SMS messages can only be approved as Ordinary income, Transfer, Borrow money, or Collect repayment.';
      }
      return 'Choose a valid classification before approving.';
    }
    if (feeCentsOverride != null && feeCentsOverride < 0) {
      return 'Transfer fee cannot be negative.';
    }
    final effectivePrincipal =
        principalCentsOverride ?? draft.effectivePrincipalCents;
    if (effectivePrincipal <= 0) {
      return 'Draft principal amount must be greater than zero ETB.';
    }
    if (accountId.trim().isEmpty) {
      return 'Select an active ETB account before approving.';
    }
    if (resolvedClass == SmsApprovalClassification.transfer) {
      if (destinationAccountId == null || destinationAccountId.trim().isEmpty) {
        return 'Select a destination ETB account for the transfer.';
      }
      if (destinationAccountId.trim() == accountId.trim()) {
        return 'Source and destination accounts must be distinct.';
      }
    }
    if (hasSplitAllocations &&
        resolvedClass != SmsApprovalClassification.expense) {
      return 'Split allocations are only supported for expense SMS drafts.';
    }
    if (resolvedClass.isNewDebtClassification) {
      final cleanPartyId = partyId?.trim() ?? '';
      if (cleanPartyId.isEmpty) {
        return resolvedClass == SmsApprovalClassification.lend
            ? 'Select the person receiving the money before approving.'
            : 'Select the person or organization you borrowed from before approving.';
      }
      if (parties != null) {
        PartyModel? matchedParty;
        for (final p in parties) {
          if (p.id == cleanPartyId) {
            matchedParty = p;
            break;
          }
        }
        if (matchedParty == null) {
          return 'Selected person was not found.';
        }
        if (matchedParty.isArchived) {
          return 'Selected person "${matchedParty.name}" is archived.';
        }
      }
      final cleanDueDate = dueDate?.trim() ?? '';
      if (cleanDueDate.isNotEmpty &&
          CalendarDate.tryParse(cleanDueDate) == null) {
        return 'Due date must be YYYY-MM-DD.';
      }
    } else if (resolvedClass.isSettlementClassification) {
      if (hasMultiLoanAllocation) {
        final cleanPartyId = partyId?.trim() ?? '';
        if (cleanPartyId.isEmpty) {
          return resolvedClass == SmsApprovalClassification.repayDebt
              ? 'Select the person you are repaying before approving.'
              : 'Select the person repaying you before approving.';
        }
        if (parties != null) {
          PartyModel? matchedParty;
          for (final p in parties) {
            if (p.id == cleanPartyId) {
              matchedParty = p;
              break;
            }
          }
          if (matchedParty == null) {
            return 'Selected person was not found.';
          }
        }
        return null;
      }
      final cleanDebtId = debtId?.trim() ?? '';
      if (cleanDebtId.isEmpty) {
        return resolvedClass == SmsApprovalClassification.repayDebt
            ? 'Select the outstanding payable debt you are repaying before approving.'
            : 'Select the outstanding receivable debt you are collecting before approving.';
      }
      if (debts != null) {
        DebtModel? matchedDebt;
        for (final d in debts) {
          if (d.id == cleanDebtId) {
            matchedDebt = d;
            break;
          }
        }
        if (matchedDebt == null) {
          return 'Selected debt record was not found.';
        }
        final expectedType =
            resolvedClass == SmsApprovalClassification.repayDebt
                ? DebtType.payable
                : DebtType.receivable;
        if (matchedDebt.debtType != expectedType) {
          return resolvedClass == SmsApprovalClassification.repayDebt
              ? 'Pay back debt can only settle an active payable (money you owe).'
              : 'Collect repayment can only settle an active receivable (money owed to you).';
        }
        if (matchedDebt.status != DebtStatus.active ||
            matchedDebt.outstandingCents <= 0) {
          return 'Selected debt is already ${matchedDebt.status.dbValue} and cannot be settled.';
        }
        if (!DoubleEntryEngine.isEtb(matchedDebt.currencyCode)) {
          return 'Legacy non-ETB debts are read-only and cannot be settled.';
        }
        if (accounts != null && entries != null && postings != null) {
          final classifications = DoubleEntryEngine.classifyAllEntries(
            entries: entries,
            postings: postings,
            accounts: accounts,
          );
          final originClass = classifications[matchedDebt.originEntryId];
          if (originClass == null || !originClass.isEligibleEtb) {
            return 'Legacy non-ETB debts are read-only and cannot be settled.';
          }
        }
        if (effectivePrincipal > matchedDebt.outstandingCents) {
          return 'Settlement principal (${_formatCentsFixed(effectivePrincipal)} ETB) exceeds remaining debt balance (${_formatCentsFixed(matchedDebt.outstandingCents)} ETB).';
        }
      }
    }
    return null;
  }

  static String _formatCentsFixed(int cents) {
    final whole = cents ~/ 100;
    final frac = (cents % 100).toString().padLeft(2, '0');
    return '$whole.$frac';
  }

  static String formatFeeBreakdownNote(
    FinanceSmsDraftModel draft,
    String defaultLabel,
  ) {
    final effFees = draft.effectiveFeeCents;
    if (effFees <= 0) return defaultLabel;
    if (draft.reviewedFeeCents != null &&
        draft.reviewedFeeCents != draft.totalFeesCents) {
      return '$defaultLabel (Transfer fee: ETB ${_formatCentsFixed(effFees)})';
    }
    final parts = <String>[];
    if (draft.serviceFeeCents > 0) {
      parts.add('Service fee: ETB ${_formatCentsFixed(draft.serviceFeeCents)}');
    }
    if (draft.vatCents > 0) {
      parts.add('VAT: ETB ${_formatCentsFixed(draft.vatCents)}');
    }
    if (draft.otherChargesCents > 0) {
      parts.add(
        'Disaster Recovery / Other: ETB ${_formatCentsFixed(draft.otherChargesCents)}',
      );
    }
    if (parts.isEmpty) {
      return '$defaultLabel (Transfer fee: ETB ${_formatCentsFixed(effFees)})';
    }
    return '$defaultLabel (${parts.join(', ')})';
  }

  /// Concise human-friendly headline for SMS Inbox cards without reference clutter.
  static String buildConciseDraftHeadline(FinanceSmsDraftModel draft) {
    final customDesc = draft.reviewedDescription?.trim();
    if (customDesc != null && customDesc.isNotEmpty) return customDesc;
    final counterparty = draft.counterpartyName?.trim();
    if (counterparty != null && counterparty.isNotEmpty) return counterparty;
    if (draft.isNonLedgerNotice) return 'Card or account notice';
    if (draft.suggestedType == SmsSuggestedTransactionType.transfer) {
      return 'Account transfer';
    }
    if (draft.direction == SmsDirection.incoming) return 'Incoming deposit';
    if (draft.direction == SmsDirection.outgoing) {
      return 'Payment or withdrawal';
    }
    return '${draft.provider.displayName} message';
  }

  static const String _unsafeRepairNote =
      'Automatic repair could not safely reconstruct this draft from stored raw SMS text; please verify amounts, accounts, and date manually before approving.';

  /// Safely and idempotently repairs an existing unapproved SMS draft from its
  /// stored [rawSmsText].
  /// - NEVER modifies `approved` or `dismissed` drafts.
  /// - Preserves `id`, `fingerprint`, `receivedAtUtc`, and `createdAt` (unless
  ///   upgrading an estimated import fallback timestamp to an authentic SMS
  ///   timestamp).
  /// - Leaves unparseable/corrupt pending drafts for manual review with an
  ///   explanation in `parseNotes`.
  static ({
    FinanceSmsDraftModel draft,
    bool changed,
    String? unrecoverableReason,
  }) repairExistingSmsDraft(
    FinanceSmsDraftModel existing, {
    List<AccountModel> accounts = const [],
    List<TransactionCategoryModel> categories = const [],
    DateTime? nowUtc,
    DateTime? upgradeReceivedAtUtc,
    bool? upgradeIsDateEstimated,
  }) {
    if (existing.status == SmsDraftStatus.approved ||
        existing.status == SmsDraftStatus.dismissed) {
      return (draft: existing, changed: false, unrecoverableReason: null);
    }

    final shouldUpgradeEstimated = existing.isDateEstimated &&
        upgradeIsDateEstimated == false &&
        upgradeReceivedAtUtc != null;
    final nextReceivedAtUtc = shouldUpgradeEstimated
        ? upgradeReceivedAtUtc.toUtc()
        : existing.receivedAtUtc.toUtc();
    final nextIsReceivedEstimated =
        nextReceivedAtUtc != existing.receivedAtUtc.toUtc()
            ? false
            : existing.isDateEstimated;

    final trimmedRaw = existing.rawSmsText.trim();
    if (trimmedRaw.isEmpty) {
      final existingNotes = existing.parseNotes?.trim() ?? '';
      if (existingNotes.contains(_unsafeRepairNote)) {
        return (
          draft: existing,
          changed: false,
          unrecoverableReason: 'Stored raw SMS text is empty.',
        );
      }
      final nextNotes = existingNotes.isEmpty
          ? _unsafeRepairNote
          : '$existingNotes $_unsafeRepairNote';
      return (
        draft: existing.copyWith(
          parseNotes: nextNotes,
          updatedAt: (nowUtc ?? EthiopiaClock.nowUtc()).toUtc(),
        ),
        changed: true,
        unrecoverableReason: 'Stored raw SMS text is empty.',
      );
    }

    final outcome = parseFinancialSmsMessage(
      trimmedRaw,
      providerHint:
          existing.provider != SmsProvider.unknown ? existing.provider : null,
      receivedAtUtc: nextReceivedAtUtc,
      isReceivedAtEstimated: nextIsReceivedEstimated,
      accounts: accounts,
      categories: categories,
    );

    final reparsedDraft = outcome.draft;
    var cannotReconstruct =
        outcome.isIgnoredNonTransactional || reparsedDraft == null;
    if (!cannotReconstruct &&
        existing.status == SmsDraftStatus.needsReview &&
        (reparsedDraft.status == SmsDraftStatus.unrecognized ||
            reparsedDraft.isNonLedgerNotice ||
            reparsedDraft.principalCents <= 0)) {
      cannotReconstruct = true;
    }
    if (cannotReconstruct) {
      final existingNotes = existing.parseNotes?.trim() ?? '';
      if (existingNotes.contains(_unsafeRepairNote)) {
        return (
          draft: existing,
          changed: false,
          unrecoverableReason:
              outcome.ignoreReason ?? 'Unparseable stored raw SMS text.',
        );
      }
      final nextNotes = existingNotes.isEmpty
          ? _unsafeRepairNote
          : '$existingNotes $_unsafeRepairNote';
      return (
        draft: existing.copyWith(
          parseNotes: nextNotes,
          updatedAt: (nowUtc ?? EthiopiaClock.nowUtc()).toUtc(),
        ),
        changed: true,
        unrecoverableReason:
            outcome.ignoreReason ?? 'Unparseable stored raw SMS text.',
      );
    }

    final reparsed = reparsedDraft!;
    final existingRef = existing.transactionReference?.trim();
    final resolvedRef = (existingRef != null && existingRef.isNotEmpty)
        ? existing.transactionReference
        : reparsed.transactionReference;
    final existingUrl = existing.receiptUrl?.trim();
    final resolvedReceiptUrl = (existingUrl != null && existingUrl.isNotEmpty)
        ? existing.receiptUrl
        : reparsed.receiptUrl;
    final resolvedIsDateEstimated =
        reparsed.transactionDateIso == null && nextIsReceivedEstimated;

    bool isAccountValid(String? accId) {
      if (accId == null || accId.isEmpty) return false;
      if (accounts.isEmpty) return true;
      return accounts.any(
        (a) => a.id == accId && DoubleEntryEngine.isActiveVerifiedEtbAccount(a),
      );
    }

    final hintChanged = existing.accountHint != reparsed.accountHint;
    final accountStillValid = isAccountValid(existing.suggestedAccountId);
    final reparsedTrailingDigits =
        _extractTrailingDigitsHint(reparsed.accountHint);
    final existingAccountConflictsWithReparsedHint =
        reparsedTrailingDigits != null &&
            existing.suggestedAccountId != null &&
            accounts.any(
              (a) =>
                  a.id == existing.suggestedAccountId &&
                  _hasConflictingAccountDigits(a.name, reparsedTrailingDigits),
            );
    final preserveUserAccountSelection = existing.hasUserAccountEdit &&
        (existing.suggestedAccountId == null || accountStillValid);
    final fallbackAccountId =
        (accountStillValid && !existingAccountConflictsWithReparsedHint)
            ? existing.suggestedAccountId
            : null;
    final resolvedSuggestedAccountId = preserveUserAccountSelection
        ? existing.suggestedAccountId
        : ((hintChanged ||
                !accountStillValid ||
                existingAccountConflictsWithReparsedHint)
            ? (reparsed.suggestedAccountId ?? fallbackAccountId)
            : existing.suggestedAccountId);

    // Derive user-edit status strictly from explicit review-edit metadata,
    // never from `updatedAt != createdAt` (which automatic repairs update).
    final isEditedByUser = existing.hasExplicitUserReviewEdit;
    final hasAccountsContext = accounts.isNotEmpty;
    var resolvedSuggestedType = existing.suggestedType;
    if (existing.suggestedType == SmsSuggestedTransactionType.unknown ||
        existing.status == SmsDraftStatus.unrecognized ||
        existing.direction != reparsed.direction ||
        (hasAccountsContext && !isEditedByUser)) {
      resolvedSuggestedType = reparsed.suggestedType;
    }

    bool isCatValid(String? catId) {
      if (catId == null || catId.isEmpty) return false;
      if (categories.isEmpty) return true;
      return categories.any((c) => c.id == catId && !c.isArchived);
    }

    final fallbackCategoryId = isCatValid(existing.suggestedCategoryId)
        ? existing.suggestedCategoryId
        : reparsed.suggestedCategoryId;
    final resolvedSuggestedCategoryId =
        resolvedSuggestedType == SmsSuggestedTransactionType.transfer
            ? null
            : fallbackCategoryId;
    final resolvedReviewedClassification =
        (existing.reviewedClassification != null &&
                existing.reviewedClassification !=
                    SmsApprovalClassification.unknown &&
                existing.reviewedClassification!
                    .isAllowedForDirection(reparsed.direction))
            ? existing.reviewedClassification
            : null;

    final changed = existing.provider != reparsed.provider ||
        existing.transactionReference != resolvedRef ||
        existing.receiptUrl != resolvedReceiptUrl ||
        existing.suggestedType != resolvedSuggestedType ||
        existing.direction != reparsed.direction ||
        existing.principalCents != reparsed.principalCents ||
        existing.serviceFeeCents != reparsed.serviceFeeCents ||
        existing.vatCents != reparsed.vatCents ||
        existing.otherChargesCents != reparsed.otherChargesCents ||
        existing.totalAmountCents != reparsed.totalAmountCents ||
        existing.hasAmountMismatch != reparsed.hasAmountMismatch ||
        existing.currencyCode != reparsed.currencyCode ||
        existing.accountHint != reparsed.accountHint ||
        existing.counterpartyName != reparsed.counterpartyName ||
        existing.counterpartyHint != reparsed.counterpartyHint ||
        existing.reportedBalanceCents != reparsed.reportedBalanceCents ||
        existing.transactionTimestampUtc?.toUtc() !=
            reparsed.transactionTimestampUtc?.toUtc() ||
        existing.transactionDateIso != reparsed.transactionDateIso ||
        existing.isDateEstimated != resolvedIsDateEstimated ||
        existing.receivedAtUtc.toUtc() != nextReceivedAtUtc ||
        existing.confidence != reparsed.confidence ||
        existing.status != reparsed.status ||
        existing.isNonLedgerNotice != reparsed.isNonLedgerNotice ||
        existing.parseNotes != reparsed.parseNotes ||
        existing.suggestedAccountId != resolvedSuggestedAccountId ||
        existing.suggestedCategoryId != resolvedSuggestedCategoryId ||
        existing.reviewedClassification != resolvedReviewedClassification;

    if (!changed) {
      return (draft: existing, changed: false, unrecoverableReason: null);
    }

    final repairedDraft = FinanceSmsDraftModel(
      id: existing.id,
      provider: reparsed.provider,
      fingerprint: existing.fingerprint,
      transactionReference: resolvedRef,
      receiptUrl: resolvedReceiptUrl,
      suggestedType: resolvedSuggestedType,
      direction: reparsed.direction,
      principalCents: reparsed.principalCents,
      serviceFeeCents: reparsed.serviceFeeCents,
      vatCents: reparsed.vatCents,
      otherChargesCents: reparsed.otherChargesCents,
      totalAmountCents: reparsed.totalAmountCents,
      hasAmountMismatch: reparsed.hasAmountMismatch,
      currencyCode: reparsed.currencyCode,
      accountHint: reparsed.accountHint,
      counterpartyName: reparsed.counterpartyName,
      counterpartyHint: reparsed.counterpartyHint,
      reportedBalanceCents: reparsed.reportedBalanceCents,
      transactionTimestampUtc: reparsed.transactionTimestampUtc,
      transactionDateIso: reparsed.transactionDateIso,
      receivedAtUtc: nextReceivedAtUtc,
      isDateEstimated: resolvedIsDateEstimated,
      confidence: reparsed.confidence,
      status: reparsed.status,
      isNonLedgerNotice: reparsed.isNonLedgerNotice,
      parseNotes: reparsed.parseNotes,
      suggestedAccountId: resolvedSuggestedAccountId,
      suggestedCategoryId: resolvedSuggestedCategoryId,
      reviewedClassification: resolvedReviewedClassification,
      reviewedPartyId: existing.reviewedPartyId,
      reviewedDueDate: existing.reviewedDueDate,
      reviewedDebtId: existing.reviewedDebtId,
      reviewedDestinationAccountId: existing.reviewedDestinationAccountId,
      reviewedFeeCategoryId: existing.reviewedFeeCategoryId,
      reviewedOccurrenceDateIso: existing.reviewedOccurrenceDateIso,
      reviewedDescription: existing.reviewedDescription,
      reviewedPayee: existing.reviewedPayee,
      reviewedSplitAllocations: existing.reviewedSplitAllocations,
      reviewedPrincipalCents: existing.reviewedPrincipalCents,
      reviewedFeeCents: existing.reviewedFeeCents,
      approvedEntryId: existing.approvedEntryId,
      approvedEntryIds: existing.approvedEntryIds,
      hasUserReviewEdit: existing.hasUserReviewEdit,
      hasUserAccountEdit: existing.hasUserAccountEdit,
      rawSmsText: existing.rawSmsText,
      createdAt: existing.createdAt,
      updatedAt: (nowUtc ?? EthiopiaClock.nowUtc()).toUtc(),
    );

    return (draft: repairedDraft, changed: true, unrecoverableReason: null);
  }

  static List<SmsSplitAllocationModel> ensureDefaultSplitFeeAssignment(
    List<SmsSplitAllocationModel> allocations,
    int feeCents,
  ) {
    if (feeCents <= 0) {
      return allocations
          .map(
            (item) =>
                item.feeAssigned ? item.copyWith(feeAssigned: false) : item,
          )
          .toList(growable: false);
    }
    return allocations;
  }

  /// Maximum number of allocations allowed in the principal-only split editor.
  static const int maxSmsSplitAllocations = 4;

  /// Extracts the principal cents for [allocation] from its persisted internal
  /// reported total (`amountCents`), stripping [feeCents] when this row carries
  /// the transaction fee.
  static int extractSplitPrincipalCents(
    SmsSplitAllocationModel allocation,
    int feeCents,
  ) {
    final safeFee = feeCents > 0 ? feeCents : 0;
    final carriesFee = safeFee > 0 && allocation.feeAssigned;
    final principal = allocation.amountCents - (carriesFee ? safeFee : 0);
    return principal < 0 ? 0 : principal;
  }

  /// Returns the deterministic fee-bearing allocation index for [allocations].
  /// Returns `-1` when [feeCents] `<= 0` or [allocations] is empty.
  static int findSplitFeeOwnerIndex(
    List<SmsSplitAllocationModel> allocations,
    int feeCents,
  ) {
    if (feeCents <= 0 || allocations.isEmpty) return -1;
    for (var i = 0; i < allocations.length; i++) {
      if (allocations[i].feeAssigned) return i;
    }
    return 0;
  }

  /// Rebuilds internal `SmsSplitAllocationModel` rows from exact integer
  /// [principalCentsList] values while enforcing that **exactly one** row owns
  /// [feeCents] when `feeCents > 0` (and zero rows when `feeCents <= 0`).
  ///
  /// Each row's persisted internal `amountCents` equals
  /// `principal + (bearsFee ? feeCents : 0)`. Changing [feeOwnerIndex] never
  /// modifies any row's principal cents.
  static List<SmsSplitAllocationModel> buildSplitAllocationsFromPrincipals({
    required List<SmsSplitAllocationModel> allocations,
    required List<int> principalCentsList,
    required int feeCents,
    int? feeOwnerIndex,
  }) {
    if (allocations.isEmpty) return const <SmsSplitAllocationModel>[];
    final safeFee = feeCents > 0 ? feeCents : 0;
    final ownerIdx = safeFee > 0
        ? (feeOwnerIndex != null &&
                feeOwnerIndex >= 0 &&
                feeOwnerIndex < allocations.length
            ? feeOwnerIndex
            : findSplitFeeOwnerIndex(allocations, safeFee))
        : -1;
    return [
      for (var i = 0; i < allocations.length; i++)
        () {
          final rawPrincipal =
              i < principalCentsList.length ? principalCentsList[i] : 0;
          final principal = rawPrincipal < 0 ? 0 : rawPrincipal;
          final bearsFee = safeFee > 0 && i == ownerIdx;
          return allocations[i].copyWith(
            amountCents: principal + (bearsFee ? safeFee : 0),
            feeAssigned: bearsFee,
          );
        }(),
    ];
  }

  /// Ensures **exactly one** allocation owns [feeCents] (or none when
  /// `feeCents <= 0`) while keeping every allocation's principal amount
  /// strictly unchanged.
  static List<SmsSplitAllocationModel> normalizeSplitFeeOwnership({
    required List<SmsSplitAllocationModel> allocations,
    required int feeCents,
    int? preferredOwnerIndex,
  }) {
    if (allocations.isEmpty) return const <SmsSplitAllocationModel>[];
    final principals = [
      for (final row in allocations) extractSplitPrincipalCents(row, feeCents),
    ];
    return buildSplitAllocationsFromPrincipals(
      allocations: allocations,
      principalCentsList: principals,
      feeCents: feeCents,
      feeOwnerIndex: preferredOwnerIndex,
    );
  }

  /// Computes the maximum editable principal cents for [targetIndex] so that
  /// the sibling (2-split) or auto-calculated final split (3-4 splits) remains
  /// strictly positive (`> 0`).
  static int computeMaxEditablePrincipalCents({
    required List<SmsSplitAllocationModel> allocations,
    required int targetIndex,
    required int principalTotalCents,
    required int feeCents,
  }) {
    final total = principalTotalCents > 0 ? principalTotalCents : 0;
    if (total <= 1 || allocations.length < 2) return total;
    if (allocations.length == 2) {
      return total - 1;
    }
    if (targetIndex < 0 || targetIndex >= allocations.length - 1) {
      return 0;
    }
    var otherEditableSum = 0;
    for (var i = 0; i < allocations.length - 1; i++) {
      if (i == targetIndex) continue;
      otherEditableSum += extractSplitPrincipalCents(allocations[i], feeCents);
    }
    final maxAllowed = total - otherEditableSum - 1;
    return maxAllowed < 0 ? 0 : maxAllowed;
  }

  /// Applies a principal-only edit at [editedIndex] using integer cents:
  /// - Rejects `newPrincipalCents <= 0` or `>= principalTotalCents`.
  /// - **2 splits:** updates the sibling so `split1 + split2 == principalTotal`.
  /// - **3-4 splits:** keeps other editable rows untouched, caps the edit so
  ///   the final split stays `> 0`, and auto-calculates the final split.
  /// - Never alters any row's principal when changing [feeOwnerIndex].
  static ({
    List<SmsSplitAllocationModel> allocations,
    String? error,
  }) applyPrincipalEditToSplitAllocations({
    required List<SmsSplitAllocationModel> allocations,
    required int editedIndex,
    required int newPrincipalCents,
    required int principalTotalCents,
    required int feeCents,
    int? feeOwnerIndex,
  }) {
    if (allocations.isEmpty ||
        editedIndex < 0 ||
        editedIndex >= allocations.length) {
      return (allocations: allocations, error: null);
    }
    final principals = [
      for (final row in allocations) extractSplitPrincipalCents(row, feeCents),
    ];
    final targetOwner = feeCents > 0
        ? (feeOwnerIndex != null &&
                feeOwnerIndex >= 0 &&
                feeOwnerIndex < allocations.length
            ? feeOwnerIndex
            : findSplitFeeOwnerIndex(allocations, feeCents))
        : -1;

    if (allocations.length >= 3 && editedIndex == allocations.length - 1) {
      return (
        allocations: buildSplitAllocationsFromPrincipals(
          allocations: allocations,
          principalCentsList: principals,
          feeCents: feeCents,
          feeOwnerIndex: targetOwner,
        ),
        error: null,
      );
    }

    if (newPrincipalCents <= 0 || newPrincipalCents >= principalTotalCents) {
      return (
        allocations: allocations,
        error: 'Enter an amount between 0.01 and '
            '${((principalTotalCents - 1) / 100).toStringAsFixed(2)} ETB.',
      );
    }

    if (allocations.length == 2) {
      final siblingIdx = editedIndex == 0 ? 1 : 0;
      principals[editedIndex] = newPrincipalCents;
      principals[siblingIdx] = principalTotalCents - newPrincipalCents;
      return (
        allocations: buildSplitAllocationsFromPrincipals(
          allocations: allocations,
          principalCentsList: principals,
          feeCents: feeCents,
          feeOwnerIndex: targetOwner,
        ),
        error: null,
      );
    }

    if (allocations.length >= 3) {
      final lastIdx = allocations.length - 1;
      var editableSum = 0;
      for (var i = 0; i < lastIdx; i++) {
        editableSum += i == editedIndex ? newPrincipalCents : principals[i];
      }
      final remainder = principalTotalCents - editableSum;
      if (remainder <= 0) {
        final maxAllowed = computeMaxEditablePrincipalCents(
          allocations: allocations,
          targetIndex: editedIndex,
          principalTotalCents: principalTotalCents,
          feeCents: feeCents,
        );
        return (
          allocations: allocations,
          error: maxAllowed > 0
              ? 'Max ${(maxAllowed / 100).toStringAsFixed(2)} ETB so Split '
                  '${allocations.length} stays above 0.00 ETB.'
              : 'Reduce an earlier split so Split ${allocations.length} stays '
                  'above 0.00 ETB.',
        );
      }
      principals[editedIndex] = newPrincipalCents;
      principals[lastIdx] = remainder;
      return (
        allocations: buildSplitAllocationsFromPrincipals(
          allocations: allocations,
          principalCentsList: principals,
          feeCents: feeCents,
          feeOwnerIndex: targetOwner,
        ),
        error: null,
      );
    }

    principals[editedIndex] = newPrincipalCents;
    return (
      allocations: buildSplitAllocationsFromPrincipals(
        allocations: allocations,
        principalCentsList: principals,
        feeCents: feeCents,
        feeOwnerIndex: targetOwner,
      ),
      error: null,
    );
  }

  /// Removes the allocation at [index] without silently redistributing across
  /// unrelated editable allocations, recalculates the final split remainder
  /// when 2+ allocations remain, and deterministically reassigns fee ownership
  /// to index `0` when the fee-bearing allocation is removed.
  static List<SmsSplitAllocationModel> removePrincipalSplitAllocation({
    required List<SmsSplitAllocationModel> allocations,
    required int index,
    required int principalTotalCents,
    required int feeCents,
  }) {
    if (allocations.length <= 1 || index < 0 || index >= allocations.length) {
      return allocations;
    }
    final oldOwner = findSplitFeeOwnerIndex(allocations, feeCents);
    final remaining = <SmsSplitAllocationModel>[];
    final principals = <int>[];
    var nextOwner = 0;

    for (var i = 0; i < allocations.length; i++) {
      if (i == index) continue;
      if (i == oldOwner) {
        nextOwner = remaining.length;
      }
      remaining.add(allocations[i]);
      principals.add(extractSplitPrincipalCents(allocations[i], feeCents));
    }

    if (remaining.length >= 2) {
      var editableSum = 0;
      for (var i = 0; i < remaining.length - 1; i++) {
        editableSum += principals[i];
      }
      final remainder = principalTotalCents - editableSum;
      principals[remaining.length - 1] = remainder > 0 ? remainder : 0;
    }

    return buildSplitAllocationsFromPrincipals(
      allocations: remaining,
      principalCentsList: principals,
      feeCents: feeCents,
      feeOwnerIndex: feeCents > 0 ? nextOwner : null,
    );
  }

  static List<SmsSplitAllocationModel> initializeSmsSplitAllocations({
    required int totalAmountCents,
    String? defaultCategoryId,
    String? defaultOccurrenceDate,
    int feeCents = 0,
  }) {
    final total = totalAmountCents < 0 ? 0 : totalAmountCents;
    final catId =
        (defaultCategoryId != null && defaultCategoryId.trim().isNotEmpty)
            ? defaultCategoryId.trim()
            : SystemControlAccounts.canonicalDefaultExpenseCategoryId;
    final occDate = (defaultOccurrenceDate != null &&
            defaultOccurrenceDate.trim().isNotEmpty)
        ? defaultOccurrenceDate.trim()
        : null;
    return [
      SmsSplitAllocationModel(
        id: 'split-1',
        type: SmsSplitAllocationType.personalExpense,
        amountCents: total,
        occurrenceDate: occDate,
        categoryId: catId,
        feeAssigned: false,
      ),
      SmsSplitAllocationModel(
        id: 'split-2',
        type: SmsSplitAllocationType.personalExpense,
        amountCents: 0,
        occurrenceDate: occDate,
        categoryId: catId,
        feeAssigned: false,
      ),
    ];
  }

  static ({
    List<SmsSplitAllocationModel> allocations,
    bool finalPortionManualOverride,
  }) recalculateSplitPortionsOnAmountEdit({
    required List<SmsSplitAllocationModel> allocations,
    required int editedIndex,
    required int newAmountCents,
    required int targetTotalCents,
    required bool finalPortionManualOverride,
  }) {
    if (editedIndex < 0 || editedIndex >= allocations.length) {
      return (
        allocations: allocations,
        finalPortionManualOverride: finalPortionManualOverride,
      );
    }
    final clamped = newAmountCents < 0 ? 0 : newAmountCents;
    final next = [
      for (var i = 0; i < allocations.length; i++)
        i == editedIndex
            ? allocations[i].copyWith(amountCents: clamped)
            : allocations[i],
    ];
    final lastIdx = next.length - 1;
    if (editedIndex == lastIdx) {
      return (
        allocations: next,
        finalPortionManualOverride: true,
      );
    }
    if (!finalPortionManualOverride && next.length >= 2) {
      var othersSum = 0;
      for (var i = 0; i < next.length - 1; i++) {
        othersSum += next[i].amountCents < 0 ? 0 : next[i].amountCents;
      }
      final remainder = targetTotalCents - othersSum;
      next[lastIdx] = next[lastIdx].copyWith(
        amountCents: remainder < 0 ? 0 : remainder,
      );
      return (
        allocations: next,
        finalPortionManualOverride: false,
      );
    }
    return (
      allocations: next,
      finalPortionManualOverride: finalPortionManualOverride,
    );
  }

  static String _nextUniqueSplitId(List<SmsSplitAllocationModel> allocations) {
    var maxIdx = allocations.length;
    final pattern = RegExp(r'^split-(\d+)$');
    for (final item in allocations) {
      final m = pattern.firstMatch(item.id);
      if (m != null) {
        final parsed = int.tryParse(m.group(1)!);
        if (parsed != null && parsed > maxIdx) maxIdx = parsed;
      }
    }
    return 'split-${maxIdx + 1}';
  }

  static ({
    List<SmsSplitAllocationModel> allocations,
    bool finalPortionManualOverride,
  }) addSmsSplitPortion({
    required List<SmsSplitAllocationModel> allocations,
    required int targetTotalCents,
    String? defaultCategoryId,
    String? defaultOccurrenceDate,
    int feeCents = 0,
    String? nextId,
  }) {
    var existingSum = 0;
    for (final item in allocations) {
      existingSum += item.amountCents < 0 ? 0 : item.amountCents;
    }
    final remainder = targetTotalCents - existingSum;
    final catId =
        (defaultCategoryId != null && defaultCategoryId.trim().isNotEmpty)
            ? defaultCategoryId.trim()
            : SystemControlAccounts.canonicalDefaultExpenseCategoryId;
    final occDate = (defaultOccurrenceDate != null &&
            defaultOccurrenceDate.trim().isNotEmpty)
        ? defaultOccurrenceDate.trim()
        : null;
    final resolvedId = (nextId != null && nextId.trim().isNotEmpty)
        ? nextId.trim()
        : _nextUniqueSplitId(allocations);
    final appended = [
      ...allocations,
      SmsSplitAllocationModel(
        id: resolvedId,
        type: SmsSplitAllocationType.personalExpense,
        amountCents: remainder < 0 ? 0 : remainder,
        occurrenceDate: occDate,
        categoryId: catId,
      ),
    ];
    return (
      allocations: ensureDefaultSplitFeeAssignment(appended, feeCents),
      finalPortionManualOverride: false,
    );
  }

  static ({
    List<SmsSplitAllocationModel> allocations,
    bool finalPortionManualOverride,
  }) removeSmsSplitPortion({
    required List<SmsSplitAllocationModel> allocations,
    required int index,
    required int targetTotalCents,
    required bool finalPortionManualOverride,
    int feeCents = 0,
  }) {
    if (allocations.length <= 1 || index < 0 || index >= allocations.length) {
      return (
        allocations: allocations,
        finalPortionManualOverride: finalPortionManualOverride,
      );
    }
    final remaining = <SmsSplitAllocationModel>[
      for (var i = 0; i < allocations.length; i++)
        if (i != index) allocations[i],
    ];
    if (!finalPortionManualOverride && remaining.length >= 2) {
      var othersSum = 0;
      for (var i = 0; i < remaining.length - 1; i++) {
        othersSum +=
            remaining[i].amountCents < 0 ? 0 : remaining[i].amountCents;
      }
      final remainder = targetTotalCents - othersSum;
      remaining[remaining.length - 1] = remaining.last.copyWith(
        amountCents: remainder < 0 ? 0 : remainder,
      );
    }
    return (
      allocations: ensureDefaultSplitFeeAssignment(remaining, feeCents),
      finalPortionManualOverride: finalPortionManualOverride,
    );
  }

  /// Validates SMS transaction split allocations in strict integer ETB cents.
  /// - Supports `personal_expense`, `receivable` (optional `partyId`), and `transfer`.
  /// - When `feeCents > 0`, enforces that **exactly ONE** portion carries `feeAssigned == true`
  ///   and its gross `amountCents` exceeds `feeCents` so net principal > 0.
  static SmsSplitValidationResult validateSmsSplitAllocations({
    required int originalCents,
    required List<SmsSplitAllocationModel> allocations,
    int feeCents = 0,
    String? sourceAccountId,
    List<AccountModel>? accounts,
    List<TransactionCategoryModel>? categories,
    List<PartyModel>? parties,
  }) {
    final errors = <String>[];
    if (originalCents <= 0) {
      errors.add('Original SMS transaction amount must be greater than zero.');
    }
    if (feeCents < 0) {
      errors.add('Transfer fee cannot be negative.');
    }
    if (allocations.isEmpty) {
      errors.add('Add at least one portion to split this transaction.');
    }

    final accountById = accounts != null
        ? {for (final a in accounts) a.id: a}
        : const <String, AccountModel>{};
    final categoryById = categories != null
        ? {for (final c in categories) c.id: c}
        : const <String, TransactionCategoryModel>{};
    final partyById = parties != null
        ? {for (final p in parties) p.id: p}
        : const <String, PartyModel>{};

    var allocatedCents = 0;
    var personalPrincipalCents = 0;
    var receivablePrincipalCents = 0;
    var transferPrincipalCents = 0;
    var feeAssignedCount = 0;
    var hasFeeExceedsSplitError = false;
    final safeFeeCents = feeCents < 0 ? 0 : feeCents;

    for (var i = 0; i < allocations.length; i++) {
      final item = allocations[i];
      final label = 'Portion ${i + 1}';
      final validAmount = item.amountCents > 0;
      if (validAmount) {
        allocatedCents += item.amountCents;
      } else {
        errors.add('$label: amount must be greater than zero.');
      }

      final occDate = item.occurrenceDate?.trim();
      if (occDate != null &&
          occDate.isNotEmpty &&
          CalendarDate.tryParse(occDate) == null) {
        errors.add('$label: date must be YYYY-MM-DD.');
      }

      final carriesFee = safeFeeCents > 0 && item.feeAssigned;
      if (carriesFee) {
        feeAssignedCount += 1;
        if (validAmount && item.amountCents <= safeFeeCents) {
          hasFeeExceedsSplitError = true;
          errors.add(
            '$label: carries the ETB ${(safeFeeCents / 100).toStringAsFixed(2)} fee and must exceed the fee amount.',
          );
        }
      }
      final netAmt = validAmount
          ? (item.amountCents - (carriesFee ? safeFeeCents : 0))
          : 0;
      final safeNetAmt = netAmt < 0 ? 0 : netAmt;

      if (item.type == SmsSplitAllocationType.personalExpense) {
        personalPrincipalCents += safeNetAmt;
        final catId = item.categoryId?.trim();
        if (catId == null || catId.isEmpty) {
          errors.add('$label: select an expense category.');
        } else if (categories != null) {
          final cat = categoryById[catId];
          if (cat == null) {
            errors.add('$label: selected expense category was not found.');
          } else if (cat.isArchived) {
            errors.add('$label: category "${cat.name}" is archived.');
          } else if (cat.type != 'expense') {
            errors.add(
              '$label: category "${cat.name}" must be an expense category.',
            );
          }
        }
      } else if (item.type == SmsSplitAllocationType.receivable) {
        receivablePrincipalCents += safeNetAmt;
        final partyId = item.partyId?.trim();
        if (partyId != null && partyId.isNotEmpty && parties != null) {
          final party = partyById[partyId];
          if (party == null) {
            errors.add('$label: selected person was not found.');
          } else if (party.isArchived) {
            errors.add('$label: person "${party.name}" is archived.');
          }
        }
        final dueDate = item.dueDate?.trim();
        if (dueDate != null &&
            dueDate.isNotEmpty &&
            CalendarDate.tryParse(dueDate) == null) {
          errors.add('$label: due date must be YYYY-MM-DD.');
        }
      } else {
        transferPrincipalCents += safeNetAmt;
        final destId = item.destinationAccountId?.trim();
        if (destId == null || destId.isEmpty) {
          errors.add('$label: select a destination account for this transfer.');
        } else if (sourceAccountId != null &&
            destId == sourceAccountId.trim()) {
          errors.add(
            '$label: destination account must differ from the source account.',
          );
        } else if (accounts != null) {
          final destAcc = accountById[destId];
          final isTransferable = destAcc != null &&
              !destAcc.isArchived &&
              destAcc.currencyCode.trim().toUpperCase() == 'ETB' &&
              destAcc.subType != AccountSubType.receivable &&
              destAcc.subType != AccountSubType.payable &&
              (destAcc.type == AccountType.asset ||
                  (destAcc.type == AccountType.liability &&
                      destAcc.subType == AccountSubType.creditCard));
          if (!isTransferable) {
            errors.add(
              '$label: destination account must be an active ETB account.',
            );
          }
        }
      }
    }

    final isFeeAssignmentValid =
        safeFeeCents == 0 || (allocations.isNotEmpty && feeAssignedCount == 1);
    if (safeFeeCents > 0 && allocations.isNotEmpty) {
      if (feeAssignedCount == 0) {
        errors.add('Select which portion covers the bank transfer fee.');
      } else if (feeAssignedCount > 1) {
        errors.add('Only one split portion can cover the bank transfer fee.');
      }
    }

    final remainingCents = originalCents - allocatedCents;
    if (allocations.isNotEmpty) {
      if (remainingCents > 0) {
        errors.add(
          'Remaining ETB ${(remainingCents / 100).toStringAsFixed(2)} must be allocated before approval.',
        );
      } else if (remainingCents < 0) {
        errors.add(
          'Allocated total exceeds bank deduction by ETB ${(-remainingCents / 100).toStringAsFixed(2)}.',
        );
      }
    }

    // Never emit double-counted or fabricated net principal/expense totals when
    // the fee assignment is missing, duplicated, or exceeds its split portion.
    final hasResolvedFeeBreakdown =
        isFeeAssignmentValid && !hasFeeExceedsSplitError;

    return SmsSplitValidationResult(
      isValid: errors.isEmpty &&
          allocations.isNotEmpty &&
          remainingCents == 0 &&
          originalCents > 0 &&
          feeCents >= 0,
      originalCents: originalCents,
      allocatedCents: allocatedCents,
      remainingCents: remainingCents,
      personalPrincipalCents:
          hasResolvedFeeBreakdown ? personalPrincipalCents : 0,
      receivablePrincipalCents:
          hasResolvedFeeBreakdown ? receivablePrincipalCents : 0,
      transferPrincipalCents:
          hasResolvedFeeBreakdown ? transferPrincipalCents : 0,
      feeCents: safeFeeCents,
      totalPersonalExpenseCents:
          hasResolvedFeeBreakdown ? (personalPrincipalCents + safeFeeCents) : 0,
      feeAssignedCount: feeAssignedCount,
      isFeeAssignmentValid: isFeeAssignmentValid,
      errors: errors,
    );
  }
}
