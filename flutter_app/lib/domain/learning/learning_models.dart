/// Pure-Dart domain models for the Daywell Personal Learning Engine (Stage 2A).
///
/// Architectural guarantees:
/// - Zero Flutter, Drift, SQLite, `dart:io`, or platform-channel imports.
/// - Distinguishes confirmed historical facts from probabilistic predictions
///   and insufficient data via [LearningEpistemicState].
/// - Never stores raw SMS text inside feedback events or feature vectors.
/// - Advisory only: no model or snapshot can mutate accounting records.
library;

/// Supported Daywell domains that can consume the shared learning engine.
enum LearningDomain {
  finance('finance'),
  tasks('tasks'),
  inbox('inbox'),
  notes('notes');

  final String wireValue;
  const LearningDomain(this.wireValue);

  static LearningDomain? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.wireValue == normalized) return value;
    }
    return null;
  }

  static LearningDomain fromWireValue(String raw) {
    return tryParse(raw) ??
        (throw ArgumentError.value(raw, 'raw', 'Unknown LearningDomain'));
  }
}

/// Specific learning task within a [LearningDomain].
enum LearningTaskType {
  category('category'),
  transactionType('transaction_type'),
  account('account'),
  party('party'),
  merchant('merchant'),
  recurrence('recurrence'),
  anomaly('anomaly');

  final String wireValue;
  const LearningTaskType(this.wireValue);

  static LearningTaskType? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.wireValue == normalized) return value;
    }
    return null;
  }

  static LearningTaskType fromWireValue(String raw) {
    return tryParse(raw) ??
        (throw ArgumentError.value(raw, 'raw', 'Unknown LearningTaskType'));
  }
}

/// Explicit distinction between confirmed facts, statistical associations,
/// uncertain predictions, and insufficient information.
enum LearningEpistemicState {
  /// Confirmed directly from authoritative records or explicit user action.
  confirmedHistorical('confirmed_historical'),

  /// Supported by repeated statistical association in user history.
  learnedAssociation('learned_association'),

  /// Tentative statistical prediction with material uncertainty.
  uncertainPrediction('uncertain_prediction'),

  /// Not enough historical evidence to emit a reliable claim or suggestion.
  insufficientInformation('insufficient_information');

  final String wireValue;
  const LearningEpistemicState(this.wireValue);

  bool get isConfirmedFact => this == LearningEpistemicState.confirmedHistorical;

  bool get isAdvisoryPrediction =>
      this == LearningEpistemicState.learnedAssociation ||
      this == LearningEpistemicState.uncertainPrediction;

  static LearningEpistemicState? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.wireValue == normalized) return value;
    }
    return null;
  }

  static LearningEpistemicState fromWireValue(String raw) {
    return tryParse(raw) ??
        (throw ArgumentError.value(
          raw,
          'raw',
          'Unknown LearningEpistemicState',
        ));
  }
}

/// Confidence tier derived empirically during evaluation/calibration.
enum LearningConfidenceBand {
  high('high'),
  medium('medium'),
  low('low'),
  insufficientData('insufficient_data');

  final String wireValue;
  const LearningConfidenceBand(this.wireValue);

  static LearningConfidenceBand? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.wireValue == normalized) return value;
    }
    return null;
  }

  static LearningConfidenceBand fromWireValue(String raw) {
    return tryParse(raw) ??
        (throw ArgumentError.value(
          raw,
          'raw',
          'Unknown LearningConfidenceBand',
        ));
  }
}

/// Precise semantics for user feedback on suggestions and drafts.
///
/// Unknown, duplicate, non-ledger, and ignored actions MUST NOT be interpreted
/// as negative evidence against a classification label.
enum LearningFeedbackAction {
  accepted('accepted'),
  corrected('corrected'),
  dismissedWrong('dismissed_wrong'),
  dismissedDuplicateOrRecorded('dismissed_duplicate_or_recorded'),
  dismissedNonLedger('dismissed_non_ledger'),
  dismissedOther('dismissed_other'),
  confirmedMatch('confirmed_match'),
  ignoredOrClosed('ignored_or_closed');

