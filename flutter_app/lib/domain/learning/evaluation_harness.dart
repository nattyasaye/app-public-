/// Pure-Dart chronological evaluation harness, calibration scorer, and
/// promotion gate for the Daywell Personal Learning Engine (Stage 2B).
///
/// Architectural guarantees:
/// - Zero Flutter, Drift, SQLite, `dart:io`, or platform-channel imports.
/// - Non-destructive shadow evaluation: never mutates ledger or user records.
/// - Strict chronological expanding-window splits preventing future-data and
///   economic-group leakage.
/// - Every [EvaluationReport] explicitly tags [LearningDataOrigin] so synthetic
///   fixture results can never be confused with local user history replay.
/// - Minimum sample counts are eligibility requirements only, never proof of
///   model accuracy.
library;

import 'dart:math' as math;

import 'learning_contracts.dart';
import 'learning_models.dart';

/// A single chronological walk-forward validation fold.
class EvaluationFold {
  final int foldIndex;
  final String trainStartDateIso;
  final String trainEndDateIso;
  final String testStartDateIso;
  final String testEndDateIso;
  final List<CanonicalTrainingRecord> trainRecords;
  final List<CanonicalTrainingRecord> testRecords;

  EvaluationFold({
    required this.foldIndex,
    required this.trainStartDateIso,
    required this.trainEndDateIso,
    required this.testStartDateIso,
    required this.testEndDateIso,
    required List<CanonicalTrainingRecord> trainRecords,
    required List<CanonicalTrainingRecord> testRecords,
  })  : trainRecords = List<CanonicalTrainingRecord>.unmodifiable(trainRecords),
        testRecords = List<CanonicalTrainingRecord>.unmodifiable(testRecords);
}

/// Fold-scoped trainer interface ensuring vocabulary, IDF, priors, medians, and
/// calibration parameters are fit exclusively on each training fold.
abstract class IFoldTrainer<TState> {
  String get algorithm;

  int get modelVersion;

  TState fitFold({
    required List<CanonicalTrainingRecord> trainRecords,
    required Set<String> knownLabels,
  });

  LearningPredictionSnapshot predictInFold({
    required TState state,
    required CanonicalTrainingRecord record,
    Set<String>? allowedLabels,
  });
}

/// One scored prediction produced during shadow or holdout evaluation.
class EvaluatedSample {
  final String recordId;
  final String economicGroupId;
  final String occurrenceDateIso;
  final DateTime createdAtUtc;
  final String trueLabelId;
  final String? predictedLabelId;
  final Map<String, double> probabilities;
  final bool abstained;
  final LearningConfidenceBand confidenceBand;
  final LearningDataOrigin dataOrigin;

  EvaluatedSample({
    required this.recordId,
    required this.economicGroupId,
    required this.occurrenceDateIso,
    required DateTime createdAtUtc,
    required this.trueLabelId,
    this.predictedLabelId,
    Map<String, double> probabilities = const <String, double>{},
    required this.abstained,
    required this.confidenceBand,
    required this.dataOrigin,
  })  : createdAtUtc = createdAtUtc.toUtc(),
        probabilities = Map<String, double>.unmodifiable(probabilities);
}

/// One bin in a confidence reliability diagram.
class ReliabilityBin {
  final int binIndex;
  final double lowerBound;
  final double upperBound;
  final int count;
  final double meanConfidence;
  final double empiricalAccuracy;
  final double calibrationGap;

  const ReliabilityBin({
    required this.binIndex,
    required this.lowerBound,
    required this.upperBound,
    required this.count,
    required this.meanConfidence,
    required this.empiricalAccuracy,
    required this.calibrationGap,
  });
}

/// Per-class classification summary computed from a [ConfusionMatrix].
class ClassMetricSummary {
  final String labelId;
  final int support;
  final int truePositives;
  final int falsePositives;
  final int falseNegatives;
  final int trueNegatives;
  final double precision;
  final double recall;
  final double f1;
  final double falsePositiveRate;

  const ClassMetricSummary({
    required this.labelId,
    required this.support,
    required this.truePositives,
    required this.falsePositives,
    required this.falseNegatives,
    required this.trueNegatives,
    required this.precision,
    required this.recall,
    required this.f1,
    required this.falsePositiveRate,
  });
}

/// Immutable confusion matrix over evaluated (non-abstained) samples.
class ConfusionMatrix {
  final List<String> labels;
  final Map<String, Map<String, int>> counts;
  final int totalSamples;

