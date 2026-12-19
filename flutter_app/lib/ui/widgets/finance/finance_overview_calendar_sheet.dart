import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/finance_models.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';
import 'finance_transaction_detail_sheet.dart';

/// Visual polarity used for a calendar activity row inside an account group.
enum FinanceCalendarRowTone {
  inflow,
  outflow,
  transfer,
  neutral,
}

/// Activity indicator metadata for a single civil day in the month grid.
@immutable
class FinanceCalendarDayMarker {
  final bool hasInflow;
  final bool hasOutflow;
  final bool hasTransfer;
  final int count;

  const FinanceCalendarDayMarker({
    required this.hasInflow,
    required this.hasOutflow,
    required this.hasTransfer,
    required this.count,
  });

  bool get hasAny => count > 0;
}

/// A single transaction row projected into a specific account group.
@immutable
class FinanceCalendarAccountRowItem {
  final UnifiedTransactionViewModel viewModel;
  final String accountId;
  final String amountText;
  final FinanceCalendarRowTone tone;
  final String? transferDirectionLabel;
  final String subtitle;

  const FinanceCalendarAccountRowItem({
    required this.viewModel,
    required this.accountId,
    required this.amountText,
    required this.tone,
    required this.subtitle,
    this.transferDirectionLabel,
  });
}

/// Non-empty group of transactions for a single user account on a date.
@immutable
class FinanceCalendarAccountGroup {
  final String accountId;
  final String accountName;
  final List<FinanceCalendarAccountRowItem> items;

  const FinanceCalendarAccountGroup({
    required this.accountId,
    required this.accountName,
    required this.items,
  });
}

/// Grouped transactions and deduplicated day totals for a single date.
///
/// Multi-account transfers appear inside each participating user account group
/// with account-relative direction and sign, while [transactionCount],
/// [inflowCents], [outflowCents], and [transferCount] deduplicate by
/// `entryId` so transfers are never double-counted.
@immutable
class FinanceCalendarDayGroupResult {
  final List<FinanceCalendarAccountGroup> accountGroups;
  final int transactionCount;
  final int inflowCents;
  final int outflowCents;
  final int transferCount;

  const FinanceCalendarDayGroupResult({
    required this.accountGroups,
    required this.transactionCount,
    required this.inflowCents,
    required this.outflowCents,
    required this.transferCount,
  });

  bool get isEmpty => accountGroups.isEmpty;
}

/// Finance-specific iOS-inspired Calendar Activity Explorer modal bottom sheet.
///
/// Reuses Daywell's core civil date engine (`CalendarDate`, `EthiopianDate`,
/// `CalendarMetadata`, `LocalDateTime`, `SharedDateFormatter`) without
/// embedding or modifying the global Calendar module UI.
class FinanceOverviewCalendarSheet extends StatefulWidget {
  final FinanceController controller;
  final ScrollController scrollController;
  final CalendarDate initialDate;
  final VoidCallback? onOpenSmsDrafts;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const FinanceOverviewCalendarSheet({
    super.key,
    required this.controller,
    required this.scrollController,
    required this.initialDate,
    this.onOpenSmsDrafts,
    this.onOpenPeopleBalances,
  });

  static const ValueKey<String> sheetKey =
      ValueKey<String>('finance_overview_calendar_sheet');
  static const ValueKey<String> todayButtonKey =
      ValueKey<String>('finance_overview_calendar_today_btn');
  static const ValueKey<String> closeButtonKey =
      ValueKey<String>('finance_overview_calendar_close_btn');
  static const ValueKey<String> prevMonthButtonKey =
      ValueKey<String>('finance_overview_calendar_prev_month_btn');
  static const ValueKey<String> nextMonthButtonKey =
      ValueKey<String>('finance_overview_calendar_next_month_btn');

  static ValueKey<String> dayCellKey(String isoDate) =>
      ValueKey<String>('finance_overview_calendar_day_$isoDate');

  static ValueKey<String> accountGroupKey(String accountId) =>
      ValueKey<String>('finance_overview_calendar_group_$accountId');

  static ValueKey<String> entryRowKey(String accountId, String entryId) =>
      ValueKey<String>('finance_overview_calendar_row_${accountId}_$entryId');

