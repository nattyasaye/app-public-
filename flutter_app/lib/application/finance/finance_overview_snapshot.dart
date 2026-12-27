import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/date/shared_date.dart';
import '../../domain/finance/double_entry_engine.dart';
import '../../domain/finance/finance_models.dart';
import '../../domain/finance/finance_reconciliation.dart';
import '../../domain/finance/finance_sms_models.dart';
import '../../domain/finance/unified_transaction_presenter.dart';
import 'finance_state.dart';

/// Supported persistent period modes for Finance Overview insight sheets.
const List<ReportPeriodMode> kSupportedOverviewPeriodModes =
    <ReportPeriodMode>[
  ReportPeriodMode.thisMonth,
  ReportPeriodMode.ethiopianMonth,
  ReportPeriodMode.last30Days,
  ReportPeriodMode.thisYear,
];

/// Normalizes unsupported modes (such as [ReportPeriodMode.custom]) safely to
/// [ReportPeriodMode.thisMonth].
ReportPeriodMode normalizeOverviewPeriodMode(ReportPeriodMode mode) {
  return switch (mode) {
    ReportPeriodMode.thisMonth ||
    ReportPeriodMode.ethiopianMonth ||
    ReportPeriodMode.last30Days ||
    ReportPeriodMode.thisYear =>
      mode,
    ReportPeriodMode.custom => ReportPeriodMode.thisMonth,
  };
}

/// Parses a stored Overview period mode string safely, falling back to
/// [ReportPeriodMode.thisMonth] on missing, empty, or invalid values.
ReportPeriodMode parseOverviewPeriodMode(String? raw) {
  final normalized = raw?.trim();
  if (normalized == null || normalized.isEmpty) {
    return ReportPeriodMode.thisMonth;
  }
  return switch (normalized) {
    'thisMonth' => ReportPeriodMode.thisMonth,
    'ethiopianMonth' => ReportPeriodMode.ethiopianMonth,
    'last30Days' => ReportPeriodMode.last30Days,
    'thisYear' => ReportPeriodMode.thisYear,
    _ => ReportPeriodMode.thisMonth,
  };
}

/// Real-data interval bucket used inside Cash Flow and Financial Trend views.
@immutable
class FinanceOverviewTrendBucket {
  final int index;
  final String label;
  final String shortLabel;
  final CalendarDate start;
  final CalendarDate end;
  final int incomeCents;
  final int expenseCents;
  final int netCents;

  const FinanceOverviewTrendBucket({
    required this.index,
    required this.label,
    required this.shortLabel,
    required this.start,
    required this.end,
    required this.incomeCents,
    required this.expenseCents,
    required this.netCents,
  });

  bool get hasActivity => incomeCents > 0 || expenseCents > 0;
}

/// Daily income/expense point for the Overview 7-day trend summary.
typedef OverviewDailyTrendPoint = ({
  CalendarDate date,
  int incomeCents,
  int expenseCents,
});

/// Short Ethiopian month label derived directly from canonical
/// [EthiopianDate.englishMonthName] metadata (zero duplicate month lists).
String _shortEthiopianMonthLabel(EthiopianDate eth) {
  final name = eth.englishMonthName;
  return name.length <= 3 ? name : name.substring(0, 3);
}

