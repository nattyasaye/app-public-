import 'dart:math' as math;

import '../../core/date/shared_date.dart';
import '../calendar/calendar_view_helpers.dart';
import 'double_entry_engine.dart';
import 'finance_models.dart';
import 'recurring_engine.dart';

/// Primary navigation modes inside Daywell Finance Reports (Stage 2).
enum FinanceReportsTabMode {
  today,
  week,
  month,
}

/// Secondary extended/custom ranges exposed via the Reports `More Ranges` menu.
enum FinanceExtendedRangeMode {
  none,
  last30Days,
  ethiopianYear,
  gregorianYear,
  custom,
}

/// Resolved Ethiopian-first reporting window with fair-comparison metadata.
class FinanceReportPeriod {
  final FinanceReportsTabMode tabMode;
  final FinanceExtendedRangeMode extendedMode;
  final CalendarDate start;
  final CalendarDate end;
  final CalendarDate previousStart;
  final CalendarDate previousEnd;
  final CalendarDate effectiveComparisonEnd;
  final CalendarDate previousComparisonEnd;
  final String primaryLabel;
  final String secondaryLabel;
  final String baselineLabel;
  final int daysInCurrent;
  final int daysInPrevious;
  final int elapsedDays;
  final bool isPartialPeriod;
  final bool isPagume;
  final bool baselineIsPagume;
  final bool lengthMismatch;
  final bool isFairTotalComparison;
  final bool canStepNext;
  final String? comparisonNote;
  final int ethYear;
  final int ethMonth;
  final int gregYear;

  const FinanceReportPeriod({
    required this.tabMode,
    required this.extendedMode,
    required this.start,
    required this.end,
    required this.previousStart,
    required this.previousEnd,
    required this.effectiveComparisonEnd,
    required this.previousComparisonEnd,
    required this.primaryLabel,
    required this.secondaryLabel,
    required this.baselineLabel,
    required this.daysInCurrent,
    required this.daysInPrevious,
    required this.elapsedDays,
    required this.isPartialPeriod,
    required this.isPagume,
    required this.baselineIsPagume,
    required this.lengthMismatch,
    required this.isFairTotalComparison,
    required this.canStepNext,
    this.comparisonNote,
    required this.ethYear,
    required this.ethMonth,
    required this.gregYear,
  });

  String get startIso => start.toIsoString();
  String get endIso => end.toIsoString();
  String get previousStartIso => previousStart.toIsoString();
  String get previousEndIso => previousEnd.toIsoString();
  String get effectiveComparisonEndIso => effectiveComparisonEnd.toIsoString();
  String get previousComparisonEndIso => previousComparisonEnd.toIsoString();
  bool get isExtendedRange => extendedMode != FinanceExtendedRangeMode.none;
  int get comparisonDays =>
      effectiveComparisonEnd.differenceInDays(start) + 1;
}

/// Fair, NaN-free comparison metric for one period value versus its baseline.
class FinanceComparisonMetric {
  final int currentCents;
  final int previousCents;
  final int deltaCents;
  final int? currentDailyAvgCents;
  final int? previousDailyAvgCents;
  final int? dailyAvgDeltaCents;
  final double? percentageChange;
  final String? percentageDisplay;
  final bool? isPositiveOutcome;
  final bool isZeroBaseline;
  final bool isFairTotalComparison;
  final bool usedDailyAverage;

  const FinanceComparisonMetric({
    required this.currentCents,
    required this.previousCents,
    required this.deltaCents,
    required this.currentDailyAvgCents,
    required this.previousDailyAvgCents,
    required this.dailyAvgDeltaCents,
    required this.percentageChange,
    required this.percentageDisplay,
    required this.isPositiveOutcome,
    required this.isZeroBaseline,
    required this.isFairTotalComparison,
    required this.usedDailyAverage,
  });
}

/// Occurrence-basis summary (economic date) separating genuine income,
/// genuine spending, fees, interest, refunds, and non-cash-funded expenses.
class FinanceOccurrenceSummary {
  final int incomeCents;
  final int expenseCents;
  final int netCents;
  final int feeCents;
  final int feeCount;
  final int interestIncomeCents;
  final int interestExpenseCents;
  final int refundCents;
  final int receivableFundedExpenseCents;
  final int thirdPartyPaidExpenseCents;
  final int expenseEntryCount;
  final int incomeEntryCount;
  final int totalEntryCount;
  final int? savingsRatePercent;
  final String? largestExpenseEntryId;
  final String? largestExpenseTitle;
  final int largestExpenseCents;
  final bool hasMovementOccurrenceDateDiff;

  const FinanceOccurrenceSummary({
    required this.incomeCents,
    required this.expenseCents,
    required this.netCents,
    required this.feeCents,
    required this.feeCount,
    required this.interestIncomeCents,
    required this.interestExpenseCents,
    required this.refundCents,
    required this.receivableFundedExpenseCents,
    required this.thirdPartyPaidExpenseCents,
    required this.expenseEntryCount,
    required this.incomeEntryCount,
    required this.totalEntryCount,
    required this.savingsRatePercent,
    required this.largestExpenseEntryId,
    required this.largestExpenseTitle,
    required this.largestExpenseCents,
    required this.hasMovementOccurrenceDateDiff,
  });

  int get nonCashFundedExpenseCents =>
      receivableFundedExpenseCents + thirdPartyPaidExpenseCents;
}

/// Decomposed liquid ETB cash movement on [PostingModel.accountMovementDate].
///
/// Internal transfers between liquid accounts are reported strictly as a
/// one-way total so they never inflate headline inflows or outflows.
class FinanceCashMovementSummary {
  final int ordinaryInflowCents;
  final int ordinaryOutflowCents;
  final int refundsReceivedCents;
  final int internalTransferCents;
  final int vaultTransferToVaultCents;
  final int vaultTransferFromVaultCents;
  final int moneyLentCents;
  final int moneyBorrowedCents;
  final int repaymentsCollectedCents;
  final int repaymentsPaidCents;
  final int feesPaidCents;
  final int interestReceivedCents;
  final int interestPaidCents;
  final int netLiquidChangeCents;
  final bool hasDateMismatch;

  const FinanceCashMovementSummary({
    required this.ordinaryInflowCents,
    required this.ordinaryOutflowCents,
    this.refundsReceivedCents = 0,
    required this.internalTransferCents,
    required this.vaultTransferToVaultCents,
    required this.vaultTransferFromVaultCents,
    required this.moneyLentCents,
    required this.moneyBorrowedCents,
    required this.repaymentsCollectedCents,
    required this.repaymentsPaidCents,
    required this.feesPaidCents,
    required this.interestReceivedCents,
    required this.interestPaidCents,
    required this.netLiquidChangeCents,
    required this.hasDateMismatch,
  });

  /// Exact signed sum of all decomposed liquid cash-movement components.
  ///
  /// Internal liquid-to-liquid transfers are neutral (0 net effect) and
  /// excluded from this sum so they never inflate inflows or outflows.
  int get reconciledNetLiquidChangeCents =>
      ordinaryInflowCents +
      refundsReceivedCents +
      interestReceivedCents +
      vaultTransferFromVaultCents +
      moneyBorrowedCents +
      repaymentsCollectedCents -
      ordinaryOutflowCents -
      feesPaidCents -
      interestPaidCents -
      vaultTransferToVaultCents -
      moneyLentCents -
      repaymentsPaidCents;

  int get totalDebtActivityCents =>
      moneyLentCents +
      moneyBorrowedCents +
      repaymentsCollectedCents +
      repaymentsPaidCents;

  bool get hasNonOrdinaryActivity =>
      internalTransferCents > 0 ||
      vaultTransferToVaultCents > 0 ||
      vaultTransferFromVaultCents > 0 ||
      totalDebtActivityCents > 0;
}

/// Fair period comparison bundle pairing current and baseline metrics.
class FinanceFairComparison {
  final FinanceOccurrenceSummary current;
  final FinanceOccurrenceSummary previous;
  final FinanceComparisonMetric income;
  final FinanceComparisonMetric expense;
  final FinanceComparisonMetric net;
  final bool hasBaselineHistory;

  const FinanceFairComparison({
    required this.current,
    required this.previous,
    required this.income,
    required this.expense,
    required this.net,
    required this.hasBaselineHistory,
  });
}

/// Category spending row paired with optional fair previous-period comparison.
class FinanceCategoryComparisonRow {
  final CategorySpendRow row;
  final int previousRollupCents;
  final FinanceComparisonMetric? delta;
  final List<FinanceCategoryComparisonRow> children;

  const FinanceCategoryComparisonRow({
    required this.row,
    required this.previousRollupCents,
    required this.delta,
    required this.children,
  });
}

/// Net-negative category (refunds exceeding spend in the period).
class FinanceRefundCreditCategory {
  final String categoryId;
  final String categoryName;
  final int netCreditCents;

  const FinanceRefundCreditCategory({
    required this.categoryId,
    required this.categoryName,
    required this.netCreditCents,
  });
}

/// Extended category spend summary preserving both tree & net-refund info.
class FinanceCategoryReportBundle {
  final CanonicalCategorySpendReport report;
  final List<FinanceCategoryComparisonRow> comparisonRows;
  final List<FinanceRefundCreditCategory> netRefundCategories;

  const FinanceCategoryReportBundle({
    required this.report,
    required this.comparisonRows,
    required this.netRefundCategories,
  });
}

/// Uncapped Gregorian-month budget row (fixes 100% display clamping).
class FinanceBudgetItemReport {
  final String budgetId;
  final String categoryId;
  final String categoryName;
  final String monthIso;
  final int limitCents;
  final int spentCents;
  final int remainingCents;
  final int rawPercentUsed;
  final double barFraction;
  final bool isOverBudget;
  final bool rolloverEnabled;

  const FinanceBudgetItemReport({
    required this.budgetId,
    required this.categoryId,
    required this.categoryName,
    required this.monthIso,
    required this.limitCents,
    required this.spentCents,
    required this.remainingCents,
    required this.rawPercentUsed,
    required this.barFraction,
    required this.isOverBudget,
    required this.rolloverEnabled,
  });
}

/// One actual Gregorian `YYYY-MM` budget period overlapping an Ethiopian range.
class FinanceBudgetPeriodGroup {
  final String monthIso;
  final String label;
  final CalendarDate start;
  final CalendarDate end;
  final bool isPartialOverlap;
  final int totalLimitCents;
  final int totalSpentCents;
  final int rawPercentUsed;
  final List<FinanceBudgetItemReport> items;

  const FinanceBudgetPeriodGroup({
    required this.monthIso,
    required this.label,
    required this.start,
    required this.end,
    required this.isPartialOverlap,
    required this.totalLimitCents,
    required this.totalSpentCents,
    required this.rawPercentUsed,
    required this.items,
  });
}

/// Median spending baseline from recent equivalent weekdays.
class FinanceTypicalWeekdayResult {
  final bool hasEnoughData;
  final int sampleCount;
  final int medianExpenseCents;
  final String weekdayName;

  const FinanceTypicalWeekdayResult({
    required this.hasEnoughData,
    required this.sampleCount,
    required this.medianExpenseCents,
    required this.weekdayName,
  });
}

/// Trend interval bucket for Reports interactive charts.
class FinanceReportsChartBucket {
  final int index;
  final String label;
  final String shortLabel;
  final CalendarDate start;
  final CalendarDate end;
  final int incomeCents;
  final int expenseCents;
  final int netCents;

