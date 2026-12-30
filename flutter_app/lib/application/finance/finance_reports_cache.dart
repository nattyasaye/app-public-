import 'package:flutter/foundation.dart';

import '../../core/date/shared_date.dart';
import '../../domain/finance/double_entry_engine.dart';
import '../../domain/finance/finance_reports_engine.dart';
import 'finance_overview_snapshot.dart';
import 'finance_state.dart';

/// Complete memoized data bundle powering one render of `FinanceReportsTab`.
@immutable
class FinanceReportsPeriodSnapshot {
  final FinanceReportPeriod period;
  final FinanceFairComparison comparison;
  final FinanceCashMovementSummary cashMovement;
  final FinanceCategoryReportBundle categories;
  final List<FinanceReportsChartBucket> chartBuckets;
  final List<FinanceBudgetPeriodGroup> budgetGroups;
  final FinanceTypicalWeekdayResult? typicalWeekday;
  final List<FinanceReportInsight> insights;

  const FinanceReportsPeriodSnapshot({
    required this.period,
    required this.comparison,
    required this.cashMovement,
    required this.categories,
    required this.chartBuckets,
    required this.budgetGroups,
    required this.typicalWeekday,
    required this.insights,
  });
}

@immutable
class _ReportsLedgerKey {
  final Object accountsRef;
  final int accountsLen;
  final Object entriesRef;
  final int entriesLen;
  final Object postingsRef;
  final int postingsLen;
  final Object debtsRef;
  final int debtsLen;
  final Object allocationsRef;
  final int allocationsLen;

  const _ReportsLedgerKey({
    required this.accountsRef,
    required this.accountsLen,
    required this.entriesRef,
    required this.entriesLen,
    required this.postingsRef,
    required this.postingsLen,
    required this.debtsRef,
    required this.debtsLen,
    required this.allocationsRef,
    required this.allocationsLen,
  });

  factory _ReportsLedgerKey.fromState(FinanceModuleState state) {
    return _ReportsLedgerKey(
      accountsRef: state.accounts,
      accountsLen: state.accounts.length,
      entriesRef: state.journalEntries,
      entriesLen: state.journalEntries.length,
      postingsRef: state.postings,
      postingsLen: state.postings.length,
      debtsRef: state.debts,
      debtsLen: state.debts.length,
      allocationsRef: state.settlementAllocations,
      allocationsLen: state.settlementAllocations.length,
    );
  }

  bool matches(FinanceModuleState state) {
    return identical(accountsRef, state.accounts) &&
        accountsLen == state.accounts.length &&
        identical(entriesRef, state.journalEntries) &&
        entriesLen == state.journalEntries.length &&
        identical(postingsRef, state.postings) &&
        postingsLen == state.postings.length &&
        identical(debtsRef, state.debts) &&
        debtsLen == state.debts.length &&
        identical(allocationsRef, state.settlementAllocations) &&
        allocationsLen == state.settlementAllocations.length;
  }
}

@immutable
class _ReportsExtraKey {
  final Object categoriesRef;
  final int categoriesLen;
  final Object budgetsRef;
  final int budgetsLen;
  final Object commitmentsRef;
  final int commitmentsLen;
  final Object commitmentSettlementsRef;
  final int commitmentSettlementsLen;
  final Object recurringRef;
  final int recurringLen;
  final Object goalsRef;
  final int goalsLen;
  final Object partiesRef;
  final int partiesLen;
  final Object smsRef;
  final int smsLen;
  final String horizonIso;
  final String todayIso;

  const _ReportsExtraKey({
    required this.categoriesRef,
    required this.categoriesLen,
    required this.budgetsRef,
    required this.budgetsLen,
    required this.commitmentsRef,
    required this.commitmentsLen,
    required this.commitmentSettlementsRef,
    required this.commitmentSettlementsLen,
    required this.recurringRef,
    required this.recurringLen,
    required this.goalsRef,
    required this.goalsLen,
    required this.partiesRef,
    required this.partiesLen,
    required this.smsRef,
    required this.smsLen,
    required this.horizonIso,
    required this.todayIso,
  });