/// Builds real-data daily, weekly, or monthly buckets matching [period] with
/// unambiguous, Ethiopian-aware labels derived from existing calendar utilities.
List<FinanceOverviewTrendBucket> buildOverviewTrendBuckets({
  required FinanceModuleState state,
  required ResolvedReportPeriod period,
}) {
  final start = CalendarDate.tryParse(period.currentStart);
  final end = CalendarDate.tryParse(period.currentEnd);
  if (start == null || end == null || end.isBefore(start)) {
    return const <FinanceOverviewTrendBucket>[];
  }

  final buckets = <FinanceOverviewTrendBucket>[];
  var index = 0;

  if (period.mode == ReportPeriodMode.thisYear) {
    var cursor = start.startOfGregorianMonth;
    while (!cursor.isAfter(end)) {
      final bucketStart = cursor.isBefore(start) ? start : cursor;
      final monthEnd = cursor.endOfGregorianMonth;
      final bucketEnd = monthEnd.isAfter(end) ? end : monthEnd;
      final pnl = state.occurrencePnlForRange(bucketStart, bucketEnd);
      buckets.add(
        FinanceOverviewTrendBucket(
          index: index++,
          label: '${cursor.gregorianFullMonthName} ${cursor.year}',
          shortLabel: cursor.gregorianShortMonthName,
          start: bucketStart,
          end: bucketEnd,
          incomeCents: math.max(0, pnl.incomeCents),
          expenseCents: math.max(0, pnl.expenseCents),
          netCents: pnl.netCashflowCents,
        ),
      );
      cursor = cursor.nextGregorianMonth().startOfGregorianMonth;
    }
    return buckets;
  }

  final isEthiopianMode = period.mode == ReportPeriodMode.ethiopianMonth;
  final totalDays = end.differenceInDays(start) + 1;

  if (totalDays <= 7) {
    var cursor = start;
    while (!cursor.isAfter(end)) {
      final pnl = state.occurrencePnlForRange(cursor, cursor);
      final String label;
      final String shortLabel;
      if (isEthiopianMode) {
        final eth = cursor.toEthiopian();
        label = SharedDateFormatter.formatEthiopian(
          eth,
          useAmharic: false,
          includeEra: true,
        );
        shortLabel = '${_shortEthiopianMonthLabel(eth)} ${eth.day}';
      } else {
        label = '${cursor.shortEnglishWeekdayName}, '
            '${SharedDateFormatter.formatGregorianShort(cursor)}';
        shortLabel = cursor.shortEnglishWeekdayName;
      }
      buckets.add(
        FinanceOverviewTrendBucket(
          index: index++,
          label: label,
          shortLabel: shortLabel,
          start: cursor,
          end: cursor,
          incomeCents: math.max(0, pnl.incomeCents),
          expenseCents: math.max(0, pnl.expenseCents),
          netCents: pnl.netCashflowCents,
        ),
      );
      cursor = cursor.addDays(1);
    }
    return buckets;
  }

  final spansMultipleMonths =
      start.year != end.year || start.month != end.month;
  final startEthPeriod = isEthiopianMode ? start.toEthiopian() : null;
  final endEthPeriod = isEthiopianMode ? end.toEthiopian() : null;
  final ethSpansMultipleMonths = startEthPeriod != null &&
      endEthPeriod != null &&
      (startEthPeriod.year != endEthPeriod.year ||
          startEthPeriod.month != endEthPeriod.month);

  var cursor = start;
  while (!cursor.isAfter(end)) {
    final chunkEnd = cursor.addDays(6);
    final bucketEnd = chunkEnd.isAfter(end) ? end : chunkEnd;
    final pnl = state.occurrencePnlForRange(cursor, bucketEnd);
    final isSingleDay = bucketEnd.isSameDay(cursor);

    final String label;
    final String shortLabel;
    if (isEthiopianMode) {
      final startEth = cursor.toEthiopian();
      final endEth = bucketEnd.toEthiopian();
      if (isSingleDay) {
        label = SharedDateFormatter.formatEthiopian(
          startEth,
          useAmharic: false,
          includeEra: true,
        );
        shortLabel = ethSpansMultipleMonths
            ? '${_shortEthiopianMonthLabel(startEth)} ${startEth.day}'
            : '${startEth.day}';
      } else if (startEth.year == endEth.year &&
          startEth.month == endEth.month) {
        label = '${startEth.englishMonthName} ${startEth.day} – '
            '${endEth.day}, ${startEth.year} E.C.';
        shortLabel = ethSpansMultipleMonths
            ? '${_shortEthiopianMonthLabel(startEth)} '
                '${startEth.day}–${endEth.day}'
            : '${startEth.day}–${endEth.day}';
      } else {
        label = '${startEth.englishMonthName} ${startEth.day} – '
            '${endEth.englishMonthName} ${endEth.day}, ${endEth.year} E.C.';
        shortLabel = '${_shortEthiopianMonthLabel(startEth)} ${startEth.day}';
      }
    } else {
      if (isSingleDay) {
        label = SharedDateFormatter.formatGregorianShort(cursor);
        shortLabel = spansMultipleMonths
            ? '${cursor.gregorianShortMonthName} ${cursor.day}'
            : '${cursor.day}';
      } else if (cursor.year == bucketEnd.year &&
          cursor.month == bucketEnd.month) {
        label = '${cursor.gregorianShortMonthName} ${cursor.day} – '
            '${bucketEnd.day}, ${cursor.year}';
        shortLabel = spansMultipleMonths
            ? '${cursor.gregorianShortMonthName} ${cursor.day}'
            : '${cursor.day}–${bucketEnd.day}';
      } else {
        label = '${cursor.gregorianShortMonthName} ${cursor.day} – '
            '${bucketEnd.gregorianShortMonthName} ${bucketEnd.day}, '
            '${bucketEnd.year}';
        shortLabel = '${cursor.gregorianShortMonthName} ${cursor.day}';
      }
    }

    buckets.add(
      FinanceOverviewTrendBucket(
        index: index++,
        label: label,
        shortLabel: shortLabel,
        start: cursor,
        end: bucketEnd,
        incomeCents: math.max(0, pnl.incomeCents),
        expenseCents: math.max(0, pnl.expenseCents),
        netCents: pnl.netCashflowCents,
      ),
    );
    cursor = bucketEnd.addDays(1);
  }
  return buckets;
}

