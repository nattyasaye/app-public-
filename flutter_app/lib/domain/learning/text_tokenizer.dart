/// Pure-Dart Unicode-safe text sanitizer and sparse feature extractor for the
/// Daywell Personal Learning Engine (Stage 2A).
///
/// Supports English/Latin, Amharic, and Ethiopic/Ge'ez Unicode (`\u1200-\u135F`,
/// `\u1380-\u1399`, `\u2D80-\u2DDF`, `\uAB00-\uAB2F`).
///
/// Privacy note: This sanitizer removes recognized URLs, phone numbers, account
/// numbers/masks, dates, times, currency amounts, and transaction reference
/// codes before n-gram extraction, and never stores raw source text in emitted
/// [LearningFeatureVector] objects. However, sanitized text features are **not**
/// a guarantee of full anonymization because non-numeric words (such as a
/// merchant or person name) may still appear in extracted tokens.
library;

import 'dart:math' as math;

import 'learning_contracts.dart';
import 'learning_models.dart';

/// Default pure-Dart tokenizer producing sanitized word 1–2 grams, character
/// 3–5 grams (rune-safe for Ethiopic/Ge'ez), and structured metadata features.
class LearningTextTokenizer implements ILearningTextTokenizer {
  final int featureSchemaVersion;
  final int defaultMaxFeatures;
  final int maxTokenRunesForCharNgrams;

  const LearningTextTokenizer({
    this.featureSchemaVersion =
        LearningPolicyConfig.currentFeatureSchemaVersion,
    this.defaultMaxFeatures = LearningPolicyConfig.defaultMaxFeaturesPerVector,
    this.maxTokenRunesForCharNgrams = 24,
  });

  // --- Sanitization Patterns (applied before tokenization & n-grams) ---

  static final RegExp _urlPattern = RegExp(
    r'(?:https?://|www\.)\S+|'
    r'\b(?:apps\.cbe\.com\.et|cs\.bankofabyssinia\.com|transactioninfo\.ethiotelecom\.et)\S*|'
    r'\b[a-z0-9-]+(?:\.[a-z0-9-]+)+/\S*',
    caseSensitive: false,
  );

  static final RegExp _emailPattern = RegExp(
    r'\b[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}\b',
    caseSensitive: false,
  );

  // Masked account or card strings like `1****1234`, `XXXX5678`, `****9012`.
  static final RegExp _maskedAccountPattern = RegExp(
    r'\b[a-z0-9]{0,6}\*{2,}[a-z0-9]{0,6}\b|\bx{3,}\d{2,}\b',
    caseSensitive: false,
  );

  // International/Ethiopian phone numbers and spaced/hyphenated 7+ digit numbers.
  static final RegExp _phonePattern = RegExp(
    r'(?:\+|00)?\d{1,3}[\s-]?\d{2,3}[\s-]?\d{3}[\s-]?\d{3,4}\b|'
    r'\b(?:\+251|00251|251|0)(?:9|7)\d{8}\b',
  );

  // ISO dates (`2026-12-20`) and slash/dash dates (`20/12/2026`, `12/20/26`).
  static final RegExp _datePattern = RegExp(
    r'\b\d{4}[-/]\d{1,2}[-/]\d{1,2}\b|\b\d{1,2}[-/]\d{1,2}[-/]\d{2,4}\b',
  );

  // Clock times (`14:35`, `14:35:09`, `09:15 AM`, `2:30pm`).
  static final RegExp _timePattern = RegExp(
    r'\b\d{1,2}:\d{2}(?::\d{2})?(?:\s*(?:am|pm))?\b',
    caseSensitive: false,
  );

  // Prefixed bank/mobile-money reference identifiers (requires explicit ref
  // punctuation or at least one digit so ordinary words like "chicken",
  // "choice", "cinema", or phrases like "no fee" are preserved).
  static final RegExp _prefixedRefPattern = RegExp(
    r'\b(?:ref|txn|tx|id|no|num|receipt|code)\s*[:#]\s*[a-z0-9-]{4,}\b|'
    r'\b(?:ref|txn|receipt|code)[\s_-]+(?=[a-z0-9-]*\d)[a-z0-9-]{4,}\b|'
    r'\b(?:ft|ch|ci|tx)(?=[a-z0-9]*\d)[a-z0-9]{4,}\b',
    caseSensitive: false,
  );

  // Standalone mixed alphanumeric reference codes (>= 6 chars with >= 1 letter & >= 1 digit).
  static final RegExp _mixedIdTokenPattern = RegExp(
    r'\b(?=[a-z0-9]*[a-z])(?=[a-z0-9]*\d)[a-z0-9]{6,}\b',
    caseSensitive: false,
  );

  // Standalone comma-grouped or decimal currency amounts and standalone integers.
  static final RegExp _amountOrNumberPattern = RegExp(
    r'\b\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?\b|\b\d+(?:\.\d+)?\b',
  );