  /// Opens the Calendar Activity Explorer as a large (~82% height) dismissible
  /// bottom sheet sharing Finance's rounded-top sheet design language.
  static Future<void> show(
    BuildContext context, {
    required FinanceController controller,
    CalendarDate? initialDate,
    VoidCallback? onOpenSmsDrafts,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
  }) async {
    final startDate = initialDate ?? CalendarDate.today();
    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.large,
      initialChildSize: 0.82,
      minChildSize: 0.55,
      maxChildSize: 0.92,
      scrollableBuilder: (
        BuildContext sheetCtx,
        ScrollController controllerScroll,
      ) {
        return FinanceOverviewCalendarSheet(
          controller: controller,
          scrollController: controllerScroll,
          initialDate: startDate,
          onOpenSmsDrafts: onOpenSmsDrafts,
          onOpenPeopleBalances: onOpenPeopleBalances,
        );
      },
    );
  }

  /// Computes activity dot markers keyed by `YYYY-MM-DD` for all active ETB
  /// entries falling inside [monthAnchor]'s Gregorian month.
  static Map<String, FinanceCalendarDayMarker> activityDatesForMonth({
    required CalendarDate monthAnchor,
    required List<UnifiedTransactionViewModel> viewModels,
  }) {
    final startIso = monthAnchor.startOfGregorianMonth.toIsoString();
    final endIso = monthAnchor.endOfGregorianMonth.toIsoString();
    final seenByDate = <String, Set<String>>{};
    final inflowByDate = <String, bool>{};
    final outflowByDate = <String, bool>{};
    final transferByDate = <String, bool>{};

    for (final vm in viewModels) {
      if (!vm.isEtb || vm.isVoided || vm.isSuperseded) continue;
      final dateIso = vm.occurrenceDate;
      if (dateIso.compareTo(startIso) < 0 || dateIso.compareTo(endIso) > 0) {
        continue;
      }
      final seen = seenByDate.putIfAbsent(dateIso, () => <String>{});
      if (!seen.add(vm.entryId)) continue;

      switch (vm.direction) {
        case UnifiedFinancialDirection.inflow:
          inflowByDate[dateIso] = true;
        case UnifiedFinancialDirection.outflow:
          outflowByDate[dateIso] = true;
        case UnifiedFinancialDirection.internalTransfer:
          transferByDate[dateIso] = true;
        case UnifiedFinancialDirection.nonCash:
          // Treat non-cash adjustments as neutral activity if no cash flow exists.
          break;
      }
    }

    final result = <String, FinanceCalendarDayMarker>{};
    for (final entry in seenByDate.entries) {
      final dateIso = entry.key;
      result[dateIso] = FinanceCalendarDayMarker(
        hasInflow: inflowByDate[dateIso] ?? false,
        hasOutflow: outflowByDate[dateIso] ?? false,
        hasTransfer: transferByDate[dateIso] ?? false,
        count: entry.value.length,
      );
    }
    return result;
  }

  /// Groups active ETB transactions for [dateIso] by non-system account.
  ///
  /// Transfers appear under both source and destination accounts with clear
  /// direction subtitles and account-relative signs, while day-level totals
  /// deduplicate by `entryId` and exclude internal transfers from income/expense
  /// sums. Empty account sections are never returned.
  static FinanceCalendarDayGroupResult groupEntriesForDate({
    required String dateIso,
    required List<UnifiedTransactionViewModel> viewModels,
    required List<AccountModel> accounts,
  }) {
    final matching = viewModels
        .where(
          (vm) =>
              vm.isEtb &&
              !vm.isVoided &&
              !vm.isSuperseded &&
              vm.occurrenceDate == dateIso,
        )
        .toList(growable: false)
      ..sort((a, b) {
        final createdCmp = b.createdAt.compareTo(a.createdAt);
        if (createdCmp != 0) return createdCmp;
        return a.entryId.compareTo(b.entryId);
      });

    final seenEntries = <String>{};
    var inflowCents = 0;
    var outflowCents = 0;
    var transferCount = 0;

    final accountOrder = <String, int>{};
    final accountNameById = <String, String>{};
    for (var i = 0; i < accounts.length; i++) {
      final acc = accounts[i];
      accountOrder[acc.id] = i;
      accountNameById[acc.id] = acc.name;
    }

    final grouped = <String, List<FinanceCalendarAccountRowItem>>{};
    final groupLabels = <String, String>{};

    for (final vm in matching) {
      if (seenEntries.add(vm.entryId)) {
        switch (vm.direction) {
          case UnifiedFinancialDirection.inflow:
            inflowCents += vm.amountCents;
          case UnifiedFinancialDirection.outflow:
            outflowCents += vm.amountCents;
          case UnifiedFinancialDirection.internalTransfer:
            transferCount += 1;
          case UnifiedFinancialDirection.nonCash:
            break;
        }
      }

      final nonSystemAccounts = vm.involvedAccounts
          .where((a) => !a.isSystem && a.currencyCode.toUpperCase() == 'ETB')
          .toList(growable: false);

      final targetAccounts = <({String id, String name})>[];
      if (nonSystemAccounts.isNotEmpty) {
        final addedIds = <String>{};
        for (final acc in nonSystemAccounts) {
          if (addedIds.add(acc.id)) {
            targetAccounts.add((
              id: acc.id,
              name: accountNameById[acc.id] ?? acc.name,
            ));
          }
        }
      } else {
        targetAccounts.add((id: '__other__', name: 'Other Activity'));
      }

      for (final target in targetAccounts) {
        groupLabels[target.id] = target.name;
        final item = _buildRowItemForAccount(
          vm: vm,
          accountId: target.id,
          accountNameById: accountNameById,
        );
        grouped.putIfAbsent(target.id, () => <FinanceCalendarAccountRowItem>[])
            .add(item);
      }
    }

    final sortedIds = grouped.keys.toList(growable: false)
      ..sort((a, b) {
        if (a == '__other__') return 1;
        if (b == '__other__') return -1;
        final orderA = accountOrder[a] ?? 1 << 20;
        final orderB = accountOrder[b] ?? 1 << 20;
        if (orderA != orderB) return orderA.compareTo(orderB);
        return (groupLabels[a] ?? a).compareTo(groupLabels[b] ?? b);
      });

    final groups = <FinanceCalendarAccountGroup>[
      for (final id in sortedIds)
        FinanceCalendarAccountGroup(
          accountId: id,
          accountName: groupLabels[id] ?? id,
          items: List<FinanceCalendarAccountRowItem>.unmodifiable(grouped[id]!),
        ),
    ];

    return FinanceCalendarDayGroupResult(
      accountGroups: List<FinanceCalendarAccountGroup>.unmodifiable(groups),
      transactionCount: seenEntries.length,
      inflowCents: inflowCents,
      outflowCents: outflowCents,
      transferCount: transferCount,
    );
  }

  static FinanceCalendarAccountRowItem _buildRowItemForAccount({
    required UnifiedTransactionViewModel vm,
    required String accountId,
    required Map<String, String> accountNameById,
  }) {
    final isTransfer =
        vm.direction == UnifiedFinancialDirection.internalTransfer;
    String? transferDirection;
    String amountText;
    FinanceCalendarRowTone tone;

    if (isTransfer) {
      tone = FinanceCalendarRowTone.transfer;
      final isSource = vm.sourceAccountId == accountId;
      final isDest = vm.destinationAccountId == accountId;
      final base = FinanceUiFormatters.formatEtbCents(vm.amountCents);
      if (isSource && !isDest) {
        final destName = vm.destinationAccountName ??
            accountNameById[vm.destinationAccountId] ??
            'account';
        transferDirection = 'To $destName';
        amountText = '-$base';
      } else if (isDest && !isSource) {
        final srcName = vm.sourceAccountName ??
            accountNameById[vm.sourceAccountId] ??
            'account';
        transferDirection = 'From $srcName';
        amountText = '+$base';
      } else {
        transferDirection = vm.accountsDisplayLabel;
        amountText = base;
      }
    } else {
      amountText = FinanceTransactionDetailSheet.formatVmSignedAmount(vm);
      tone = switch (vm.direction) {
        UnifiedFinancialDirection.inflow => FinanceCalendarRowTone.inflow,
        UnifiedFinancialDirection.outflow => FinanceCalendarRowTone.outflow,
        UnifiedFinancialDirection.internalTransfer =>
          FinanceCalendarRowTone.transfer,
        UnifiedFinancialDirection.nonCash => FinanceCalendarRowTone.neutral,
      };
    }

    final localTime = LocalDateTime.fromUtcInstant(vm.createdAt.toUtc());
    final hasNonMidnightTime =
        localTime.hour != 0 || localTime.minute != 0;
    final timeLabel = hasNonMidnightTime
        ? '${localTime.hour.toString().padLeft(2, '0')}:'
            '${localTime.minute.toString().padLeft(2, '0')}'
        : null;

    final subtitleParts = <String>[
      vm.typeLabel,
      if (transferDirection != null && transferDirection.isNotEmpty)
        transferDirection
      else if (vm.counterpartyName != null && vm.counterpartyName!.isNotEmpty)
        vm.counterpartyName!
      else if (vm.categoryName != null && vm.categoryName!.isNotEmpty)
        vm.categoryName!,
      if (timeLabel != null) timeLabel,
    ];

    return FinanceCalendarAccountRowItem(
      viewModel: vm,
      accountId: accountId,
      amountText: amountText,
      tone: tone,
      transferDirectionLabel: transferDirection,
      subtitle: subtitleParts.join(' · '),
    );
  }

  @override
  State<FinanceOverviewCalendarSheet> createState() =>
      _FinanceOverviewCalendarSheetState();
}

