import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_models.dart';
import 'package:personal_management_app/domain/finance/finance_sms_models.dart';
import 'package:personal_management_app/domain/finance/learning/canonical_training_extractor.dart';
import 'package:personal_management_app/domain/learning/evaluation_harness.dart';
import 'package:personal_management_app/domain/learning/learning_models.dart';

class _CapturingMajorityTrainer implements IFoldTrainer<Map<String, int>> {
  final List<List<CanonicalTrainingRecord>> seenTrainFolds =
      <List<CanonicalTrainingRecord>>[];
  final List<Set<String>> seenLabelSets = <Set<String>>[];

  @override
  String get algorithm => 'b0_majority';

  @override
  int get modelVersion => 1;

  @override
  Map<String, int> fitFold({
    required List<CanonicalTrainingRecord> trainRecords,
    required Set<String> knownLabels,
  }) {
    seenTrainFolds.add(List<CanonicalTrainingRecord>.from(trainRecords));
    seenLabelSets.add(Set<String>.from(knownLabels));
    final counts = <String, int>{};
    for (final r in trainRecords) {
      final label = r.labelId;
      if (label != null) counts[label] = (counts[label] ?? 0) + 1;
    }
    return counts;
  }

  @override
  LearningPredictionSnapshot predictInFold({
    required Map<String, int> state,
    required CanonicalTrainingRecord record,
    Set<String>? allowedLabels,
  }) {
    final total = state.values.fold<int>(0, (sum, c) => sum + c);
    if (total == 0) {
      return LearningPredictionSnapshot(
        domain: LearningDomain.finance,
        taskType: LearningTaskType.category,
        confidenceBand: LearningConfidenceBand.insufficientData,
        epistemicState: LearningEpistemicState.insufficientInformation,
        modelVersion: modelVersion,
        featureSchemaVersion: 1,
      );
    }
    String bestLabel = '';
    var bestCount = -1;
    state.forEach((label, count) {
      if (count > bestCount ||
          (count == bestCount && label.compareTo(bestLabel) < 0)) {
        bestLabel = label;
        bestCount = count;
      }
    });
    final candidates = state.entries
        .map(
          (e) => LearningCandidateScore(
            labelId: e.key,
            rawScore: e.value.toDouble(),
            calibratedProbability: e.value / total,
          ),
        )
        .toList()
      ..sort(
          (a, b) => b.calibratedProbability.compareTo(a.calibratedProbability));

    return LearningPredictionSnapshot(
      domain: LearningDomain.finance,
      taskType: LearningTaskType.category,
      predictedLabelId: bestLabel,
      rankedCandidates: candidates,
      rawScore: bestCount.toDouble(),
      calibratedProbability: bestCount / total,
      confidenceBand: LearningConfidenceBand.medium,
      epistemicState: LearningEpistemicState.learnedAssociation,
      modelVersion: modelVersion,
      featureSchemaVersion: 1,
      sampleCount: total,
    );
  }
}

CanonicalTrainingRecord _syntheticRecord({
  required String id,
  required String groupId,
  required String dateIso,
  required DateTime createdAtUtc,
  required String label,
  int amountCents = 10000,
  bool isFeeExcluded = false,
  bool isVoidedOrSuperseded = false,
}) {
  return CanonicalTrainingRecord(
    economicGroupId: groupId,
    recordId: id,
    domain: LearningDomain.finance,
    labelId: label,
    occurrenceDateIso: dateIso,
    createdAtUtc: createdAtUtc,
    amountCents: amountCents,
    direction: 'outgoing',
    isFeeExcluded: isFeeExcluded,
    isVoidedOrSuperseded: isVoidedOrSuperseded,
    sourceKind: 'standard_expense',
    featureVector: LearningFeatureVector(
      featureSchemaVersion: 1,
      weights: const <String, double>{'w:synthetic': 1.0},
    ),
  );
}