  ConfusionMatrix({
    required List<String> labels,
    required Map<String, Map<String, int>> counts,
    required this.totalSamples,
  })  : labels = List<String>.unmodifiable(labels),
        counts = Map<String, Map<String, int>>.unmodifiable(
          counts.map(
            (rowKey, row) => MapEntry<String, Map<String, int>>(
              rowKey,
              Map<String, int>.unmodifiable(row),
            ),
          ),
        );

  int countFor(String trueLabel, String predictedLabel) =>
      counts[trueLabel]?[predictedLabel] ?? 0;
}

/// Aggregate evaluation metrics covering accuracy, class balance, calibration,
/// false-positive rate, and abstention/coverage.
class EvaluationMetrics {
  final int sampleCount;
  final int evaluatedCount;
  final int abstainedCount;
  final double coverage;
  final double abstentionRate;
  final double accuracy;
  final double macroPrecision;
  final double macroRecall;
  final double macroF1;
  final double weightedF1;
  final double macroFalsePositiveRate;
  final double logLoss;
  final double brierScore;
  final double expectedCalibrationError;
  final List<ReliabilityBin> reliabilityBins;
  final Map<String, ClassMetricSummary> perClass;
  final ConfusionMatrix confusionMatrix;

  EvaluationMetrics({
    required this.sampleCount,
    required this.evaluatedCount,
    required this.abstainedCount,
    required this.coverage,
    required this.abstentionRate,
    required this.accuracy,
    required this.macroPrecision,
    required this.macroRecall,
    required this.macroF1,
    required this.weightedF1,
    required this.macroFalsePositiveRate,
    required this.logLoss,
    required this.brierScore,
    required this.expectedCalibrationError,
    required List<ReliabilityBin> reliabilityBins,
    required Map<String, ClassMetricSummary> perClass,
    required this.confusionMatrix,
  })  : reliabilityBins = List<ReliabilityBin>.unmodifiable(reliabilityBins),
        perClass = Map<String, ClassMetricSummary>.unmodifiable(perClass);

  int get distinctTrueClassCount =>
      perClass.values.where((summary) => summary.support > 0).length;
}

/// Non-destructive evaluation report with mandatory [LearningDataOrigin].
class EvaluationReport {
  final String reportId;
  final LearningDomain domain;
  final LearningTaskType taskType;
  final String algorithm;
  final int modelVersion;
  final int featureSchemaVersion;
  final int evalProtocolVersion;
  final LearningDataOrigin dataOrigin;
  final int foldCount;
  final EvaluationMetrics metrics;
  final List<EvaluationMetrics> foldMetrics;
  final List<String> notes;

  EvaluationReport({
    required this.reportId,
    required this.domain,
    required this.taskType,
    required this.algorithm,
    required this.modelVersion,
    required this.featureSchemaVersion,
    required this.evalProtocolVersion,
    required this.dataOrigin,
    required this.foldCount,
    required this.metrics,
    List<EvaluationMetrics> foldMetrics = const <EvaluationMetrics>[],
    List<String> notes = const <String>[],
  })  : foldMetrics = List<EvaluationMetrics>.unmodifiable(foldMetrics),
        notes = List<String>.unmodifiable(notes);

  /// Only `localUserHistoryReplay` represents real personal-data evidence.
  bool get isRealUserEvidence => dataOrigin.isRealUserData;

  LearningEpistemicState get epistemicState => metrics.evaluatedCount == 0
      ? LearningEpistemicState.insufficientInformation
      : LearningEpistemicState.learnedAssociation;
}

/// Outcome of comparing a candidate model against a baseline model.
enum LearningPromotionDecisionStatus {
  promote('promote'),
  reject('reject'),
  insufficientEvidence('insufficient_evidence');

  final String wireValue;
  const LearningPromotionDecisionStatus(this.wireValue);
}

/// Empirical promotion criteria.
///
/// Minimum sample counts below are **eligibility gates only** and never imply
/// that a model is accurate.
class LearningPromotionCriteria {
  final int minEvaluatedSamples;
  final int minDistinctClasses;
  final double minMacroF1Gain;
  final double maxBrierRegression;
  final double maxLogLossRegression;
  final double maxEceRegression;
  final double maxFalsePositiveRateRegression;
  final double minCoverageRatio;

  const LearningPromotionCriteria({
    this.minEvaluatedSamples =
        LearningPolicyConfig.minLabeledExamplesForNaiveBayes,
    this.minDistinctClasses = 2,
    this.minMacroF1Gain = 0.01,
    this.maxBrierRegression = 0.02,
    this.maxLogLossRegression = 0.02,
    this.maxEceRegression = 0.02,
    this.maxFalsePositiveRateRegression = 0.02,
    this.minCoverageRatio = 0.30,
  });
}