  final String wireValue;
  const LearningFeedbackAction(this.wireValue);

  /// Whether this action confirms the predicted or linked value directly.
  bool get isPositiveEvidence =>
      this == LearningFeedbackAction.accepted ||
      this == LearningFeedbackAction.confirmedMatch;

  /// Whether the user explicitly replaced a prediction with another label.
  bool get isCorrection => this == LearningFeedbackAction.corrected;

  /// Whether a dismissal itself explicitly indicates an incorrect classification.
  ///
  /// Strictly `true` only for [dismissedWrong]. Duplicate, non-ledger, other/
  /// unknown dismissals, and ignored sheets return `false`.
  bool get isNegativeClassificationEvidence =>
      this == LearningFeedbackAction.dismissedWrong;

  /// Whether the predicted label received negative evidence relative to a
  /// known user decision (either explicitly dismissed as wrong or replaced by
  /// an explicit correction).
  bool get isNegativeForPredictedLabel =>
      this == LearningFeedbackAction.dismissedWrong ||
      this == LearningFeedbackAction.corrected;

  /// Whether the same repeated suggestion should be suppressed temporarily.
  bool get shouldSuppressRepeatedSuggestion =>
      this == LearningFeedbackAction.dismissedWrong ||
      this == LearningFeedbackAction.dismissedDuplicateOrRecorded ||
      this == LearningFeedbackAction.dismissedNonLedger ||
      this == LearningFeedbackAction.dismissedOther;

  /// Whether this action carries no classification correctness judgment.
  bool get isNeutralToClassification =>
      this == LearningFeedbackAction.dismissedDuplicateOrRecorded ||
      this == LearningFeedbackAction.dismissedNonLedger ||
      this == LearningFeedbackAction.dismissedOther ||
      this == LearningFeedbackAction.ignoredOrClosed;

  static LearningFeedbackAction? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.wireValue == normalized) return value;
    }
    return null;
  }

  static LearningFeedbackAction fromWireValue(String raw) {
    return tryParse(raw) ??
        (throw ArgumentError.value(
          raw,
          'raw',
          'Unknown LearningFeedbackAction',
        ));
  }
}

/// Provenance tag ensuring synthetic fixture results are never presented as
/// real user-data accuracy.
enum LearningDataOrigin {
  syntheticFixture('synthetic_fixture'),
  localUserHistoryReplay('local_user_history_replay');

  final String wireValue;
  const LearningDataOrigin(this.wireValue);

  bool get isRealUserData =>
      this == LearningDataOrigin.localUserHistoryReplay;

  static LearningDataOrigin? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.wireValue == normalized) return value;
    }
    return null;
  }

  static LearningDataOrigin fromWireValue(String raw) {
    return tryParse(raw) ??
        (throw ArgumentError.value(
          raw,
          'raw',
          'Unknown LearningDataOrigin',
        ));
  }
}

/// Scored candidate label within a [LearningPredictionSnapshot].
class LearningCandidateScore {
  final String labelId;
  final double rawScore;
  final double calibratedProbability;

  const LearningCandidateScore({
    required this.labelId,
    required this.rawScore,
    required this.calibratedProbability,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'labelId': labelId,
        'rawScore': rawScore,
        'calibratedProbability': calibratedProbability,
      };

  factory LearningCandidateScore.fromJson(Map<String, dynamic> json) {
    return LearningCandidateScore(
      labelId: json['labelId']?.toString() ?? '',
      rawScore: _asDouble(json['rawScore']),
      calibratedProbability: _asDouble(json['calibratedProbability']),
    );
  }
}

/// Immutable advisory prediction snapshot.
///
/// Rejects [LearningEpistemicState.confirmedHistorical] because a prediction
/// must never be represented as a confirmed historical fact.
class LearningPredictionSnapshot {
  final LearningDomain domain;
  final LearningTaskType taskType;
  final String? predictedLabelId;
  final List<LearningCandidateScore> rankedCandidates;
  final double rawScore;
  final double calibratedProbability;
  final LearningConfidenceBand confidenceBand;
  final LearningEpistemicState epistemicState;
  final int modelVersion;
  final int featureSchemaVersion;
  final List<String> reasonCodes;
  final int sampleCount;