EvaluationReport _makeReport({
  required String algorithm,
  required LearningDataOrigin dataOrigin,
  required int evaluatedCount,
  required double macroF1,
  required double brier,
  required double logLoss,
  required double ece,
  required double fpr,
  double coverage = 0.9,
  int foldCount = 3,
  int distinctClasses = 3,
}) {
  final perClass = <String, ClassMetricSummary>{
    for (var i = 0; i < distinctClasses; i++)
      'c$i': ClassMetricSummary(
        labelId: 'c$i',
        support: 10,
        truePositives: 8,
        falsePositives: 1,
        falseNegatives: 2,
        trueNegatives: 20,
        precision: 0.89,
        recall: 0.80,
        f1: macroF1,
        falsePositiveRate: fpr,
      ),
  };
  return EvaluationReport(
    reportId: 'rep-$algorithm',
    domain: LearningDomain.finance,
    taskType: LearningTaskType.category,
    algorithm: algorithm,
    modelVersion: 1,
    featureSchemaVersion: 1,
    evalProtocolVersion: 1,
    dataOrigin: dataOrigin,
    foldCount: foldCount,
    metrics: EvaluationMetrics(
      sampleCount: (evaluatedCount / coverage).round(),
      evaluatedCount: evaluatedCount,
      abstainedCount: (evaluatedCount / coverage).round() - evaluatedCount,
      coverage: coverage,
      abstentionRate: 1.0 - coverage,
      accuracy: macroF1,
      macroPrecision: macroF1,
      macroRecall: macroF1,
      macroF1: macroF1,
      weightedF1: macroF1,
      macroFalsePositiveRate: fpr,
      logLoss: logLoss,
      brierScore: brier,
      expectedCalibrationError: ece,
      reliabilityBins: const <ReliabilityBin>[],
      perClass: perClass,
      confusionMatrix: ConfusionMatrix(
        labels: perClass.keys.toList(),
        counts: const <String, Map<String, int>>{},
        totalSamples: evaluatedCount,
      ),
    ),
  );
}