class _FinanceOverviewCalendarSheetState
    extends State<FinanceOverviewCalendarSheet> {
  late CalendarDate _displayedMonth;
  late CalendarDate _selectedDate;

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate;
    _displayedMonth = widget.initialDate.startOfGregorianMonth;
  }

  void _selectToday() {
    final today = CalendarDate.today();
    setState(() {
      _selectedDate = today;
      _displayedMonth = today.startOfGregorianMonth;
    });
  }

  void _goPreviousMonth() {
    setState(() {
      _displayedMonth =
          _displayedMonth.previousGregorianMonth().startOfGregorianMonth;
    });
  }

  void _goNextMonth() {
    setState(() {
      _displayedMonth =
          _displayedMonth.nextGregorianMonth().startOfGregorianMonth;
    });
  }

  String _ethiopianMonthSubtitle() {
    final startEth = _displayedMonth.startOfGregorianMonth.toEthiopian();
    final endEth = _displayedMonth.endOfGregorianMonth.toEthiopian();
    if (startEth.year == endEth.year && startEth.month == endEth.month) {
      return '${startEth.englishMonthName} ${startEth.year}';
    }
    if (startEth.year == endEth.year) {
      return '${startEth.englishMonthName} – '
          '${endEth.englishMonthName} ${endEth.year}';
    }
    return '${startEth.englishMonthName} ${startEth.year} – '
        '${endEth.englishMonthName} ${endEth.year}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) {
        final state = widget.controller.state;
        final semantic = context.daywellColors;
        final metrics = context.daywellMetrics;
        final hairline = context.daywellHairline;
        final today = CalendarDate.today();

        final allViewModels = UnifiedTransactionPresenter.presentAll(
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

        final monthMarkers = FinanceOverviewCalendarSheet.activityDatesForMonth(
          monthAnchor: _displayedMonth,
          viewModels: allViewModels,
        );
        final selectedIso = _selectedDate.toIsoString();
        final dayResult = FinanceOverviewCalendarSheet.groupEntriesForDate(
          dateIso: selectedIso,
          viewModels: allViewModels,
          accounts: state.accounts,
        );
        final selectedEth = _selectedDate.toEthiopian();
        final isTodaySelected = _selectedDate.isSameDay(today);

        return ListView(
          key: FinanceOverviewCalendarSheet.sheetKey,
          controller: widget.scrollController,
          padding: EdgeInsets.fromLTRB(
            metrics.screenMarginHorizontal,
            metrics.spacingXxs,
            metrics.screenMarginHorizontal,
            metrics.spacingXl,
          ),
          children: [
            // Header row
            Wrap(
              spacing: metrics.spacingSm,
              runSpacing: metrics.spacingXxs,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Activity',
                        style: DaywellTypography.title3(
                          color: semantic.labelPrimary,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      _ethiopianMonthSubtitle(),
                      style: DaywellTypography.caption1(
                        color: semantic.labelSecondary,
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DaywellButton.finance(
                      key: FinanceOverviewCalendarSheet.todayButtonKey,
                      label: 'Today',
                      variant: DaywellFinanceButtonVariant.plain,
                      size: DaywellFinanceButtonSize.small,
                      onPressed: isTodaySelected &&
                              _displayedMonth.year == today.year &&
                              _displayedMonth.month == today.month
                          ? null
                          : _selectToday,
                    ),
                    SizedBox(width: metrics.spacingXxs),
                    Semantics(
                      button: true,
                      label: 'Close activity calendar',
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: FinanceOverviewCalendarSheet.closeButtonKey,
                          borderRadius:
                              BorderRadius.circular(metrics.minTouchTarget),
                          onTap: () => Navigator.of(context).pop(),
                          child: SizedBox(
                            width: metrics.minTouchTarget,
                            height: metrics.minTouchTarget,
                            child: Center(
                              child: Container(
                                width: 30.0,
                                height: 30.0,
                                decoration: BoxDecoration(
                                  color: semantic.fillSecondary,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  DaywellIcons.close,
                                  size: DaywellIconSize.xs,
                                  color: semantic.labelSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            SizedBox(height: metrics.spacingSm),

            // Compact calendar container (secondary visual weight)
            DaywellCard.finance(
              padding: EdgeInsets.fromLTRB(
                metrics.spacingXs,
                metrics.spacingXxs,
                metrics.spacingXs,
                metrics.spacingXs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildMonthNavHeader(context),
                  SizedBox(height: metrics.spacingXxs),
                  _buildWeekdayRow(context),
                  _buildMonthGrid(
                    context,
                    today: today,
                    markers: monthMarkers,
                  ),
                ],
              ),
            ),

            SizedBox(height: metrics.spacingMd),
            Divider(
              height: hairline,
              thickness: hairline,
              color: semantic.separator.withValues(alpha: 0.65),
            ),
            SizedBox(height: metrics.spacingCompact),

            // Selected date header + deduplicated summary
            _buildSelectedDayHeader(
              context,
              selectedEth: selectedEth,
              dayResult: dayResult,
            ),
            SizedBox(height: metrics.spacingSm),

            // Unified vertically scrollable list grouped by account
            if (dayResult.isEmpty)
              DaywellEmptyState.finance(
                icon: DaywellIcons.calendarMonth,
                message: 'No activity on this date',
                subtitle: 'Choose another highlighted date to inspect entries.',
                compact: true,
                grouped: true,
              )
            else
              for (var g = 0; g < dayResult.accountGroups.length; g++) ...[
                if (g > 0) SizedBox(height: metrics.spacingCompact),
                _buildAccountGroupSection(
                  context,
                  group: dayResult.accountGroups[g],
                ),
              ],
          ],
        );
      },
    );
  }

  Widget _buildMonthNavHeader(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final monthLabel =
        '${_displayedMonth.gregorianFullMonthName} ${_displayedMonth.year}';

    return Row(
      children: [
        Semantics(
          button: true,
          label: 'Previous month',
          child: InkWell(
            key: FinanceOverviewCalendarSheet.prevMonthButtonKey,
            borderRadius: BorderRadius.circular(metrics.smallRadius),
            onTap: _goPreviousMonth,
            child: SizedBox(
              width: metrics.minTouchTarget,
              height: metrics.minTouchTarget,
              child: Icon(
                DaywellIcons.chevronLeft,
                size: DaywellIconSize.sm,
                color: semantic.tint,
              ),
            ),
          ),
        ),
        Expanded(
          child: Text(
            monthLabel,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DaywellTypography.subhead(
              color: semantic.labelPrimary,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        Semantics(
          button: true,
          label: 'Next month',
          child: InkWell(
            key: FinanceOverviewCalendarSheet.nextMonthButtonKey,
            borderRadius: BorderRadius.circular(metrics.smallRadius),
            onTap: _goNextMonth,
            child: SizedBox(
              width: metrics.minTouchTarget,
              height: metrics.minTouchTarget,
              child: Icon(
                DaywellIcons.chevronRight,
                size: DaywellIconSize.sm,
                color: semantic.tint,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWeekdayRow(BuildContext context) {
    final semantic = context.daywellColors;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final useSingleLetter =
            constraints.maxWidth < 300.0 || textScale >= 1.5;
        return Row(
          children: [
            for (final shortName in CalendarMetadata.weekdayShortEnglishNames)
              Expanded(
                child: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4.0),
                    child: Text(
                      useSingleLetter ? shortName.substring(0, 1) : shortName,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DaywellTypography.caption2(
                        color: semantic.labelTertiary,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildMonthGrid(
    BuildContext context, {
    required CalendarDate today,
    required Map<String, FinanceCalendarDayMarker> markers,
  }) {
    final days = CalendarDate.monthDaysGrid(
      CalendarSystem.gregorian,
      _displayedMonth.year,
      _displayedMonth.month,
    );
    final leadingEmpty = days.first.weekday - 1;
    final totalCells = ((leadingEmpty + days.length + 6) ~/ 7) * 7;
    final rowCount = totalCells ~/ 7;

    return Column(
      children: [
        for (var r = 0; r < rowCount; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: () {
                    final cellIndex = r * 7 + c;
                    final dayIndex = cellIndex - leadingEmpty;
                    if (dayIndex < 0 || dayIndex >= days.length) {
                      return const SizedBox(height: 44.0);
                    }
                    final date = days[dayIndex];
                    final iso = date.toIsoString();
                    final marker = markers[iso];
                    final isSelected = date.isSameDay(_selectedDate);
                    final isToday = date.isSameDay(today);
                    return _buildDayCell(
                      context,
                      date: date,
                      iso: iso,
                      isSelected: isSelected,
                      isToday: isToday,
                      marker: marker,
                    );
                  }(),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildDayCell(
    BuildContext context, {
    required CalendarDate date,
    required String iso,
    required bool isSelected,
    required bool isToday,
    required FinanceCalendarDayMarker? marker,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hasActivity = marker != null && marker.hasAny;
    final dateLabel = SharedDateFormatter.formatGregorianLong(date);
    final semanticParts = <String>[
      dateLabel,
      if (isToday) 'Today',
      if (isSelected) 'Selected',
      if (hasActivity)
        '${marker.count} ${marker.count == 1 ? 'transaction' : 'transactions'}',
    ];

    final colorScheme = Theme.of(context).colorScheme;
    final onTint = colorScheme.onPrimary;
    final dotColors = <Color>[
      if (marker != null && marker.hasInflow)
        isSelected ? onTint : semantic.income,
      if (marker != null && marker.hasOutflow)
        isSelected ? onTint : semantic.expense,
      if (marker != null && marker.hasTransfer)
        isSelected ? onTint : semantic.transfer,
    ];

    final Color textColor = isSelected
        ? onTint
        : isToday
            ? semantic.tint
            : semantic.labelPrimary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: semanticParts.join(', '),
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: FinanceOverviewCalendarSheet.dayCellKey(iso),
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          onTap: () => setState(() => _selectedDate = date),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 30.0,
                  height: 30.0,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isSelected ? semantic.tint : Colors.transparent,
                    shape: BoxShape.circle,
                    border: !isSelected && isToday
                        ? Border.all(color: semantic.tint, width: 1.5)
                        : null,
                  ),
                  child: Text(
                    '${date.day}',
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: DaywellTypography.withTabularFigures(
                      DaywellTypography.footnote(color: textColor),
                    ).copyWith(
                      fontWeight: isSelected || isToday
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
                const SizedBox(height: 2.0),
                SizedBox(
                  height: 5.0,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (dotColors.isNotEmpty)
                        for (var i = 0; i < dotColors.length; i++) ...[
                          if (i > 0) const SizedBox(width: 2.0),
                          Container(
                            width: 4.0,
                            height: 4.0,
                            decoration: BoxDecoration(
                              color: dotColors[i],
                              shape: BoxShape.circle,
                            ),
                          ),
                        ]
                      else if (hasActivity)
                        Container(
                          width: 4.0,
                          height: 4.0,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? onTint
                                : semantic.labelTertiary,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedDayHeader(
    BuildContext context, {
    required EthiopianDate selectedEth,
    required FinanceCalendarDayGroupResult dayResult,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final primaryDate = SharedDateFormatter.formatGregorianLong(_selectedDate);
    final ethDate = SharedDateFormatter.formatEthiopian(
      selectedEth,
      useAmharic: false,
      includeEra: false,
    );

    final summaryParts = <String>[
      if (dayResult.transactionCount == 0)
        'No entries'
      else
        '${dayResult.transactionCount} '
            '${dayResult.transactionCount == 1 ? 'transaction' : 'transactions'}',
      if (dayResult.inflowCents > 0)
        '+${FinanceUiFormatters.formatEtbCents(dayResult.inflowCents)}',
      if (dayResult.outflowCents > 0)
        '−${FinanceUiFormatters.formatEtbCents(dayResult.outflowCents)}',
      if (dayResult.transferCount > 0)
        '${dayResult.transferCount} '
            '${dayResult.transferCount == 1 ? 'transfer' : 'transfers'}',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            primaryDate,
            style: DaywellTypography.headline(
              color: semantic.labelPrimary,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        SizedBox(height: metrics.spacingXxs),
        Wrap(
          spacing: metrics.spacingSm,
          runSpacing: metrics.spacingXxs,
          children: [
            Text(
              ethDate,
              style: DaywellTypography.caption1(
                color: semantic.labelTertiary,
              ),
            ),
            Text(
              summaryParts.join(' · '),
              style: DaywellTypography.withTabularFigures(
                DaywellTypography.caption1(color: semantic.labelSecondary),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAccountGroupSection(
    BuildContext context, {
    required FinanceCalendarAccountGroup group,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      key: FinanceOverviewCalendarSheet.accountGroupKey(group.accountId),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(
            left: metrics.spacingXxs,
            right: metrics.spacingXxs,
            bottom: metrics.spacingXs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  group.accountName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '${group.items.length}',
                style: DaywellTypography.withTabularFigures(
                  DaywellTypography.caption1(color: semantic.labelTertiary),
                ),
              ),
            ],
          ),
        ),
        DaywellGroupedSection.finance(
          separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(
            context,
            leadingWidth: 30.0,
          ),
          children: [
            for (final item in group.items)
              _buildTransactionRow(
                context,
                item: item,
                isDark: isDark,
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildTransactionRow(
    BuildContext context, {
    required FinanceCalendarAccountRowItem item,
    required bool isDark,
  }) {
    final semantic = context.daywellColors;
    final vm = item.viewModel;
    final Color accentColor = switch (item.tone) {
      FinanceCalendarRowTone.inflow => semantic.income,
      FinanceCalendarRowTone.outflow => semantic.expense,
      FinanceCalendarRowTone.transfer => semantic.transfer,
      FinanceCalendarRowTone.neutral => semantic.labelSecondary,
    };
    final IconData icon = switch (vm.transactionType) {
      UnifiedTransactionType.transfer ||
      UnifiedTransactionType.smsSplitTransfer =>
        DaywellIcons.transfer,
      UnifiedTransactionType.lend ||
      UnifiedTransactionType.borrow ||
      UnifiedTransactionType.cashSettlement ||
      UnifiedTransactionType.nonCashSettlement ||
      UnifiedTransactionType.debtWriteOff ||
      UnifiedTransactionType.openingDebt =>
        DaywellIcons.handshake,
      UnifiedTransactionType.expenseRefund => DaywellIcons.undo,
      UnifiedTransactionType.manualSplitExpense ||
      UnifiedTransactionType.smsSplitExpense ||
      UnifiedTransactionType.smsSplitReceivable =>
        DaywellIcons.split,
      _ => switch (item.tone) {
          FinanceCalendarRowTone.inflow => DaywellIcons.arrowDown,
          FinanceCalendarRowTone.outflow => DaywellIcons.arrowUp,
          FinanceCalendarRowTone.transfer => DaywellIcons.transfer,
          FinanceCalendarRowTone.neutral => DaywellIcons.receipt,
        },
    };

    return DaywellListRow(
      key: FinanceOverviewCalendarSheet.entryRowKey(item.accountId, vm.entryId),
      leading: Container(
        width: 30.0,
        height: 30.0,
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: isDark ? 0.18 : 0.10),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: DaywellIconSize.xs,
          color: accentColor,
        ),
      ),
      title: vm.title,
      titleMaxLines: 1,
      subtitle: item.subtitle,
      trailingValue: item.amountText,
      trailingValueColor: accentColor,
      showChevron: true,
      semanticLabel: '${vm.title}, ${item.subtitle}, ${item.amountText}',
      onTap: () => unawaited(
        FinanceTransactionDetailSheet.show(
          context,
          controller: widget.controller,
          initialEntryId: vm.entryId,
          onOpenSmsDrafts: widget.onOpenSmsDrafts,
          onOpenPeopleBalances: widget.onOpenPeopleBalances,
        ),
      ),
    );
  }
}