  // Ethiopic/Ge'ez punctuation (\u1360-\u1368), Ethiopic numerals (\u1369-\u137C),
  // and ASCII punctuation normalized to spaces.
  static final RegExp _separatorPattern = RegExp(
    r'[\u1360-\u137C\s.,;:!?()\[\]{}<>"`'
    "'"
    r'/\\|@#$%^&*+=~_\-–—]+',
  );

  // Word token matcher preserving Latin letters and Ethiopic/Ge'ez syllables.
  static final RegExp _wordTokenPattern = RegExp(
    r'[a-z]+|[\u1200-\u135A\u135D-\u135F\u1380-\u1399\u2D80-\u2DDF\uAB00-\uAB2F]+',
  );

  static final RegExp _repeatedAsciiPattern = RegExp(r'([a-z])\1{2,}');

  static const Set<String> _asciiStopwords = <String>{
    'the',
    'and',
    'for',
    'with',
    'your',
    'you',
    'has',
    'have',
    'had',
    'was',
    'were',
    'been',
    'from',
    'that',
    'this',
    'are',
    'not',
    'our',
    'via',
    'at',
    'on',
    'in',
    'to',
    'of',
    'by',
    'is',
    'it',
    'etb',
    'birr',
    'br',
    'dear',
    'customer',
    'account',
    'transaction',
    'thank',
    'thanks',
    'banking',
    'please',
    'total',
    'current',
    'available',
    'balance',
    'number',
    'ref',
    'receipt',
    'id',
  };

  static const Set<String> _ethiopicStopwords = <String>{
    'ብር',
    'የ',
    'ለ',
    'በ',
    'ከ',
    'ወደ',
    'እና',
    'ነው',
  };

  static const Set<String> _allowedProviders = <String>{
    'cbe',
    'boa',
    'telebirr',
    'manual',
    'unknown',
  };

  static const Set<String> _allowedDirections = <String>{
    'incoming',
    'outgoing',
    'internal',
    'uncertain',
  };

  static final RegExp _sensitiveUrlInFeature = RegExp(
    r'https?://|www\.|\.(?:com|et|net|org)\b',
    caseSensitive: false,
  );
  static final RegExp _sensitiveDigitsInFeature = RegExp(r'\d{6,}');
  static final RegExp _sensitiveMaskInFeature = RegExp(r'\*{2,}');
  static final RegExp _sensitivePhoneInFeature = RegExp(
    r'(?:\+251|00251|0[79]\d{4,})',
  );
  static final RegExp _sensitiveRefInFeature = RegExp(
    r'\bft[a-z0-9]{4,}\b|\b(?=[a-z0-9]*[a-z])(?=[a-z0-9]*\d)[a-z0-9]{6,}\b',
    caseSensitive: false,
  );