/// Cached presentation list derived from [UnifiedTransactionPresenter.presentAll].
@immutable
class FinanceOverviewPresentedCache {
  final List<UnifiedTransactionViewModel> allViewModels;
  final List<UnifiedTransactionViewModel> activeEtbSorted;

  const FinanceOverviewPresentedCache({
    required this.allViewModels,
    required this.activeEtbSorted,
  });
}

/// Cached reconciliation output derived from
/// [FinanceReconciliationHelper.buildAccountSummaries].
@immutable
class FinanceOverviewReconciliationCache {
  final List<AccountReconciliationSummary> summaries;
  final List<AccountReconciliationSummary> discrepancies;

  const FinanceOverviewReconciliationCache({
    required this.summaries,
    required this.discrepancies,
  });
}

/// Cached analytical snapshot for a specific `(mode, todayIso)` pair.
@immutable
class FinanceOverviewPeriodSnapshot {
  final ResolvedReportPeriod period;
  final PeriodComparisonReport comparison;
  final CanonicalCategorySpendReport categorySpend;
  final List<FinanceOverviewTrendBucket> buckets;

  const FinanceOverviewPeriodSnapshot({
    required this.period,
    required this.comparison,
    required this.categorySpend,
    required this.buckets,
  });
}

/// Complete memoized data bundle consumed by `FinanceOverviewTab`.
@immutable
class FinanceOverviewSnapshot {
  final CalendarDate today;
  final String todayIso;
  final FinanceOverviewReconciliationCache reconciliation;
  final FinanceOverviewPresentedCache presented;
  final FinanceOverviewPeriodSnapshot monthSnapshot;
  final List<OverviewDailyTrendPoint> sevenDayTrend;
  final bool hasTrendActivity;
  final List<UnifiedTransactionViewModel> recentActivity;
  final int todayEntryCount;

  const FinanceOverviewSnapshot({
    required this.today,
    required this.todayIso,
    required this.reconciliation,
    required this.presented,
    required this.monthSnapshot,
    required this.sevenDayTrend,
    required this.hasTrendActivity,
    required this.recentActivity,
    required this.todayEntryCount,
  });
}

/// Identity-based memoization key covering all ledger collections read by
/// [UnifiedTransactionPresenter.presentAll].
class _PresentedDataKey {
  final List<AccountModel> accounts;
  final List<JournalEntryModel> journalEntries;
  final List<PostingModel> postings;
  final List<TransactionCategoryModel> categories;
  final List<PartyModel> parties;
  final List<DebtModel> debts;
  final List<SettlementAllocationModel> settlementAllocations;
  final List<CommitmentModel> commitments;
  final List<CommitmentSettlementModel> commitmentSettlements;
  final List<FinanceSmsDraftModel> smsDrafts;

  const _PresentedDataKey({
    required this.accounts,
    required this.journalEntries,
    required this.postings,
    required this.categories,
    required this.parties,
    required this.debts,
    required this.settlementAllocations,
    required this.commitments,
    required this.commitmentSettlements,
    required this.smsDrafts,
  });

  factory _PresentedDataKey.fromState(FinanceModuleState state) {
    return _PresentedDataKey(
      accounts: state.accounts,
      journalEntries: state.journalEntries,
      postings: state.postings,
      categories: state.categories,
      parties: state.parties,
      debts: state.debts,
      settlementAllocations: state.settlementAllocations,
      commitments: state.commitments,
      commitmentSettlements: state.commitmentSettlements,
      smsDrafts: state.smsDrafts,
    );
  }

