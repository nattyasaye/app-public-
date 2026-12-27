import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/date/shared_date.dart';
import '../../domain/finance/double_entry_engine.dart';
import '../../domain/finance/finance_models.dart';
import '../../domain/finance/finance_reconciliation.dart';
import '../../domain/finance/finance_sms_models.dart';
import '../../domain/finance/recurring_engine.dart';
import '../../domain/finance/unified_transaction_presenter.dart';
import 'finance_state.dart';

/// Supported persistent period modes for Finance Overview insight sheets.
const List<ReportPeriodMode> kSupportedOverviewPeriodModes = <ReportPeriodMode>[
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

  bool get hasActivity => incomeCents != 0 || expenseCents != 0;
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
          incomeCents: pnl.incomeCents,
          expenseCents: pnl.expenseCents,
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
          incomeCents: pnl.incomeCents,
          expenseCents: pnl.expenseCents,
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
        incomeCents: pnl.incomeCents,
        expenseCents: pnl.expenseCents,
        netCents: pnl.netCashflowCents,
      ),
    );
    cursor = bucketEnd.addDays(1);
  }
  return buckets;
}

/// A single eligible account entry paired with its authoritative ledger balance.
@immutable
class OverviewAccountSnapshotItem {
  final AccountModel account;
  final int balanceCents;
  final bool isEtb;
  final String currencyCode;

  const OverviewAccountSnapshotItem({
    required this.account,
    required this.balanceCents,
    required this.isEtb,
    required this.currencyCode,
  });
}

/// Authoritative, currency-isolated account snapshot for Finance Overview.
///
/// Active verified ETB accounts are separated from active non-ETB accounts so
/// foreign-currency balances keep their currency identity and are never summed
/// into ETB totals. Archived and system control accounts are excluded.
@immutable
class FinanceOverviewAccountsSnapshot {
  final List<OverviewAccountSnapshotItem> etbAccounts;
  final List<OverviewAccountSnapshotItem> foreignCurrencyAccounts;

  const FinanceOverviewAccountsSnapshot({
    required this.etbAccounts,
    required this.foreignCurrencyAccounts,
  });

  static const FinanceOverviewAccountsSnapshot empty =
      FinanceOverviewAccountsSnapshot(
    etbAccounts: <OverviewAccountSnapshotItem>[],
    foreignCurrencyAccounts: <OverviewAccountSnapshotItem>[],
  );
}