  factory _ReportsExtraKey.fromState(
    FinanceModuleState state, {
    required String horizonIso,
    required String todayIso,
  }) {
    return _ReportsExtraKey(
      categoriesRef: state.categories,
      categoriesLen: state.categories.length,
      budgetsRef: state.budgets,
      budgetsLen: state.budgets.length,
      commitmentsRef: state.commitments,
      commitmentsLen: state.commitments.length,
      commitmentSettlementsRef: state.commitmentSettlements,
      commitmentSettlementsLen: state.commitmentSettlements.length,
      recurringRef: state.recurringRules,
      recurringLen: state.recurringRules.length,
      goalsRef: state.savingsGoals,
      goalsLen: state.savingsGoals.length,
      partiesRef: state.parties,
      partiesLen: state.parties.length,
      smsRef: state.smsDrafts,
      smsLen: state.smsDrafts.length,
      horizonIso: horizonIso,
      todayIso: todayIso,
    );
  }

  bool matches(
    FinanceModuleState state, {
    required String horizonIso,
    required String todayIso,
  }) {
    return identical(categoriesRef, state.categories) &&
        categoriesLen == state.categories.length &&
        identical(budgetsRef, state.budgets) &&
        budgetsLen == state.budgets.length &&
        identical(commitmentsRef, state.commitments) &&
        commitmentsLen == state.commitments.length &&
        identical(commitmentSettlementsRef, state.commitmentSettlements) &&
        commitmentSettlementsLen == state.commitmentSettlements.length &&
        identical(recurringRef, state.recurringRules) &&
        recurringLen == state.recurringRules.length &&
        identical(goalsRef, state.savingsGoals) &&
        goalsLen == state.savingsGoals.length &&
        identical(partiesRef, state.parties) &&
        partiesLen == state.parties.length &&
        identical(smsRef, state.smsDrafts) &&
        smsLen == state.smsDrafts.length &&
        this.horizonIso == horizonIso &&
        this.todayIso == todayIso;
  }
}

/// Identity-keyed memoization cache for `FinanceReportsTab` following the
/// `FinanceOverviewCache` pattern. Classifies all ledger entries strictly once
/// per relevant state identity so widget rebuilds never repeat full scans.
class FinanceReportsCache {
  _ReportsLedgerKey? _ledgerKey;
  Map<String, EntryCurrencyClassification>? _classifications;
  AccountBalancesReport? _accountBalances;
  SavingsVaultsReport? _savingsVaults;
  Object? _goalsRef;
  int _goalsLen = 0;

  _ReportsExtraKey? _extraKey;
  FinancePlanningOutlook? _planningOutlook;
  AlignedBalanceSheetReport? _balanceSheet;
  int? _pendingSmsCount;
  Object? _smsRef;
  int _smsLen = 0;

  final Map<String, FinanceReportsPeriodSnapshot> _periodSnapshots =
      <String, FinanceReportsPeriodSnapshot>{};

  final FinanceOverviewCache _overviewCache = FinanceOverviewCache();

  int _classifyComputeCount = 0;
  int _periodComputeCount = 0;
  int _planningComputeCount = 0;

  @visibleForTesting
  int get classifyComputeCount => _classifyComputeCount;

  @visibleForTesting
  int get periodComputeCount => _periodComputeCount;

  @visibleForTesting
  int get planningComputeCount => _planningComputeCount;

  void _ensureLedgerCache(FinanceModuleState state) {
    if (_ledgerKey != null && _ledgerKey!.matches(state)) return;
    _ledgerKey = _ReportsLedgerKey.fromState(state);
    _classifyComputeCount += 1;
    _classifications = DoubleEntryEngine.classifyAllEntries(
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      debts: state.debts,
      allocations: state.settlementAllocations,
    );
    _accountBalances = DoubleEntryEngine.buildAccountBalancesReport(
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
    );
    _savingsVaults = null;
    _planningOutlook = null;
    _balanceSheet = null;
    _pendingSmsCount = null;
    _periodSnapshots.clear();
  }