/// Auditable promotion-gate decision between a baseline and candidate report.
class LearningPromotionDecision {
  final LearningPromotionDecisionStatus status;
  final String baselineAlgorithm;
  final String candidateAlgorithm;
  final LearningDataOrigin dataOrigin;
  final double macroF1Delta;
  final double brierDelta;
  final double logLossDelta;
  final double eceDelta;
  final double fprDelta;
  final List<String> reasons;

  LearningPromotionDecision({
    required this.status,
    required this.baselineAlgorithm,
    required this.candidateAlgorithm,
    required this.dataOrigin,
    required this.macroF1Delta,
    required this.brierDelta,
    required this.logLossDelta,
    required this.eceDelta,
    required this.fprDelta,
    required List<String> reasons,
  }) : reasons = List<String>.unmodifiable(reasons);

  bool get shouldPromote => status == LearningPromotionDecisionStatus.promote;
}

/// Pure-Dart chronological evaluation harness and promotion gate.
class LearningEvaluationHarness {
  const LearningEvaluationHarness._();

  static const double _logLossEps = 1e-12;

  /// Deterministically sorts records strictly chronologically by
  /// `occurrenceDateIso`, then `createdAtUtc`, then `recordId`.
  static List<CanonicalTrainingRecord> sortChronologically(
    List<CanonicalTrainingRecord> records,
  ) {
    final sorted = List<CanonicalTrainingRecord>.from(records);
    sorted.sort((a, b) {
      final dateCmp = a.occurrenceDateIso.compareTo(b.occurrenceDateIso);
      if (dateCmp != 0) return dateCmp;
      final createdCmp = a.createdAtUtc.compareTo(b.createdAtUtc);
      if (createdCmp != 0) return createdCmp;
      return a.recordId.compareTo(b.recordId);
    });
    return List<CanonicalTrainingRecord>.unmodifiable(sorted);
  }

  /// Builds expanding-window walk-forward folds over eligible training records.
  ///
  /// Leakage safeguards:
  /// - Filters out non-eligible records (`isFeeExcluded`, `isVoidedOrSuperseded`,
  ///   or null `labelId`).
  /// - Groups records sharing `economicGroupId` into indivisible units so split
  ///   portions never straddle train and test.
  /// - When [groupByOccurrenceDate] is `true` (default), merges same-date
  ///   clusters so every test record has an `occurrenceDateIso` strictly later
  ///   than every training record in the same fold.
  static List<EvaluationFold> buildExpandingWindowFolds({
    required List<CanonicalTrainingRecord> records,
    int minInitialTrainCount = 10,
    int testWindowSize = 5,
    int maxFolds = 12,
    bool groupByOccurrenceDate = true,
  }) {
    if (minInitialTrainCount < 1 || testWindowSize < 1 || maxFolds < 1) {
      throw ArgumentError(
        'Fold sizes and maxFolds must all be strictly positive integers.',
      );
    }

    final eligible = sortChronologically(
      records.where((r) => r.isEligibleForTraining).toList(growable: false),
    );
    if (eligible.isEmpty) return const <EvaluationFold>[];

    // Step 1: Group records sharing economicGroupId (union-find via merging).
    final byGroup = <String, List<CanonicalTrainingRecord>>{};
    for (final record in eligible) {
      final key = record.economicGroupId.isEmpty
          ? 'record:${record.recordId}'
          : record.economicGroupId;
      byGroup.putIfAbsent(key, () => <CanonicalTrainingRecord>[]).add(record);
    }

    // Step 2: Optionally merge clusters sharing any occurrenceDateIso so a
    // single civil day never splits across train and test.
    final clusters = _mergeClustersIfSameDate(
      byGroup.values.toList(growable: false),
      groupByOccurrenceDate: groupByOccurrenceDate,
    );

    if (clusters.length < 2) return const <EvaluationFold>[];

    // Order clusters by their latest timestamp (prevents any future-date row
    // inside a multi-date economic group from leaking into an earlier fold).
    clusters.sort((a, b) {
      final dateCmp = a.maxDateIso.compareTo(b.maxDateIso);
      if (dateCmp != 0) return dateCmp;
      final createdCmp = a.maxCreatedAtUtc.compareTo(b.maxCreatedAtUtc);
      if (createdCmp != 0) return createdCmp;
      return a.firstRecordId.compareTo(b.firstRecordId);
    });

    final folds = <EvaluationFold>[];
    final trainRecords = <CanonicalTrainingRecord>[];
    var cursor = 0;

    // Fill initial training prefix with at least minInitialTrainCount records.
    while (cursor < clusters.length &&
        trainRecords.length < minInitialTrainCount) {
      trainRecords.addAll(clusters[cursor].records);
      cursor++;
    }

    while (cursor < clusters.length && folds.length < maxFolds) {
      final sortedTrain = sortChronologically(trainRecords);
      final maxTrainDate = sortedTrain.last.occurrenceDateIso;
      final maxTrainCreated = sortedTrain.last.createdAtUtc;

      final testRecords = <CanonicalTrainingRecord>[];
      var nextCursor = cursor;

      while (
          nextCursor < clusters.length && testRecords.length < testWindowSize) {
        final candidateCluster = clusters[nextCursor];
        final isStrictlyFuture = groupByOccurrenceDate
            ? candidateCluster.minDateIso.compareTo(maxTrainDate) > 0
            : _isClusterStrictlyAfter(
                candidateCluster,
                maxTrainDate,
                maxTrainCreated,
              );
        if (!isStrictlyFuture) {
          // Cannot put overlapping-date cluster in test without leakage; absorb
          // into training history before advancing.
          trainRecords.addAll(candidateCluster.records);
          nextCursor++;
          continue;
        }
        testRecords.addAll(candidateCluster.records);
        nextCursor++;
      }

      if (testRecords.isEmpty) {
        cursor = nextCursor;
        continue;
      }

      final finalizedTrain = sortChronologically(trainRecords);
      final finalizedTest = sortChronologically(testRecords);

      folds.add(
        EvaluationFold(
          foldIndex: folds.length,
          trainStartDateIso: finalizedTrain.first.occurrenceDateIso,
          trainEndDateIso: finalizedTrain.last.occurrenceDateIso,
          testStartDateIso: finalizedTest.first.occurrenceDateIso,
          testEndDateIso: finalizedTest.last.occurrenceDateIso,
          trainRecords: finalizedTrain,
          testRecords: finalizedTest,
        ),
      );

      // Expand training window with this completed test slice.
      trainRecords.addAll(finalizedTest);
      cursor = nextCursor;
    }

    return List<EvaluationFold>.unmodifiable(folds);
  }