void main() {
  group('Stage 2B — Evaluation Harness & Promotion Gate', () {
    test(
        'strict chronological ordering sorts by occurrenceDate, createdAt, then recordId',
        () {
      final records = <CanonicalTrainingRecord>[
        _syntheticRecord(
          id: 'r-b',
          groupId: 'g-b',
          dateIso: '2026-11-02',
          createdAtUtc: DateTime.utc(2026, 11, 2, 10),
          label: 'cat-food',
        ),
        _syntheticRecord(
          id: 'r-a2',
          groupId: 'g-a2',
          dateIso: '2026-11-01',
          createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          label: 'cat-transport',
        ),
        _syntheticRecord(
          id: 'r-a1',
          groupId: 'g-a1',
          dateIso: '2026-11-01',
          createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          label: 'cat-food',
        ),
        _syntheticRecord(
          id: 'r-a0',
          groupId: 'g-a0',
          dateIso: '2026-11-01',
          createdAtUtc: DateTime.utc(2026, 11, 1, 8),
          label: 'cat-utilities',
        ),
      ];

      final sorted = LearningEvaluationHarness.sortChronologically(records);
      expect(
        sorted.map((r) => r.recordId).toList(),
        equals(<String>['r-a0', 'r-a1', 'r-a2', 'r-b']),
      );
    });

    test(
        'expanding-window folds prevent future-data and same-day/group leakage',
        () {
      final records = <CanonicalTrainingRecord>[
        for (var day = 1; day <= 20; day++)
          _syntheticRecord(
            id: 'r-$day',
            groupId: day == 5 || day == 6 ? 'shared-split' : 'g-$day',
            dateIso: '2026-10-${day.toString().padLeft(2, '0')}',
            createdAtUtc: DateTime.utc(2026, 10, day, 12),
            label: day % 3 == 0 ? 'cat-transport' : 'cat-food',
          ),
        // Non-eligible rows must be excluded from folds.
        _syntheticRecord(
          id: 'fee-1',
          groupId: 'g-fee',
          dateIso: '2026-10-03',
          createdAtUtc: DateTime.utc(2026, 10, 3, 12),
          label: 'cat-fees',
          isFeeExcluded: true,
        ),
        _syntheticRecord(
          id: 'void-1',
          groupId: 'g-void',
          dateIso: '2026-10-04',
          createdAtUtc: DateTime.utc(2026, 10, 4, 12),
          label: 'cat-food',
          isVoidedOrSuperseded: true,
        ),
      ];

      final folds = LearningEvaluationHarness.buildExpandingWindowFolds(
        records: records,
        minInitialTrainCount: 6,
        testWindowSize: 4,
      );

      expect(folds.length, greaterThanOrEqualTo(3));
      for (final fold in folds) {
        final maxTrainDate = fold.trainRecords.last.occurrenceDateIso;
        final minTestDate = fold.testRecords.first.occurrenceDateIso;
        expect(minTestDate.compareTo(maxTrainDate) > 0, isTrue);

        final trainGroups =
            fold.trainRecords.map((r) => r.economicGroupId).toSet();
        final testGroups =
            fold.testRecords.map((r) => r.economicGroupId).toSet();
        expect(trainGroups.intersection(testGroups), isEmpty);

        expect(
          fold.trainRecords.every((r) => r.isEligibleForTraining),
          isTrue,
        );
        expect(
          fold.testRecords.every((r) => r.isEligibleForTraining),
          isTrue,
        );
      }

      // Verify trainer never sees future labels in fitFold.
      final trainer = _CapturingMajorityTrainer();
      final report = LearningEvaluationHarness.runShadowWalkForwardEvaluation(
        reportId: 'shadow-test',
        domain: LearningDomain.finance,
        taskType: LearningTaskType.category,
        dataOrigin: LearningDataOrigin.syntheticFixture,
        records: records,
        trainer: trainer,
        minInitialTrainCount: 6,
        testWindowSize: 4,
      );

      expect(report.dataOrigin, LearningDataOrigin.syntheticFixture);
      expect(report.isRealUserEvidence, isFalse);
      expect(report.epistemicState, LearningEpistemicState.learnedAssociation);
      expect(trainer.seenTrainFolds.length, folds.length);
      for (var i = 0; i < folds.length; i++) {
        expect(
          trainer.seenTrainFolds[i].length,
          folds[i].trainRecords.length,
        );
      }
    });

    test(
        'computes Macro-F1 vs Weighted-F1 under imbalance, log-loss, Brier, and ECE accurately',
        () {
      final t = DateTime.utc(2026, 11, 1, 9);
      final samples = <EvaluatedSample>[
        // 8 majority-class samples predicted correctly at p=0.9
        for (var i = 0; i < 8; i++)
          EvaluatedSample(
            recordId: 'maj-$i',
            economicGroupId: 'gm-$i',
            occurrenceDateIso: '2026-11-01',
            createdAtUtc: t,
            trueLabelId: 'cat-food',
            predictedLabelId: 'cat-food',
            probabilities: const <String, double>{
              'cat-food': 0.9,
              'cat-utilities': 0.1,
            },
            abstained: false,
            confidenceBand: LearningConfidenceBand.high,
            dataOrigin: LearningDataOrigin.syntheticFixture,
          ),
        // 2 minority-class samples misclassified as majority at p=0.8
        for (var i = 0; i < 2; i++)
          EvaluatedSample(
            recordId: 'min-$i',
            economicGroupId: 'gn-$i',
            occurrenceDateIso: '2026-11-02',
            createdAtUtc: t,
            trueLabelId: 'cat-utilities',
            predictedLabelId: 'cat-food',
            probabilities: const <String, double>{
              'cat-food': 0.8,
              'cat-utilities': 0.2,
            },
            abstained: false,
            confidenceBand: LearningConfidenceBand.medium,
            dataOrigin: LearningDataOrigin.syntheticFixture,
          ),
        // 2 abstained samples
        for (var i = 0; i < 2; i++)
          EvaluatedSample(
            recordId: 'abs-$i',
            economicGroupId: 'ga-$i',
            occurrenceDateIso: '2026-11-03',
            createdAtUtc: t,
            trueLabelId: 'cat-utilities',
            abstained: true,
            confidenceBand: LearningConfidenceBand.low,
            dataOrigin: LearningDataOrigin.syntheticFixture,
          ),
      ];

      final m = LearningEvaluationHarness.computeMetrics(samples: samples);
      expect(m.sampleCount, 12);
      expect(m.evaluatedCount, 10);
      expect(m.abstainedCount, 2);
      expect(m.coverage, closeTo(10 / 12, 1e-9));
      expect(m.abstentionRate, closeTo(2 / 12, 1e-9));
      expect(m.accuracy, closeTo(0.8, 1e-9));

      // cat-food: TP=8, FP=2, FN=0 -> prec=0.8, rec=1.0, f1=16/18=0.888888...
      // cat-utilities: TP=0, FP=0, FN=2 -> f1=0.0
      const foodF1 = (2 * 0.8 * 1.0) / (0.8 + 1.0);
      expect(m.macroF1, closeTo(foodF1 / 2.0, 1e-9));
      expect(m.weightedF1, closeTo((8 * foodF1) / 10.0, 1e-9));
      expect(m.weightedF1, greaterThan(m.macroF1));

      // Exact log-loss: (8 * -ln(0.9) + 2 * -ln(0.2)) / 10
      final expectedLogLoss = (8 * -math.log(0.9) + 2 * -math.log(0.2)) / 10.0;
      expect(m.logLoss, closeTo(expectedLogLoss, 1e-9));

      // Exact multi-class Brier:
      // maj: (0.9-1)^2 + (0.1-0)^2 = 0.02; min: (0.8-0)^2 + (0.2-1)^2 = 1.28
      const expectedBrier = (8 * 0.02 + 2 * 1.28) / 10.0;
      expect(m.brierScore, closeTo(expectedBrier, 1e-9));

      // Reliability bins: bin 9 has 8 correct at 0.9 (gap 0.1); bin 8 has 0/2 at 0.8 (gap 0.8)
      const expectedEce = (8 * 0.1 + 2 * 0.8) / 10.0;
      expect(m.expectedCalibrationError, closeTo(expectedEce, 1e-9));
      expect(m.reliabilityBins[9].count, 8);
      expect(m.reliabilityBins[8].count, 2);
      expect(m.confusionMatrix.countFor('cat-utilities', 'cat-food'), 2);
    });

    test(
        'promotion gate rejects higher-sample candidate with worse F1 and blocks mixed origins',
        () {
      final base = _makeReport(
        algorithm: 'b1_nb',
        dataOrigin: LearningDataOrigin.localUserHistoryReplay,
        evaluatedCount: 40,
        macroF1: 0.78,
        brier: 0.28,
        logLoss: 0.55,
        ece: 0.06,
        fpr: 0.08,
      );
      final worseMoreSamples = _makeReport(
        algorithm: 'b2_logreg',
        dataOrigin: LearningDataOrigin.localUserHistoryReplay,
        evaluatedCount: 120,
        macroF1: 0.76,
        brier: 0.29,
        logLoss: 0.57,
        ece: 0.07,
        fpr: 0.09,
      );
      final rejectDecision = LearningEvaluationHarness.evaluatePromotionGate(
        baseline: base,
        candidate: worseMoreSamples,
      );
      expect(rejectDecision.status, LearningPromotionDecisionStatus.reject);
      expect(rejectDecision.shouldPromote, isFalse);

      final syntheticCandidate = _makeReport(
        algorithm: 'b2_logreg',
        dataOrigin: LearningDataOrigin.syntheticFixture,
        evaluatedCount: 120,
        macroF1: 0.95,
        brier: 0.10,
        logLoss: 0.20,
        ece: 0.02,
        fpr: 0.02,
      );
      final mixedOriginDecision =
          LearningEvaluationHarness.evaluatePromotionGate(
        baseline: base,
        candidate: syntheticCandidate,
      );
      expect(
        mixedOriginDecision.status,
        LearningPromotionDecisionStatus.reject,
      );

      final insufficient = _makeReport(
        algorithm: 'b2_logreg',
        dataOrigin: LearningDataOrigin.localUserHistoryReplay,
        evaluatedCount: 12,
        macroF1: 0.92,
        brier: 0.15,
        logLoss: 0.30,
        ece: 0.04,
        fpr: 0.03,
      );
      final insuffDecision = LearningEvaluationHarness.evaluatePromotionGate(
        baseline: base,
        candidate: insufficient,
      );
      expect(
        insuffDecision.status,
        LearningPromotionDecisionStatus.insufficientEvidence,
      );

      final validBetter = _makeReport(
        algorithm: 'b2_logreg',
        dataOrigin: LearningDataOrigin.localUserHistoryReplay,
        evaluatedCount: 45,
        macroF1: 0.84,
        brier: 0.24,
        logLoss: 0.48,
        ece: 0.05,
        fpr: 0.06,
      );
      final promoteDecision = LearningEvaluationHarness.evaluatePromotionGate(
        baseline: base,
        candidate: validBetter,
      );
      expect(promoteDecision.status, LearningPromotionDecisionStatus.promote);
      expect(promoteDecision.shouldPromote, isTrue);
    });
  });

  group('Stage 2B — FinanceCanonicalTrainingExtractor', () {
    List<AccountModel> baseAccounts() => <AccountModel>[
          AccountModel(
            id: 'acc-bank',
            name: 'Synthetic Bank',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            currencyCode: 'ETB',
          ),
          AccountModel(
            id: 'acc-wallet',
            name: 'Synthetic Wallet',
            type: AccountType.asset,
            subType: AccountSubType.mobileMoney,
            currencyCode: 'ETB',
          ),
          AccountModel(
            id: SystemControlAccounts.expense,
            name: 'Expenses',
            type: AccountType.expense,
            subType: AccountSubType.nominalExpense,
            isSystem: true,
          ),
          AccountModel(
            id: SystemControlAccounts.income,
            name: 'Income',
            type: AccountType.income,
            subType: AccountSubType.nominalIncome,
            isSystem: true,
          ),
          AccountModel(
            id: SystemControlAccounts.receivable,
            name: 'Receivables',
            type: AccountType.asset,
            subType: AccountSubType.receivable,
            isSystem: true,
          ),
          AccountModel(
            id: SystemControlAccounts.payable,
            name: 'Payables',
            type: AccountType.liability,
            subType: AccountSubType.payable,
            isSystem: true,
          ),
          AccountModel(
            id: SystemControlAccounts.equity,
            name: 'Opening Equity',
            type: AccountType.equity,
            subType: AccountSubType.openingEquity,
            isSystem: true,
          ),
        ];

    test(
        'never unions legacy mirror transactions, excludes fees, voids, corrections, opening balances, transfers, debts, and settlements',
        () {
      final accounts = baseAccounts();
      final entries = <JournalEntryModel>[];
      final postings = <PostingModel>[];

      void addBuilt(Map<String, dynamic> built,
          {String? legacyTxId, bool isVoided = false, String? correctedFrom}) {
        final e = (built['entry'] as JournalEntryModel).copyWith(
          legacySourceTxId: legacyTxId,
          isVoided: isVoided,
          correctedFromEntryId: correctedFrom,
        );
        entries.add(e);
        postings.addAll(built['postings'] as List<PostingModel>);
      }

      // 1. Ordinary expense with fee + legacy mirror row (must emit 1 record, exclude fee, ignore mirror duplicate).
      addBuilt(
        DoubleEntryEngine.buildDirectExpense(
          entryId: 'e-exp-1',
          paidAccountId: 'acc-bank',
          categoryId: 'cat-food',
          amountCents: 30000,
          feeCents: 500,
          date: '2026-12-01',
          description: 'Synthetic Cafe Lunch',
        ),
        legacyTxId: 'tx-mirror-1',
      );

      // 2. Superseded original + corrected replacement (must emit ONLY replacement).
      addBuilt(
        DoubleEntryEngine.buildDirectExpense(
          entryId: 'e-orig-1',
          paidAccountId: 'acc-bank',
          categoryId: 'cat-other-exp',
          amountCents: 20000,
          date: '2026-12-02',
          description: 'Synthetic Market',
        ),
      );
      addBuilt(
        DoubleEntryEngine.buildDirectExpense(
          entryId: 'e-corr-1',
          paidAccountId: 'acc-bank',
          categoryId: 'cat-food',
          amountCents: 20000,
          date: '2026-12-02',
          description: 'Synthetic Market Corrected',
        ),
        correctedFrom: 'e-orig-1',
      );

      // 3. Voided entry.
      addBuilt(
        DoubleEntryEngine.buildDirectExpense(
          entryId: 'e-void-1',
          paidAccountId: 'acc-bank',
          categoryId: 'cat-transport',
          amountCents: 15000,
          date: '2026-12-03',
          description: 'Voided Ride',
        ),
        isVoided: true,
      );

      // 4. Transfer with fee.
      addBuilt(
        DoubleEntryEngine.buildTransfer(
          entryId: 'e-tr-1',
          fromAssetAccountId: 'acc-bank',
          toAssetAccountId: 'acc-wallet',
          amountCents: 50000,
          transferFeeCents: 300,
          feeExpenseAccountId: SystemControlAccounts.expense,
          date: '2026-12-04',
          description: 'Wallet Topup',
        ),
      );

      // 5. Lending (debt issuance) with fee + subsequent settlement (collection).
      final lendBuilt = DoubleEntryEngine.buildLendMoney(
        entryId: 'e-lend-1',
        debtId: 'debt-1',
        partyId: 'party-a',
        receivableAccountId: SystemControlAccounts.receivable,
        sourceAssetAccountId: 'acc-bank',
        amountCents: 40000,
        feeCents: 200,
        feeExpenseAccountId: SystemControlAccounts.expense,
        date: '2026-12-05',
        description: 'Synthetic Lend',
      );
      addBuilt(lendBuilt);
      final lendDebt = lendBuilt['debt'] as DebtModel;

      final settlementBuilt = DoubleEntryEngine.buildDebtSettlement(
        settlementEntryId: 'e-settle-1',
        debt: lendDebt,
        settlementAssetAccountId: 'acc-bank',
        debtAccountId: SystemControlAccounts.receivable,
        allocatedPrincipalCents: 20000,
        settlementDate: '2026-12-06',
        description: 'Synthetic Partial Collection',
      );
      addBuilt(settlementBuilt);
      final settlementAllocation =
          settlementBuilt['allocation'] as SettlementAllocationModel;

      // 6. Opening balance entry.
      entries.add(
        JournalEntryModel(
          id: 'e-open-1',
          entryType: EntryType.adjustment,
          description: 'Opening balance',
          occurrenceDate: '2026-11-30',
          legacySourceTxId: 'open:acc-bank',
          createdAt: DateTime.utc(2026, 11, 30, 8),
        ),
      );
      postings.addAll(<PostingModel>[
        PostingModel(
          id: 'p-open-dr',
          entryId: 'e-open-1',
          accountId: 'acc-bank',
          amountCents: 100000,
          direction: PostingDirection.debit,
          accountMovementDate: '2026-11-30',
        ),
        PostingModel(
          id: 'p-open-cr',
          entryId: 'e-open-1',
          accountId: SystemControlAccounts.equity,
          amountCents: 100000,
          direction: PostingDirection.credit,
          accountMovementDate: '2026-11-30',
        ),
      ]);

      final mirrors = <TransactionModel>[
        TransactionModel(
          id: 'tx-mirror-1',
          categoryId: 'cat-food',
          categoryName: 'Food',
          amountCents: 30000,
          type: 'expense',
          transactionDate: CalendarDate(year: 2026, month: 12, day: 1),
          payee: 'Synthetic Bakery',
        ),
        // Orphan mirror row with no journal entry must be counted, not unioned.
        TransactionModel(
          id: 'tx-orphan-1',
          categoryId: 'cat-food',
          categoryName: 'Food',
          amountCents: 12000,
          type: 'expense',
          transactionDate: CalendarDate(year: 2026, month: 12, day: 6),
        ),
      ];

      // 7. Nominal expense with missing categoryId label.
      entries.add(
        JournalEntryModel(
          id: 'e-nolabel-1',
          entryType: EntryType.standard,
          description: 'Synthetic Uncategorized Purchase',
          occurrenceDate: '2026-12-07',
          createdAt: DateTime.utc(2026, 12, 7, 9),
        ),
      );
      postings.addAll(<PostingModel>[
        PostingModel(
          id: 'p-nolabel-dr',
          entryId: 'e-nolabel-1',
          accountId: SystemControlAccounts.expense,
          amountCents: 5000,
          direction: PostingDirection.debit,
          accountMovementDate: '2026-12-07',
        ),
        PostingModel(
          id: 'p-nolabel-cr',
          entryId: 'e-nolabel-1',
          accountId: 'acc-bank',
          amountCents: 5000,
          direction: PostingDirection.credit,
          accountMovementDate: '2026-12-07',
        ),
      ]);

      // 8. Standard entry with non-nominal structure (ambiguous).
      entries.add(
        JournalEntryModel(
          id: 'e-ambig-1',
          entryType: EntryType.standard,
          description: 'Synthetic Ambiguous Move',
          occurrenceDate: '2026-12-07',
          createdAt: DateTime.utc(2026, 12, 7, 10),
        ),
      );
      postings.addAll(<PostingModel>[
        PostingModel(
          id: 'p-ambig-dr',
          entryId: 'e-ambig-1',
          accountId: 'acc-wallet',
          amountCents: 3000,
          direction: PostingDirection.debit,
          accountMovementDate: '2026-12-07',
        ),
        PostingModel(
          id: 'p-ambig-cr',
          entryId: 'e-ambig-1',
          accountId: 'acc-bank',
          amountCents: 3000,
          direction: PostingDirection.credit,
          accountMovementDate: '2026-12-07',
        ),
      ]);

      final res = FinanceCanonicalTrainingExtractor.extract(
        entries: entries,
        postings: postings,
        accounts: accounts,
        legacyMirrorTransactions: mirrors,
        debts: <DebtModel>[lendDebt],
        allocations: <SettlementAllocationModel>[settlementAllocation],
      );

      // Only 2 active ordinary nominal lines: e-exp-1 principal + e-corr-1.
      expect(res.trainingRecords.length, 2);
      expect(res.trainingRecords.map((r) => r.amountCents),
          containsAll(<int>[30000, 20000]));
      expect(res.ignoredMirrorRecordCount, 1);
      expect(res.unmatchedMirrorRecordCount, 1);

      // Enriched payee token from mirror row appears without creating duplicate record.
      final expRec =
          res.trainingRecords.firstWhere((r) => r.amountCents == 30000);
      expect(expRec.featureVector.weights.keys, contains('w:bakery'));

      final reasons = res.excludedItems.map((e) => e.reason).toSet();
      expect(
        reasons,
        containsAll(<FinanceExtractionExclusionReason>[
          FinanceExtractionExclusionReason.feePostingExcluded,
          FinanceExtractionExclusionReason.supersededByCorrection,
          FinanceExtractionExclusionReason.voidedEntry,
          FinanceExtractionExclusionReason.transferNotOrdinaryExpense,
          FinanceExtractionExclusionReason.debtIssuanceNotOrdinaryExpense,
          FinanceExtractionExclusionReason.settlementNotOrdinaryExpense,
          FinanceExtractionExclusionReason.openingBalance,
          FinanceExtractionExclusionReason.missingCategoryLabel,
          FinanceExtractionExclusionReason.ambiguousEntryStructure,
        ]),
      );
    });

    test(
        'handles manual split posting lines and groups SMS split child entries deterministically',
        () {
      final accounts = baseAccounts();
      final entries = <JournalEntryModel>[];
      final postings = <PostingModel>[];

      // Manual split: 1 personal expense line + 1 receivable line + 1 fee line.
      final splitBuilt = DoubleEntryEngine.buildMultiAllocationSplitExpense(
        entryId: 'e-msplit-1',
        expenseAccountId: SystemControlAccounts.expense,
        receivableAccountId: SystemControlAccounts.receivable,
        paidAssetAccountId: 'acc-bank',
        allocations: const <MultiAllocationSplitItem>[
          MultiAllocationSplitItem(
            treatment: SplitAllocationTreatment.personalExpense,
            amountCents: 25000,
            categoryId: 'cat-food',
            description: 'My meal',
          ),
          MultiAllocationSplitItem(
            treatment: SplitAllocationTreatment.receivable,
            amountCents: 15000,
            partyId: 'party-b',
            description: 'Friend share',
          ),
        ],
        feeCents: 400,
        occurrenceDate: '2026-12-08',
        description: 'Synthetic Group Dinner',
      );
      entries.add(splitBuilt.entry);
      postings.addAll(splitBuilt.postings);

      // SMS split: 2 separate child entries linked to one sms draft.
      final smsChild1 = DoubleEntryEngine.buildDirectExpense(
        entryId: 'e-ssplit-1',
        paidAccountId: 'acc-wallet',
        categoryId: 'cat-food',
        amountCents: 18000,
        date: '2026-12-09',
        description: 'Groceries Portion',
      );
      final smsChild2 = DoubleEntryEngine.buildDirectExpense(
        entryId: 'e-ssplit-2',
        paidAccountId: 'acc-wallet',
        categoryId: 'cat-comm',
        amountCents: 7000,
        date: '2026-12-09',
        description: 'Airtime Portion',
      );
      entries.add(smsChild1['entry'] as JournalEntryModel);
      postings.addAll(smsChild1['postings'] as List<PostingModel>);
      entries.add(smsChild2['entry'] as JournalEntryModel);
      postings.addAll(smsChild2['postings'] as List<PostingModel>);

      final draft = FinanceSmsDraftModel(
        id: 'draft-split-1',
        provider: SmsProvider.telebirr,
        fingerprint: 'fp-synthetic-split',
        suggestedType: SmsSuggestedTransactionType.expense,
        direction: SmsDirection.outgoing,
        principalCents: 25000,
        receivedAtUtc: DateTime.utc(2026, 12, 9, 10),
        confidence: SmsParseConfidence.high,
        status: SmsDraftStatus.approved,
        approvedEntryId: 'e-ssplit-1',
        approvedEntryIds: const <String>['e-ssplit-1', 'e-ssplit-2'],
        rawSmsText:
            'Synthetic secretword FT99887766 https://example.test/r/123 +251911223344',
      );

      final res1 = FinanceCanonicalTrainingExtractor.extract(
        entries: entries,
        postings: postings,
        accounts: accounts,
        smsDrafts: <FinanceSmsDraftModel>[draft],
      );
      final res2 = FinanceCanonicalTrainingExtractor.extract(
        entries: entries.reversed.toList(),
        postings: postings.reversed.toList(),
        accounts: accounts,
        smsDrafts: <FinanceSmsDraftModel>[draft],
      );

      // 1 manual personal line (25000) + 2 SMS split lines (18000, 7000).
      expect(res1.trainingRecords.length, 3);
      expect(
        res1.trainingRecords.map((r) => r.amountCents).toList(),
        equals(<int>[25000, 18000, 7000]),
      );
      // SMS split children share the same economicGroupId.
      expect(res1.economicGroupEntryIds['sms:draft-split-1'],
          equals(<String>['e-ssplit-1', 'e-ssplit-2']));
      final smsRecs = res1.trainingRecords
          .where((r) => r.economicGroupId == 'sms:draft-split-1')
          .toList();
      expect(smsRecs.length, 2);
      expect(
        smsRecs.every(
          (r) =>
              r.sourceKind ==
              FinanceCanonicalRecordKind.smsSplitExpenseLine.wireValue,
        ),
        isTrue,
      );
      // rawSmsText content must never leak into extracted feature vectors.
      for (final rec in smsRecs) {
        expect(rec.featureVector.weights.keys, isNot(contains('w:secretword')));
      }

      // Deterministic even with reversed input lists.
      expect(
        res1.trainingRecords.map((r) => r.recordId).toList(),
        equals(res2.trainingRecords.map((r) => r.recordId).toList()),
      );
      expect(
        res1.trainingRecords.map((r) => r.economicGroupId).toList(),
        equals(res2.trainingRecords.map((r) => r.economicGroupId).toList()),
      );
    });
  });
}