  void _ensureExtraCache(
    FinanceModuleState state, {
    required String horizonIso,
    required String todayIso,
  }) {
    _ensureLedgerCache(state);
    if (_extraKey != null &&
        _extraKey!.matches(
          state,
          horizonIso: horizonIso,
          todayIso: todayIso,
        )) {
      return;
    }
    _extraKey = _ReportsExtraKey.fromState(
      state,
      horizonIso: horizonIso,
      todayIso: todayIso,
    );
    _planningOutlook = null;
    _balanceSheet = null;
    _pendingSmsCount = null;
    _periodSnapshots.clear();
  }

  Map<String, EntryCurrencyClassification> classifications(
    FinanceModuleState state,
  ) {
    _ensureLedgerCache(state);
    return _classifications!;
  }

  AccountBalancesReport accountBalances(FinanceModuleState state) {
    _ensureLedgerCache(state);
    return _accountBalances!;
  }

  SavingsVaultsReport savingsVaults(FinanceModuleState state) {
    _ensureLedgerCache(state);
    if (_savingsVaults != null &&
        identical(_goalsRef, state.savingsGoals) &&
        _goalsLen == state.savingsGoals.length) {
      return _savingsVaults!;
    }
    _goalsRef = state.savingsGoals;
    _goalsLen = state.savingsGoals.length;
    _savingsVaults = DoubleEntryEngine.buildSavingsVaultsAndGoalsReport(
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      savingsGoals: state.savingsGoals,
    );
    return _savingsVaults!;
  }

  AlignedBalanceSheetReport balanceSheet(
    FinanceModuleState state, {
    CalendarDate? today,
  }) {
    final effectiveToday = today ?? CalendarDate.today();
    final horizonEnd = state.effectivePlanningPeriodEnd;
    _ensureExtraCache(
      state,
      horizonIso: horizonEnd.toIsoString(),
      todayIso: effectiveToday.toIsoString(),
    );
    if (_balanceSheet != null) return _balanceSheet!;
    _balanceSheet = DoubleEntryEngine.buildAlignedBalanceSheetReport(
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      debts: state.debts,
      allocations: state.settlementAllocations,
      breakdown: state.availableToSpendBreakdown,
    );
    return _balanceSheet!;
  }

  FinancePlanningOutlook planningOutlook(
    FinanceModuleState state, {
    CalendarDate? today,
    CalendarDate? horizonEnd,
  }) {
    final effectiveToday = today ?? CalendarDate.today();
    final effectiveHorizon = horizonEnd ?? state.effectivePlanningPeriodEnd;
    _ensureExtraCache(
      state,
      horizonIso: effectiveHorizon.toIsoString(),
      todayIso: effectiveToday.toIsoString(),
    );
    if (_planningOutlook != null) return _planningOutlook!;
    _planningComputeCount += 1;
    _planningOutlook = FinanceReportsEngine.buildPlanningOutlook(
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      debts: state.debts,
      allocations: state.settlementAllocations,
      commitments: state.commitments,
      commitmentSettlements: state.commitmentSettlements,
      recurringRules: state.recurringRules,
      parties: state.parties,
      classifications: _classifications!,
      breakdown: state.availableToSpendBreakdown,
      today: effectiveToday,
      horizonEnd: effectiveHorizon,
    );
    return _planningOutlook!;
  }

  int pendingSmsDraftCount(FinanceModuleState state) {
    if (_pendingSmsCount != null &&
        identical(_smsRef, state.smsDrafts) &&
        _smsLen == state.smsDrafts.length) {
      return _pendingSmsCount!;
    }
    _smsRef = state.smsDrafts;
    _smsLen = state.smsDrafts.length;
    _pendingSmsCount = _overviewCache.pendingSmsDraftCount(state);
    return _pendingSmsCount!;
  }

  FinanceOverviewPresentedCache presentedTransactions(
    FinanceModuleState state,
  ) {
    return _overviewCache.presentedTransactions(state);
  }