  /// Runs a non-destructive expanding-window walk-forward evaluation using
  /// fold-local fitting via [trainer].
  static EvaluationReport runShadowWalkForwardEvaluation<TState>({
    required String reportId,
    required LearningDomain domain,
    required LearningTaskType taskType,
    required LearningDataOrigin dataOrigin,
    required List<CanonicalTrainingRecord> records,
    required IFoldTrainer<TState> trainer,
    int featureSchemaVersion = LearningPolicyConfig.currentFeatureSchemaVersion,
    int evalProtocolVersion = LearningPolicyConfig.currentEvalProtocolVersion,
    int minInitialTrainCount = 10,
    int testWindowSize = 5,
    int maxFolds = 12,
    bool groupByOccurrenceDate = true,
    int calibrationBinCount = 10,
  }) {
    final folds = buildExpandingWindowFolds(
      records: records,
      minInitialTrainCount: minInitialTrainCount,
      testWindowSize: testWindowSize,
      maxFolds: maxFolds,
      groupByOccurrenceDate: groupByOccurrenceDate,
    );

    if (folds.isEmpty) {
      return EvaluationReport(
        reportId: reportId,
        domain: domain,
        taskType: taskType,
        algorithm: trainer.algorithm,
        modelVersion: trainer.modelVersion,
        featureSchemaVersion: featureSchemaVersion,
        evalProtocolVersion: evalProtocolVersion,
        dataOrigin: dataOrigin,
        foldCount: 0,
        metrics: computeMetrics(
          samples: const <EvaluatedSample>[],
          calibrationBinCount: calibrationBinCount,
        ),
        notes: const <String>[
          'Insufficient chronologically separated records to construct a fold.',
        ],
      );
    }

    final allSamples = <EvaluatedSample>[];
    final foldMetrics = <EvaluationMetrics>[];
    final globalLabels = <String>{};

    for (final fold in folds) {
      // Labels known ONLY from this training fold (zero future label leakage).
      final trainLabels = <String>{
        for (final r in fold.trainRecords)
          if (r.labelId != null) r.labelId!,
      };
      globalLabels.addAll(trainLabels);
      final state = trainer.fitFold(
        trainRecords: fold.trainRecords,
        knownLabels: Set<String>.unmodifiable(trainLabels),
      );

      final thisFoldSamples = <EvaluatedSample>[];
      for (final testRecord in fold.testRecords) {
        final trueLabel = testRecord.labelId;
        if (trueLabel == null) continue;
        globalLabels.add(trueLabel);

        final prediction = trainer.predictInFold(
          state: state,
          record: testRecord,
        );
        final probs = _extractProbabilityMap(prediction);
        final abstained = !prediction.canPresentAsSuggestion;

        final evaluated = EvaluatedSample(
          recordId: testRecord.recordId,
          economicGroupId: testRecord.economicGroupId,
          occurrenceDateIso: testRecord.occurrenceDateIso,
          createdAtUtc: testRecord.createdAtUtc,
          trueLabelId: trueLabel,
          predictedLabelId: abstained ? null : prediction.predictedLabelId,
          probabilities: probs,
          abstained: abstained,
          confidenceBand: prediction.confidenceBand,
          dataOrigin: dataOrigin,
        );
        thisFoldSamples.add(evaluated);
        allSamples.add(evaluated);
      }

      foldMetrics.add(
        computeMetrics(
          samples: thisFoldSamples,
          allLabels: trainLabels.union(
            thisFoldSamples.map((s) => s.trueLabelId).toSet(),
          ),
          calibrationBinCount: calibrationBinCount,
        ),
      );
    }

    final aggregate = computeMetrics(
      samples: allSamples,
      allLabels: globalLabels,
      calibrationBinCount: calibrationBinCount,
    );

    return EvaluationReport(
      reportId: reportId,
      domain: domain,
      taskType: taskType,
      algorithm: trainer.algorithm,
      modelVersion: trainer.modelVersion,
      featureSchemaVersion: featureSchemaVersion,
      evalProtocolVersion: evalProtocolVersion,
      dataOrigin: dataOrigin,
      foldCount: folds.length,
      metrics: aggregate,
      foldMetrics: foldMetrics,
      notes: <String>[
        if (!dataOrigin.isRealUserData)
          'Synthetic fixture evaluation only; not evidence of real user-data accuracy.',
      ],
    );
  }