  bool matches(FinanceModuleState state) {
    return identical(accounts, state.accounts) &&
        identical(journalEntries, state.journalEntries) &&
        identical(postings, state.postings) &&
        identical(categories, state.categories) &&
        identical(parties, state.parties) &&
        identical(debts, state.debts) &&
        identical(settlementAllocations, state.settlementAllocations) &&
        identical(commitments, state.commitments) &&
        identical(commitmentSettlements, state.commitmentSettlements) &&
        identical(smsDrafts, state.smsDrafts);
  }
}

/// Identity-based memoization key covering the exact collections read by
/// [FinanceReconciliationHelper.buildAccountSummaries].
class _ReconciliationDataKey {
  final List<AccountModel> accounts;
  final List<JournalEntryModel> journalEntries;
  final List<PostingModel> postings;
  final List<FinanceSmsDraftModel> smsDrafts;

  const _ReconciliationDataKey({
    required this.accounts,
    required this.journalEntries,
    required this.postings,
    required this.smsDrafts,
  });

  factory _ReconciliationDataKey.fromState(FinanceModuleState state) {
    return _ReconciliationDataKey(
      accounts: state.accounts,
      journalEntries: state.journalEntries,
      postings: state.postings,
      smsDrafts: state.smsDrafts,
    );
  }

  bool matches(FinanceModuleState state) {
    return identical(accounts, state.accounts) &&
        identical(journalEntries, state.journalEntries) &&
        identical(postings, state.postings) &&
        identical(smsDrafts, state.smsDrafts);
  }
}

/// Identity-based memoization key covering the exact collections read by
/// [FinanceModuleState.occurrencePnlForRange].
class _PnlDataKey {
  final List<AccountModel> accounts;
  final List<JournalEntryModel> journalEntries;
  final List<PostingModel> postings;
  final List<DebtModel> debts;
  final List<SettlementAllocationModel> settlementAllocations;

  const _PnlDataKey({
    required this.accounts,
    required this.journalEntries,
    required this.postings,
    required this.debts,
    required this.settlementAllocations,
  });

  factory _PnlDataKey.fromState(FinanceModuleState state) {
    return _PnlDataKey(
      accounts: state.accounts,
      journalEntries: state.journalEntries,
      postings: state.postings,
      debts: state.debts,
      settlementAllocations: state.settlementAllocations,
    );
  }

  bool matches(FinanceModuleState state) {
    return identical(accounts, state.accounts) &&
        identical(journalEntries, state.journalEntries) &&
        identical(postings, state.postings) &&
        identical(debts, state.debts) &&
        identical(settlementAllocations, state.settlementAllocations);
  }
}

/// Identity-based memoization key covering the exact collections read by
/// period comparison, canonical category spend, and trend buckets.
class _PeriodDataKey {
  final List<AccountModel> accounts;
  final List<JournalEntryModel> journalEntries;
  final List<PostingModel> postings;
  final List<TransactionCategoryModel> categories;
  final List<DebtModel> debts;
  final List<SettlementAllocationModel> settlementAllocations;

  const _PeriodDataKey({
    required this.accounts,
    required this.journalEntries,
    required this.postings,
    required this.categories,
    required this.debts,
    required this.settlementAllocations,
  });

  factory _PeriodDataKey.fromState(FinanceModuleState state) {
    return _PeriodDataKey(
      accounts: state.accounts,
      journalEntries: state.journalEntries,
      postings: state.postings,
      categories: state.categories,
      debts: state.debts,
      settlementAllocations: state.settlementAllocations,
    );
  }

  bool matches(FinanceModuleState state) {
    return identical(accounts, state.accounts) &&
        identical(journalEntries, state.journalEntries) &&
        identical(postings, state.postings) &&
        identical(categories, state.categories) &&
        identical(debts, state.debts) &&
        identical(settlementAllocations, state.settlementAllocations);
  }
}