  const FinanceReportsChartBucket({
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

/// Deterministic, explainable financial insight categories.
enum FinanceInsightKind {
  pendingSmsDrafts,
  upcomingObligations,
  spendingVsCashGap,
  unusualSpending,
  spendingPace,
  recordedFees,
  largeOneOff,
  topCategory,
  calmPace,
}

/// Semantic visual tone for an insight card.
enum FinanceInsightTone {
  neutral,
  positive,
  warning,
  info,
}

/// Navigation target when the user taps an insight card.
enum FinanceInsightAction {
  none,
  smsDrafts,
  plan,
  transactions,
  category,
  entryDetail,
}

/// One deterministic, evidence-backed financial insight.
class FinanceReportInsight {
  final FinanceInsightKind kind;
  final FinanceInsightTone tone;
  final String title;
  final String body;
  final String evidenceLabel;
  final FinanceInsightAction action;
  final String? actionLabel;
  final String? drilldownStartIso;
  final String? drilldownEndIso;
  final Set<String>? drilldownCategoryIds;
  final String? drilldownEntryId;

  const FinanceReportInsight({
    required this.kind,
    required this.tone,
    required this.title,
    required this.body,
    required this.evidenceLabel,
    required this.action,
    this.actionLabel,
    this.drilldownStartIso,
    this.drilldownEndIso,
    this.drilldownCategoryIds,
    this.drilldownEntryId,
  });
}

/// Classification bucket for honest planning outlook items.
enum FinancePlanningBucket {
  scheduled,
  expected,
  receivable,
  payable,
  uncertain,
}

/// One source-traceable item inside [FinancePlanningOutlook].
class FinancePlanningItem {
  final String id;
  final String title;
  final int amountCents;
  final CalendarDate? dueDate;
  final FinancePlanningBucket bucket;
  final bool isOverdue;
  final bool isDueToday;
  final bool isPartial;
  final bool isRecurring;
  final bool isMaterialized;
  final String? commitmentId;
  final String? debtId;
  final String? partyId;
  final String? uncertaintyReason;

  const FinancePlanningItem({
    required this.id,
    required this.title,
    required this.amountCents,
    required this.dueDate,
    required this.bucket,
    required this.isOverdue,
    required this.isDueToday,
    this.isPartial = false,
    this.isRecurring = false,
    this.isMaterialized = false,
    this.commitmentId,
    this.debtId,
    this.partyId,
    this.uncertaintyReason,
  });
}

/// Honest, non-fabricated financial planning outlook distinguishing actual,
/// scheduled, expected, receivable, payable, and uncertain records.
class FinancePlanningOutlook {
  final CalendarDate today;
  final CalendarDate horizonEnd;
  final int actualLiquidCashCents;
  final int actualVaultSavingsCents;
  final int scheduledOutflowTotalCents;
  final int overdueOutflowTotalCents;
  final int expectedInflowTotalCents;
  final int totalReceivablesCents;
  final int totalPayablesCents;
  final int? projectedAfterScheduledCents;
  final bool hasGregorianRecurringRules;
  final List<FinancePlanningItem> overdueItems;
  final List<FinancePlanningItem> dueTodayItems;
  final List<FinancePlanningItem> scheduledOutflows;
  final List<FinancePlanningItem> expectedInflows;
  final List<FinancePlanningItem> receivables;
  final List<FinancePlanningItem> payables;
  final List<FinancePlanningItem> uncertainItems;

  const FinancePlanningOutlook({
    required this.today,
    required this.horizonEnd,
    required this.actualLiquidCashCents,
    required this.actualVaultSavingsCents,
    required this.scheduledOutflowTotalCents,
    required this.overdueOutflowTotalCents,
    required this.expectedInflowTotalCents,
    required this.totalReceivablesCents,
    required this.totalPayablesCents,
    required this.projectedAfterScheduledCents,
    required this.hasGregorianRecurringRules,
    required this.overdueItems,
    required this.dueTodayItems,
    required this.scheduledOutflows,
    required this.expectedInflows,
    required this.receivables,
    required this.payables,
    required this.uncertainItems,
  });

  bool get hasAnyActionableItems =>
      overdueItems.isNotEmpty ||
      dueTodayItems.isNotEmpty ||
      scheduledOutflows.isNotEmpty ||
      expectedInflows.isNotEmpty ||
      receivables.isNotEmpty ||
      payables.isNotEmpty ||
      uncertainItems.isNotEmpty;

  bool get hasScheduledShortfall =>
      projectedAfterScheduledCents != null &&
      projectedAfterScheduledCents! < 0;
}

/// Pure Dart reporting engine for Daywell Finance Reports (Stage 2).
///
/// Reuses [CalendarEngine], [EthiopianDate], [CalendarDate], [EthiopiaClock],
/// [CalendarViewHelpers.buildWeekDates], [DoubleEntryEngine], and
/// [RecurringEngine] directly with zero duplicate calendar or accounting code.
class FinanceReportsEngine {
  const FinanceReportsEngine._();

  static const int minMedianBaselineDays = 3;
  static const int minSpikePriorPeriods = 3;
  static const int minSpikeDeltaCents = 20000; // 200 ETB
  static const double minSpikeMultiplier = 1.5;
  static const int minFeeInsightCount = 2;
  static const int minFeeInsightCents = 1000; // 10 ETB
  static const int minPaceElapsedDays = 5;
  static const int minPacePriorMonths = 2;
  static const int minPaceDeltaCents = 20000; // 200 ETB
  static const double minPaceRatioDelta = 0.15;
  static const int minOneOffEntryCount = 4;
  static const double minOneOffShare = 0.35;
  static const int minTopCategoryEntryCount = 3;
  static const double minTopCategoryShare = 0.25;

  // ---------------------------------------------------------------------------
  // Formatting helpers (pure Dart)
  // ---------------------------------------------------------------------------

  static String formatCompactEtb(int cents) {
    final isNeg = cents < 0;
    final abs = cents.abs();
    final whole = abs ~/ 100;
    final frac = (abs % 100).toString().padLeft(2, '0');
    final raw = whole.toString();
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final posFromEnd = raw.length - i;
      if (i > 0 && posFromEnd % 3 == 0) buf.write(',');
      buf.write(raw[i]);
    }
    final sign = isNeg ? '-' : '';
    return '$sign$buf.$frac ETB';
  }

  static String shortEthiopianMonthName(EthiopianDate eth) {
    final name = eth.englishMonthName;
    return name.length <= 3 ? name : name.substring(0, 3);
  }

  static String formatEthiopianRangeLabel(
    CalendarDate start,
    CalendarDate end,
  ) {
    final startEth = start.toEthiopian();
    final endEth = end.toEthiopian();
    if (start.jdn == end.jdn) {
      return '${startEth.englishMonthName} ${startEth.day}, ${startEth.year} '
          'E.C.';
    }
    if (startEth.year != endEth.year) {
      return '${startEth.englishMonthName} ${startEth.day}, ${startEth.year} '
          '– ${endEth.englishMonthName} ${endEth.day}, ${endEth.year} E.C.';
    }
    if (startEth.month == endEth.month) {
      return '${startEth.englishMonthName} ${startEth.day} – ${endEth.day}, '
          '${startEth.year} E.C.';
    }
    return '${startEth.englishMonthName} ${startEth.day} – '
        '${endEth.englishMonthName} ${endEth.day}, ${startEth.year} E.C.';
  }

  static String formatGregorianRangeLabel(
    CalendarDate start,
    CalendarDate end,
  ) {
    if (start.jdn == end.jdn) {
      return SharedDateFormatter.formatGregorianShort(start);
    }
    if (start.year != end.year) {
      return '${start.gregorianShortMonthName} ${start.day}, ${start.year} – '
          '${end.gregorianShortMonthName} ${end.day}, ${end.year}';
    }
    if (start.month == end.month) {
      return '${start.gregorianShortMonthName} ${start.day} – ${end.day}, '
          '${start.year}';
    }
    return '${start.gregorianShortMonthName} ${start.day} – '
        '${end.gregorianShortMonthName} ${end.day}, ${start.year}';
  }

  static String weekdayEnglishName(CalendarDate date) {
    const names = <String>[
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final idx = (date.weekday - 1).clamp(0, 6);
    return names[idx];
  }

  static String weekdayShortEnglishName(CalendarDate date) {
    const names = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final idx = (date.weekday - 1).clamp(0, 6);
    return names[idx];
  }

  static String gregorianMonthIso(CalendarDate date) {
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}';
  }

  static String gregorianMonthDisplayLabel(String monthIso) {
    final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(monthIso.trim());
    if (match == null) return monthIso;
    final y = int.parse(match.group(1)!);
    final m = int.parse(match.group(2)!).clamp(1, 12);
    final d = CalendarDate(year: y, month: m, day: 1);
    return '${d.gregorianFullMonthName} $y';
  }

  // ---------------------------------------------------------------------------
  // Period Resolution (Ethiopian-first)
  // ---------------------------------------------------------------------------

  static FinanceReportPeriod resolveReportPeriod({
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
    final todayEth = effectiveToday.toEthiopian();

    if (extendedMode == FinanceExtendedRangeMode.last30Days) {
      final start = effectiveToday.subtractDays(29);
      final end = effectiveToday;
      final prevEnd = start.subtractDays(1);
      final prevStart = prevEnd.subtractDays(29);
      return FinanceReportPeriod(
        tabMode: tabMode,
        extendedMode: extendedMode,
        start: start,
        end: end,
        previousStart: prevStart,
        previousEnd: prevEnd,
        effectiveComparisonEnd: end,
        previousComparisonEnd: prevEnd,
        primaryLabel: 'Last 30 Days',
        secondaryLabel: formatEthiopianRangeLabel(start, end),
        baselineLabel: 'Previous 30 days',
        daysInCurrent: 30,
        daysInPrevious: 30,
        elapsedDays: 30,
        isPartialPeriod: false,
        isPagume: false,
        baselineIsPagume: false,
        lengthMismatch: false,
        isFairTotalComparison: true,
        canStepNext: false,
        ethYear: todayEth.year,
        ethMonth: todayEth.month,
        gregYear: effectiveToday.year,
      );
    }

    if (extendedMode == FinanceExtendedRangeMode.ethiopianYear) {
      final y = ethYear ?? todayEth.year;
      final ethStart = EthiopianDate(year: y, month: 1, day: 1);
      final ethEnd = EthiopianDate(year: y, month: 13, day: 1).endOfMonth;
      final start = ethStart.toCalendarDate();
      final end = ethEnd.toCalendarDate();
      final prevStartEth = EthiopianDate(year: y - 1, month: 1, day: 1);
      final prevEndEth =
          EthiopianDate(year: y - 1, month: 13, day: 1).endOfMonth;
      final prevStart = prevStartEth.toCalendarDate();
      final prevEnd = prevEndEth.toCalendarDate();
      final daysCur = end.differenceInDays(start) + 1;
      final daysPrev = prevEnd.differenceInDays(prevStart) + 1;
      final isPartial = y == todayEth.year && effectiveToday.isBefore(end);
      final effEnd = isPartial ? effectiveToday : end;
      final elapsed = effEnd.differenceInDays(start) + 1;
      final prevEffEndRaw = prevStart.addDays(elapsed - 1);
      final prevEffEnd =
          prevEffEndRaw.isAfter(prevEnd) ? prevEnd : prevEffEndRaw;
      final lengthMismatch = !isPartial && daysCur != daysPrev;
      return FinanceReportPeriod(
        tabMode: tabMode,
        extendedMode: extendedMode,
        start: start,
        end: end,
        previousStart: prevStart,
        previousEnd: prevEnd,
        effectiveComparisonEnd: effEnd,
        previousComparisonEnd: prevEffEnd,
        primaryLabel: '$y E.C. (Ethiopian Year)',
        secondaryLabel: formatGregorianRangeLabel(start, end),
        baselineLabel: isPartial
            ? 'Same days in ${y - 1} E.C.'
            : '${y - 1} E.C.',
        daysInCurrent: daysCur,
        daysInPrevious: daysPrev,
        elapsedDays: elapsed,
        isPartialPeriod: isPartial,
        isPagume: false,
        baselineIsPagume: false,
        lengthMismatch: lengthMismatch,
        isFairTotalComparison: !lengthMismatch,
        canStepNext: y < todayEth.year,
        comparisonNote: isPartial
            ? 'Day $elapsed of $daysCur compared with the first $elapsed days '
                'of ${y - 1} E.C.'
            : (lengthMismatch
                ? 'Leap-year length differs ($daysCur vs $daysPrev days); '
                    'using daily averages.'
                : null),
        ethYear: y,
        ethMonth: todayEth.month,
        gregYear: effectiveToday.year,
      );
    }

    if (extendedMode == FinanceExtendedRangeMode.gregorianYear) {
      final y = gregYear ?? effectiveToday.year;
      final start = CalendarDate(year: y, month: 1, day: 1);
      final end = CalendarDate(year: y, month: 12, day: 31);
      final prevStart = CalendarDate(year: y - 1, month: 1, day: 1);
      final prevEnd = CalendarDate(year: y - 1, month: 12, day: 31);
      final daysCur = end.differenceInDays(start) + 1;
      final daysPrev = prevEnd.differenceInDays(prevStart) + 1;
      final isPartial = y == effectiveToday.year && effectiveToday.isBefore(end);
      final effEnd = isPartial ? effectiveToday : end;
      final elapsed = effEnd.differenceInDays(start) + 1;
      final prevEffEndRaw = prevStart.addDays(elapsed - 1);
      final prevEffEnd =
          prevEffEndRaw.isAfter(prevEnd) ? prevEnd : prevEffEndRaw;
      final lengthMismatch = !isPartial && daysCur != daysPrev;
      return FinanceReportPeriod(
        tabMode: tabMode,
        extendedMode: extendedMode,
        start: start,
        end: end,
        previousStart: prevStart,
        previousEnd: prevEnd,
        effectiveComparisonEnd: effEnd,
        previousComparisonEnd: prevEffEnd,
        primaryLabel: 'Gregorian Year $y',
        secondaryLabel: formatEthiopianRangeLabel(start, end),
        baselineLabel: isPartial ? 'Same days in ${y - 1}' : '${y - 1}',
        daysInCurrent: daysCur,
        daysInPrevious: daysPrev,
        elapsedDays: elapsed,
        isPartialPeriod: isPartial,
        isPagume: false,
        baselineIsPagume: false,
        lengthMismatch: lengthMismatch,
        isFairTotalComparison: !lengthMismatch,
        canStepNext: y < effectiveToday.year,
        comparisonNote: isPartial
            ? 'Day $elapsed of $daysCur compared with the first $elapsed days '
                'of ${y - 1}.'
            : (lengthMismatch
                ? 'Leap-year length differs ($daysCur vs $daysPrev days); '
                    'using daily averages.'
                : null),
        ethYear: todayEth.year,
        ethMonth: todayEth.month,
        gregYear: y,
      );
    }

    if (extendedMode == FinanceExtendedRangeMode.custom) {
      final rawStart = customStart ?? effectiveToday.subtractDays(29);
      final rawEnd = customEnd ?? effectiveToday;
      final start = rawStart.isAfter(rawEnd) ? rawEnd : rawStart;
      final end = rawStart.isAfter(rawEnd) ? rawStart : rawEnd;
      final days = end.differenceInDays(start) + 1;
      final prevEnd = start.subtractDays(1);
      final prevStart = prevEnd.subtractDays(days - 1);
      return FinanceReportPeriod(
        tabMode: tabMode,
        extendedMode: extendedMode,
        start: start,
        end: end,
        previousStart: prevStart,
        previousEnd: prevEnd,
        effectiveComparisonEnd: end,
        previousComparisonEnd: prevEnd,
        primaryLabel: formatEthiopianRangeLabel(start, end),
        secondaryLabel: formatGregorianRangeLabel(start, end),
        baselineLabel: 'Previous $days days',
        daysInCurrent: days,
        daysInPrevious: days,
        elapsedDays: days,
        isPartialPeriod: false,
        isPagume: false,
        baselineIsPagume: false,
        lengthMismatch: false,
        isFairTotalComparison: true,
        canStepNext: false,
        ethYear: start.toEthiopian().year,
        ethMonth: start.toEthiopian().month,
        gregYear: start.year,
      );
    }

    // Primary tab modes: Today | Week | Month
    if (tabMode == FinanceReportsTabMode.today) {
      final anchor = dayAnchor ?? effectiveToday;
      final eth = anchor.toEthiopian();
      final prev = anchor.subtractDays(1);
      final isToday = anchor.jdn == effectiveToday.jdn;
      final isYesterday = anchor.jdn == effectiveToday.subtractDays(1).jdn;
      final prefix = isToday ? 'Today · ' : (isYesterday ? 'Yesterday · ' : '');
      return FinanceReportPeriod(
        tabMode: FinanceReportsTabMode.today,
        extendedMode: FinanceExtendedRangeMode.none,
        start: anchor,
        end: anchor,
        previousStart: prev,
        previousEnd: prev,
        effectiveComparisonEnd: anchor,
        previousComparisonEnd: prev,
        primaryLabel: '$prefix${eth.englishMonthName} ${eth.day}, ${eth.year}',
        secondaryLabel:
            '${weekdayEnglishName(anchor)}, '
            '${SharedDateFormatter.formatGregorianShort(anchor)}',
        baselineLabel: 'Previous day',
        daysInCurrent: 1,
        daysInPrevious: 1,
        elapsedDays: 1,
        isPartialPeriod: false,
        isPagume: eth.month == 13,
        baselineIsPagume: prev.toEthiopian().month == 13,
        lengthMismatch: false,
        isFairTotalComparison: true,
        canStepNext: anchor.isBefore(effectiveToday),
        ethYear: eth.year,
        ethMonth: eth.month,
        gregYear: anchor.year,
      );
    }

    if (tabMode == FinanceReportsTabMode.week) {
      final anchor = weekAnchor ?? effectiveToday;
      final weekDates = CalendarViewHelpers.buildWeekDates(anchor);
      final start = weekDates.first;
      final end = weekDates.last;
      final prevStart = start.subtractDays(7);
      final prevEnd = end.subtractDays(7);
      final isCurrentWeek =
          !effectiveToday.isBefore(start) && !effectiveToday.isAfter(end);
      final isPartial = isCurrentWeek && effectiveToday.isBefore(end);
      final effEnd = isPartial ? effectiveToday : end;
      final elapsed = effEnd.differenceInDays(start) + 1;
      final prevEffEnd = isPartial ? prevStart.addDays(elapsed - 1) : prevEnd;
      final startEth = start.toEthiopian();
      final endEth = end.toEthiopian();
      return FinanceReportPeriod(
        tabMode: FinanceReportsTabMode.week,
        extendedMode: FinanceExtendedRangeMode.none,
        start: start,
        end: end,
        previousStart: prevStart,
        previousEnd: prevEnd,
        effectiveComparisonEnd: effEnd,
        previousComparisonEnd: prevEffEnd,
        primaryLabel: formatEthiopianRangeLabel(start, end),
        secondaryLabel: 'Mon–Sun · ${formatGregorianRangeLabel(start, end)}',
        baselineLabel: isPartial
            ? 'First $elapsed days of last week'
            : 'Last week',
        daysInCurrent: 7,
        daysInPrevious: 7,
        elapsedDays: elapsed,
        isPartialPeriod: isPartial,
        isPagume: startEth.month == 13 || endEth.month == 13,
        baselineIsPagume: prevStart.toEthiopian().month == 13 ||
            prevEnd.toEthiopian().month == 13,
        lengthMismatch: false,
        isFairTotalComparison: true,
        canStepNext: end.isBefore(effectiveToday),
        comparisonNote: isPartial
            ? 'Comparing Mon–${weekdayShortEnglishName(effEnd)} with the same '
                'days last week.'
            : null,
        ethYear: startEth.year,
        ethMonth: startEth.month,
        gregYear: start.year,
      );
    }

    // Default: Month (Ethiopian calendar month, 1..13 including Pagume 5/6)
    final y = ethYear ?? todayEth.year;
    final rawM = ethMonth ?? todayEth.month;
    final m = rawM < 1 ? 1 : (rawM > 13 ? 13 : rawM);
    final ethStart = EthiopianDate(year: y, month: m, day: 1);
    final ethEnd = ethStart.endOfMonth;
    final prevEthStart = ethStart.previousMonth().startOfMonth;
    final prevEthEnd = prevEthStart.endOfMonth;

    final start = ethStart.toCalendarDate();
    final end = ethEnd.toCalendarDate();
    final prevStart = prevEthStart.toCalendarDate();
    final prevEnd = prevEthEnd.toCalendarDate();

    final daysCur = ethStart.daysInMonth;
    final daysPrev = prevEthStart.daysInMonth;
    final isPagume = m == 13;
    final baselineIsPagume = prevEthStart.month == 13;
    final isCurrentMonth = y == todayEth.year && m == todayEth.month;
    final isPartial = isCurrentMonth && effectiveToday.isBefore(end);
    final effEnd = isPartial ? effectiveToday : end;
    final elapsed = effEnd.differenceInDays(start) + 1;

    final lengthMismatch = isPagume ||
        baselineIsPagume ||
        (isPartial && elapsed > daysPrev);
    final prevEffEnd = (!lengthMismatch && isPartial)
        ? prevStart.addDays(elapsed - 1)
        : prevEnd;
    final isFairTotal = !lengthMismatch;

    String? note;
    if (isPagume) {
      note = ethStart.isLeapYear
          ? 'Pagume is a 6-day leap year-end month; comparing daily averages '
              'against ${prevEthStart.englishMonthName}.'
          : 'Pagume is a 5-day year-end month; comparing daily averages '
              'against ${prevEthStart.englishMonthName}.';
    } else if (baselineIsPagume) {
      note = '${prevEthStart.englishMonthName} has only $daysPrev days; '
          'comparing daily averages instead of raw totals.';
    } else if (isPartial) {
      note = 'Day $elapsed of $daysCur · compared with the first $elapsed days '
          'of ${prevEthStart.englishMonthName}.';
    }

    final isBeforeCurrent =
        y < todayEth.year || (y == todayEth.year && m < todayEth.month);

    return FinanceReportPeriod(
      tabMode: FinanceReportsTabMode.month,
      extendedMode: FinanceExtendedRangeMode.none,
      start: start,
      end: end,
      previousStart: prevStart,
      previousEnd: prevEnd,
      effectiveComparisonEnd: effEnd,
      previousComparisonEnd: prevEffEnd,
      primaryLabel:
          '${ethStart.englishMonthName} ${ethStart.year} '
          '(${ethStart.amharicMonthName})',
      secondaryLabel: isPagume
          ? '$daysCur days · ${formatGregorianRangeLabel(start, end)}'
          : formatGregorianRangeLabel(start, end),
      baselineLabel: isPartial && !baselineIsPagume
          ? 'First $elapsed days of ${prevEthStart.englishMonthName}'
          : '${prevEthStart.englishMonthName} ${prevEthStart.year}',
      daysInCurrent: daysCur,
      daysInPrevious: daysPrev,
      elapsedDays: elapsed,
      isPartialPeriod: isPartial,
      isPagume: isPagume,
      baselineIsPagume: baselineIsPagume,
      lengthMismatch: lengthMismatch,
      isFairTotalComparison: isFairTotal,
      canStepNext: isBeforeCurrent,
      comparisonNote: note,
      ethYear: y,
      ethMonth: m,
      gregYear: start.year,
    );
  }

  // ---------------------------------------------------------------------------
  // Occurrence Summary & Cash Movement Decomposition (single-pass classified)
  // ---------------------------------------------------------------------------

  static FinanceOccurrenceSummary calculateOccurrenceSummary({
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    required Map<String, EntryCurrencyClassification> classifications,
    required String startDateIso,
    required String endDateIso,
    List<DebtModel>? debts,
  }) {
    final entryById = {for (final e in entries) e.id: e};
    final accountById = {for (final a in accounts) a.id: a};
    final debtByOriginEntry = <String, DebtModel>{
      if (debts != null)
        for (final d in debts) d.originEntryId: d,
    };

    var incomeCents = 0;
    var expenseCents = 0;
    var feeCents = 0;
    var feeCount = 0;
    var interestIncomeCents = 0;
    var interestExpenseCents = 0;
    var refundCents = 0;
    var receivableFundedExpenseCents = 0;
    var thirdPartyPaidExpenseCents = 0;
    var hasDateDiff = false;

    final expenseByEntry = <String, int>{};
    final incomeEntryIds = <String>{};
    final activeEntryIds = <String>{};

    for (final p in postings) {
      final entry = entryById[p.entryId];
      if (entry == null || entry.isVoided) continue;
      if (entry.legacySourceTxId?.startsWith('open:') ?? false) continue;
      if (!(classifications[p.entryId]?.isEligibleEtb ?? false)) continue;
      if (entry.occurrenceDate.compareTo(startDateIso) < 0 ||
          entry.occurrenceDate.compareTo(endDateIso) > 0) {
        continue;
      }

      activeEntryIds.add(entry.id);
      if (p.accountMovementDate != entry.occurrenceDate) {
        hasDateDiff = true;
      }

      final acc = accountById[p.accountId];
      final isIncomeAcc = acc != null
          ? acc.type == AccountType.income
          : p.accountId == SystemControlAccounts.income;
      final isExpenseAcc = acc != null
          ? acc.type == AccountType.expense
          : p.accountId == SystemControlAccounts.expense;

      if (isIncomeAcc) {
        final delta = p.direction == PostingDirection.credit
            ? p.amountCents
            : -p.amountCents;
        incomeCents += delta;
        incomeEntryIds.add(entry.id);
        if (p.categoryId == SystemControlAccounts.interestIncomeCategoryId) {
          interestIncomeCents += delta;
        }
      } else if (isExpenseAcc) {
        final delta = p.direction == PostingDirection.debit
            ? p.amountCents
            : -p.amountCents;
        expenseCents += delta;
        expenseByEntry[entry.id] = (expenseByEntry[entry.id] ?? 0) + delta;

        if (p.direction == PostingDirection.credit) {
          refundCents += p.amountCents;
        }
        if (p.categoryId == SystemControlAccounts.feeCategoryId) {
          feeCents += delta;
          if (p.direction == PostingDirection.debit) {
            feeCount += 1;
          }
        }
        if (p.categoryId == SystemControlAccounts.interestExpenseCategoryId) {
          interestExpenseCents += delta;
        }
      }
    }

    // Identify receivable-funded and third-party-paid genuine expenses.
    final postingsByEntry = <String, List<PostingModel>>{};
    for (final p in postings) {
      if (activeEntryIds.contains(p.entryId)) {
        postingsByEntry.putIfAbsent(p.entryId, () => []).add(p);
      }
    }
    for (final entryId in activeEntryIds) {
      final entry = entryById[entryId];
      final expAmount = expenseByEntry[entryId] ?? 0;
      if (entry == null || expAmount <= 0) continue;
      final ePostings = postingsByEntry[entryId] ?? const <PostingModel>[];
      final creditsReceivable = ePostings.any(
        (p) =>
            p.direction == PostingDirection.credit &&
            p.accountId == SystemControlAccounts.receivable,
      );
      final creditsPayable = ePostings.any(
        (p) =>
            p.direction == PostingDirection.credit &&
            p.accountId == SystemControlAccounts.payable,
      );
      final debt = debtByOriginEntry[entryId];
      if (creditsReceivable && entry.entryType == EntryType.settlement) {
        receivableFundedExpenseCents += expAmount;
      } else if (creditsPayable &&
          (entry.entryType == EntryType.debtIssuance ||
              debt?.sourceType ==
                  DoubleEntryEngine.thirdPartyExpenseSourceType)) {
        thirdPartyPaidExpenseCents += expAmount;
      }
    }

    String? largestEntryId;
    String? largestTitle;
    var largestCents = 0;
    var expenseEntryCount = 0;
    for (final item in expenseByEntry.entries) {
      if (item.value <= 0) continue;
      expenseEntryCount += 1;
      if (item.value > largestCents) {
        largestCents = item.value;
        largestEntryId = item.key;
        largestTitle = entryById[item.key]?.description;
      }
    }

    final netCents = incomeCents - expenseCents;
    final int? savingsRate = incomeCents > 0
        ? ((netCents / incomeCents) * 100).round()
        : null;

    return FinanceOccurrenceSummary(
      incomeCents: incomeCents,
      expenseCents: expenseCents,
      netCents: netCents,
      feeCents: math.max(0, feeCents),
      feeCount: feeCount,
      interestIncomeCents: interestIncomeCents,
      interestExpenseCents: interestExpenseCents,
      refundCents: refundCents,
      receivableFundedExpenseCents: receivableFundedExpenseCents,
      thirdPartyPaidExpenseCents: thirdPartyPaidExpenseCents,
      expenseEntryCount: expenseEntryCount,
      incomeEntryCount: incomeEntryIds.length,
      totalEntryCount: activeEntryIds.length,
      savingsRatePercent: savingsRate,
      largestExpenseEntryId: largestEntryId,
      largestExpenseTitle: largestTitle,
      largestExpenseCents: largestCents,
      hasMovementOccurrenceDateDiff: hasDateDiff,
    );
  }

  /// Decomposes liquid ETB cash movement on [PostingModel.accountMovementDate]
  /// so internal transfers, loans, and repayments never inflate headline
  /// ordinary inflow/outflow.
  static FinanceCashMovementSummary calculateCashMovementSummary({
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    required Map<String, EntryCurrencyClassification> classifications,
    required String startDateIso,
    required String endDateIso,
  }) {
    final entryById = {for (final e in entries) e.id: e};
    final accountById = {for (final a in accounts) a.id: a};

    bool isLiquidAsset(AccountModel? acc) {
      return DoubleEntryEngine.isActiveVerifiedEtbAccount(acc) &&
          acc!.type == AccountType.asset &&
          !acc.subType.isSavingsVault &&
          acc.subType != AccountSubType.receivable &&
          !acc.name.toLowerCase().contains('receivable');
    }

    bool isVaultAsset(AccountModel? acc) {
      return DoubleEntryEngine.isActiveVerifiedEtbAccount(acc) &&
          acc!.type == AccountType.asset &&
          acc.subType.isSavingsVault;
    }

    final postingsByEntry = <String, List<PostingModel>>{};
    var hasDateMismatch = false;
    var netLiquidChangeCents = 0;

    for (final p in postings) {
      final entry = entryById[p.entryId];
      if (entry == null || entry.isVoided) continue;
      if (entry.legacySourceTxId?.startsWith('open:') ?? false) continue;
      if (!(classifications[p.entryId]?.isEligibleEtb ?? false)) continue;
      if (p.accountMovementDate.compareTo(startDateIso) < 0 ||
          p.accountMovementDate.compareTo(endDateIso) > 0) {
        continue;
      }
      if (p.accountMovementDate != entry.occurrenceDate) {
        hasDateMismatch = true;
      }
      postingsByEntry.putIfAbsent(p.entryId, () => []).add(p);
      final acc = accountById[p.accountId];
      if (isLiquidAsset(acc)) {
        netLiquidChangeCents += p.direction == PostingDirection.debit
            ? p.amountCents
            : -p.amountCents;
      }
    }

    var ordinaryInflow = 0;
    var ordinaryOutflow = 0;
    var refundsReceived = 0;
    var internalTransfer = 0;
    var vaultTo = 0;
    var vaultFrom = 0;
    var lent = 0;
    var borrowed = 0;
    var repCollected = 0;
    var repPaid = 0;
    var feesPaid = 0;
    var intReceived = 0;
    var intPaid = 0;

    for (final entryPostings in postingsByEntry.values) {
      var liquidDebits = 0;
      var liquidCredits = 0;
      var vaultDebits = 0;
      var vaultCredits = 0;
      var incomeCredits = 0;
      var incomeDebits = 0;
      var expenseDebits = 0;
      var expenseCredits = 0;
      var receivableDebits = 0;
      var receivableCredits = 0;
      var payableDebits = 0;
      var payableCredits = 0;
      var feeDebits = 0;
      var intExpDebits = 0;
      var intIncCredits = 0;

      for (final p in entryPostings) {
        final acc = accountById[p.accountId];
        final isDebit = p.direction == PostingDirection.debit;
        if (isLiquidAsset(acc)) {
          if (isDebit) {
            liquidDebits += p.amountCents;
          } else {
            liquidCredits += p.amountCents;
          }
        } else if (isVaultAsset(acc)) {
          if (isDebit) {
            vaultDebits += p.amountCents;
          } else {
            vaultCredits += p.amountCents;
          }
        } else if (p.accountId == SystemControlAccounts.income ||
            acc?.type == AccountType.income) {
          if (isDebit) {
            incomeDebits += p.amountCents;
          } else {
            incomeCredits += p.amountCents;
            if (p.categoryId ==
                SystemControlAccounts.interestIncomeCategoryId) {
              intIncCredits += p.amountCents;
            }
          }
        } else if (p.accountId == SystemControlAccounts.expense ||
            acc?.type == AccountType.expense) {
          if (isDebit) {
            expenseDebits += p.amountCents;
            if (p.categoryId == SystemControlAccounts.feeCategoryId) {
              feeDebits += p.amountCents;
            } else if (p.categoryId ==
                SystemControlAccounts.interestExpenseCategoryId) {
              intExpDebits += p.amountCents;
            }
          } else {
            expenseCredits += p.amountCents;
          }
        } else if (p.accountId == SystemControlAccounts.receivable) {
          if (isDebit) {
            receivableDebits += p.amountCents;
          } else {
            receivableCredits += p.amountCents;
          }
        } else if (p.accountId == SystemControlAccounts.payable) {
          if (isDebit) {
            payableDebits += p.amountCents;
          } else {
            payableCredits += p.amountCents;
          }
        }
      }

      final hasLiquid = liquidDebits > 0 || liquidCredits > 0;
      if (!hasLiquid) continue;

      // Internal liquid-to-liquid transfer is counted once (matched pair).
      final matchedInternal = math.min(liquidDebits, liquidCredits);
      if (matchedInternal > 0) {
        internalTransfer += matchedInternal;
      }

      // Vault transfers funded by/into liquid cash.
      if (vaultDebits > 0 && liquidCredits > 0) {
        vaultTo += math.min(vaultDebits, liquidCredits);
      }
      if (vaultCredits > 0 && liquidDebits > 0) {
        vaultFrom += math.min(vaultCredits, liquidDebits);
      }

      // Debt principal movements backed by liquid cash.
      if (receivableDebits > 0 && liquidCredits > 0) {
        lent += math.min(receivableDebits, liquidCredits);
      }
      if (payableCredits > 0 && liquidDebits > 0) {
        borrowed += math.min(payableCredits, liquidDebits);
      }
      if (receivableCredits > 0 && liquidDebits > 0) {
        repCollected += math.min(receivableCredits, liquidDebits);
      }
      if (payableDebits > 0 && liquidCredits > 0) {
        repPaid += math.min(payableDebits, liquidCredits);
      }

      // Fees & interest backed by liquid cash.
      final entryFeesPaid =
          feeDebits > 0 && liquidCredits > 0 ? feeDebits : 0;
      final entryIntPaid =
          intExpDebits > 0 && liquidCredits > 0 ? intExpDebits : 0;
      final entryIntRec =
          intIncCredits > 0 && liquidDebits > 0 ? intIncCredits : 0;
      feesPaid += entryFeesPaid;
      intPaid += entryIntPaid;
      intReceived += entryIntRec;

      // Ordinary income (excluding interest) touching liquid cash.
      final nonIntIncomeNet =
          (incomeCredits - intIncCredits) - incomeDebits;
      if (nonIntIncomeNet > 0 && liquidDebits > 0) {
        ordinaryInflow += math.min(nonIntIncomeNet, liquidDebits);
      }
      // Refunds returned to liquid cash are tracked separately from ordinary
      // income and never clamped out when they exceed ordinary spending.
      if (expenseCredits > 0 && liquidDebits > 0) {
        refundsReceived += math.min(expenseCredits, liquidDebits);
      }
      // Ordinary expenses (excluding fees & interest) paid from liquid cash.
      final nonFeeIntExpense =
          math.max(0, expenseDebits - feeDebits - intExpDebits);
      if (nonFeeIntExpense > 0 && liquidCredits > 0) {
        ordinaryOutflow += math.min(nonFeeIntExpense, liquidCredits);
      }
    }

    return FinanceCashMovementSummary(
      ordinaryInflowCents: math.max(0, ordinaryInflow),
      ordinaryOutflowCents: math.max(0, ordinaryOutflow),
      refundsReceivedCents: math.max(0, refundsReceived),
      internalTransferCents: internalTransfer,
      vaultTransferToVaultCents: vaultTo,
      vaultTransferFromVaultCents: vaultFrom,
      moneyLentCents: lent,
      moneyBorrowedCents: borrowed,
      repaymentsCollectedCents: repCollected,
      repaymentsPaidCents: repPaid,
      feesPaidCents: feesPaid,
      interestReceivedCents: intReceived,
      interestPaidCents: intPaid,
      netLiquidChangeCents: netLiquidChangeCents,
      hasDateMismatch: hasDateMismatch,
    );
  }

  // ---------------------------------------------------------------------------
  // Fair Comparison Calculation (zero NaN / Pagume-safe)
  // ---------------------------------------------------------------------------

  static FinanceComparisonMetric buildFairMetric({
    required int currentCents,
    required int previousCents,
    required int currentDays,
    required int previousDays,
    required bool isFairTotalComparison,
    required bool higherIsBetter,
  }) {
    final safeCurDays = math.max(1, currentDays);
    final safePrevDays = math.max(1, previousDays);
    final deltaCents = currentCents - previousCents;
    final curDaily = (currentCents / safeCurDays).round();
    final prevDaily = (previousCents / safePrevDays).round();
    final dailyDelta = curDaily - prevDaily;

    final usedDaily = !isFairTotalComparison;
    final baseForPct = usedDaily ? prevDaily : previousCents;
    final curForPct = usedDaily ? curDaily : currentCents;
    final effectiveDelta = usedDaily ? dailyDelta : deltaCents;

    final isZeroBaseline = baseForPct == 0;
    double? pctChange;
    String? pctDisplay;
    if (!isZeroBaseline && baseForPct != 0) {
      final raw = ((curForPct - baseForPct) / baseForPct.abs()) * 100.0;
      if (raw.isFinite) {
        pctChange = raw;
        final sign = raw > 0 ? '+' : '';
        pctDisplay = '$sign${raw.toStringAsFixed(0)}%';
      }
    }

    bool? isPositiveOutcome;
    if (!isZeroBaseline && effectiveDelta != 0) {
      isPositiveOutcome =
          higherIsBetter ? effectiveDelta > 0 : effectiveDelta < 0;
    }

    return FinanceComparisonMetric(
      currentCents: currentCents,
      previousCents: previousCents,
      deltaCents: deltaCents,
      currentDailyAvgCents: curDaily,
      previousDailyAvgCents: prevDaily,
      dailyAvgDeltaCents: dailyDelta,
      percentageChange: pctChange,
      percentageDisplay: pctDisplay,
      isPositiveOutcome: isPositiveOutcome,
      isZeroBaseline: isZeroBaseline,
      isFairTotalComparison: isFairTotalComparison,
      usedDailyAverage: usedDaily,
    );
  }

  static FinanceFairComparison buildFairComparison({
    required FinanceReportPeriod period,
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    required Map<String, EntryCurrencyClassification> classifications,
    List<DebtModel>? debts,
  }) {
    final current = calculateOccurrenceSummary(
      accounts: accounts,
      entries: entries,
      postings: postings,
      classifications: classifications,
      startDateIso: period.startIso,
      endDateIso: period.effectiveComparisonEndIso,
      debts: debts,
    );
    final previous = calculateOccurrenceSummary(
      accounts: accounts,
      entries: entries,
      postings: postings,
      classifications: classifications,
      startDateIso: period.previousStartIso,
      endDateIso: period.previousComparisonEndIso,
      debts: debts,
    );

    final curDays = period.isFairTotalComparison
        ? period.comparisonDays
        : period.elapsedDays;
    final prevDays = period.isFairTotalComparison
        ? (period.previousComparisonEnd.differenceInDays(period.previousStart) +
            1)
        : period.daysInPrevious;

    return FinanceFairComparison(
      current: current,
      previous: previous,
      hasBaselineHistory: previous.totalEntryCount > 0,
      income: buildFairMetric(
        currentCents: current.incomeCents,
        previousCents: previous.incomeCents,
        currentDays: curDays,
        previousDays: prevDays,
        isFairTotalComparison: period.isFairTotalComparison,
        higherIsBetter: true,
      ),
      expense: buildFairMetric(
        currentCents: current.expenseCents,
        previousCents: previous.expenseCents,
        currentDays: curDays,
        previousDays: prevDays,
        isFairTotalComparison: period.isFairTotalComparison,
        higherIsBetter: false,
      ),
      net: buildFairMetric(
        currentCents: current.netCents,
        previousCents: previous.netCents,
        currentDays: curDays,
        previousDays: prevDays,
        isFairTotalComparison: period.isFairTotalComparison,
        higherIsBetter: true,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Category Breakdown + Comparison + Refund Credits
  // ---------------------------------------------------------------------------

  static FinanceCategoryReportBundle buildCategoryReportBundle({
    required FinanceReportPeriod period,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    required List<AccountModel> accounts,
    required List<TransactionCategoryModel> categories,
    List<DebtModel>? debts,
    List<SettlementAllocationModel>? allocations,
  }) {
    final currentReport = DoubleEntryEngine.calculateCanonicalCategorySpend(
      entries: entries,
      postings: postings,
      accounts: accounts,
      categories: categories,
      debts: debts,
      allocations: allocations,
      startDateIso: period.startIso,
      endDateIso: period.effectiveComparisonEndIso,
    );
    final prevReport = DoubleEntryEngine.calculateCanonicalCategorySpend(
      entries: entries,
      postings: postings,
      accounts: accounts,
      categories: categories,
      debts: debts,
      allocations: allocations,
      startDateIso: period.previousStartIso,
      endDateIso: period.previousComparisonEndIso,
    );

    final curDays = period.elapsedDays;
    final prevDays = period.isFairTotalComparison
        ? (period.previousComparisonEnd.differenceInDays(period.previousStart) +
            1)
        : period.daysInPrevious;

    FinanceCategoryComparisonRow pair(CategorySpendRow row) {
      final prevCents = prevReport.rollupSpendByCategoryId[row.categoryId] ?? 0;
      final showDelta = prevCents >= 10000 && period.isFairTotalComparison;
      final delta = showDelta
          ? buildFairMetric(
              currentCents: row.rollupCents,
              previousCents: prevCents,
              currentDays: curDays,
              previousDays: prevDays,
              isFairTotalComparison: period.isFairTotalComparison,
              higherIsBetter: false,
            )
          : null;
      return FinanceCategoryComparisonRow(
        row: row,
        previousRollupCents: prevCents,
        delta: delta,
        children: row.children.map(pair).toList(growable: false),
      );
    }

    final refundCredits = <FinanceRefundCreditCategory>[];
    for (final entry in currentReport.directSpendByCategoryId.entries) {
      if (entry.value < 0) {
        refundCredits.add(
          FinanceRefundCreditCategory(
            categoryId: entry.key,
            categoryName: DoubleEntryEngine.resolveCategoryDisplayName(
              categories,
              entry.key,
            ),
            netCreditCents: -entry.value,
          ),
        );
      }
    }
    refundCredits.sort((a, b) => b.netCreditCents.compareTo(a.netCreditCents));

    return FinanceCategoryReportBundle(
      report: currentReport,
      comparisonRows: currentReport.rows.map(pair).toList(growable: false),
      netRefundCategories: List.unmodifiable(refundCredits),
    );
  }

  // ---------------------------------------------------------------------------
  // Overlapping Gregorian Budgets (transparent, uncapped overrun %)
  // ---------------------------------------------------------------------------

  static List<FinanceBudgetPeriodGroup> buildOverlappingBudgetGroups({
    required FinanceReportPeriod period,
    required List<BudgetModel> budgets,
    required List<TransactionCategoryModel> categories,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    required List<AccountModel> accounts,
    List<DebtModel>? debts,
    List<SettlementAllocationModel>? allocations,
  }) {
    if (budgets.isEmpty) return const <FinanceBudgetPeriodGroup>[];

    // Collect every distinct Gregorian YYYY-MM touched by [period.start..end].
    final monthIsos = <String>[];
    final seen = <String>{};
    var cursor = CalendarDate(
      year: period.start.year,
      month: period.start.month,
      day: 1,
    );
    final endMonthStart = CalendarDate(
      year: period.end.year,
      month: period.end.month,
      day: 1,
    );
    while (!cursor.isAfter(endMonthStart)) {
      final iso = gregorianMonthIso(cursor);
      if (seen.add(iso)) monthIsos.add(iso);
      cursor = cursor.nextGregorianMonth();
    }

    final groups = <FinanceBudgetPeriodGroup>[];
    for (final monthIso in monthIsos) {
      final matching = budgets
          .where((b) => b.monthIso == monthIso)
          .toList(growable: false);
      if (matching.isEmpty) continue;
      final parts = monthIso.split('-');
      final y = int.parse(parts[0]);
      final m = int.parse(parts[1]);
      final bounds = CalendarDate.monthBounds(CalendarSystem.gregorian, y, m);
      final isPartial = bounds.start.isBefore(period.start) ||
          bounds.end.isAfter(period.end);

      final spendReport = DoubleEntryEngine.calculateCanonicalCategorySpend(
        entries: entries,
        postings: postings,
        accounts: accounts,
        categories: categories,
        debts: debts,
        allocations: allocations,
        startDateIso: bounds.start.toIsoString(),
        endDateIso: bounds.end.toIsoString(),
      );

      final items = matching.map((b) {
        final spentCents = DoubleEntryEngine.getCanonicalBudgetSpentCents(
          spendReport,
          b.categoryId,
          categories,
        );
        final rawPct = b.limitCents > 0
            ? ((spentCents / b.limitCents) * 100).round()
            : 0;
        final barFrac = b.limitCents > 0
            ? (spentCents / b.limitCents).clamp(0.0, 1.0)
            : 0.0;
        return FinanceBudgetItemReport(
          budgetId: b.id,
          categoryId: b.categoryId,
          categoryName: DoubleEntryEngine.resolveCategoryDisplayName(
            categories,
            b.categoryId,
          ),
          monthIso: b.monthIso,
          limitCents: b.limitCents,
          spentCents: spentCents,
          remainingCents: b.limitCents - spentCents,
          rawPercentUsed: rawPct,
          barFraction: barFrac,
          isOverBudget: spentCents > b.limitCents,
          rolloverEnabled: b.rolloverEnabled,
        );
      }).toList(growable: false);

      final totalLimit = items.fold<int>(0, (s, i) => s + i.limitCents);
      final totalSpent = items.fold<int>(0, (s, i) => s + i.spentCents);
      final totalPct =
          totalLimit > 0 ? ((totalSpent / totalLimit) * 100).round() : 0;

      groups.add(
        FinanceBudgetPeriodGroup(
          monthIso: monthIso,
          label: gregorianMonthDisplayLabel(monthIso),
          start: bounds.start,
          end: bounds.end,
          isPartialOverlap: isPartial,
          totalLimitCents: totalLimit,
          totalSpentCents: totalSpent,
          rawPercentUsed: totalPct,
          items: List.unmodifiable(items),
        ),
      );
    }

    return List.unmodifiable(groups);
  }

  // ---------------------------------------------------------------------------
  // Chart Buckets (Ethiopian-first, Pagume-safe)
  // ---------------------------------------------------------------------------

  static List<FinanceReportsChartBucket> buildChartBuckets({
    required FinanceReportPeriod period,
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    required Map<String, EntryCurrencyClassification> classifications,
  }) {
    final buckets = <FinanceReportsChartBucket>[];
    var idx = 0;

    ({int income, int expense}) rangeTotals(CalendarDate s, CalendarDate e) {
      final sum = calculateOccurrenceSummary(
        accounts: accounts,
        entries: entries,
        postings: postings,
        classifications: classifications,
        startDateIso: s.toIsoString(),
        endDateIso: e.toIsoString(),
      );
      return (income: sum.incomeCents, expense: sum.expenseCents);
    }

    if (period.extendedMode == FinanceExtendedRangeMode.ethiopianYear) {
      for (var m = 1; m <= 13; m++) {
        final ethStart = EthiopianDate(year: period.ethYear, month: m, day: 1);
        final ethEnd = ethStart.endOfMonth;
        final s = ethStart.toCalendarDate();
        final e = ethEnd.toCalendarDate();
        final t = rangeTotals(s, e);
        buckets.add(
          FinanceReportsChartBucket(
            index: idx++,
            label: '${ethStart.englishMonthName} ${ethStart.year} E.C.',
            shortLabel: shortEthiopianMonthName(ethStart),
            start: s,
            end: e,
            incomeCents: t.income,
            expenseCents: t.expense,
            netCents: t.income - t.expense,
          ),
        );
      }
      return List.unmodifiable(buckets);
    }

    if (period.extendedMode == FinanceExtendedRangeMode.gregorianYear) {
      for (var m = 1; m <= 12; m++) {
        final bounds = CalendarDate.monthBounds(
          CalendarSystem.gregorian,
          period.gregYear,
          m,
        );
        final t = rangeTotals(bounds.start, bounds.end);
        buckets.add(
          FinanceReportsChartBucket(
            index: idx++,
            label: '${bounds.start.gregorianFullMonthName} ${period.gregYear}',
            shortLabel: bounds.start.gregorianShortMonthName,
            start: bounds.start,
            end: bounds.end,
            incomeCents: t.income,
            expenseCents: t.expense,
            netCents: t.income - t.expense,
          ),
        );
      }
      return List.unmodifiable(buckets);
    }

    final totalDays = period.end.differenceInDays(period.start) + 1;

    // Daily bars for Week (7 days), Pagume (5 or 6 days), or short ranges <= 7d.
    if (totalDays <= 7) {
      var cursor = period.start;
      while (!cursor.isAfter(period.end)) {
        final eth = cursor.toEthiopian();
        final t = rangeTotals(cursor, cursor);
        final shortLbl = period.tabMode == FinanceReportsTabMode.week
            ? weekdayShortEnglishName(cursor)
            : '${eth.day}';
        buckets.add(
          FinanceReportsChartBucket(
            index: idx++,
            label: '${weekdayEnglishName(cursor)}, '
                '${eth.englishMonthName} ${eth.day}',
            shortLabel: shortLbl,
            start: cursor,
            end: cursor,
            incomeCents: t.income,
            expenseCents: t.expense,
            netCents: t.income - t.expense,
          ),
        );
        cursor = cursor.addDays(1);
      }
      return List.unmodifiable(buckets);
    }

    // 30-day Ethiopian month: clean 6-day blocks (1-6, 7-12, ..., 25-30).
    if (period.extendedMode == FinanceExtendedRangeMode.none &&
        period.tabMode == FinanceReportsTabMode.month &&
        !period.isPagume) {
      for (var d = 1; d <= period.daysInCurrent; d += 6) {
        final endDay = math.min(period.daysInCurrent, d + 5);
        final sEth = EthiopianDate(
          year: period.ethYear,
          month: period.ethMonth,
          day: d,
        );
        final eEth = EthiopianDate(
          year: period.ethYear,
          month: period.ethMonth,
          day: endDay,
        );
        final s = sEth.toCalendarDate();
        final e = eEth.toCalendarDate();
        final t = rangeTotals(s, e);
        buckets.add(
          FinanceReportsChartBucket(
            index: idx++,
            label: '${sEth.englishMonthName} $d–$endDay',
            shortLabel: '$d–$endDay',
            start: s,
            end: e,
            incomeCents: t.income,
            expenseCents: t.expense,
            netCents: t.income - t.expense,
          ),
        );
      }
      return List.unmodifiable(buckets);
    }

    // Adaptive chunking for custom / last-30-days ranges (~5–7 readable bars).
    final step = totalDays <= 45 ? 6 : (totalDays <= 120 ? 15 : 30);
    var cursor = period.start;
    while (!cursor.isAfter(period.end)) {
      final rawEnd = cursor.addDays(step - 1);
      final bEnd = rawEnd.isAfter(period.end) ? period.end : rawEnd;
      final sEth = cursor.toEthiopian();
      final eEth = bEnd.toEthiopian();
      final t = rangeTotals(cursor, bEnd);
      buckets.add(
        FinanceReportsChartBucket(
          index: idx++,
          label: formatEthiopianRangeLabel(cursor, bEnd),
          shortLabel: sEth.month == eEth.month
              ? '${sEth.day}–${eEth.day}'
              : '${shortEthiopianMonthName(sEth)} ${sEth.day}',
          start: cursor,
          end: bEnd,
          incomeCents: t.income,
          expenseCents: t.expense,
          netCents: t.income - t.expense,
        ),
      );
      cursor = bEnd.addDays(1);
    }

    return List.unmodifiable(buckets);
  }

  // ---------------------------------------------------------------------------
  // Typical Weekday Median Baseline
  // ---------------------------------------------------------------------------

  static FinanceTypicalWeekdayResult computeTypicalWeekday({
    required CalendarDate targetDate,
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    required Map<String, EntryCurrencyClassification> classifications,
  }) {
    final samples = <int>[];
    for (var weeksBack = 1; weeksBack <= 4; weeksBack++) {
      final probe = targetDate.subtractDays(weeksBack * 7);
      final sum = calculateOccurrenceSummary(
        accounts: accounts,
        entries: entries,
        postings: postings,
        classifications: classifications,
        startDateIso: probe.toIsoString(),
        endDateIso: probe.toIsoString(),
      );
      if (sum.expenseEntryCount > 0 || sum.expenseCents > 0) {
        samples.add(sum.expenseCents);
      }
    }

    if (samples.length < minMedianBaselineDays) {
      return FinanceTypicalWeekdayResult(
        hasEnoughData: false,
        sampleCount: samples.length,
        medianExpenseCents: 0,
        weekdayName: weekdayEnglishName(targetDate),
      );
    }

    samples.sort();
    final mid = samples.length ~/ 2;
    final median = samples.length.isOdd
        ? samples[mid]
        : ((samples[mid - 1] + samples[mid]) / 2).round();

    return FinanceTypicalWeekdayResult(
      hasEnoughData: true,
      sampleCount: samples.length,
      medianExpenseCents: median,
      weekdayName: weekdayEnglishName(targetDate),
    );
  }

  static int _medianInt(List<int> values) {
    if (values.isEmpty) return 0;
    final sorted = List<int>.from(values)..sort();
    final mid = sorted.length ~/ 2;
    if (sorted.length.isOdd) return sorted[mid];
    return ((sorted[mid - 1] + sorted[mid]) / 2).round();
  }

  // ---------------------------------------------------------------------------
  // Honest Planning Outlook
  // ---------------------------------------------------------------------------

  static FinancePlanningOutlook buildPlanningOutlook({
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    required List<DebtModel> debts,
    required List<SettlementAllocationModel> allocations,
    required List<CommitmentModel> commitments,
    required List<CommitmentSettlementModel> commitmentSettlements,
    required List<RecurringRuleModel> recurringRules,
    required List<PartyModel> parties,
    required Map<String, EntryCurrencyClassification> classifications,
    required AvailableToSpendBreakdown breakdown,
    required CalendarDate today,
    required CalendarDate horizonEnd,
  }) {
    final accountById = {for (final a in accounts) a.id: a};
    final debtById = {for (final d in debts) d.id: d};
    final entryById = {for (final e in entries) e.id: e};
    final ruleById = {for (final r in recurringRules) r.id: r};
    final partyById = {for (final p in parties) p.id: p};
    final settlementsByCommitment = <String, List<CommitmentSettlementModel>>{};
    for (final s in commitmentSettlements) {
      settlementsByCommitment.putIfAbsent(s.commitmentId, () => []).add(s);
    }

    // Deduplication keys matching DriftFinanceRepository.processDueRecurringRules.
    final materializedCommitmentIds = <String>{};
    final materializedRuleDateKeys = <String>{};
    for (final c in commitments) {
      materializedCommitmentIds.add(c.id);
      final ruleId = c.recurringRuleId?.trim();
      if (ruleId != null && ruleId.isNotEmpty) {
        materializedRuleDateKeys.add('$ruleId:${c.dueDate.toIsoString()}');
      }
    }
    final postedRecurringKeys = <String>{
      for (final e in entries)
        if (e.legacySourceTxId != null && e.legacySourceTxId!.startsWith('rec:'))
          e.legacySourceTxId!,
    };

    final overdue = <FinancePlanningItem>[];
    final dueToday = <FinancePlanningItem>[];
    final scheduled = <FinancePlanningItem>[];
    final expected = <FinancePlanningItem>[];
    final receivables = <FinancePlanningItem>[];
    final payables = <FinancePlanningItem>[];
    final uncertain = <FinancePlanningItem>[];

    // 1. Materialized pending commitments (never double-counted with paid ones).
    for (final c in commitments) {
      if (c.isPaid || c.legacyPaidUnverified) continue;
      final remaining = c.remainingCents;
      if (remaining <= 0) continue;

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
        classificationsByEntryId: classifications,
        ruleById: ruleById,
        settlementsByCommitmentId: settlementsByCommitment,
      );
      if (!res.isEligibleEtb) {
        uncertain.add(
          FinancePlanningItem(
            id: c.id,
            title: c.title,
            amountCents: remaining,
            dueDate: c.dueDate,
            bucket: FinancePlanningBucket.uncertain,
            isOverdue: c.dueDate.isBefore(today),
            isDueToday: c.dueDate.jdn == today.jdn,
            isMaterialized: true,
            commitmentId: c.id,
            uncertaintyReason: 'Currency needs verification',
          ),
        );
        continue;
      }

      final inWindow = !c.dueDate.isAfter(horizonEnd);
      if (!inWindow) continue;

      final isOver = c.dueDate.isBefore(today);
      final isToday = c.dueDate.jdn == today.jdn;
      final item = FinancePlanningItem(
        id: c.id,
        title: c.title,
        amountCents: remaining,
        dueDate: c.dueDate,
        bucket: c.direction == CommitmentDirection.outflow
            ? FinancePlanningBucket.scheduled
            : FinancePlanningBucket.expected,
        isOverdue: isOver,
        isDueToday: isToday,
        isPartial: c.status == CommitmentStatus.partial,
        isRecurring: (c.recurringRuleId?.trim().isNotEmpty ?? false),
        isMaterialized: true,
        commitmentId: c.id,
      );
      if (c.direction == CommitmentDirection.outflow) {
        scheduled.add(item);
        if (isOver) overdue.add(item);
        if (isToday) dueToday.add(item);
      } else {
        expected.add(item);
      }
    }

    // 2. Unmaterialized active recurring rules inside horizon.
    var hasGregorianRecurring = false;
    for (final rule in recurringRules) {
      if (!rule.isActive) continue;
      if (rule.frequency == RecurrenceFrequency.monthly ||
          rule.frequency == RecurrenceFrequency.quarterly ||
          rule.frequency == RecurrenceFrequency.yearly) {
        hasGregorianRecurring = true;
      }
      if (rule.ruleType == RecurringRuleType.transfer) continue;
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
              classifications: classifications,
            );
      } else if (accountId != null && accountId.isNotEmpty) {
        final acc = accountById[accountId];
        isEligibleEtb =
            acc != null && DoubleEntryEngine.isActiveVerifiedEtbAccount(acc);
      } else {
        isEligibleEtb = false;
      }

      if (!isEligibleEtb) {
        if (!rule.nextOccurrenceDate.isAfter(horizonEnd)) {
          uncertain.add(
            FinancePlanningItem(
              id: 'rule-unc-${rule.id}',
              title: rule.title,
              amountCents: rule.amountCents,
              dueDate: rule.nextOccurrenceDate,
              bucket: FinancePlanningBucket.uncertain,
              isOverdue: rule.nextOccurrenceDate.isBefore(today),
              isDueToday: rule.nextOccurrenceDate.jdn == today.jdn,
              isRecurring: true,
              uncertaintyReason: 'Missing verified ETB account link',
            ),
          );
        }
        continue;
      }

      final dueDates = RecurringEngine.collectDueOccurrences(
        rule: rule,
        asOfDate: horizonEnd,
      );
      for (final occDate in dueDates) {
        final occIso = occDate.toIsoString();
        final comId = 'com-rec-${rule.id}-$occIso';
        if (materializedCommitmentIds.contains(comId)) continue;
        if (materializedRuleDateKeys.contains('${rule.id}:$occIso')) continue;
        if (postedRecurringKeys.contains('rec:${rule.id}:$occIso')) continue;

        final isOver = occDate.isBefore(today);
        final isToday = occDate.jdn == today.jdn;
        final isIncome = rule.ruleType == RecurringRuleType.income;
        final item = FinancePlanningItem(
          id: comId,
          title: rule.title,
          amountCents: rule.amountCents,
          dueDate: occDate,
          bucket: isIncome
              ? FinancePlanningBucket.expected
              : FinancePlanningBucket.scheduled,
          isOverdue: isOver,
          isDueToday: isToday,
          isRecurring: true,
          isMaterialized: false,
        );
        if (isIncome) {
          expected.add(item);
        } else {
          scheduled.add(item);
          if (isOver) overdue.add(item);
          if (isToday) dueToday.add(item);
        }
      }
    }

    // 3. Active ETB receivables and payables (distinct from liquid cash!).
    var totalRec = 0;
    var totalPay = 0;
    for (final d in debts) {
      if (d.status != DebtStatus.active) continue;
      if (!DoubleEntryEngine.isDebtEligibleEtb(
        d,
        entryById: entryById,
        classifications: classifications,
      )) {
        continue;
      }
      final rem = math.max(0, d.outstandingCents);
      if (rem <= 0) continue;
      final parsedDue = CalendarDate.tryParse(d.dueDate);
      final personName =
          d.partyId != null ? partyById[d.partyId!]?.name : null;
      final title = (d.description != null && d.description!.trim().isNotEmpty)
          ? d.description!.trim()
          : (personName ??
              (d.debtType == DebtType.receivable ? 'Receivable' : 'Payable'));
      final isOver = parsedDue != null && parsedDue.isBefore(today);
      final isToday = parsedDue != null && parsedDue.jdn == today.jdn;

      final item = FinancePlanningItem(
        id: d.id,
        title: title,
        amountCents: rem,
        dueDate: parsedDue,
        bucket: d.debtType == DebtType.receivable
            ? FinancePlanningBucket.receivable
            : FinancePlanningBucket.payable,
        isOverdue: isOver,
        isDueToday: isToday,
        debtId: d.id,
        partyId: d.partyId,
        uncertaintyReason: parsedDue == null ? 'No due date set' : null,
      );
      if (d.debtType == DebtType.receivable) {
        receivables.add(item);
        totalRec += rem;
      } else {
        payables.add(item);
        totalPay += rem;
      }
    }

    int compareByDue(FinancePlanningItem a, FinancePlanningItem b) {
      if (a.isOverdue != b.isOverdue) return a.isOverdue ? -1 : 1;
      if (a.dueDate == null && b.dueDate != null) return 1;
      if (a.dueDate != null && b.dueDate == null) return -1;
      if (a.dueDate != null && b.dueDate != null) {
        final cmp = a.dueDate!.jdn.compareTo(b.dueDate!.jdn);
        if (cmp != 0) return cmp;
      }
      return b.amountCents.compareTo(a.amountCents);
    }

    overdue.sort(compareByDue);
    dueToday.sort(compareByDue);
    scheduled.sort(compareByDue);
    expected.sort(compareByDue);
    receivables.sort(compareByDue);
    payables.sort(compareByDue);
    uncertain.sort(compareByDue);

    final scheduledTotal = scheduled.fold<int>(0, (s, i) => s + i.amountCents);
    final overdueTotal = overdue.fold<int>(0, (s, i) => s + i.amountCents);
    final expectedTotal = expected.fold<int>(0, (s, i) => s + i.amountCents);

    // Only project when scheduled outflows exist; never add expected inflows
    // or receivables into available cash.
    final int? projectedAfterScheduled = scheduled.isNotEmpty
        ? breakdown.liquidCashCents - scheduledTotal
        : null;

    return FinancePlanningOutlook(
      today: today,
      horizonEnd: horizonEnd,
      actualLiquidCashCents: breakdown.liquidCashCents,
      actualVaultSavingsCents: breakdown.vaultSavingsCents,
      scheduledOutflowTotalCents: scheduledTotal,
      overdueOutflowTotalCents: overdueTotal,
      expectedInflowTotalCents: expectedTotal,
      totalReceivablesCents: totalRec,
      totalPayablesCents: totalPay,
      projectedAfterScheduledCents: projectedAfterScheduled,
      hasGregorianRecurringRules: hasGregorianRecurring,
      overdueItems: List.unmodifiable(overdue),
      dueTodayItems: List.unmodifiable(dueToday),
      scheduledOutflows: List.unmodifiable(scheduled),
      expectedInflows: List.unmodifiable(expected),
      receivables: List.unmodifiable(receivables),
      payables: List.unmodifiable(payables),
      uncertainItems: List.unmodifiable(uncertain),
    );
  }

  // ---------------------------------------------------------------------------
  // Deterministic Explainable Insights (max 2 per view, zero ML)
  // ---------------------------------------------------------------------------

  static List<FinanceReportInsight> buildInsights({
    required FinanceReportPeriod period,
    required FinanceFairComparison comparison,
    required FinanceCategoryReportBundle categories,
    required FinancePlanningOutlook outlook,
    required int pendingSmsDraftCount,
    required List<AccountModel> accounts,
    required List<JournalEntryModel> entries,
    required List<PostingModel> postings,
    required Map<String, EntryCurrencyClassification> classifications,
    int maxInsights = 2,
  }) {
    final candidates = <FinanceReportInsight>[];
    final cur = comparison.current;

    // 1. Unreviewed SMS drafts affecting accuracy.
    if (pendingSmsDraftCount > 0) {
      candidates.add(
        FinanceReportInsight(
          kind: FinanceInsightKind.pendingSmsDrafts,
          tone: FinanceInsightTone.info,
          title: pendingSmsDraftCount == 1
              ? '1 bank SMS isn\'t included yet'
              : '$pendingSmsDraftCount bank SMS messages aren\'t included yet',
          body: 'Review pending messages so these totals stay complete.',
          evidenceLabel: 'SMS Inbox',
          action: FinanceInsightAction.smsDrafts,
          actionLabel: 'Review SMS',
        ),
      );
    }

    // 2. Upcoming overdue or shortfall obligations.
    if (outlook.overdueItems.isNotEmpty) {
      candidates.add(
        FinanceReportInsight(
          kind: FinanceInsightKind.upcomingObligations,
          tone: FinanceInsightTone.warning,
          title: outlook.overdueItems.length == 1
              ? '1 bill looks overdue (${formatCompactEtb(outlook.overdueOutflowTotalCents)})'
              : '${outlook.overdueItems.length} bills look overdue '
                  '(${formatCompactEtb(outlook.overdueOutflowTotalCents)})',
          body: 'Check whether these have been paid or still need attention.',
          evidenceLabel: 'Scheduled commitments',
          action: FinanceInsightAction.plan,
          actionLabel: 'Open Plan',
        ),
      );
    } else if (outlook.hasScheduledShortfall) {
      candidates.add(
        FinanceReportInsight(
          kind: FinanceInsightKind.upcomingObligations,
          tone: FinanceInsightTone.warning,
          title: 'Scheduled bills exceed current liquid cash',
          body: '${formatCompactEtb(outlook.scheduledOutflowTotalCents)} is '
              'scheduled before ${formatEthiopianRangeLabel(outlook.horizonEnd, outlook.horizonEnd)}.',
          evidenceLabel: 'Actual cash vs scheduled',
          action: FinanceInsightAction.plan,
          actionLabel: 'Open Plan',
        ),
      );
    }

    // 3. Spending vs cash-movement gap (receivable-funded / third-party-paid).
    if (cur.nonCashFundedExpenseCents > 0) {
      final parts = <String>[
        if (cur.receivableFundedExpenseCents > 0)
          '${formatCompactEtb(cur.receivableFundedExpenseCents)} from '
              'receivables',
        if (cur.thirdPartyPaidExpenseCents > 0)
          '${formatCompactEtb(cur.thirdPartyPaidExpenseCents)} paid by someone '
              'else',
      ];
      candidates.add(
        FinanceReportInsight(
          kind: FinanceInsightKind.spendingVsCashGap,
          tone: FinanceInsightTone.info,
          title: 'Not all spending left your bank yet',
          body: '${parts.join(' and ')} counted as spending without lowering '
              'your liquid cash.',
          evidenceLabel: 'Recorded entries',
          action: FinanceInsightAction.transactions,
          actionLabel: 'View entries',
          drilldownStartIso: period.startIso,
          drilldownEndIso: period.endIso,
        ),
      );
    }

    // 4. Unusual total spending vs median of prior 4 equivalent periods.
    // Suppressed in Pagume or against Pagume baseline.
    if (!period.isExtendedRange &&
        !period.isPagume &&
        !period.baselineIsPagume &&
        (period.tabMode == FinanceReportsTabMode.week ||
            period.tabMode == FinanceReportsTabMode.month)) {
      final priorTotals = <int>[];
      for (var k = 1; k <= 4; k++) {
        final CalendarDate pStart;
        final CalendarDate pEnd;
        if (period.tabMode == FinanceReportsTabMode.week) {
          pStart = period.start.subtractDays(k * 7);
          pEnd = pStart.addDays(period.elapsedDays - 1);
        } else {
          var probe = EthiopianDate(
            year: period.ethYear,
            month: period.ethMonth,
            day: 1,
          );
          for (var j = 0; j < k; j++) {
            probe = probe.previousMonth();
          }
          if (probe.month == 13) continue; // skip Pagume baseline
          pStart = probe.toCalendarDate();
          final endDay = math.min(period.elapsedDays, probe.daysInMonth);
          pEnd = EthiopianDate(
            year: probe.year,
            month: probe.month,
            day: endDay,
          ).toCalendarDate();
        }
        final sum = calculateOccurrenceSummary(
          accounts: accounts,
          entries: entries,
          postings: postings,
          classifications: classifications,
          startDateIso: pStart.toIsoString(),
          endDateIso: pEnd.toIsoString(),
        );
        if (sum.expenseEntryCount > 0 || sum.expenseCents > 0) {
          priorTotals.add(sum.expenseCents);
        }
      }
      if (priorTotals.length >= minSpikePriorPeriods) {
        final median = _medianInt(priorTotals);
        final delta = cur.expenseCents - median;
        if (median > 0 &&
            cur.expenseCents > median * minSpikeMultiplier &&
            delta >= minSpikeDeltaCents) {
          final ratio = (cur.expenseCents / median).toStringAsFixed(1);
          candidates.add(
            FinanceReportInsight(
              kind: FinanceInsightKind.unusualSpending,
              tone: FinanceInsightTone.warning,
              title: 'Spending is ${ratio}× your recent median',
              body: '${formatCompactEtb(cur.expenseCents)} vs a typical '
                  '${formatCompactEtb(median)} across the last '
                  '${priorTotals.length} comparable periods.',
              evidenceLabel: 'Median of ${priorTotals.length} periods',
              action: FinanceInsightAction.transactions,
              actionLabel: 'Inspect spending',
              drilldownStartIso: period.startIso,
              drilldownEndIso: period.endIso,
            ),
          );
        }
      }
    }

    // 5. Spending pace vs prior completed Ethiopian months (Month view only).
    if (period.extendedMode == FinanceExtendedRangeMode.none &&
        period.tabMode == FinanceReportsTabMode.month &&
        !period.isPagume &&
        period.isPartialPeriod &&
        period.elapsedDays >= minPaceElapsedDays) {
      final paceTotals = <int>[];
      var probe = EthiopianDate(
        year: period.ethYear,
        month: period.ethMonth,
        day: 1,
      );
      for (var k = 0; k < 4 && paceTotals.length < 3; k++) {
        probe = probe.previousMonth();
        if (probe.month == 13) continue; // skip Pagume
        final pStart = probe.toCalendarDate();
        final pEnd = EthiopianDate(
          year: probe.year,
          month: probe.month,
          day: math.min(period.elapsedDays, probe.daysInMonth),
        ).toCalendarDate();
        final sum = calculateOccurrenceSummary(
          accounts: accounts,
          entries: entries,
          postings: postings,
          classifications: classifications,
          startDateIso: pStart.toIsoString(),
          endDateIso: pEnd.toIsoString(),
        );
        if (sum.expenseEntryCount > 0) paceTotals.add(sum.expenseCents);
      }
      if (paceTotals.length >= minPacePriorMonths) {
        final avg = (paceTotals.fold<int>(0, (s, v) => s + v) /
                paceTotals.length)
            .round();
        final delta = cur.expenseCents - avg;
        if (avg > 0 &&
            delta.abs() >= minPaceDeltaCents &&
            (delta.abs() / avg) >= minPaceRatioDelta) {
          final isFaster = delta > 0;
          candidates.add(
            FinanceReportInsight(
              kind: FinanceInsightKind.spendingPace,
              tone: isFaster
                  ? FinanceInsightTone.warning
                  : FinanceInsightTone.positive,
              title: isFaster
                  ? 'Spending is running ahead of your usual pace'
                  : 'Spending is calmer than your usual pace',
              body: 'Through day ${period.elapsedDays}: '
                  '${formatCompactEtb(cur.expenseCents)} vs '
                  '${formatCompactEtb(avg)} average for the same days across '
                  'the last ${paceTotals.length} months.',
              evidenceLabel: 'All recorded expenses',
              action: FinanceInsightAction.transactions,
              actionLabel: 'View month',
              drilldownStartIso: period.startIso,
              drilldownEndIso: period.effectiveComparisonEndIso,
            ),
          );
        }
      }
    }

    // 6. Recorded transaction fees quietly adding up.
    if (cur.feeCount >= minFeeInsightCount &&
        cur.feeCents >= minFeeInsightCents) {
      candidates.add(
        FinanceReportInsight(
          kind: FinanceInsightKind.recordedFees,
          tone: FinanceInsightTone.neutral,
          title: 'Fees added up to ${formatCompactEtb(cur.feeCents)}',
          body: 'From ${cur.feeCount} recorded bank or transfer fees in this '
              'period.',
          evidenceLabel: 'Recorded fees category',
          action: FinanceInsightAction.category,
          actionLabel: 'View fees',
          drilldownStartIso: period.startIso,
          drilldownEndIso: period.endIso,
          drilldownCategoryIds: const {SystemControlAccounts.feeCategoryId},
        ),
      );
    }

    // 7. Large one-off expense context.
    if (cur.expenseEntryCount >= minOneOffEntryCount &&
        cur.expenseCents > 0 &&
        cur.largestExpenseEntryId != null &&
        cur.largestExpenseCents >= cur.expenseCents * minOneOffShare) {
      final rest = math.max(0, cur.expenseCents - cur.largestExpenseCents);
      final title = (cur.largestExpenseTitle?.trim().isNotEmpty ?? false)
          ? cur.largestExpenseTitle!.trim()
          : 'One large expense';
      candidates.add(
        FinanceReportInsight(
          kind: FinanceInsightKind.largeOneOff,
          tone: FinanceInsightTone.neutral,
          title: 'One entry drove a big share of spending',
          body: 'Without "$title" (${formatCompactEtb(cur.largestExpenseCents)}), '
              'your remaining spending was ${formatCompactEtb(rest)}.',
          evidenceLabel: 'Largest recorded entry',
          action: FinanceInsightAction.entryDetail,
          actionLabel: 'Open entry',
          drilldownEntryId: cur.largestExpenseEntryId,
        ),
      );
    }

    // 8. Largest spending category driver.
    if (cur.expenseEntryCount >= minTopCategoryEntryCount &&
        categories.report.rows.isNotEmpty &&
        categories.report.totalExpenseCents > 0) {
      final topRow = categories.report.rows.firstWhere(
        (r) => r.categoryId != SystemControlAccounts.feeCategoryId,
        orElse: () => categories.report.rows.first,
      );
      if (topRow.exactShareRatio >= minTopCategoryShare) {
        candidates.add(
          FinanceReportInsight(
            kind: FinanceInsightKind.topCategory,
            tone: FinanceInsightTone.neutral,
            title: '${topRow.categoryName} led your spending '
                '(${topRow.sharePercent}%)',
            body: '${formatCompactEtb(topRow.rollupCents)} of '
                '${formatCompactEtb(categories.report.totalExpenseCents)} '
                'total recorded expenses.',
            evidenceLabel: 'Category breakdown',
            action: FinanceInsightAction.category,
            actionLabel: 'View category',
            drilldownStartIso: period.startIso,
            drilldownEndIso: period.endIso,
            drilldownCategoryIds: collectCategorySubtreeIds(topRow),
          ),
        );
      }
    }

    // 9. Genuine positive observation when nothing urgent fired.
    if (candidates.isEmpty &&
        comparison.hasBaselineHistory &&
        period.isFairTotalComparison &&
        cur.expenseCents < comparison.previous.expenseCents &&
        cur.netCents >= 0 &&
        cur.expenseEntryCount > 0) {
      final savedDelta = comparison.previous.expenseCents - cur.expenseCents;
      candidates.add(
        FinanceReportInsight(
          kind: FinanceInsightKind.calmPace,
          tone: FinanceInsightTone.positive,
          title: 'Spending is ${formatCompactEtb(savedDelta)} below '
              '${period.baselineLabel.toLowerCase()}',
          body: 'Left over after recorded expenses: '
              '${formatCompactEtb(cur.netCents)}.',
          evidenceLabel: 'Period comparison',
          action: FinanceInsightAction.none,
        ),
      );
    }

    return List.unmodifiable(candidates.take(math.max(0, maxInsights)));
  }

  static Set<String> collectCategorySubtreeIds(CategorySpendRow row) {
    final ids = <String>{row.categoryId};
    for (final child in row.children) {
      ids.addAll(collectCategorySubtreeIds(child));
    }
    return ids;
  }
}