  /// Computes confusion matrix, precision/recall/F1 (macro & weighted), FPR,
  /// multi-class log-loss, multi-class Brier score, ECE, reliability bins, and
  /// coverage/abstention metrics over [samples].
  static EvaluationMetrics computeMetrics({
    required List<EvaluatedSample> samples,
    Set<String>? allLabels,
    int calibrationBinCount = 10,
  }) {
    if (calibrationBinCount < 1) {
      throw ArgumentError.value(
        calibrationBinCount,
        'calibrationBinCount',
        'Must be >= 1.',
      );
    }

    final totalCount = samples.length;
    final evaluated = samples
        .where((s) => !s.abstained && s.predictedLabelId != null)
        .toList(growable: false);
    final evaluatedCount = evaluated.length;
    final abstainedCount = totalCount - evaluatedCount;
    final coverage = totalCount > 0 ? evaluatedCount / totalCount : 0.0;
    final abstentionRate = totalCount > 0 ? abstainedCount / totalCount : 0.0;

    final labelSet = <String>{
      if (allLabels != null) ...allLabels,
      for (final s in evaluated) ...<String>[
        s.trueLabelId,
        s.predictedLabelId!,
        ...s.probabilities.keys,
      ],
    };
    final labels = labelSet.toList()..sort();

    final matrixCounts = <String, Map<String, int>>{
      for (final row in labels)
        row: <String, int>{for (final col in labels) col: 0},
    };

    var correctCount = 0;
    var logLossSum = 0.0;
    var brierSum = 0.0;

    final binCounts = List<int>.filled(calibrationBinCount, 0);
    final binConfSums = List<double>.filled(calibrationBinCount, 0.0);
    final binCorrectSums = List<double>.filled(calibrationBinCount, 0.0);

    for (final sample in evaluated) {
      final t = sample.trueLabelId;
      final p = sample.predictedLabelId!;
      matrixCounts.putIfAbsent(
        t,
        () => <String, int>{for (final col in labels) col: 0},
      );
      matrixCounts[t]![p] = (matrixCounts[t]![p] ?? 0) + 1;

      final isCorrect = t == p;
      if (isCorrect) correctCount++;

      // Normalize / clamp probability distribution defensively.
      final pTrue = _clampProb(sample.probabilities[t] ?? 0.0);
      logLossSum += -math.log(pTrue);

      var sampleBrier = 0.0;
      for (final c in labels) {
        final prob = (sample.probabilities[c] ?? 0.0).clamp(0.0, 1.0);
        final target = c == t ? 1.0 : 0.0;
        final diff = prob - target;
        sampleBrier += diff * diff;
      }
      brierSum += sampleBrier;

      final conf = (sample.probabilities[p] ?? 0.0).clamp(0.0, 1.0);
      final rawBin = (conf * calibrationBinCount).floor();
      final binIdx =
          rawBin >= calibrationBinCount ? calibrationBinCount - 1 : rawBin;
      binCounts[binIdx] += 1;
      binConfSums[binIdx] += conf;
      binCorrectSums[binIdx] += isCorrect ? 1.0 : 0.0;
    }

    final confusion = ConfusionMatrix(
      labels: labels,
      counts: matrixCounts,
      totalSamples: evaluatedCount,
    );

    final perClass = <String, ClassMetricSummary>{};
    var macroPrecSum = 0.0;
    var macroRecSum = 0.0;
    var macroF1Sum = 0.0;
    var weightedF1Sum = 0.0;
    var macroFprSum = 0.0;
    var supportedClassCount = 0;

    for (final c in labels) {
      final tp = confusion.countFor(c, c);
      var fp = 0;
      var fn = 0;
      for (final other in labels) {
        if (other == c) continue;
        fp += confusion.countFor(other, c);
        fn += confusion.countFor(c, other);
      }
      final tn = evaluatedCount - tp - fp - fn;
      final support = tp + fn;
      final precision = (tp + fp) > 0 ? tp / (tp + fp) : 0.0;
      final recall = support > 0 ? tp / support : 0.0;
      final f1 = (precision + recall) > 0
          ? 2.0 * precision * recall / (precision + recall)
          : 0.0;
      final fpr = (fp + tn) > 0 ? fp / (fp + tn) : 0.0;

      perClass[c] = ClassMetricSummary(
        labelId: c,
        support: support,
        truePositives: tp,
        falsePositives: fp,
        falseNegatives: fn,
        trueNegatives: tn < 0 ? 0 : tn,
        precision: precision,
        recall: recall,
        f1: f1,
        falsePositiveRate: fpr,
      );

      if (support > 0) {
        supportedClassCount++;
        macroPrecSum += precision;
        macroRecSum += recall;
        macroF1Sum += f1;
        weightedF1Sum += support * f1;
        macroFprSum += fpr;
      }
    }

    final bins = <ReliabilityBin>[];
    var ece = 0.0;
    for (var i = 0; i < calibrationBinCount; i++) {
      final lower = i / calibrationBinCount;
      final upper = (i + 1) / calibrationBinCount;
      final count = binCounts[i];
      final meanConf = count > 0 ? binConfSums[i] / count : 0.0;
      final empAcc = count > 0 ? binCorrectSums[i] / count : 0.0;
      final gap = count > 0 ? (meanConf - empAcc).abs() : 0.0;
      if (evaluatedCount > 0 && count > 0) {
        ece += (count / evaluatedCount) * gap;
      }
      bins.add(
        ReliabilityBin(
          binIndex: i,
          lowerBound: lower,
          upperBound: upper,
          count: count,
          meanConfidence: meanConf,
          empiricalAccuracy: empAcc,
          calibrationGap: gap,
        ),
      );
    }

    return EvaluationMetrics(
      sampleCount: totalCount,
      evaluatedCount: evaluatedCount,
      abstainedCount: abstainedCount,
      coverage: coverage,
      abstentionRate: abstentionRate,
      accuracy: evaluatedCount > 0 ? correctCount / evaluatedCount : 0.0,
      macroPrecision:
          supportedClassCount > 0 ? macroPrecSum / supportedClassCount : 0.0,
      macroRecall:
          supportedClassCount > 0 ? macroRecSum / supportedClassCount : 0.0,
      macroF1: supportedClassCount > 0 ? macroF1Sum / supportedClassCount : 0.0,
      weightedF1: evaluatedCount > 0 ? weightedF1Sum / evaluatedCount : 0.0,
      macroFalsePositiveRate:
          supportedClassCount > 0 ? macroFprSum / supportedClassCount : 0.0,
      logLoss: evaluatedCount > 0 ? logLossSum / evaluatedCount : 0.0,
      brierScore: evaluatedCount > 0 ? brierSum / evaluatedCount : 0.0,
      expectedCalibrationError: ece,
      reliabilityBins: bins,
      perClass: perClass,
      confusionMatrix: confusion,
    );
  }