/// Controller-scoped memoized cache eliminating redundant synchronous Overview
/// and insight-sheet recomputations on unrelated rebuilds.
///
/// Each cached calculation is keyed strictly by its own input dependencies so
/// unrelated changes (such as SMS draft imports, party edits, commitment edits,
/// `planningPeriodEnd`, or `overviewPeriodMode`) never trigger unnecessary
/// cross-invalidation. Horizon-dependent values (`availableToSpendBreakdown`,
/// `isShortfall`, `effectivePlanningPeriodEnd`) are intentionally NOT cached
/// here and are always evaluated live from `FinanceModuleState`.
class FinanceOverviewCache {
  _PresentedDataKey? _presentedKey;
  FinanceOverviewPresentedCache? _presented;
  _ReconciliationDataKey? _reconciliationKey;
  FinanceOverviewReconciliationCache? _reconciliation;
  _PnlDataKey? _sevenDayKey;
  String? _sevenDayTodayIso;
  List<OverviewDailyTrendPoint>? _sevenDayTrend;
  _PeriodDataKey? _periodKey;
  String? _periodCacheTodayIso;
  final Map<ReportPeriodMode, FinanceOverviewPeriodSnapshot> _periodSnapshots =
      <ReportPeriodMode, FinanceOverviewPeriodSnapshot>{};

  int _presentAllComputeCount = 0;
  int _reconciliationComputeCount = 0;
  int _periodSnapshotComputeCount = 0;
  int _sevenDayTrendComputeCount = 0;

  @visibleForTesting
  int get presentAllComputeCount => _presentAllComputeCount;

  @visibleForTesting
  int get reconciliationComputeCount => _reconciliationComputeCount;

  @visibleForTesting
  int get periodSnapshotComputeCount => _periodSnapshotComputeCount;

  @visibleForTesting
  int get sevenDayTrendComputeCount => _sevenDayTrendComputeCount;

  /// Clears all cached derived snapshots explicitly.
  void invalidate() {
    _presentedKey = null;
    _presented = null;
    _reconciliationKey = null;
    _reconciliation = null;
    _sevenDayKey = null;
    _sevenDayTodayIso = null;
    _sevenDayTrend = null;
    _periodKey = null;
    _periodCacheTodayIso = null;
    _periodSnapshots.clear();
  }

  /// Returns memoized [UnifiedTransactionPresenter.presentAll] output plus the
  /// sorted active ETB list for [state].
  FinanceOverviewPresentedCache presentedTransactions(
    FinanceModuleState state,
  ) {
    final cached = _presented;
    if (cached != null &&
        _presentedKey != null &&
        _presentedKey!.matches(state)) {
      return cached;
    }

    _presentAllComputeCount += 1;
    final allVms = UnifiedTransactionPresenter.presentAll(
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      categories: state.categories,
      parties: state.parties,
      debts: state.debts,
      allocations: state.settlementAllocations,
      commitments: state.commitments,
      commitmentSettlements: state.commitmentSettlements,
      smsDrafts: state.smsDrafts,
    );
    final activeEtb = allVms
        .where((vm) => vm.isEtb && !vm.isVoided && !vm.isSuperseded)
        .toList(growable: false)
      ..sort((a, b) {
        final dateCmp = b.occurrenceDate.compareTo(a.occurrenceDate);
        if (dateCmp != 0) return dateCmp;
        return b.createdAt.compareTo(a.createdAt);
      });

    final result = FinanceOverviewPresentedCache(
      allViewModels: allVms,
      activeEtbSorted: activeEtb,
    );
    _presentedKey = _PresentedDataKey.fromState(state);
    _presented = result;
    return result;
  }

  /// Returns memoized account reconciliation summaries and discrepancies.
  FinanceOverviewReconciliationCache reconciliation(FinanceModuleState state) {
    final cached = _reconciliation;
    if (cached != null &&
        _reconciliationKey != null &&
        _reconciliationKey!.matches(state)) {
      return cached;
    }

    _reconciliationComputeCount += 1;
    final summaries = FinanceReconciliationHelper.buildAccountSummaries(
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      smsDrafts: state.smsDrafts,
    );
    final discrepancies =
        summaries.where((s) => s.isDiscrepancy).toList(growable: false);

    final result = FinanceOverviewReconciliationCache(
      summaries: summaries,
      discrepancies: discrepancies,
    );
    _reconciliationKey = _ReconciliationDataKey.fromState(state);
    _reconciliation = result;
    return result;
  }

