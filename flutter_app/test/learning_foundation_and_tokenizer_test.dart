import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/domain/learning/learning_contracts.dart';
import 'package:personal_management_app/domain/learning/learning_models.dart';
import 'package:personal_management_app/domain/learning/text_tokenizer.dart';

void main() {
  group('Stage 2A — Learning models & contracts', () {
    test('epistemic states separate confirmed facts from advisory predictions',
        () {
      expect(
          LearningEpistemicState.confirmedHistorical.isConfirmedFact, isTrue);
      expect(
        LearningEpistemicState.confirmedHistorical.isAdvisoryPrediction,
        isFalse,
      );
      expect(
        LearningEpistemicState.learnedAssociation.isAdvisoryPrediction,
        isTrue,
      );
      expect(
        LearningEpistemicState.uncertainPrediction.isAdvisoryPrediction,
        isTrue,
      );
      expect(
        LearningEpistemicState.insufficientInformation.isConfirmedFact,
        isFalse,
      );
      expect(
        LearningEpistemicState.insufficientInformation.isAdvisoryPrediction,
        isFalse,
      );

      // Prediction snapshots must never claim confirmedHistorical state.
      expect(
        () => LearningPredictionSnapshot(
          domain: LearningDomain.finance,
          taskType: LearningTaskType.category,
          predictedLabelId: 'cat-food',
          calibratedProbability: 0.92,
          confidenceBand: LearningConfidenceBand.high,
          epistemicState: LearningEpistemicState.confirmedHistorical,
          modelVersion: 1,
          featureSchemaVersion:
              LearningPolicyConfig.currentFeatureSchemaVersion,
        ),
        throwsArgumentError,
      );

      // Out-of-range probability is rejected.
      expect(
        () => LearningPredictionSnapshot(
          domain: LearningDomain.finance,
          taskType: LearningTaskType.category,
          predictedLabelId: 'cat-food',
          calibratedProbability: 1.2,
          confidenceBand: LearningConfidenceBand.high,
          epistemicState: LearningEpistemicState.learnedAssociation,
          modelVersion: 1,
          featureSchemaVersion:
              LearningPolicyConfig.currentFeatureSchemaVersion,
        ),
        throwsArgumentError,
      );
    });

    test(
        'feedback actions preserve exact non-negative semantics for dismissals',
        () {
      expect(LearningFeedbackAction.accepted.isPositiveEvidence, isTrue);
      expect(LearningFeedbackAction.confirmedMatch.isPositiveEvidence, isTrue);
      expect(LearningFeedbackAction.corrected.isCorrection, isTrue);
      expect(
        LearningFeedbackAction.corrected.isNegativeForPredictedLabel,
        isTrue,
      );
      expect(
        LearningFeedbackAction.dismissedWrong.isNegativeClassificationEvidence,
        isTrue,
      );
      expect(
        LearningFeedbackAction.dismissedWrong.shouldSuppressRepeatedSuggestion,
        isTrue,
      );

      for (final neutralAction in const <LearningFeedbackAction>[
        LearningFeedbackAction.dismissedDuplicateOrRecorded,
        LearningFeedbackAction.dismissedNonLedger,
        LearningFeedbackAction.dismissedOther,
        LearningFeedbackAction.ignoredOrClosed,
      ]) {
        expect(neutralAction.isNegativeClassificationEvidence, isFalse);
        expect(neutralAction.isNegativeForPredictedLabel, isFalse);
        expect(neutralAction.isNeutralToClassification, isTrue);
      }

      expect(
        LearningFeedbackAction.ignoredOrClosed.shouldSuppressRepeatedSuggestion,
        isFalse,
      );
      expect(
        LearningFeedbackAction
            .dismissedDuplicateOrRecorded.shouldSuppressRepeatedSuggestion,
        isTrue,
      );
      expect(
        LearningFeedbackAction
            .dismissedNonLedger.shouldSuppressRepeatedSuggestion,
        isTrue,
      );
      expect(
        LearningFeedbackAction.dismissedOther.shouldSuppressRepeatedSuggestion,
        isTrue,
      );
    });

    test('prediction, feedback, canonical record, and artifact round-trip JSON',
        () {
      final snapshot = LearningPredictionSnapshot(
        domain: LearningDomain.finance,
        taskType: LearningTaskType.category,
        predictedLabelId: 'cat-food',
        rankedCandidates: const <LearningCandidateScore>[
          LearningCandidateScore(
            labelId: 'cat-food',
            rawScore: 1.4,
            calibratedProbability: 0.86,
          ),
          LearningCandidateScore(
            labelId: 'cat-other-exp',
            rawScore: -0.3,
            calibratedProbability: 0.14,
          ),
        ],
        rawScore: 1.4,
        calibratedProbability: 0.86,
        confidenceBand: LearningConfidenceBand.high,
        epistemicState: LearningEpistemicState.learnedAssociation,
        modelVersion: 2,
        featureSchemaVersion: 1,
        reasonCodes: const <String>['token_match'],
        sampleCount: 42,
      );

      expect(snapshot.requiresUserConfirmation, isTrue);
      expect(snapshot.isConfirmedFact, isFalse);
      expect(snapshot.canPresentAsSuggestion, isTrue);

      final roundTrippedSnap =
          LearningPredictionSnapshot.fromJson(snapshot.toJson());
      expect(roundTrippedSnap.predictedLabelId, 'cat-food');
      expect(roundTrippedSnap.rankedCandidates.length, 2);
      expect(
        roundTrippedSnap.epistemicState,
        LearningEpistemicState.learnedAssociation,
      );

      // Low confidence / insufficient data never surface as suggestions.
      final lowSnap = LearningPredictionSnapshot(
        domain: LearningDomain.finance,
        taskType: LearningTaskType.category,
        predictedLabelId: 'cat-food',
        calibratedProbability: 0.45,
        confidenceBand: LearningConfidenceBand.low,
        epistemicState: LearningEpistemicState.uncertainPrediction,
        modelVersion: 1,
        featureSchemaVersion: 1,
      );
      expect(lowSnap.canPresentAsSuggestion, isFalse);

      final event = LearningFeedbackEvent(
        id: 'evt-1',
        domain: LearningDomain.finance,
        taskType: LearningTaskType.category,
        subjectType: 'sms_draft',
        subjectId: 'draft-1',
        originalPredictionSnapshot: snapshot,
        action: LearningFeedbackAction.corrected,
        finalLabelId: 'cat-utilities',
        sanitizedFeatureKeys: const <String>['w:electric', 's:prov:cbe'],
        occurredDateIso: '2026-12-20',
        createdAtUtc: DateTime.utc(2026, 12, 20, 8, 30),
        modelVersion: 2,
        featureSchemaVersion: 1,
      );
      final eventJson = event.toJson();
      expect(eventJson.containsKey('rawSmsText'), isFalse);
      final roundTrippedEvent = LearningFeedbackEvent.fromJson(eventJson);
      expect(roundTrippedEvent.action, LearningFeedbackAction.corrected);
      expect(roundTrippedEvent.finalLabelId, 'cat-utilities');
      expect(
        roundTrippedEvent.originalPredictionSnapshot?.predictedLabelId,
        'cat-food',
      );

      final record = CanonicalTrainingRecord(
        economicGroupId: 'grp-1',
        recordId: 'post-1',
        domain: LearningDomain.finance,
        labelId: 'cat-food',
        occurrenceDateIso: '2026-12-20',
        createdAtUtc: DateTime.utc(2026, 12, 20, 9, 0),
        amountCents: 25000,
        direction: 'outgoing',
        sourceKind: 'posting',
        featureVector: LearningFeatureVector(
          featureSchemaVersion: 1,
          weights: const <String, double>{'w:coffee': 1.0},
          metadataTags: const <String, String>{'amountBucket': '100_499'},
        ),
      );
      expect(record.isEligibleForTraining, isTrue);
      final roundTrippedRecord =
          CanonicalTrainingRecord.fromJson(record.toJson());
      expect(roundTrippedRecord.economicGroupId, 'grp-1');
      expect(roundTrippedRecord.amountCents, 25000);

      final feeRecord = CanonicalTrainingRecord(
        economicGroupId: 'grp-1',
        recordId: 'post-fee-1',
        domain: LearningDomain.finance,
        labelId: 'cat-utilities',
        occurrenceDateIso: '2026-12-20',
        createdAtUtc: DateTime.utc(2026, 12, 20, 9, 0),
        amountCents: 500,
        isFeeExcluded: true,
        sourceKind: 'posting',
        featureVector: LearningFeatureVector(featureSchemaVersion: 1),
      );
      expect(feeRecord.isEligibleForTraining, isFalse);

      final artifact = LearningStoredArtifact(
        metadata: LearningModelMetadata(
          id: 'finance:category:active',
          domain: LearningDomain.finance,
          taskType: LearningTaskType.category,
          algorithm: 'complement_nb',
          modelVersion: 1,
          featureSchemaVersion: 1,
          evalProtocolVersion: 1,
          sampleCount: 30,
          isActive: true,
          trainedAtUtc: DateTime.utc(2026, 12, 20, 10, 0),
        ),
        calibrationTemperature: 1.15,
        highThreshold: 0.91,
        mediumThreshold: 0.67,
        weightsJson: '{"classes":[]}',
        evalMetricsJson: '{"macroF1":0.0}',
      );
      final roundTrippedArtifact =
          LearningStoredArtifact.fromJson(artifact.toJson());
      expect(roundTrippedArtifact.metadata.algorithm, 'complement_nb');
      expect(roundTrippedArtifact.calibrationTemperature, 1.15);

      expect(LearningDataOrigin.syntheticFixture.isRealUserData, isFalse);
      expect(LearningDataOrigin.localUserHistoryReplay.isRealUserData, isTrue);
      expect(
        LearningResetScope.values,
        equals(const <LearningResetScope>[
          LearningResetScope.all,
          LearningResetScope.domain,
        ]),
      );
    });
  });

  group('Stage 2A — LearningTextTokenizer (Unicode-safe & sanitized)', () {
    const tokenizer = LearningTextTokenizer();

    test('preserves English, Amharic, and Ethiopic/Ge\'ez words cleanly', () {
      const sample = 'Paid at ቡና ቤት፡ የምግብ ግብይት። Fresh chicken & coffee፣ ተከፈለ!';
      final tokens = tokenizer.tokenizeWords(sample);

      expect(
          tokens,
          containsAll(<String>[
            'paid',
            'ቡና',
            'ቤት',
            'የምግብ',
            'ግብይት',
            'fresh',
            'chicken',
            'coffee',
            'ተከፈለ',
          ]));
      // Ethiopic punctuation and single-char prepositions are excluded.
      expect(tokens, isNot(contains('፡')));
      expect(tokens, isNot(contains('።')));
      expect(tokens, isNot(contains('፣')));
      expect(tokens, isNot(contains('ከ')));
    });

    test(
        'strips URLs, phone numbers, account masks, dates, times, amounts, and refs before n-grams',
        () {
      const syntheticRaw =
          'Paid ETB 1,250.50 to Bole Bakery on 2026-12-20 14:35 '
          'from account 1****9876 phone +251900112233 '
          'Ref: FT2612AB99 https://example.invalid/receipt/XYZ123456 '
          'email user@example.invalid code AB99CD12';

      final sanitized = tokenizer.sanitizeText(syntheticRaw);
      expect(sanitized, contains('bole'));
      expect(sanitized, contains('bakery'));
      expect(sanitized, isNot(contains('1250')));
      expect(sanitized, isNot(contains('9876')));
      expect(sanitized, isNot(contains('251')));
      expect(sanitized, isNot(contains('ft2612ab99')));
      expect(sanitized, isNot(contains('example')));
      expect(sanitized, isNot(contains('xyz123456')));
      expect(sanitized, isNot(contains('ab99cd12')));
      expect(sanitized, isNot(contains('2026')));

      final vec = tokenizer.extractFeatureVector(
        text: syntheticRaw,
        amountCents: 125050,
        provider: 'cbe',
        direction: 'outgoing',
        dayOfWeek: 7,
        accountSubType: 'bank',
      );

      expect(vec.metadataTags['amountBucket'], '500_1999');
      expect(vec.metadataTags['provider'], 'cbe');
      expect(vec.metadataTags['direction'], 'outgoing');
      expect(vec.metadataTags['dayOfWeek'], '7');
      expect(vec.metadataTags['isWeekend'], '1');
      expect(vec.metadataTags['accountSubType'], 'bank');

      expect(
        tokenizer.containsSensitiveIdentifierToken(vec.featureKeys),
        isFalse,
      );
      expect(vec.toJson().containsKey('rawSmsText'), isFalse);
      // Confirm L2 normalization (~1.0 norm).
      var normSq = 0.0;
      for (final w in vec.weights.values) {
        normSq += w * w;
      }
      expect(math.sqrt(normSq), closeTo(1.0, 1e-9));
    });

    test('preserves normal words like chicken, choice, cinema, and "no fee"',
        () {
      const text = 'Cinema choice chicken lunch no fee charged';
      final tokens = tokenizer.tokenizeWords(text);
      expect(
        tokens,
        containsAll(<String>['cinema', 'choice', 'chicken', 'lunch', 'fee']),
      );
    });

    test(
        'emits word bigrams and rune-safe Ethiopic & Latin char 3-5 grams for variations',
        () {
      final vecA = tokenizer.extractFeatureVector(
        text: 'Supermarket grocery የምግብ',
        maxFeatures: 200,
      );
      final vecB = tokenizer.extractFeatureVector(
        text: 'Supermarkts groceries የምግብ',
        maxFeatures: 200,
      );

      expect(vecA.weights.keys, contains('w:supermarket'));
      expect(vecA.weights.keys, contains('w2:supermarket_grocery'));
      expect(vecA.weights.keys, contains('c:sup'));
      expect(vecA.weights.keys, contains('c:የምግ'));
      expect(vecA.weights.keys, contains('c:ምግብ'));

      // Shared character/Ethiopic features yield positive similarity.
      final sharedKeys =
          vecA.weights.keys.toSet().intersection(vecB.weights.keys.toSet());
      expect(sharedKeys, isNotEmpty);
      expect(sharedKeys, contains('c:super'));
      expect(sharedKeys, contains('w:የምግብ'));
    });

    test(
        'enforces deterministic maxFeatures cap and detects leaked identifiers',
        () {
      final vec = tokenizer.extractFeatureVector(
        text: 'Bole cafe coffee breakfast pastry morning commute taxi fuel',
        amountCents: 35000,
        provider: 'telebirr',
        maxFeatures: 12,
      );
      expect(vec.weights.length, 12);

      // Re-running yields identical keys and weights.
      final vec2 = tokenizer.extractFeatureVector(
        text: 'Bole cafe coffee breakfast pastry morning commute taxi fuel',
        amountCents: 35000,
        provider: 'telebirr',
        maxFeatures: 12,
      );
      expect(vec.weights, equals(vec2.weights));

      expect(
        tokenizer.containsSensitiveIdentifierToken(
          const <String>['w:https://example.invalid/receipt'],
        ),
        isTrue,
      );
      expect(
        tokenizer.containsSensitiveIdentifierToken(
          const <String>['w:0900112233'],
        ),
        isTrue,
      );
      expect(
        tokenizer.containsSensitiveIdentifierToken(
          const <String>['w:ft2612ab99'],
        ),
        isTrue,
      );
      expect(
        tokenizer.containsSensitiveIdentifierToken(
          const <String>['s:amt:500_1999', 'w:coffee', 'w:ቡና'],
        ),
        isFalse,
      );
    });
  });
}