  /// Evaluates whether [candidate] deserves promotion over [baseline].
  ///
  /// Enforces that:
  /// - Reports share the same [LearningDataOrigin] (never mixes synthetic and
  ///   real history).
  /// - Sample counts act strictly as eligibility checks, never as proof of
  ///   superiority.
  /// - Candidate must outperform baseline Macro-F1 without unacceptable
  ///   Brier, log-loss, ECE, false-positive, or coverage regressions.
  static LearningPromotionDecision evaluatePromotionGate({
    required EvaluationReport baseline,
    required EvaluationReport candidate,
    LearningPromotionCriteria criteria = const LearningPromotionCriteria(),
  }) {
    final baseM = baseline.metrics;
    final candM = candidate.metrics;
    final macroF1Delta = candM.macroF1 - baseM.macroF1;
    final brierDelta = candM.brierScore - baseM.brierScore;
    final logLossDelta = candM.logLoss - baseM.logLoss;
    final eceDelta =
        candM.expectedCalibrationError - baseM.expectedCalibrationError;
    final fprDelta =
        candM.macroFalsePositiveRate - baseM.macroFalsePositiveRate;

    if (baseline.dataOrigin != candidate.dataOrigin) {
      return LearningPromotionDecision(
        status: LearningPromotionDecisionStatus.reject,
        baselineAlgorithm: baseline.algorithm,
        candidateAlgorithm: candidate.algorithm,
        dataOrigin: candidate.dataOrigin,
        macroF1Delta: macroF1Delta,
        brierDelta: brierDelta,
        logLossDelta: logLossDelta,
        eceDelta: eceDelta,
        fprDelta: fprDelta,
        reasons: const <String>[
          'Cannot compare reports with different dataOrigin values.',
        ],
      );
    }

    final insufficientReasons = <String>[];
    if (baseline.foldCount == 0 || candidate.foldCount == 0) {
      insufficientReasons.add('Missing chronological evaluation folds.');
    }
    if (candM.evaluatedCount < criteria.minEvaluatedSamples ||
        baseM.evaluatedCount < criteria.minEvaluatedSamples) {
      insufficientReasons.add(
        'Evaluated sample count below eligibility minimum '
        '(${criteria.minEvaluatedSamples}). Sample count alone is not accuracy.',
      );
    }
    if (candM.distinctTrueClassCount < criteria.minDistinctClasses) {
      insufficientReasons.add(
        'Fewer than ${criteria.minDistinctClasses} distinct true classes '
        'represented in holdout evaluation.',
      );
    }
    if (insufficientReasons.isNotEmpty) {
      return LearningPromotionDecision(
        status: LearningPromotionDecisionStatus.insufficientEvidence,
        baselineAlgorithm: baseline.algorithm,
        candidateAlgorithm: candidate.algorithm,
        dataOrigin: candidate.dataOrigin,
        macroF1Delta: macroF1Delta,
        brierDelta: brierDelta,
        logLossDelta: logLossDelta,
        eceDelta: eceDelta,
        fprDelta: fprDelta,
        reasons: insufficientReasons,
      );
    }

    final rejectReasons = <String>[];
    if (macroF1Delta < criteria.minMacroF1Gain) {
      rejectReasons.add(
        'Macro-F1 gain (${macroF1Delta.toStringAsFixed(4)}) below required '
        'minimum (${criteria.minMacroF1Gain.toStringAsFixed(4)}).',
      );
    }
    if (brierDelta > criteria.maxBrierRegression) {
      rejectReasons.add(
        'Brier score regressed by ${brierDelta.toStringAsFixed(4)} '
        '(max allowed ${criteria.maxBrierRegression.toStringAsFixed(4)}).',
      );
    }
    if (logLossDelta > criteria.maxLogLossRegression) {
      rejectReasons.add(
        'Log-loss regressed by ${logLossDelta.toStringAsFixed(4)} '
        '(max allowed ${criteria.maxLogLossRegression.toStringAsFixed(4)}).',
      );
    }
    if (eceDelta > criteria.maxEceRegression) {
      rejectReasons.add(
        'ECE regressed by ${eceDelta.toStringAsFixed(4)} '
        '(max allowed ${criteria.maxEceRegression.toStringAsFixed(4)}).',
      );
    }
    if (fprDelta > criteria.maxFalsePositiveRateRegression) {
      rejectReasons.add(
        'False-positive rate regressed by ${fprDelta.toStringAsFixed(4)} '
        '(max allowed ${criteria.maxFalsePositiveRateRegression.toStringAsFixed(4)}).',
      );
    }
    if (candM.coverage < criteria.minCoverageRatio) {
      rejectReasons.add(
        'Coverage (${candM.coverage.toStringAsFixed(3)}) below required '
        'minimum (${criteria.minCoverageRatio.toStringAsFixed(3)}).',
      );
    }

    if (rejectReasons.isNotEmpty) {
      return LearningPromotionDecision(
        status: LearningPromotionDecisionStatus.reject,
        baselineAlgorithm: baseline.algorithm,
        candidateAlgorithm: candidate.algorithm,
        dataOrigin: candidate.dataOrigin,
        macroF1Delta: macroF1Delta,
        brierDelta: brierDelta,
        logLossDelta: logLossDelta,
        eceDelta: eceDelta,
        fprDelta: fprDelta,
        reasons: rejectReasons,
      );
    }

    return LearningPromotionDecision(
      status: LearningPromotionDecisionStatus.promote,
      baselineAlgorithm: baseline.algorithm,
      candidateAlgorithm: candidate.algorithm,
      dataOrigin: candidate.dataOrigin,
      macroF1Delta: macroF1Delta,
      brierDelta: brierDelta,
      logLossDelta: logLossDelta,
      eceDelta: eceDelta,
      fprDelta: fprDelta,
      reasons: <String>[
        'Candidate improved Macro-F1 by ${macroF1Delta.toStringAsFixed(4)} '
            'without violating calibration, false-positive, or coverage guards.',
        if (!candidate.isRealUserEvidence)
          'Note: Based on synthetic fixtures only; re-evaluate on local user history before production reliance.',
      ],
    );
  }