  LearningPredictionSnapshot({
    required this.domain,
    required this.taskType,
    this.predictedLabelId,
    List<LearningCandidateScore> rankedCandidates =
        const <LearningCandidateScore>[],
    this.rawScore = 0.0,
    this.calibratedProbability = 0.0,
    required this.confidenceBand,
    required this.epistemicState,
    required this.modelVersion,
    required this.featureSchemaVersion,
    List<String> reasonCodes = const <String>[],
    this.sampleCount = 0,
  })  : rankedCandidates =
            List<LearningCandidateScore>.unmodifiable(rankedCandidates),
        reasonCodes = List<String>.unmodifiable(reasonCodes) {
    if (epistemicState == LearningEpistemicState.confirmedHistorical) {
      throw ArgumentError.value(
        epistemicState,
        'epistemicState',
        'A prediction snapshot must never claim confirmedHistorical state.',
      );
    }
    if (calibratedProbability < 0.0 || calibratedProbability > 1.0) {
      throw ArgumentError.value(
        calibratedProbability,
        'calibratedProbability',
        'Calibrated probability must be within [0.0, 1.0].',
      );
    }
    if (sampleCount < 0) {
      throw ArgumentError.value(
        sampleCount,
        'sampleCount',
        'Sample count cannot be negative.',
      );
    }
  }

  /// Advisory predictions always require user confirmation before mutating
  /// authoritative records.
  bool get requiresUserConfirmation => true;

  bool get isConfirmedFact => false;

  /// Whether this prediction is reliable enough to surface as a suggestion.
  bool get canPresentAsSuggestion =>
      predictedLabelId != null &&
      predictedLabelId!.trim().isNotEmpty &&
      epistemicState != LearningEpistemicState.insufficientInformation &&
      confidenceBand != LearningConfidenceBand.low &&
      confidenceBand != LearningConfidenceBand.insufficientData;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'domain': domain.wireValue,
        'taskType': taskType.wireValue,
        'predictedLabelId': predictedLabelId,
        'rankedCandidates':
            rankedCandidates.map((c) => c.toJson()).toList(growable: false),
        'rawScore': rawScore,
        'calibratedProbability': calibratedProbability,
        'confidenceBand': confidenceBand.wireValue,
        'epistemicState': epistemicState.wireValue,
        'modelVersion': modelVersion,
        'featureSchemaVersion': featureSchemaVersion,
        'reasonCodes': reasonCodes,
        'sampleCount': sampleCount,
      };

