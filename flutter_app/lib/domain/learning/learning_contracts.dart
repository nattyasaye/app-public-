/// Pure-Dart contracts and policy configuration for the Daywell Personal
/// Learning Engine (Stage 2A).
///
/// Zero Flutter, Drift, SQLite, `dart:io`, or platform-channel dependencies.
library;

import 'learning_models.dart';

/// Shared version and eligibility configuration for local learning models.
///
/// Minimum sample thresholds below are **initial eligibility gates only**;
/// they are NOT proof of model accuracy. Models must still pass chronological
/// holdout evaluation before promotion.
class LearningPolicyConfig {
  static const int currentFeatureSchemaVersion = 1;
  static const int currentEvalProtocolVersion = 1;

  static const int defaultMaxVocabularySize = 2500;
  static const int defaultMaxFeaturesPerVector = 128;

  // Initial eligibility gates (never treated as accuracy guarantees).
  static const int minLabeledExamplesForNaiveBayes = 24;
  static const int minExamplesPerClassForNaiveBayes = 3;
  static const int minLabeledExamplesForLogistic = 80;
  static const int minExamplesPerClassForLogistic = 5;
  static const int minValidationEventsForCalibration = 25;

  final int featureSchemaVersion;
  final int evalProtocolVersion;
  final int maxVocabularySize;
  final int maxFeaturesPerVector;

  const LearningPolicyConfig({
    this.featureSchemaVersion = currentFeatureSchemaVersion,
    this.evalProtocolVersion = currentEvalProtocolVersion,
    this.maxVocabularySize = defaultMaxVocabularySize,
    this.maxFeaturesPerVector = defaultMaxFeaturesPerVector,
  });
}

/// Reset scopes supported in Stage 2.
///
/// Single-entity and single-alias forgetting are intentionally deferred until
/// the entity-recognition stages.
enum LearningResetScope {
  all,
  domain,
}

/// Local storage contract implemented in Stage 2C by the Drift repository.
///
/// Must remain completely decoupled from ledger mutation methods so learning
/// persistence can never alter accounting records.
abstract class ILearningStore {
  Future<bool> isEnabled();

  Future<void> setEnabled(bool enabled);

  Future<void> appendFeedbackEvent(LearningFeedbackEvent event);

  Future<List<LearningFeedbackEvent>> listFeedbackEvents({
    LearningDomain? domain,
    LearningTaskType? taskType,
    int limit = 200,
    int offset = 0,
  });

  Future<void> upsertEntityAlias(LearningEntityAliasRecord alias);

  Future<List<LearningEntityAliasRecord>> listEntityAliases({
    required LearningDomain domain,
    String? entityKind,
    String? provider,
  });

  Future<void> saveModelArtifact(LearningStoredArtifact artifact);

  Future<LearningStoredArtifact?> loadActiveModelArtifact({
    required LearningDomain domain,
    required LearningTaskType taskType,
  });

  /// Clears all locally persisted learning feedback, aliases, and model
  /// artifacts without modifying any financial or user module records.
  Future<void> resetAll();

  /// Clears locally persisted learning feedback, aliases, and model artifacts
  /// for a single [LearningDomain] without modifying financial records.
  Future<void> resetDomain(LearningDomain domain);
}

/// Pure-Dart Unicode-safe text sanitization and feature extraction contract.
abstract class ILearningTextTokenizer {
  /// Removes recognized URLs, phone numbers, account masks/numbers, dates,
  /// times, currency amounts, and transaction references while preserving
  /// English/Latin, Amharic, and Ethiopic/Ge'ez words.
  String sanitizeText(String rawText);

  /// Produces normalized word tokens suitable for n-gram feature generation.
  List<String> tokenizeWords(String rawText);

  /// Extracts a bounded, L2-normalized sparse [LearningFeatureVector] without
  /// retaining raw input text.
  LearningFeatureVector extractFeatureVector({
    required String text,
    int? amountCents,
    String? provider,
    String? direction,
    int? dayOfWeek,
    String? accountSubType,
    int? maxFeatures,
  });

  /// Returns `true` if any feature key appears to retain an identifying URL,
  /// phone number, account mask, long numeric sequence, or transaction code.
  bool containsSensitiveIdentifierToken(Iterable<String> featureKeys);
}

/// Read-only advisory classifier contract.
abstract class ILearningClassifier {
  LearningModelMetadata get metadata;

  /// Emits an advisory [LearningPredictionSnapshot]. When [allowedLabels] is
  /// provided, ranking is constrained strictly to those labels.
  LearningPredictionSnapshot predict(
    LearningFeatureVector features, {
    Set<String>? allowedLabels,
  });
}