  @override
  String sanitizeText(String rawText) {
    if (rawText.trim().isEmpty) return '';

    var text = rawText;
    text = text.replaceAll(_urlPattern, ' ');
    text = text.replaceAll(_emailPattern, ' ');
    text = text.replaceAll(_maskedAccountPattern, ' ');
    text = text.replaceAll(_datePattern, ' ');
    text = text.replaceAll(_timePattern, ' ');
    text = text.replaceAll(_phonePattern, ' ');
    text = text.replaceAll(_prefixedRefPattern, ' ');
    text = text.replaceAll(_mixedIdTokenPattern, ' ');
    text = text.replaceAll(_amountOrNumberPattern, ' ');
    text = text.toLowerCase();
    text = text.replaceAll(_separatorPattern, ' ');
    text =
        text.replaceAllMapped(_repeatedAsciiPattern, (m) => '${m[1]}${m[1]}');
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  @override
  List<String> tokenizeWords(String rawText) {
    final sanitized = sanitizeText(rawText);
    if (sanitized.isEmpty) return const <String>[];

    final tokens = <String>[];
    for (final match in _wordTokenPattern.allMatches(sanitized)) {
      final token = match.group(0);
      if (token == null || token.isEmpty) continue;

      final isAscii = _isPureAsciiLower(token);
      if (isAscii) {
        if (token.length < 2 || _asciiStopwords.contains(token)) continue;
      } else {
        final runeLen = token.runes.length;
        if (runeLen < 2 || _ethiopicStopwords.contains(token)) continue;
      }
      tokens.add(token);
    }
    return List<String>.unmodifiable(tokens);
  }

  @override
  LearningFeatureVector extractFeatureVector({
    required String text,
    int? amountCents,
    String? provider,
    String? direction,
    int? dayOfWeek,
    String? accountSubType,
    int? maxFeatures,
  }) {
    final cap = maxFeatures ?? defaultMaxFeatures;
    final words = tokenizeWords(text);
    final counts = <String, int>{};
    final baseWeights = <String, double>{};

    void addFeature(String key, double baseWeight) {
      counts[key] = (counts[key] ?? 0) + 1;
      baseWeights[key] = baseWeight;
    }

    // Word unigrams.
    for (final word in words) {
      addFeature('w:$word', 1.0);
    }

    // Word bigrams.
    for (var i = 0; i + 1 < words.length; i++) {
      addFeature('w2:${words[i]}_${words[i + 1]}', 0.8);
    }

    // Rune-safe character 3–5 grams (preserves Ethiopic/Ge'ez syllables safely).
    for (final word in words) {
      final runes = word.runes.toList(growable: false);
      final boundedLen = runes.length > maxTokenRunesForCharNgrams
          ? maxTokenRunesForCharNgrams
          : runes.length;
      if (boundedLen < 3) continue;
      for (var n = 3; n <= 5; n++) {
        if (boundedLen < n) continue;
        for (var start = 0; start + n <= boundedLen; start++) {
          final gram = String.fromCharCodes(runes.sublist(start, start + n));
          addFeature('c:$gram', 0.35);
        }
      }
    }

    // Structured non-identifying metadata tags & indicator features.
    final tags = <String, String>{};
    if (amountCents != null && amountCents >= 0) {
      final bucket = amountBucketForCents(amountCents);
      tags['amountBucket'] = bucket;
      addFeature('s:amt:$bucket', 1.0);
    }
    if (provider != null && provider.trim().isNotEmpty) {
      final normalizedProvider = provider.trim().toLowerCase();
      final safeProvider = _allowedProviders.contains(normalizedProvider)
          ? normalizedProvider
          : 'unknown';
      tags['provider'] = safeProvider;
      addFeature('s:prov:$safeProvider', 1.0);
    }
    if (direction != null && direction.trim().isNotEmpty) {
      final normalizedDirection = direction.trim().toLowerCase();
      final safeDirection = _allowedDirections.contains(normalizedDirection)
          ? normalizedDirection
          : 'uncertain';
      tags['direction'] = safeDirection;
      addFeature('s:dir:$safeDirection', 1.0);
    }
    if (dayOfWeek != null && dayOfWeek >= 1 && dayOfWeek <= 7) {
      tags['dayOfWeek'] = dayOfWeek.toString();
      addFeature('s:dow:$dayOfWeek', 0.6);
      final isWeekend = (dayOfWeek == 6 || dayOfWeek == 7) ? '1' : '0';
      tags['isWeekend'] = isWeekend;
      addFeature('s:weekend:$isWeekend', 0.6);
    }
    if (accountSubType != null && accountSubType.trim().isNotEmpty) {
      final safeSubType = accountSubType
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z_]'), '');
      if (safeSubType.isNotEmpty) {
        tags['accountSubType'] = safeSubType;
        addFeature('s:acct:$safeSubType', 0.8);
      }
    }

    if (counts.isEmpty || cap <= 0) {
      return LearningFeatureVector(
        featureSchemaVersion: featureSchemaVersion,
        weights: const <String, double>{},
        metadataTags: tags,
      );
    }

    // Sublinear TF scaling: weight = baseWeight * (1 + ln(count)).
    final scaled = <MapEntry<String, double>>[];
    counts.forEach((key, count) {
      final base = baseWeights[key] ?? 1.0;
      if (count > 0 && base > 0.0) {
        scaled
            .add(MapEntry<String, double>(key, base * (1.0 + math.log(count))));
      }
    });

    // Deterministic cap by descending weight, then ascending key.
    scaled.sort((a, b) {
      final cmp = b.value.compareTo(a.value);
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });
    final selected = scaled.length > cap ? scaled.sublist(0, cap) : scaled;

    // L2 normalize.
    var sumSquares = 0.0;
    for (final entry in selected) {
      sumSquares += entry.value * entry.value;
    }
    final norm = sumSquares > 0.0 ? math.sqrt(sumSquares) : 1.0;

    final normalizedWeights = <String, double>{};
    for (final entry in selected) {
      normalizedWeights[entry.key] = entry.value / norm;
    }

    return LearningFeatureVector(
      featureSchemaVersion: featureSchemaVersion,
      weights: normalizedWeights,
      metadataTags: tags,
    );
  }

  @override
  bool containsSensitiveIdentifierToken(Iterable<String> featureKeys) {
    for (final key in featureKeys) {
      if (key.startsWith('s:')) continue;
      final colonIdx = key.indexOf(':');
      final payload = colonIdx >= 0 ? key.substring(colonIdx + 1) : key;
      if (_sensitiveUrlInFeature.hasMatch(payload) ||
          _sensitiveDigitsInFeature.hasMatch(payload) ||
          _sensitiveMaskInFeature.hasMatch(payload) ||
          _sensitivePhoneInFeature.hasMatch(payload) ||
          _sensitiveRefInFeature.hasMatch(payload)) {
        return true;
      }
    }
    return false;
  }

  /// Coarse ETB magnitude bucket in integer minor units (`1 ETB = 100 cents`).
  static String amountBucketForCents(int amountCents) {
    final absCents = amountCents.abs();
    if (absCents < 10000) return 'lt_100';
    if (absCents < 50000) return '100_499';
    if (absCents < 200000) return '500_1999';
    if (absCents < 1000000) return '2000_9999';
    return 'gte_10000';
  }

  static bool _isPureAsciiLower(String value) {
    for (final unit in value.codeUnits) {
      if (unit < 0x61 || unit > 0x7A) return false;
    }
    return true;
  }
}