  factory LearningPredictionSnapshot.fromJson(Map<String, dynamic> json) {
    final rawCandidates = json['rankedCandidates'];
    final candidates = <LearningCandidateScore>[];
    if (rawCandidates is List) {
      for (final item in rawCandidates) {
        if (item is Map<String, dynamic>) {
          candidates.add(LearningCandidateScore.fromJson(item));
        } else if (item is Map) {
          candidates.add(
            LearningCandidateScore.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      }
    }
    final rawReasons = json['reasonCodes'];
    final reasons = rawReasons is List
        ? rawReasons.map((e) => e.toString()).toList(growable: false)
        : const <String>[];

    return LearningPredictionSnapshot(
      domain: LearningDomain.fromWireValue(json['domain']?.toString() ?? ''),
      taskType:
          LearningTaskType.fromWireValue(json['taskType']?.toString() ?? ''),
      predictedLabelId: json['predictedLabelId']?.toString(),
      rankedCandidates: candidates,
      rawScore: _asDouble(json['rawScore']),
      calibratedProbability: _asDouble(json['calibratedProbability']),
      confidenceBand: LearningConfidenceBand.fromWireValue(
        json['confidenceBand']?.toString() ?? '',
      ),
      epistemicState: LearningEpistemicState.fromWireValue(
        json['epistemicState']?.toString() ?? '',
      ),
      modelVersion: _asInt(json['modelVersion']),
      featureSchemaVersion: _asInt(json['featureSchemaVersion']),
      reasonCodes: reasons,
      sampleCount: _asInt(json['sampleCount']),
    );
  }
}

/// Sparse numeric feature vector plus bounded structured metadata tags.
///
/// Intentionally holds NO raw SMS body or un-sanitized source text.
class LearningFeatureVector {
  final int featureSchemaVersion;
  final Map<String, double> weights;
  final Map<String, String> metadataTags;

  LearningFeatureVector({
    required this.featureSchemaVersion,
    Map<String, double> weights = const <String, double>{},
    Map<String, String> metadataTags = const <String, String>{},
  })  : weights = Map<String, double>.unmodifiable(weights),
        metadataTags = Map<String, String>.unmodifiable(metadataTags);

  bool get isEmpty => weights.isEmpty && metadataTags.isEmpty;

  List<String> get featureKeys =>
      List<String>.unmodifiable(weights.keys);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'featureSchemaVersion': featureSchemaVersion,
        'weights': weights,
        'metadataTags': metadataTags,
      };

  factory LearningFeatureVector.fromJson(Map<String, dynamic> json) {
    final rawWeights = json['weights'];
    final parsedWeights = <String, double>{};
    if (rawWeights is Map) {
      rawWeights.forEach((key, value) {
        parsedWeights[key.toString()] = _asDouble(value);
      });
    }
    final rawTags = json['metadataTags'];
    final parsedTags = <String, String>{};
    if (rawTags is Map) {
      rawTags.forEach((key, value) {
        if (value != null) {
          parsedTags[key.toString()] = value.toString();
        }
      });
    }
    return LearningFeatureVector(
      featureSchemaVersion: _asInt(json['featureSchemaVersion']),
      weights: parsedWeights,
      metadataTags: parsedTags,
    );
  }
}

/// Immutable user-feedback event linked to an advisory prediction.
///
/// Intentionally excludes raw SMS text; only sanitized non-identifying feature
/// keys and structured decision fields are stored.
class LearningFeedbackEvent {
  final String id;
  final LearningDomain domain;
  final LearningTaskType taskType;
  final String subjectType;
  final String? subjectId;
  final LearningPredictionSnapshot? originalPredictionSnapshot;
  final LearningFeedbackAction action;
  final String? finalLabelId;
  final String? dismissalDetail;
  final List<String> sanitizedFeatureKeys;
  final String occurredDateIso;
  final DateTime createdAtUtc;
  final int modelVersion;
  final int featureSchemaVersion;

  LearningFeedbackEvent({
    required this.id,
    required this.domain,
    required this.taskType,
    required this.subjectType,
    this.subjectId,
    this.originalPredictionSnapshot,
    required this.action,
    this.finalLabelId,
    this.dismissalDetail,
    List<String> sanitizedFeatureKeys = const <String>[],
    required this.occurredDateIso,
    required DateTime createdAtUtc,
    required this.modelVersion,
    required this.featureSchemaVersion,
  })  : sanitizedFeatureKeys = List<String>.unmodifiable(sanitizedFeatureKeys),
        createdAtUtc = createdAtUtc.toUtc();

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'domain': domain.wireValue,
        'taskType': taskType.wireValue,
        'subjectType': subjectType,
        'subjectId': subjectId,
        'originalPredictionSnapshot': originalPredictionSnapshot?.toJson(),
        'action': action.wireValue,
        'finalLabelId': finalLabelId,
        'dismissalDetail': dismissalDetail,
        'sanitizedFeatureKeys': sanitizedFeatureKeys,
        'occurredDateIso': occurredDateIso,
        'createdAtUtc': createdAtUtc.toIso8601String(),
        'modelVersion': modelVersion,
        'featureSchemaVersion': featureSchemaVersion,
      };