  /// Returns memoized trailing 7-day daily occurrence P&L points.
  List<OverviewDailyTrendPoint> sevenDayTrend(
    FinanceModuleState state, {
    CalendarDate? today,
  }) {
    final effectiveToday = today ?? CalendarDate.today();
    final todayIso = effectiveToday.toIsoString();
    final cached = _sevenDayTrend;
    if (cached != null &&
        _sevenDayTodayIso == todayIso &&
        _sevenDayKey != null &&
        _sevenDayKey!.matches(state)) {
      return cached;
    }

    _sevenDayTrendComputeCount += 1;
    final points = <OverviewDailyTrendPoint>[
      for (var offset = 6; offset >= 0; offset--)
        () {
          final day = effectiveToday.subtractDays(offset);
          final pnl = state.occurrencePnlForRange(day, day);
          return (
            date: day,
            incomeCents: math.max(0, pnl.incomeCents),
            expenseCents: math.max(0, pnl.expenseCents),
          );
        }(),
    ];
    _sevenDayKey = _PnlDataKey.fromState(state);
    _sevenDayTodayIso = todayIso;
    _sevenDayTrend = List<OverviewDailyTrendPoint>.unmodifiable(points);
    return _sevenDayTrend!;
  }

  /// Returns memoized period comparison, canonical category spend, and trend
  /// buckets for [mode] on [today].
  FinanceOverviewPeriodSnapshot periodSnapshot(
    FinanceModuleState state, {
    required ReportPeriodMode mode,
    CalendarDate? today,
  }) {
    final normalizedMode = normalizeOverviewPeriodMode(mode);
    final effectiveToday = today ?? CalendarDate.today();
    final todayIso = effectiveToday.toIsoString();

    if (_periodCacheTodayIso != todayIso ||
        _periodKey == null ||
        !_periodKey!.matches(state)) {
      _periodKey = _PeriodDataKey.fromState(state);
      _periodCacheTodayIso = todayIso;
      _periodSnapshots.clear();
    }

    final cached = _periodSnapshots[normalizedMode];
    if (cached != null) return cached;

    _periodSnapshotComputeCount += 1;
    final period = DoubleEntryEngine.resolveReportPeriodWithComparison(
      mode: normalizedMode,
      todayIso: todayIso,
    );
    final comparison = DoubleEntryEngine.calculatePeriodComparisonReport(
      period: period,
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      debts: state.debts,
      allocations: state.settlementAllocations,
    );
    final categorySpend = DoubleEntryEngine.calculateCanonicalCategorySpend(
      entries: state.journalEntries,
      postings: state.postings,
      accounts: state.accounts,
      categories: state.categories,
      debts: state.debts,
      allocations: state.settlementAllocations,
      startDateIso: period.currentStart,
      endDateIso: period.currentEnd,
    );
    final buckets = buildOverviewTrendBuckets(state: state, period: period);

    final snapshot = FinanceOverviewPeriodSnapshot(
      period: period,
      comparison: comparison,
      categorySpend: categorySpend,
      buckets: buckets,
    );
    _periodSnapshots[normalizedMode] = snapshot;
    return snapshot;
  }

  /// Returns the full memoized snapshot backing `FinanceOverviewTab`.
  FinanceOverviewSnapshot overviewSnapshot(
    FinanceModuleState state, {
    CalendarDate? today,
  }) {
    final effectiveToday = today ?? CalendarDate.today();
    final todayIso = effectiveToday.toIsoString();
    final recon = reconciliation(state);
    final presented = presentedTransactions(state);
    final monthSnap = periodSnapshot(
      state,
      mode: ReportPeriodMode.thisMonth,
      today: effectiveToday,
    );
    final trendPoints = sevenDayTrend(state, today: effectiveToday);
    final hasTrendActivity = trendPoints.any(
      (p) => p.incomeCents > 0 || p.expenseCents > 0,
    );
    final recentActivity =
        presented.activeEtbSorted.take(4).toList(growable: false);
    final todayEntryCount = presented.activeEtbSorted
        .where((vm) => vm.occurrenceDate == todayIso)
        .length;

    return FinanceOverviewSnapshot(
      today: effectiveToday,
      todayIso: todayIso,
      reconciliation: recon,
      presented: presented,
      monthSnapshot: monthSnap,
      sevenDayTrend: trendPoints,
      hasTrendActivity: hasTrendActivity,
      recentActivity: recentActivity,
      todayEntryCount: todayEntryCount,
    );
  }
}