  static double _clampProb(double p) {
    if (p < _logLossEps) return _logLossEps;
    if (p > 1.0 - _logLossEps) return 1.0 - _logLossEps;
    return p;
  }

  static Map<String, double> _extractProbabilityMap(
    LearningPredictionSnapshot snapshot,
  ) {
    final map = <String, double>{};
    for (final c in snapshot.rankedCandidates) {
      map[c.labelId] = c.calibratedProbability.clamp(0.0, 1.0);
    }
    if (map.isEmpty && snapshot.predictedLabelId != null) {
      map[snapshot.predictedLabelId!] =
          snapshot.calibratedProbability.clamp(0.0, 1.0);
    }
    return map;
  }

  static bool _isClusterStrictlyAfter(
    _RecordCluster cluster,
    String maxTrainDateIso,
    DateTime maxTrainCreatedUtc,
  ) {
    final dateCmp = cluster.minDateIso.compareTo(maxTrainDateIso);
    if (dateCmp > 0) return true;
    if (dateCmp < 0) return false;
    return cluster.minCreatedAtUtc.isAfter(maxTrainCreatedUtc);
  }

  static List<_RecordCluster> _mergeClustersIfSameDate(
    List<List<CanonicalTrainingRecord>> initialGroups, {
    required bool groupByOccurrenceDate,
  }) {
    if (!groupByOccurrenceDate) {
      return initialGroups.map(_RecordCluster.fromRecords).toList();
    }

    // Union-find across groups that share any occurrenceDateIso so multi-date
    // economic groups and same-date records stay atomically indivisible.
    final parent = List<int>.generate(initialGroups.length, (i) => i);
    int find(int x) {
      while (parent[x] != x) {
        parent[x] = parent[parent[x]];
        x = parent[x];
      }
      return x;
    }

    void union(int a, int b) {
      final ra = find(a);
      final rb = find(b);
      if (ra != rb) parent[rb] = ra;
    }

    final dateOwner = <String, int>{};
    for (var i = 0; i < initialGroups.length; i++) {
      for (final r in initialGroups[i]) {
        final existing = dateOwner[r.occurrenceDateIso];
        if (existing == null) {
          dateOwner[r.occurrenceDateIso] = i;
        } else {
          union(existing, i);
        }
      }
    }

    final merged = <int, List<CanonicalTrainingRecord>>{};
    for (var i = 0; i < initialGroups.length; i++) {
      final root = find(i);
      merged
          .putIfAbsent(root, () => <CanonicalTrainingRecord>[])
          .addAll(initialGroups[i]);
    }

    return merged.values.map(_RecordCluster.fromRecords).toList();
  }
}