  FinanceReportsPeriodSnapshot periodSnapshot(
    FinanceModuleState state, {
    required FinanceReportsTabMode tabMode,
    FinanceExtendedRangeMode extendedMode = FinanceExtendedRangeMode.none,
    CalendarDate? dayAnchor,
    CalendarDate? weekAnchor,
    int? ethYear,
    int? ethMonth,
    int? gregYear,
    CalendarDate? customStart,
    CalendarDate? customEnd,
    CalendarDate? today,
  }) {
    final effectiveToday = today ?? CalendarDate.today();
    final todayIso = effectiveToday.toIsoString();
    final horizonEnd = state.effectivePlanningPeriodEnd;
    _ensureExtraCache(
      state,
      horizonIso: horizonEnd.toIsoString(),
      todayIso: todayIso,
    );

    final cacheKey = [
      tabMode.name,
      extendedMode.name,
      dayAnchor?.toIsoString() ?? '',
      weekAnchor?.toIsoString() ?? '',
      ethYear ?? '',
      ethMonth ?? '',
      gregYear ?? '',
      customStart?.toIsoString() ?? '',
      customEnd?.toIsoString() ?? '',
      todayIso,
    ].join('|');

    final existing = _periodSnapshots[cacheKey];
    if (existing != null) return existing;

    _periodComputeCount += 1;
    final cls = _classifications!;
    final period = FinanceReportsEngine.resolveReportPeriod(
      tabMode: tabMode,
      extendedMode: extendedMode,
      dayAnchor: dayAnchor,
      weekAnchor: weekAnchor,
      ethYear: ethYear,
      ethMonth: ethMonth,
      gregYear: gregYear,
      customStart: customStart,
      customEnd: customEnd,
      today: effectiveToday,
    );

    final comparison = FinanceReportsEngine.buildFairComparison(
      period: period,
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      classifications: cls,
      debts: state.debts,
    );

    final cashMovement = FinanceReportsEngine.calculateCashMovementSummary(
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      classifications: cls,
      startDateIso: period.startIso,
      endDateIso: period.endIso,
    );

    final categories = FinanceReportsEngine.buildCategoryReportBundle(
      period: period,
      entries: state.journalEntries,
      postings: state.postings,
      accounts: state.accounts,
      categories: state.categories,
      debts: state.debts,
      allocations: state.settlementAllocations,
    );

    final chartBuckets =
        (extendedMode == FinanceExtendedRangeMode.none &&
                tabMode == FinanceReportsTabMode.today)
            ? const <FinanceReportsChartBucket>[]
            : FinanceReportsEngine.buildChartBuckets(
                period: period,
                accounts: state.accounts,
                entries: state.journalEntries,
                postings: state.postings,
                classifications: cls,
              );

    final budgetGroups = FinanceReportsEngine.buildOverlappingBudgetGroups(
      period: period,
      budgets: state.budgets,
      categories: state.categories,
      entries: state.journalEntries,
      postings: state.postings,
      accounts: state.accounts,
      debts: state.debts,
      allocations: state.settlementAllocations,
    );

    final typicalWeekday =
        (extendedMode == FinanceExtendedRangeMode.none &&
                tabMode == FinanceReportsTabMode.today)
            ? FinanceReportsEngine.computeTypicalWeekday(
                targetDate: period.start,
                accounts: state.accounts,
                entries: state.journalEntries,
                postings: state.postings,
                classifications: cls,
              )
            : null;

    final outlook = planningOutlook(
      state,
      today: effectiveToday,
      horizonEnd: horizonEnd,
    );
    final pendingSms = pendingSmsDraftCount(state);

    final insights = FinanceReportsEngine.buildInsights(
      period: period,
      comparison: comparison,
      categories: categories,
      outlook: outlook,
      pendingSmsDraftCount: pendingSms,
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      classifications: cls,
    );

    final snapshot = FinanceReportsPeriodSnapshot(
      period: period,
      comparison: comparison,
      cashMovement: cashMovement,
      categories: categories,
      chartBuckets: chartBuckets,
      budgetGroups: budgetGroups,
      typicalWeekday: typicalWeekday,
      insights: insights,
    );
    // Keep cache bounded during heavy month stepping.
    if (_periodSnapshots.length >= 24) {
      _periodSnapshots.remove(_periodSnapshots.keys.first);
    }
    _periodSnapshots[cacheKey] = snapshot;
    return snapshot;
  }
}