/// Builds a deduplicated, authoritative account-balance snapshot using
/// [DoubleEntryEngine.calculateAccountBalance] and precomputed voided entry IDs.
FinanceOverviewAccountsSnapshot buildOverviewAccountsSnapshot(
  FinanceModuleState state,
) {
  final voidedIds = <String>{
    for (final e in state.journalEntries)
      if (e.isVoided) e.id,
  };
  final seenEtbIds = <String>{};
  final seenForeignIds = <String>{};
  final etbItems = <OverviewAccountSnapshotItem>[];
  final foreignItems = <OverviewAccountSnapshotItem>[];

  for (final account in state.accounts) {
    if (account.isArchived || account.isSystem) continue;
    final balanceCents = DoubleEntryEngine.calculateAccountBalance(
      account: account,
      postings: state.postings,
      voidedEntryIds: voidedIds,
    );
    if (DoubleEntryEngine.isActiveVerifiedEtbAccount(account)) {
      if (!seenEtbIds.add(account.id)) continue;
      etbItems.add(
        OverviewAccountSnapshotItem(
          account: account,
          balanceCents: balanceCents,
          isEtb: true,
          currencyCode: 'ETB',
        ),
      );
    } else if (!DoubleEntryEngine.isEtb(account.currencyCode)) {
      if (!seenForeignIds.add(account.id)) continue;
      final normalizedCurrency =
          DoubleEntryEngine.normalizeCurrencyCode(account.currencyCode);
      foreignItems.add(
        OverviewAccountSnapshotItem(
          account: account,
          balanceCents: balanceCents,
          isEtb: false,
          currencyCode:
              normalizedCurrency.isEmpty ? 'UNVERIFIED' : normalizedCurrency,
        ),
      );
    }
  }

  return FinanceOverviewAccountsSnapshot(
    etbAccounts: List<OverviewAccountSnapshotItem>.unmodifiable(etbItems),
    foreignCurrencyAccounts:
        List<OverviewAccountSnapshotItem>.unmodifiable(foreignItems),
  );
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

/// A single unpaid ETB outflow obligation (materialized commitment or
/// unmaterialized recurring rule occurrence) for the Overview Upcoming & Due
/// Soon section.
@immutable
class OverviewUpcomingObligation {
  final String id;
  final String title;
  final CalendarDate dueDate;
  final int amountCents;
  final bool isOverdue;
  final bool isPartial;
  final bool isRecurring;
  final bool isMaterialized;
  final String? commitmentId;

  const OverviewUpcomingObligation({
    required this.id,
    required this.title,
    required this.dueDate,
    required this.amountCents,
    required this.isOverdue,
    required this.isPartial,
    required this.isRecurring,
    required this.isMaterialized,
    this.commitmentId,
  });
}

/// Bounded Upcoming & Due Soon summary retaining the full qualifying count.
@immutable
class OverviewUpcomingSummary {
  final List<OverviewUpcomingObligation> items;
  final int totalCount;

  const OverviewUpcomingSummary({
    required this.items,
    required this.totalCount,
  });

  static const OverviewUpcomingSummary empty = OverviewUpcomingSummary(
    items: <OverviewUpcomingObligation>[],
    totalCount: 0,
  );
}

/// Builds the sorted, deduplicated list of unpaid ETB outflow obligations due
/// on or before [horizonEnd] (defaulting to
/// `state.effectivePlanningPeriodEnd`), capped at [maxItems].
///
/// Reuses `state.pendingOutflowCommitments`,
/// `DoubleEntryEngine.resolveCommitmentCurrencyStatus`, and
/// `RecurringEngine.collectDueOccurrences`. Authoritative deduplication follows
/// `DriftFinanceRepository.processDueRecurringRules`:
/// - materialized commitment ID `'com-rec-<ruleId>-<dueDateIso>'`
/// - materialized commitment `recurringRuleId` + `dueDate`
/// - recurring journal entry `legacySourceTxId == 'rec:<ruleId>:<dueDateIso>'`
OverviewUpcomingSummary buildOverviewUpcomingObligations({
  required FinanceModuleState state,
  required CalendarDate today,
  CalendarDate? horizonEnd,
  int maxItems = 3,
}) {
  final effectiveHorizon = horizonEnd ?? state.effectivePlanningPeriodEnd;
  final accountById = <String, AccountModel>{
    for (final a in state.accounts) a.id: a,
  };
  final debtById = <String, DebtModel>{
    for (final d in state.debts) d.id: d,
  };
  final entryById = <String, JournalEntryModel>{
    for (final e in state.journalEntries) e.id: e,
  };
  final ruleById = <String, RecurringRuleModel>{
    for (final r in state.recurringRules) r.id: r,
  };
  final settlementsByCommitmentId = <String, List<CommitmentSettlementModel>>{};
  for (final s in state.commitmentSettlements) {
    settlementsByCommitmentId.putIfAbsent(s.commitmentId, () => []).add(s);
  }
  final classificationsByEntryId = DoubleEntryEngine.classifyAllEntries(
    accounts: state.accounts,
    entries: state.journalEntries,
    postings: state.postings,
    debts: state.debts,
    allocations: state.settlementAllocations,
  );

  // Authoritative deduplication sets across ALL commitments (including paid,
  // partial, unpaid, and legacy unverified paid) and all recurring-origin
  // entries (including voided, matching processDueRecurringRules).
  final materializedCommitmentIds = <String>{};
  final materializedRuleDateKeys = <String>{};
  for (final c in state.commitments) {
    materializedCommitmentIds.add(c.id);
    final ruleId = c.recurringRuleId?.trim();
    if (ruleId != null && ruleId.isNotEmpty) {
      materializedRuleDateKeys.add('$ruleId:${c.dueDate.toIsoString()}');
    }
  }
  final postedRecurringSourceKeys = <String>{
    for (final e in state.journalEntries)
      if (e.legacySourceTxId != null && e.legacySourceTxId!.startsWith('rec:'))
        e.legacySourceTxId!,
  };

  final obligations = <OverviewUpcomingObligation>[];

  for (final c in state.pendingOutflowCommitments) {
    final remaining = c.remainingCents;
    if (remaining <= 0) continue;
    if (c.dueDate > effectiveHorizon) continue;

    final linkedDebtId = c.linkedDebtId?.trim();
    if (linkedDebtId != null && linkedDebtId.isNotEmpty) {
      final debt = debtById[linkedDebtId];
      if (debt == null || debt.status != DebtStatus.active) continue;
    }

    final res = DoubleEntryEngine.resolveCommitmentCurrencyStatus(
      commitment: c,
      accountById: accountById,
      debtById: debtById,
      entryById: entryById,
      classificationsByEntryId: classificationsByEntryId,
      ruleById: ruleById,
      settlementsByCommitmentId: settlementsByCommitmentId,
    );
    if (!res.isEligibleEtb) continue;

    final ruleId = c.recurringRuleId?.trim();
    obligations.add(
      OverviewUpcomingObligation(
        id: c.id,
        title: c.title,
        dueDate: c.dueDate,
        amountCents: remaining,
        isOverdue: c.dueDate < today,
        isPartial: c.status == CommitmentStatus.partial,
        isRecurring: ruleId != null && ruleId.isNotEmpty,
        isMaterialized: true,
        commitmentId: c.id,
      ),
    );
  }

  for (final rule in state.activeRecurringRules) {
    if (rule.ruleType != RecurringRuleType.commitment &&
        rule.ruleType != RecurringRuleType.expense) {
      continue;
    }
    if (rule.amountCents <= 0) continue;

    final linkedDebtId = rule.linkedDebtId?.trim();
    final accountId = rule.accountId?.trim();
    final bool isEligibleEtb;
    if (linkedDebtId != null && linkedDebtId.isNotEmpty) {
      final debt = debtById[linkedDebtId];
      isEligibleEtb = debt != null &&
          debt.status == DebtStatus.active &&
          DoubleEntryEngine.isDebtEligibleEtb(
            debt,
            entryById: entryById,
            classifications: classificationsByEntryId,
          );
    } else if (accountId != null && accountId.isNotEmpty) {
      final acc = accountById[accountId];
      isEligibleEtb =
          acc != null && DoubleEntryEngine.isActiveVerifiedEtbAccount(acc);
    } else {
      // Unlinked recurring rule cannot assume ETB under Stage 2.2 isolation.
      isEligibleEtb = false;
    }
    if (!isEligibleEtb) continue;

    final dueDates = RecurringEngine.collectDueOccurrences(
      rule: rule,
      asOfDate: effectiveHorizon,
    );
    for (final occDate in dueDates) {
      final occIso = occDate.toIsoString();
      final commitmentId = 'com-rec-${rule.id}-$occIso';
      if (materializedCommitmentIds.contains(commitmentId)) continue;
      if (materializedRuleDateKeys.contains('${rule.id}:$occIso')) continue;
      if (postedRecurringSourceKeys.contains('rec:${rule.id}:$occIso')) {
        continue;
      }

      obligations.add(
        OverviewUpcomingObligation(
          id: commitmentId,
          title: rule.title,
          dueDate: occDate,
          amountCents: rule.amountCents,
          isOverdue: occDate < today,
          isPartial: false,
          isRecurring: true,
          isMaterialized: false,
        ),
      );
    }
  }

  obligations.sort((a, b) {
    if (a.isOverdue != b.isOverdue) return a.isOverdue ? -1 : 1;
    final dateCmp = a.dueDate.jdn.compareTo(b.dueDate.jdn);
    if (dateCmp != 0) return dateCmp;
    final amountCmp = b.amountCents.compareTo(a.amountCents);
    if (amountCmp != 0) return amountCmp;
    final titleCmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    if (titleCmp != 0) return titleCmp;
    return a.id.compareTo(b.id);
  });

  if (obligations.isEmpty) return OverviewUpcomingSummary.empty;
  final capped = maxItems <= 0
      ? const <OverviewUpcomingObligation>[]
      : obligations.take(maxItems).toList(growable: false);
  return OverviewUpcomingSummary(
    items: List<OverviewUpcomingObligation>.unmodifiable(capped),
    totalCount: obligations.length,
  );
}

/// Per-category monthly budget status derived from canonical category spend.
@immutable
class OverviewBudgetCategoryItem {
  final String budgetId;
  final String categoryId;
  final String rawCategoryId;
  final String monthIso;
  final int limitCents;
  final int spentCents;
  final int remainingCents;
  final bool hasPositiveLimit;
  final bool isOverBudget;
  final double? utilizationRatio;
  final int? utilizationPercent;

  const OverviewBudgetCategoryItem({
    required this.budgetId,
    required this.categoryId,
    required this.rawCategoryId,
    required this.monthIso,
    required this.limitCents,
    required this.spentCents,
    required this.remainingCents,
    required this.hasPositiveLimit,
    required this.isOverBudget,
    this.utilizationRatio,
    this.utilizationPercent,
  });
}

/// Aggregated monthly budget summary for the Overview Spending & Budget card.
///
/// Monthly budgets strictly apply to [ReportPeriodMode.thisMonth]. Zero or
/// negative budget limits never fabricate utilization percentages, and
/// descendant categories whose ancestor also has a positive budget in the same
/// month are excluded from aggregate totals to prevent double counting.
@immutable
class OverviewBudgetSummary {
  final String? monthIso;
  final bool isApplicablePeriod;
  final int totalLimitCents;
  final int totalSpentCents;
  final int remainingCents;
  final bool hasApplicableBudget;
  final bool hasPositiveBudget;
  final bool isOverBudget;
  final double? utilizationRatio;
  final int? utilizationPercent;
  final Map<String, OverviewBudgetCategoryItem> byCategoryId;
  final Set<String> zeroLimitCategoryIds;

  const OverviewBudgetSummary({
    required this.monthIso,
    required this.isApplicablePeriod,
    required this.totalLimitCents,
    required this.totalSpentCents,
    required this.remainingCents,
    required this.hasApplicableBudget,
    required this.hasPositiveBudget,
    required this.isOverBudget,
    this.utilizationRatio,
    this.utilizationPercent,
    required this.byCategoryId,
    required this.zeroLimitCategoryIds,
  });

  static const OverviewBudgetSummary none = OverviewBudgetSummary(
    monthIso: null,
    isApplicablePeriod: false,
    totalLimitCents: 0,
    totalSpentCents: 0,
    remainingCents: 0,
    hasApplicableBudget: false,
    hasPositiveBudget: false,
    isOverBudget: false,
    byCategoryId: <String, OverviewBudgetCategoryItem>{},
    zeroLimitCategoryIds: <String>{},
  );
}

String _resolveCanonicalCategoryIdForBudget(
  List<TransactionCategoryModel> categories,
  String rawCategoryId,
) {
  final matched = DoubleEntryEngine.findCategoryByIdOrAlias(
    categories,
    rawCategoryId,
  );
  return matched?.id ??
      DoubleEntryEngine.resolveCanonicalCategoryId(rawCategoryId);
}

/// Builds the Overview monthly budget summary aligned strictly to
/// [periodSnapshot]. Reuses `periodSnapshot.categorySpend` directly so spend
/// is never recomputed and always matches the Spending Breakdown section.
OverviewBudgetSummary buildOverviewBudgetSummary({
  required FinanceModuleState state,
  required FinanceOverviewPeriodSnapshot periodSnapshot,
  required CalendarDate today,
}) {
  if (periodSnapshot.period.mode != ReportPeriodMode.thisMonth) {
    return OverviewBudgetSummary.none;
  }

  final currentStart = periodSnapshot.period.currentStart;
  final monthIso = currentStart.length >= 7
      ? currentStart.substring(0, 7)
      : '${today.year.toString().padLeft(4, '0')}-'
          '${today.month.toString().padLeft(2, '0')}';

  final matching = state.budgets
      .where((b) => b.monthIso == monthIso)
      .toList(growable: false);
  if (matching.isEmpty) {
    return OverviewBudgetSummary(
      monthIso: monthIso,
      isApplicablePeriod: true,
      totalLimitCents: 0,
      totalSpentCents: 0,
      remainingCents: 0,
      hasApplicableBudget: false,
      hasPositiveBudget: false,
      isOverBudget: false,
      byCategoryId: const <String, OverviewBudgetCategoryItem>{},
      zeroLimitCategoryIds: const <String>{},
    );
  }

  final spendReport = periodSnapshot.categorySpend;
  final byCategoryId = <String, OverviewBudgetCategoryItem>{};
  final latestUpdatedByCatId = <String, DateTime>{};
  final zeroLimitIds = <String>{};

  for (final budget in matching) {
    final canonicalId = _resolveCanonicalCategoryIdForBudget(
      state.categories,
      budget.categoryId,
    );
    final prevUpdated = latestUpdatedByCatId[canonicalId];
    if (prevUpdated != null && budget.updatedAt.isBefore(prevUpdated)) {
      continue;
    }

    final spentCents = DoubleEntryEngine.getCanonicalBudgetSpentCents(
      spendReport,
      budget.categoryId,
      state.categories,
    );
    final hasPositive = budget.limitCents > 0;
    final ratio = hasPositive ? spentCents / budget.limitCents : null;
    final percent =
        hasPositive ? ((spentCents / budget.limitCents) * 100).round() : null;

    byCategoryId[canonicalId] = OverviewBudgetCategoryItem(
      budgetId: budget.id,
      categoryId: canonicalId,
      rawCategoryId: budget.categoryId,
      monthIso: budget.monthIso,
      limitCents: budget.limitCents,
      spentCents: spentCents,
      remainingCents: budget.limitCents - spentCents,
      hasPositiveLimit: hasPositive,
      isOverBudget: hasPositive && spentCents > budget.limitCents,
      utilizationRatio: ratio,
      utilizationPercent: percent,
    );
    latestUpdatedByCatId[canonicalId] = budget.updatedAt;
    if (hasPositive) {
      zeroLimitIds.remove(canonicalId);
    } else {
      zeroLimitIds.add(canonicalId);
    }
  }

  final positiveIds = <String>{
    for (final entry in byCategoryId.entries)
      if (entry.value.hasPositiveLimit) entry.key,
  };

  bool hasBudgetedAncestor(String categoryId) {
    final visited = <String>{categoryId};
    String? currentId = categoryId;
    while (currentId != null && currentId.isNotEmpty) {
      final cat = DoubleEntryEngine.findCategoryByIdOrAlias(
        state.categories,
        currentId,
      );
      final rawParent = cat?.parentId?.trim();
      if (rawParent == null || rawParent.isEmpty) {
        return false;
      }
      final parentCanonicalId = _resolveCanonicalCategoryIdForBudget(
        state.categories,
        rawParent,
      );
      if (!visited.add(parentCanonicalId)) {
        return false;
      }
      if (positiveIds.contains(parentCanonicalId)) {
        return true;
      }
      currentId = parentCanonicalId;
    }
    return false;
  }

  var totalLimitCents = 0;
  var totalSpentCents = 0;
  for (final id in positiveIds) {
    if (hasBudgetedAncestor(id)) continue;
    final item = byCategoryId[id]!;
    totalLimitCents += item.limitCents;
    totalSpentCents += item.spentCents;
  }

  final hasPositiveBudget = totalLimitCents > 0;
  final totalRatio =
      hasPositiveBudget ? totalSpentCents / totalLimitCents : null;
  final totalPercent = hasPositiveBudget
      ? ((totalSpentCents / totalLimitCents) * 100).round()
      : null;

  return OverviewBudgetSummary(
    monthIso: monthIso,
    isApplicablePeriod: true,
    totalLimitCents: totalLimitCents,
    totalSpentCents: totalSpentCents,
    remainingCents: totalLimitCents - totalSpentCents,
    hasApplicableBudget: byCategoryId.isNotEmpty,
    hasPositiveBudget: hasPositiveBudget,
    isOverBudget: hasPositiveBudget && totalSpentCents > totalLimitCents,
    utilizationRatio: totalRatio,
    utilizationPercent: totalPercent,
    byCategoryId: Map<String, OverviewBudgetCategoryItem>.unmodifiable(
      byCategoryId,
    ),
    zeroLimitCategoryIds: Set<String>.unmodifiable(zeroLimitIds),
  );
}

/// Identity-based memoization key covering all dependencies of
/// [buildOverviewBudgetSummary].
class _BudgetDataKey {
  final List<BudgetModel> budgets;
  final List<TransactionCategoryModel> categories;
  final CanonicalCategorySpendReport categorySpend;
  final ReportPeriodMode mode;
  final String periodStart;
  final String periodEnd;

  const _BudgetDataKey({
    required this.budgets,
    required this.categories,
    required this.categorySpend,
    required this.mode,
    required this.periodStart,
    required this.periodEnd,
  });

  factory _BudgetDataKey.fromInputs({
    required FinanceModuleState state,
    required FinanceOverviewPeriodSnapshot periodSnapshot,
  }) {
    return _BudgetDataKey(
      budgets: state.budgets,
      categories: state.categories,
      categorySpend: periodSnapshot.categorySpend,
      mode: periodSnapshot.period.mode,
      periodStart: periodSnapshot.period.currentStart,
      periodEnd: periodSnapshot.period.currentEnd,
    );
  }

  bool matches({
    required FinanceModuleState state,
    required FinanceOverviewPeriodSnapshot periodSnapshot,
  }) {
    return mode == periodSnapshot.period.mode &&
        periodStart == periodSnapshot.period.currentStart &&
        periodEnd == periodSnapshot.period.currentEnd &&
        identical(budgets, state.budgets) &&
        identical(categories, state.categories) &&
        identical(categorySpend, periodSnapshot.categorySpend);
  }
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

/// Identity-based memoization key covering the exact inputs read by
/// [buildOverviewUpcomingObligations].
class _UpcomingDataKey {
  final List<AccountModel> accounts;
  final List<JournalEntryModel> journalEntries;
  final List<PostingModel> postings;
  final List<DebtModel> debts;
  final List<SettlementAllocationModel> settlementAllocations;
  final List<CommitmentModel> commitments;
  final List<RecurringRuleModel> recurringRules;
  final List<CommitmentSettlementModel> commitmentSettlements;
  final String todayIso;
  final String horizonIso;

  const _UpcomingDataKey({
    required this.accounts,
    required this.journalEntries,
    required this.postings,
    required this.debts,
    required this.settlementAllocations,
    required this.commitments,
    required this.recurringRules,
    required this.commitmentSettlements,
    required this.todayIso,
    required this.horizonIso,
  });

  factory _UpcomingDataKey.fromState(
    FinanceModuleState state, {
    required String todayIso,
    required String horizonIso,
  }) {
    return _UpcomingDataKey(
      accounts: state.accounts,
      journalEntries: state.journalEntries,
      postings: state.postings,
      debts: state.debts,
      settlementAllocations: state.settlementAllocations,
      commitments: state.commitments,
      recurringRules: state.recurringRules,
      commitmentSettlements: state.commitmentSettlements,
      todayIso: todayIso,
      horizonIso: horizonIso,
    );
  }

  bool matches(
    FinanceModuleState state, {
    required String todayIso,
    required String horizonIso,
  }) {
    return this.todayIso == todayIso &&
        this.horizonIso == horizonIso &&
        identical(accounts, state.accounts) &&
        identical(journalEntries, state.journalEntries) &&
        identical(postings, state.postings) &&
        identical(debts, state.debts) &&
        identical(settlementAllocations, state.settlementAllocations) &&
        identical(commitments, state.commitments) &&
        identical(recurringRules, state.recurringRules) &&
        identical(commitmentSettlements, state.commitmentSettlements);
  }
}

/// Identity-based memoization key covering the exact collections read by
/// [buildOverviewAccountsSnapshot].
class _AccountsSnapshotDataKey {
  final List<AccountModel> accounts;
  final List<JournalEntryModel> journalEntries;
  final List<PostingModel> postings;

  const _AccountsSnapshotDataKey({
    required this.accounts,
    required this.journalEntries,
    required this.postings,
  });

  factory _AccountsSnapshotDataKey.fromState(FinanceModuleState state) {
    return _AccountsSnapshotDataKey(
      accounts: state.accounts,
      journalEntries: state.journalEntries,
      postings: state.postings,
    );
  }

  bool matches(FinanceModuleState state) {
    return identical(accounts, state.accounts) &&
        identical(journalEntries, state.journalEntries) &&
        identical(postings, state.postings);
  }
}

/// Cached ledger-wide Overview summary stats depending strictly on [_PnlDataKey].
@immutable
class FinanceOverviewLedgerStats {
  final int netFinancialPositionCents;
  final int totalPayablesCents;
  final int legacyNonEtbEntryCount;

  const FinanceOverviewLedgerStats({
    required this.netFinancialPositionCents,
    required this.totalPayablesCents,
    required this.legacyNonEtbEntryCount,
  });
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
  _UpcomingDataKey? _upcomingKey;
  OverviewUpcomingSummary? _upcomingSummary;
  _BudgetDataKey? _budgetKey;
  OverviewBudgetSummary? _budgetSummary;
  _AccountsSnapshotDataKey? _accountsSnapshotKey;
  FinanceOverviewAccountsSnapshot? _accountsSnapshot;
  _PnlDataKey? _ledgerStatsKey;
  FinanceOverviewLedgerStats? _ledgerStats;
  _ReconciliationDataKey? _pendingSmsCountKey;
  int? _pendingSmsCount;

  int _presentAllComputeCount = 0;
  int _reconciliationComputeCount = 0;
  int _periodSnapshotComputeCount = 0;
  int _sevenDayTrendComputeCount = 0;
  int _budgetSummaryComputeCount = 0;
  int _accountsSnapshotComputeCount = 0;
  int _upcomingObligationsComputeCount = 0;
  int _ledgerStatsComputeCount = 0;
  int _pendingSmsCountComputeCount = 0;

  @visibleForTesting
  int get presentAllComputeCount => _presentAllComputeCount;

  @visibleForTesting
  int get reconciliationComputeCount => _reconciliationComputeCount;

  @visibleForTesting
  int get periodSnapshotComputeCount => _periodSnapshotComputeCount;

  @visibleForTesting
  int get sevenDayTrendComputeCount => _sevenDayTrendComputeCount;

  @visibleForTesting
  int get budgetSummaryComputeCount => _budgetSummaryComputeCount;

  @visibleForTesting
  int get accountsSnapshotComputeCount => _accountsSnapshotComputeCount;

  @visibleForTesting
  int get upcomingObligationsComputeCount => _upcomingObligationsComputeCount;

  @visibleForTesting
  int get ledgerStatsComputeCount => _ledgerStatsComputeCount;

  @visibleForTesting
  int get pendingSmsCountComputeCount => _pendingSmsCountComputeCount;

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
    _upcomingKey = null;
    _upcomingSummary = null;
    _budgetKey = null;
    _budgetSummary = null;
    _accountsSnapshotKey = null;
    _accountsSnapshot = null;
    _ledgerStatsKey = null;
    _ledgerStats = null;
    _pendingSmsCountKey = null;
    _pendingSmsCount = null;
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
    final seenEntryIds = <String>{};
    final activeEtb = allVms
        .where(
          (vm) =>
              vm.isEtb &&
              !vm.isVoided &&
              !vm.isSuperseded &&
              seenEntryIds.add(vm.entryId),
        )
        .toList(growable: false)
      ..sort((a, b) {
        final dateCmp = b.occurrenceDate.compareTo(a.occurrenceDate);
        if (dateCmp != 0) return dateCmp;
        final createdCmp = b.createdAt.compareTo(a.createdAt);
        if (createdCmp != 0) return createdCmp;
        return b.entryId.compareTo(a.entryId);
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
  ///
  /// Does not eagerly compute the legacy [sevenDayTrend] series; callers that
  /// still need trailing 7-day points should invoke [sevenDayTrend] directly.
  FinanceOverviewSnapshot overviewSnapshot(
    FinanceModuleState state, {
    CalendarDate? today,
    ReportPeriodMode periodMode = ReportPeriodMode.thisMonth,
  }) {
    final effectiveToday = today ?? CalendarDate.today();
    final todayIso = effectiveToday.toIsoString();
    final recon = reconciliation(state);
    final presented = presentedTransactions(state);
    final monthSnap = periodSnapshot(
      state,
      mode: periodMode,
      today: effectiveToday,
    );
    final hasTrendActivity = monthSnap.buckets.any((b) => b.hasActivity);
    final recentActivity =
        presented.activeEtbSorted.take(5).toList(growable: false);
    final todayEntryCount = presented.activeEtbSorted
        .where((vm) => vm.occurrenceDate == todayIso)
        .length;

    return FinanceOverviewSnapshot(
      today: effectiveToday,
      todayIso: todayIso,
      reconciliation: recon,
      presented: presented,
      monthSnapshot: monthSnap,
      sevenDayTrend: const <OverviewDailyTrendPoint>[],
      hasTrendActivity: hasTrendActivity,
      recentActivity: recentActivity,
      todayEntryCount: todayEntryCount,
    );
  }

  /// Returns memoized Upcoming & Due Soon ETB outflow obligations for [state]
  /// scoped strictly to [today] and `state.effectivePlanningPeriodEnd`.
  OverviewUpcomingSummary upcomingObligations(
    FinanceModuleState state, {
    CalendarDate? today,
  }) {
    final effectiveToday = today ?? CalendarDate.today();
    final todayIso = effectiveToday.toIsoString();
    final horizonEnd = state.effectivePlanningPeriodEnd;
    final horizonIso = horizonEnd.toIsoString();

    final cached = _upcomingSummary;
    if (cached != null &&
        _upcomingKey != null &&
        _upcomingKey!.matches(
          state,
          todayIso: todayIso,
          horizonIso: horizonIso,
        )) {
      return cached;
    }

    _upcomingObligationsComputeCount += 1;
    final summary = buildOverviewUpcomingObligations(
      state: state,
      today: effectiveToday,
      horizonEnd: horizonEnd,
    );
    _upcomingKey = _UpcomingDataKey.fromState(
      state,
      todayIso: todayIso,
      horizonIso: horizonIso,
    );
    _upcomingSummary = summary;
    return summary;
  }

  /// Returns memoized monthly budget status aligned to [periodSnapshot].
  OverviewBudgetSummary monthlyBudgetSummary(
    FinanceModuleState state, {
    required FinanceOverviewPeriodSnapshot periodSnapshot,
    CalendarDate? today,
  }) {
    final effectiveToday = today ?? CalendarDate.today();
    final cached = _budgetSummary;
    if (cached != null &&
        _budgetKey != null &&
        _budgetKey!.matches(
          state: state,
          periodSnapshot: periodSnapshot,
        )) {
      return cached;
    }

    _budgetSummaryComputeCount += 1;
    final summary = buildOverviewBudgetSummary(
      state: state,
      periodSnapshot: periodSnapshot,
      today: effectiveToday,
    );
    _budgetKey = _BudgetDataKey.fromInputs(
      state: state,
      periodSnapshot: periodSnapshot,
    );
    _budgetSummary = summary;
    return summary;
  }

  /// Returns memoized current-balance accounts snapshot isolated by currency.
  FinanceOverviewAccountsSnapshot accountsSnapshot(FinanceModuleState state) {
    final cached = _accountsSnapshot;
    if (cached != null &&
        _accountsSnapshotKey != null &&
        _accountsSnapshotKey!.matches(state)) {
      return cached;
    }

    _accountsSnapshotComputeCount += 1;
    final snapshot = buildOverviewAccountsSnapshot(state);
    _accountsSnapshotKey = _AccountsSnapshotDataKey.fromState(state);
    _accountsSnapshot = snapshot;
    return snapshot;
  }

  /// Returns memoized ledger-wide Overview stats (`netFinancialPositionCents`,
  /// `totalPayablesCents`, `legacyNonEtbEntryCount`) keyed strictly on
  /// [_PnlDataKey] so unrelated UI, period-mode, horizon, or SMS draft updates
  /// never re-scan journal entries.
  FinanceOverviewLedgerStats ledgerStats(FinanceModuleState state) {
    final cached = _ledgerStats;
    if (cached != null &&
        _ledgerStatsKey != null &&
        _ledgerStatsKey!.matches(state)) {
      return cached;
    }

    _ledgerStatsComputeCount += 1;
    final stats = FinanceOverviewLedgerStats(
      netFinancialPositionCents: state.netFinancialPositionCents,
      totalPayablesCents: state.totalPayablesCents,
      legacyNonEtbEntryCount: state.legacyNonEtbEntryCount,
    );
    _ledgerStatsKey = _PnlDataKey.fromState(state);
    _ledgerStats = stats;
    return stats;
  }

  /// Returns memoized actionable pending SMS review count keyed strictly on
  /// [_ReconciliationDataKey] (`accounts`, `journalEntries`, `postings`,
  /// `smsDrafts`).
  int pendingSmsDraftCount(FinanceModuleState state) {
    final cached = _pendingSmsCount;
    if (cached != null &&
        _pendingSmsCountKey != null &&
        _pendingSmsCountKey!.matches(state)) {
      return cached;
    }

    _pendingSmsCountComputeCount += 1;
    final count = state.pendingSmsDraftCount;
    _pendingSmsCountKey = _ReconciliationDataKey.fromState(state);
    _pendingSmsCount = count;
    return count;
  }
}