class _RecordCluster {
  final List<CanonicalTrainingRecord> records;
  final String minDateIso;
  final String maxDateIso;
  final DateTime minCreatedAtUtc;
  final DateTime maxCreatedAtUtc;
  final String firstRecordId;

  const _RecordCluster({
    required this.records,
    required this.minDateIso,
    required this.maxDateIso,
    required this.minCreatedAtUtc,
    required this.maxCreatedAtUtc,
    required this.firstRecordId,
  });

  factory _RecordCluster.fromRecords(List<CanonicalTrainingRecord> raw) {
    final sorted = LearningEvaluationHarness.sortChronologically(raw);
    var minCreated = sorted.first.createdAtUtc;
    var maxCreated = sorted.first.createdAtUtc;
    for (final r in sorted) {
      if (r.createdAtUtc.isBefore(minCreated)) minCreated = r.createdAtUtc;
      if (r.createdAtUtc.isAfter(maxCreated)) maxCreated = r.createdAtUtc;
    }
    return _RecordCluster(
      records: sorted,
      minDateIso: sorted.first.occurrenceDateIso,
      maxDateIso: sorted.last.occurrenceDateIso,
      minCreatedAtUtc: minCreated,
      maxCreatedAtUtc: maxCreated,
      firstRecordId: sorted.first.recordId,
    );
  }
}