  factory LearningFeedbackEvent.fromJson(Map<String, dynamic> json) {
    final rawSnapshot = json['originalPredictionSnapshot'];
    LearningPredictionSnapshot? snapshot;
    if (rawSnapshot is Map<String, dynamic>) {
      snapshot = LearningPredictionSnapshot.fromJson(rawSnapshot);
    } else if (rawSnapshot is Map) {
      snapshot = LearningPredictionSnapshot.fromJson(
        rawSnapshot.map((k, v) => MapEntry(k.toString(), v)),
      );
    }
    final rawKeys = json['sanitizedFeatureKeys'];
    final keys = rawKeys is List
        ? rawKeys.map((e) => e.toString()).toList(growable: false)
        : const <String>[];

    return LearningFeedbackEvent(
      id: json['id']?.toString() ?? '',
      domain: LearningDomain.fromWireValue(json['domain']?.toString() ?? ''),
      taskType:
          LearningTaskType.fromWireValue(json['taskType']?.toString() ?? ''),
      subjectType: json['subjectType']?.toString() ?? '',
      subjectId: json['subjectId']?.toString(),
      originalPredictionSnapshot: snapshot,
      action: LearningFeedbackAction.fromWireValue(
        json['action']?.toString() ?? '',
      ),
      finalLabelId: json['finalLabelId']?.toString(),
      dismissalDetail: json['dismissalDetail']?.toString(),
      sanitizedFeatureKeys: keys,
      occurredDateIso: json['occurredDateIso']?.toString() ?? '',
      createdAtUtc: DateTime.parse(json['createdAtUtc'].toString()).toUtc(),
      modelVersion: _asInt(json['modelVersion']),
      featureSchemaVersion: _asInt(json['featureSchemaVersion']),
    );
  }
}

/// Canonical deduplicated training record contract.
///
/// Tracks [economicGroupId] and [correctedFromRecordId] so mirror tables,
/// split parent/child legs, fee postings, and voided/superseded entries are
/// never double-counted during training or evaluation.
class CanonicalTrainingRecord {
  final String economicGroupId;
  final String recordId;
  final LearningDomain domain;
  final String? labelId;
  final String occurrenceDateIso;
  final DateTime createdAtUtc;
  final int amountCents;
  final String? direction;
  final bool isFeeExcluded;
  final bool isVoidedOrSuperseded;
  final String? correctedFromRecordId;
  final String sourceKind;
  final LearningFeatureVector featureVector;
  final LearningEpistemicState epistemicState;

  CanonicalTrainingRecord({
    required this.economicGroupId,
    required this.recordId,
    required this.domain,
    this.labelId,
    required this.occurrenceDateIso,
    required DateTime createdAtUtc,
    required this.amountCents,
    this.direction,
    this.isFeeExcluded = false,
    this.isVoidedOrSuperseded = false,
    this.correctedFromRecordId,
    required this.sourceKind,
    required this.featureVector,
    this.epistemicState = LearningEpistemicState.confirmedHistorical,
  }) : createdAtUtc = createdAtUtc.toUtc();

  bool get isEligibleForTraining =>
      !isFeeExcluded && !isVoidedOrSuperseded && labelId != null;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'economicGroupId': economicGroupId,
        'recordId': recordId,
        'domain': domain.wireValue,
        'labelId': labelId,
        'occurrenceDateIso': occurrenceDateIso,
        'createdAtUtc': createdAtUtc.toIso8601String(),
        'amountCents': amountCents,
        'direction': direction,
        'isFeeExcluded': isFeeExcluded,
        'isVoidedOrSuperseded': isVoidedOrSuperseded,
        'correctedFromRecordId': correctedFromRecordId,
        'sourceKind': sourceKind,
        'featureVector': featureVector.toJson(),
        'epistemicState': epistemicState.wireValue,
      };

  factory CanonicalTrainingRecord.fromJson(Map<String, dynamic> json) {
    final rawVec = json['featureVector'];
    final vecMap = rawVec is Map<String, dynamic>
        ? rawVec
        : rawVec is Map
            ? rawVec.map((k, v) => MapEntry(k.toString(), v))
            : const <String, dynamic>{};

    return CanonicalTrainingRecord(
      economicGroupId: json['economicGroupId']?.toString() ?? '',
      recordId: json['recordId']?.toString() ?? '',
      domain: LearningDomain.fromWireValue(json['domain']?.toString() ?? ''),
      labelId: json['labelId']?.toString(),
      occurrenceDateIso: json['occurrenceDateIso']?.toString() ?? '',
      createdAtUtc: DateTime.parse(json['createdAtUtc'].toString()).toUtc(),
      amountCents: _asInt(json['amountCents']),
      direction: json['direction']?.toString(),
      isFeeExcluded: json['isFeeExcluded'] == true,
      isVoidedOrSuperseded: json['isVoidedOrSuperseded'] == true,
      correctedFromRecordId: json['correctedFromRecordId']?.toString(),
      sourceKind: json['sourceKind']?.toString() ?? '',
      featureVector: LearningFeatureVector.fromJson(vecMap),
      epistemicState: LearningEpistemicState.fromWireValue(
        json['epistemicState']?.toString() ??
            LearningEpistemicState.confirmedHistorical.wireValue,
      ),
    );
  }
}

/// Version metadata for a persisted local learning model artifact.
class LearningModelMetadata {
  final String id;
  final LearningDomain domain;
  final LearningTaskType taskType;
  final String algorithm;
  final int modelVersion;
  final int featureSchemaVersion;
  final int evalProtocolVersion;
  final String? trainedThroughDateIso;
  final int sampleCount;
  final bool isActive;
  final DateTime trainedAtUtc;

  LearningModelMetadata({
    required this.id,
    required this.domain,
    required this.taskType,
    required this.algorithm,
    required this.modelVersion,
    required this.featureSchemaVersion,
    required this.evalProtocolVersion,
    this.trainedThroughDateIso,
    required this.sampleCount,
    required this.isActive,
    required DateTime trainedAtUtc,
  }) : trainedAtUtc = trainedAtUtc.toUtc();

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'domain': domain.wireValue,
        'taskType': taskType.wireValue,
        'algorithm': algorithm,
        'modelVersion': modelVersion,
        'featureSchemaVersion': featureSchemaVersion,
        'evalProtocolVersion': evalProtocolVersion,
        'trainedThroughDateIso': trainedThroughDateIso,
        'sampleCount': sampleCount,
        'isActive': isActive,
        'trainedAtUtc': trainedAtUtc.toIso8601String(),
      };

  factory LearningModelMetadata.fromJson(Map<String, dynamic> json) {
    return LearningModelMetadata(
      id: json['id']?.toString() ?? '',
      domain: LearningDomain.fromWireValue(json['domain']?.toString() ?? ''),
      taskType:
          LearningTaskType.fromWireValue(json['taskType']?.toString() ?? ''),
      algorithm: json['algorithm']?.toString() ?? '',
      modelVersion: _asInt(json['modelVersion']),
      featureSchemaVersion: _asInt(json['featureSchemaVersion']),
      evalProtocolVersion: _asInt(json['evalProtocolVersion']),
      trainedThroughDateIso: json['trainedThroughDateIso']?.toString(),
      sampleCount: _asInt(json['sampleCount']),
      isActive: json['isActive'] == true,
      trainedAtUtc: DateTime.parse(json['trainedAtUtc'].toString()).toUtc(),
    );
  }
}

/// Confirmed or suppressed normalized entity association stored locally.
class LearningEntityAliasRecord {
  final String id;
  final LearningDomain domain;
  final String entityKind;
  final String? provider;
  final String normalizedKey;
  final String targetEntityId;
  final String source;
  final int positiveCount;
  final int negativeCount;
  final int conflictCount;
  final DateTime? suppressUntilUtc;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;

  LearningEntityAliasRecord({
    required this.id,
    required this.domain,
    required this.entityKind,
    this.provider,
    required this.normalizedKey,
    required this.targetEntityId,
    required this.source,
    this.positiveCount = 0,
    this.negativeCount = 0,
    this.conflictCount = 0,
    DateTime? suppressUntilUtc,
    required DateTime createdAtUtc,
    required DateTime updatedAtUtc,
  })  : suppressUntilUtc = suppressUntilUtc?.toUtc(),
        createdAtUtc = createdAtUtc.toUtc(),
        updatedAtUtc = updatedAtUtc.toUtc();

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'domain': domain.wireValue,
        'entityKind': entityKind,
        'provider': provider,
        'normalizedKey': normalizedKey,
        'targetEntityId': targetEntityId,
        'source': source,
        'positiveCount': positiveCount,
        'negativeCount': negativeCount,
        'conflictCount': conflictCount,
        'suppressUntilUtc': suppressUntilUtc?.toIso8601String(),
        'createdAtUtc': createdAtUtc.toIso8601String(),
        'updatedAtUtc': updatedAtUtc.toIso8601String(),
      };

  factory LearningEntityAliasRecord.fromJson(Map<String, dynamic> json) {
    final rawSuppress = json['suppressUntilUtc']?.toString();
    return LearningEntityAliasRecord(
      id: json['id']?.toString() ?? '',
      domain: LearningDomain.fromWireValue(json['domain']?.toString() ?? ''),
      entityKind: json['entityKind']?.toString() ?? '',
      provider: json['provider']?.toString(),
      normalizedKey: json['normalizedKey']?.toString() ?? '',
      targetEntityId: json['targetEntityId']?.toString() ?? '',
      source: json['source']?.toString() ?? '',
      positiveCount: _asInt(json['positiveCount']),
      negativeCount: _asInt(json['negativeCount']),
      conflictCount: _asInt(json['conflictCount']),
      suppressUntilUtc: rawSuppress == null || rawSuppress.isEmpty
          ? null
          : DateTime.parse(rawSuppress).toUtc(),
      createdAtUtc: DateTime.parse(json['createdAtUtc'].toString()).toUtc(),
      updatedAtUtc: DateTime.parse(json['updatedAtUtc'].toString()).toUtc(),
    );
  }
}

/// Persisted artifact wrapper combining [LearningModelMetadata], calibration
/// parameters, thresholds, serialized weights, and serialized evaluation metrics.
class LearningStoredArtifact {
  final LearningModelMetadata metadata;
  final double calibrationTemperature;
  final double highThreshold;
  final double mediumThreshold;
  final String weightsJson;
  final String evalMetricsJson;

  const LearningStoredArtifact({
    required this.metadata,
    this.calibrationTemperature = 1.0,
    this.highThreshold = 0.9,
    this.mediumThreshold = 0.65,
    required this.weightsJson,
    required this.evalMetricsJson,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'metadata': metadata.toJson(),
        'calibrationTemperature': calibrationTemperature,
        'highThreshold': highThreshold,
        'mediumThreshold': mediumThreshold,
        'weightsJson': weightsJson,
        'evalMetricsJson': evalMetricsJson,
      };

  factory LearningStoredArtifact.fromJson(Map<String, dynamic> json) {
    final rawMeta = json['metadata'];
    final metaMap = rawMeta is Map<String, dynamic>
        ? rawMeta
        : rawMeta is Map
            ? rawMeta.map((k, v) => MapEntry(k.toString(), v))
            : const <String, dynamic>{};

    return LearningStoredArtifact(
      metadata: LearningModelMetadata.fromJson(metaMap),
      calibrationTemperature: _asDouble(json['calibrationTemperature'], 1.0),
      highThreshold: _asDouble(json['highThreshold'], 0.9),
      mediumThreshold: _asDouble(json['mediumThreshold'], 0.65),
      weightsJson: json['weightsJson']?.toString() ?? '{}',
      evalMetricsJson: json['evalMetricsJson']?.toString() ?? '{}',
    );
  }
}

double _asDouble(Object? value, [double fallback = 0.0]) {
  if (value is double) return value;
  if (value is int) return value.toDouble();
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? fallback;
  return fallback;
}

int _asInt(Object? value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}
