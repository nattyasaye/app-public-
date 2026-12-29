import 'package:flutter/material.dart';

import '../../../application/finance/finance_state.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/finance_contracts.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';

/// Snapshot of a single eligible ETB loan for SMS multi-loan settlement UI.
class SmsEligibleDebtRow {
  final DebtModel debt;
  final String originDate;
  final int outstandingCents;

  const SmsEligibleDebtRow({
    required this.debt,
    required this.originDate,
    required this.outstandingCents,
  });
}

/// Summary row for choosing a counterparty in SMS settlement review.
class SmsSettlementPartyOption {
  final PartyModel party;
  final int eligibleCount;
  final int totalOutstandingCents;

  const SmsSettlementPartyOption({
    required this.party,
    required this.eligibleCount,
    required this.totalOutstandingCents,
  });
}

/// Evaluated live allocation state for an SMS repayment/collection draft.
class SmsMultiLoanEvaluation {
  final String? partyId;
  final DebtType debtType;
  final DebtAllocationStrategy strategy;
  final List<SmsEligibleDebtRow> eligibleRows;
  final int totalEligibleCents;
  final int principalCents;
  final DebtSettlementAllocationPlan? plan;
  final List<ManualDebtAllocationInput> manualInputs;
  final int manualAllocatedCents;
  final bool hasInputError;
  final bool hasOverpayment;
  final bool hasLoansChanged;
  final String? errorMessage;

  const SmsMultiLoanEvaluation({
    required this.partyId,
    required this.debtType,
    required this.strategy,
    required this.eligibleRows,
    required this.totalEligibleCents,
    required this.principalCents,
    required this.plan,
    required this.manualInputs,
    required this.manualAllocatedCents,
    required this.hasInputError,
    required this.hasOverpayment,
    required this.hasLoansChanged,
    required this.errorMessage,
  });

  bool get isMultiLoan => eligibleRows.length >= 2;
  bool get isSingleLoan => eligibleRows.length == 1;
  bool get hasNoEligibleLoans =>
      partyId != null && partyId!.trim().isNotEmpty && eligibleRows.isEmpty;
  int get remainingUnallocatedCents => principalCents - manualAllocatedCents;
  bool get canApprove =>
      eligibleRows.isNotEmpty &&
      principalCents > 0 &&
      !hasInputError &&
      !hasOverpayment &&
      errorMessage == null &&
      plan != null;
}

/// Builds a map of `debtId -> outstandingCents` to detect mid-review changes.
Map<String, int> smsEligibleDebtSnapshot(List<SmsEligibleDebtRow> rows) {
  return <String, int>{
    for (final row in rows) row.debt.id: row.outstandingCents,
  };
}

/// Returns `true` when the set of eligible debt IDs or any live balance changed
/// compared to [baseline].
bool didSmsEligibleDebtsChange(
  Map<String, int>? baseline,
  List<SmsEligibleDebtRow> currentRows,
) {
  if (baseline == null) return false;
  if (baseline.length != currentRows.length) return true;
  for (final row in currentRows) {
    final prev = baseline[row.debt.id];
    if (prev == null || prev != row.outstandingCents) return true;
  }
  return false;
}

/// Returns eligible active ETB debts for [partyId] ordered oldest-first via
/// [DoubleEntryEngine.planDebtSettlementAllocations].
List<SmsEligibleDebtRow> resolveSmsEligibleDebtsForParty(
  FinanceModuleState state, {
  required String? partyId,
  required DebtType debtType,
}) {
  final cleanParty = partyId?.trim() ?? '';
  if (cleanParty.isEmpty) return const <SmsEligibleDebtRow>[];
  final candidates = state.debts
      .where(
        (d) =>
            d.partyId == cleanParty &&
            d.debtType == debtType &&
            d.status == DebtStatus.active &&
            d.outstandingCents > 0 &&
            DoubleEntryEngine.isEtb(d.currencyCode),
      )
      .toList();
  final rawTotal = candidates.fold<int>(
    0,
    (sum, d) => sum + d.outstandingCents,
  );
  if (rawTotal <= 0) return const <SmsEligibleDebtRow>[];

  try {
    final baselinePlan = DoubleEntryEngine.planDebtSettlementAllocations(
      partyId: cleanParty,
      debtType: debtType,
      repaymentPrincipalCents: rawTotal,
      debts: state.debts,
      entries: state.journalEntries,
      postings: state.postings,
      accounts: state.accounts,
      existingAllocations: state.settlementAllocations,
      strategy: DebtAllocationStrategy.oldestFirst,
    );
    return <SmsEligibleDebtRow>[
      for (final alloc in baselinePlan.allocations)
        SmsEligibleDebtRow(
          debt: alloc.debt,
          originDate: alloc.originOccurrenceDate,
          outstandingCents: alloc.reconciledOutstandingBeforeCents,
        ),
    ];
  } on DoubleEntryValidationError {
    return const <SmsEligibleDebtRow>[];
  }
}

/// Lists active parties with their count and total of eligible ETB loans.
List<SmsSettlementPartyOption> buildSmsSettlementPartyOptions(
  FinanceModuleState state, {
  required DebtType debtType,
  String? includePartyId,
}) {
  final cleanInclude = includePartyId?.trim() ?? '';
  final options = <SmsSettlementPartyOption>[];
  for (final party in state.parties) {
    if (party.isArchived && party.id != cleanInclude) continue;
    final rows = resolveSmsEligibleDebtsForParty(
      state,
      partyId: party.id,
      debtType: debtType,
    );
    final total = rows.fold<int>(0, (sum, r) => sum + r.outstandingCents);
    options.add(
      SmsSettlementPartyOption(
        party: party,
        eligibleCount: rows.length,
        totalOutstandingCents: total,
      ),
    );
  }
  options.sort((a, b) {
    final aHas = a.eligibleCount > 0 ? 0 : 1;
    final bHas = b.eligibleCount > 0 ? 0 : 1;
    if (aHas != bHas) return aHas.compareTo(bHas);
    return a.party.name.toLowerCase().compareTo(b.party.name.toLowerCase());
  });
  return options;
}

/// Evaluates an SMS multi-loan settlement selection against live state using
/// the canonical [DoubleEntryEngine.planDebtSettlementAllocations] engine.
SmsMultiLoanEvaluation evaluateSmsMultiLoanSelection({
  required FinanceModuleState state,
  required String? partyId,
  required DebtType debtType,
  required int principalCents,
  required DebtAllocationStrategy strategy,
  required Map<String, String> manualInputsByDebtId,
  Map<String, int>? baselineSnapshot,
}) {
  final cleanParty = partyId?.trim() ?? '';
  final eligibleRows = resolveSmsEligibleDebtsForParty(
    state,
    partyId: cleanParty,
    debtType: debtType,
  );
  final totalEligible = eligibleRows.fold<int>(
    0,
    (sum, r) => sum + r.outstandingCents,
  );
  final changed = didSmsEligibleDebtsChange(baselineSnapshot, eligibleRows);
  final noun = debtType == DebtType.payable ? 'payable' : 'receivable';

  if (cleanParty.isEmpty) {
    return SmsMultiLoanEvaluation(
      partyId: null,
      debtType: debtType,
      strategy: strategy,
      eligibleRows: const <SmsEligibleDebtRow>[],
      totalEligibleCents: 0,
      principalCents: principalCents,
      plan: null,
      manualInputs: const <ManualDebtAllocationInput>[],
      manualAllocatedCents: 0,
      hasInputError: false,
      hasOverpayment: false,
      hasLoansChanged: false,
      errorMessage: 'Select the person for this repayment.',
    );
  }

  if (eligibleRows.isEmpty) {
    return SmsMultiLoanEvaluation(
      partyId: cleanParty,
      debtType: debtType,
      strategy: strategy,
      eligibleRows: const <SmsEligibleDebtRow>[],
      totalEligibleCents: 0,
      principalCents: principalCents,
      plan: null,
      manualInputs: const <ManualDebtAllocationInput>[],
      manualAllocatedCents: 0,
      hasInputError: false,
      hasOverpayment: false,
      hasLoansChanged: changed,
      errorMessage:
          'No active ETB $noun loans found for this person. Repayments '
          'never create a new debt.',
    );
  }

  if (principalCents <= 0) {
    return SmsMultiLoanEvaluation(
      partyId: cleanParty,
      debtType: debtType,
      strategy: strategy,
      eligibleRows: eligibleRows,
      totalEligibleCents: totalEligible,
      principalCents: principalCents,
      plan: null,
      manualInputs: const <ManualDebtAllocationInput>[],
      manualAllocatedCents: 0,
      hasInputError: true,
      hasOverpayment: false,
      hasLoansChanged: changed,
      errorMessage: 'Settlement amount must be greater than zero ETB.',
    );
  }

  final hasManualEntry = manualInputsByDebtId.values.any(
    (raw) => raw.trim().isNotEmpty,
  );
  final hasTotalOverpay = principalCents > totalEligible;
  final effectiveStrategy =
      (eligibleRows.length == 1 && !hasManualEntry)
          ? DebtAllocationStrategy.oldestFirst
          : strategy;

  if (effectiveStrategy == DebtAllocationStrategy.oldestFirst) {
    if (hasTotalOverpay) {
      return SmsMultiLoanEvaluation(
        partyId: cleanParty,
        debtType: debtType,
        strategy: strategy,
        eligibleRows: eligibleRows,
        totalEligibleCents: totalEligible,
        principalCents: principalCents,
        plan: null,
        manualInputs: const <ManualDebtAllocationInput>[],
        manualAllocatedCents: 0,
        hasInputError: false,
        hasOverpayment: true,
        hasLoansChanged: changed,
        errorMessage:
            'Settlement amount '
            '(${FinanceUiFormatters.formatEtbCents(principalCents)}) exceeds '
            'eligible $noun balance '
            '(${FinanceUiFormatters.formatEtbCents(totalEligible)}).',
      );
    }
    try {
      final plan = DoubleEntryEngine.planDebtSettlementAllocations(
        partyId: cleanParty,
        debtType: debtType,
        repaymentPrincipalCents: principalCents,
        debts: state.debts,
        entries: state.journalEntries,
        postings: state.postings,
        accounts: state.accounts,
        existingAllocations: state.settlementAllocations,
        strategy: DebtAllocationStrategy.oldestFirst,
      );
      return SmsMultiLoanEvaluation(
        partyId: cleanParty,
        debtType: debtType,
        strategy: strategy,
        eligibleRows: eligibleRows,
        totalEligibleCents: totalEligible,
        principalCents: principalCents,
        plan: plan,
        manualInputs: const <ManualDebtAllocationInput>[],
        manualAllocatedCents: principalCents,
        hasInputError: false,
        hasOverpayment: false,
        hasLoansChanged: changed,
        errorMessage: null,
      );
    } on DoubleEntryValidationError catch (e) {
      return SmsMultiLoanEvaluation(
        partyId: cleanParty,
        debtType: debtType,
        strategy: strategy,
        eligibleRows: eligibleRows,
        totalEligibleCents: totalEligible,
        principalCents: principalCents,
        plan: null,
        manualInputs: const <ManualDebtAllocationInput>[],
        manualAllocatedCents: 0,
        hasInputError: false,
        hasOverpayment: false,
        hasLoansChanged: changed,
        errorMessage: e.message,
      );
    }
  }

  // Manual allocation mode (only when eligibleRows.length >= 2).
  final manualInputs = <ManualDebtAllocationInput>[];
  var manualSum = 0;
  var hasInputError = false;
  String? errorMessage;

  for (final row in eligibleRows) {
    final raw = (manualInputsByDebtId[row.debt.id] ?? '').trim();
    if (raw.isEmpty) continue;
    final parsed = FinanceUiFormatters.parseEtbToCents(raw);
    if (parsed == null || parsed < 0) {
      hasInputError = true;
      errorMessage = 'Enter valid non-negative ETB amounts for each loan.';
      continue;
    }
    if (parsed == 0) continue;
    if (parsed > row.outstandingCents) {
      hasInputError = true;
      errorMessage =
          'Allocation for "${_smsDebtLabel(row.debt)}" exceeds its remaining '
          'balance (${FinanceUiFormatters.formatEtbCents(row.outstandingCents)}).';
    }
    manualSum += parsed;
    manualInputs.add(
      ManualDebtAllocationInput(debtId: row.debt.id, allocatedCents: parsed),
    );
  }

  final eligibleIds = {for (final row in eligibleRows) row.debt.id};
  final staleManualEntries = manualInputsByDebtId.entries.where((e) {
    final raw = e.value.trim();
    if (raw.isEmpty || eligibleIds.contains(e.key)) return false;
    final parsed = FinanceUiFormatters.parseEtbToCents(raw);
    return parsed != null && parsed > 0;
  }).toList();
  if (!hasInputError && staleManualEntries.isNotEmpty) {
    hasInputError = true;
    errorMessage =
        'A loan you entered an amount for is no longer eligible. Update the '
        'manual allocation before approving.';
  }

  if (hasTotalOverpay && errorMessage == null) {
    errorMessage =
        'Settlement amount '
        '(${FinanceUiFormatters.formatEtbCents(principalCents)}) exceeds '
        'eligible $noun balance '
        '(${FinanceUiFormatters.formatEtbCents(totalEligible)}).';
  }

  if (errorMessage == null) {
    if (manualInputs.isEmpty) {
      errorMessage = 'Enter at least one manual loan allocation.';
    } else if (manualSum != principalCents) {
      final diff = principalCents - manualSum;
      errorMessage = diff > 0
          ? '${FinanceUiFormatters.formatEtbCents(diff)} still unallocated.'
          : 'Allocated total exceeds SMS amount by '
              '${FinanceUiFormatters.formatEtbCents(-diff)}.';
    }
  }

  DebtSettlementAllocationPlan? plan;
  if (!hasInputError &&
      !hasTotalOverpay &&
      errorMessage == null &&
      manualInputs.isNotEmpty) {
    try {
      plan = DoubleEntryEngine.planDebtSettlementAllocations(
        partyId: cleanParty,
        debtType: debtType,
        repaymentPrincipalCents: principalCents,
        debts: state.debts,
        entries: state.journalEntries,
        postings: state.postings,
        accounts: state.accounts,
        existingAllocations: state.settlementAllocations,
        strategy: DebtAllocationStrategy.manual,
        manualAllocations: manualInputs,
      );
    } on DoubleEntryValidationError catch (e) {
      errorMessage = e.message;
    }
  }

  return SmsMultiLoanEvaluation(
    partyId: cleanParty,
    debtType: debtType,
    strategy: strategy,
    eligibleRows: eligibleRows,
    totalEligibleCents: totalEligible,
    principalCents: principalCents,
    plan: plan,
    manualInputs: manualInputs,
    manualAllocatedCents: manualSum,
    hasInputError: hasInputError,
    hasOverpayment: hasTotalOverpay,
    hasLoansChanged: changed,
    errorMessage: errorMessage,
  );
}

String _smsDebtLabel(DebtModel debt) {
  final desc = debt.description?.trim() ?? '';
  if (desc.isNotEmpty) return desc;
  return debt.debtType == DebtType.payable ? 'Payable loan' : 'Receivable loan';
}

/// Reusable allocation editor/summary card for SMS repayment review surfaces.
class SmsMultiLoanAllocationCard extends StatefulWidget {
  final SmsMultiLoanEvaluation evaluation;
  final String partyName;
  final Map<String, String> manualInputsByDebtId;
  final ValueChanged<DebtAllocationStrategy> onStrategyChanged;
  final void Function(String debtId, String rawValue) onManualInputChanged;
  final VoidCallback? onApplyOldestFirstToManual;

  const SmsMultiLoanAllocationCard({
    super.key,
    required this.evaluation,
    required this.partyName,
    required this.manualInputsByDebtId,
    required this.onStrategyChanged,
    required this.onManualInputChanged,
    this.onApplyOldestFirstToManual,
  });

  @override
  State<SmsMultiLoanAllocationCard> createState() =>
      _SmsMultiLoanAllocationCardState();
}

class _SmsMultiLoanAllocationCardState
    extends State<SmsMultiLoanAllocationCard> {
  int _manualFillRevision = 0;

  void _handleApplyOldestFirst() {
    final cb = widget.onApplyOldestFirstToManual;
    if (cb == null) return;
    cb();
    if (mounted) {
      setState(() => _manualFillRevision++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final evaluation = widget.evaluation;
    final partyName = widget.partyName;
    final manualInputsByDebtId = widget.manualInputsByDebtId;
    final isRepay = evaluation.debtType == DebtType.payable;
    final noun = isRepay ? 'payable' : 'receivable';

    if (evaluation.hasNoEligibleLoans) {
      return DaywellStatusBanner.finance(
        key: const ValueKey<String>('sms_multi_loan_empty_banner'),
        tone: DaywellStatusTone.warning,
        message:
            'No active ETB $noun loans found for $partyName. Repayments never '
            'create a new debt.',
      );
    }

    if (evaluation.eligibleRows.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (evaluation.hasLoansChanged) ...[
          DaywellStatusBanner.finance(
            key: const ValueKey<String>('sms_multi_loan_changed_banner'),
            tone: DaywellStatusTone.warning,
            message: evaluation.strategy == DebtAllocationStrategy.manual
                ? 'Loan balances changed while reviewing. Your manual entries '
                    'were kept — verify them before approving.'
                : 'Loan balances changed while reviewing. Oldest-first '
                    'allocation was updated.',
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
        ],
        if (evaluation.isSingleLoan &&
            !(evaluation.strategy == DebtAllocationStrategy.manual &&
                manualInputsByDebtId.values.any((v) => v.trim().isNotEmpty)))
          _buildSingleLoanSummary(context, evaluation.eligibleRows.single)
        else
          _buildMultiLoanEditor(context),
        if (evaluation.errorMessage != null) ...[
          const SizedBox(height: SharedDesignTokens.spacingXs),
          DaywellStatusBanner.finance(
            key: const ValueKey<String>('sms_multi_loan_error_banner'),
            tone: DaywellStatusTone.error,
            message: evaluation.errorMessage!,
          ),
        ] else ...[
          const SizedBox(height: SharedDesignTokens.spacingXs),
          DaywellStatusBanner.finance(
            tone: DaywellStatusTone.info,
            message: isRepay
                ? 'Creates one settlement reducing ${evaluation.plan?.allocations.length ?? 0} payable loan(s) in People & Balances (fees stay your personal expense).'
                : 'Creates one settlement reducing ${evaluation.plan?.allocations.length ?? 0} receivable loan(s) in People & Balances (never creates a new debt).',
          ),
        ],
      ],
    );
  }

  Widget _buildSingleLoanSummary(BuildContext context, SmsEligibleDebtRow row) {
    final evaluation = widget.evaluation;
    final partyName = widget.partyName;
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final isRepay = evaluation.debtType == DebtType.payable;
    final overpay = evaluation.principalCents > row.outstandingCents;
    final diff = overpay
        ? evaluation.principalCents - row.outstandingCents
        : row.outstandingCents - evaluation.principalCents;

    return Container(
      key: const ValueKey<String>('sms_single_loan_summary_card'),
      padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
      decoration: BoxDecoration(
        color: semantic.card,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        border: Border.all(
          color: overpay ? semantic.error : semantic.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _summaryRow(context, 'Person', partyName),
          _summaryRow(context, 'Loan', _smsDebtLabel(row.debt)),
          _summaryRow(
            context,
            'Remaining before',
            FinanceUiFormatters.formatEtbCents(row.outstandingCents),
          ),
          _summaryRow(
            context,
            isRepay ? 'SMS repayment' : 'SMS collection',
            FinanceUiFormatters.formatEtbCents(evaluation.principalCents),
          ),
          _summaryRow(
            context,
            overpay ? 'Exceeds remaining by' : 'Remaining after',
            overpay
                ? FinanceUiFormatters.formatEtbCents(diff)
                : '${FinanceUiFormatters.formatEtbCents(diff)}'
                    '${diff == 0 ? ' (Settled)' : ' (Partial)'}',
            valueColor: overpay ? semantic.error : semantic.textPrimary,
            emphasize: true,
          ),
          if (row.originDate.isNotEmpty) ...[
            const SizedBox(height: SharedDesignTokens.spacingXxs),
            Text(
              'Originated ${row.originDate}',
              style: textTheme.labelSmall?.copyWith(color: semantic.textMuted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMultiLoanEditor(BuildContext context) {
    final evaluation = widget.evaluation;
    final partyName = widget.partyName;
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final isManual = evaluation.strategy == DebtAllocationStrategy.manual;
    final allocatedByDebt = <String, int>{
      if (evaluation.plan != null)
        for (final alloc in evaluation.plan!.allocations)
          alloc.debt.id: alloc.allocatedCents,
    };
    final totalAllocated = isManual
        ? evaluation.manualAllocatedCents
        : (evaluation.plan?.totalAllocatedCents ?? 0);
    final remainingUnalloc = evaluation.principalCents - totalAllocated;

    return Container(
      key: const ValueKey<String>('sms_multi_loan_allocation_card'),
      padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
      decoration: BoxDecoration(
        color: semantic.card,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        border: Border.all(
          color: evaluation.errorMessage != null
              ? semantic.error
              : semantic.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$partyName · ${evaluation.eligibleRows.length} loans',
                  style: textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: semantic.textPrimary,
                  ),
                ),
              ),
              Text(
                FinanceUiFormatters.formatEtbCents(
                  evaluation.totalEligibleCents,
                ),
                style: textTheme.labelMedium?.copyWith(
                  color: semantic.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          DaywellSegmentedControl<DebtAllocationStrategy>.finance(
            key: const ValueKey<String>('sms_loan_allocation_strategy'),
            semanticLabel: 'SMS loan allocation strategy',
            options: const [
              DaywellSegmentOption(
                value: DebtAllocationStrategy.oldestFirst,
                label: 'Oldest First',
              ),
              DaywellSegmentOption(
                value: DebtAllocationStrategy.manual,
                label: 'Manual',
              ),
            ],
            selectedValue: evaluation.strategy,
            onChanged: widget.onStrategyChanged,
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          for (var i = 0; i < evaluation.eligibleRows.length; i++) ...[
            _buildLoanAllocationRow(
              context,
              evaluation.eligibleRows[i],
              isManual: isManual,
              autoAllocatedCents:
                  allocatedByDebt[evaluation.eligibleRows[i].debt.id] ?? 0,
            ),
            if (i < evaluation.eligibleRows.length - 1)
              Divider(
                height: SharedDesignTokens.spacingSm,
                color: semantic.border,
              ),
          ],
          Divider(height: SharedDesignTokens.spacingSm, color: semantic.border),
          _summaryRow(
            context,
            'SMS amount',
            FinanceUiFormatters.formatEtbCents(evaluation.principalCents),
          ),
          _summaryRow(
            context,
            'Allocated total',
            FinanceUiFormatters.formatEtbCents(totalAllocated),
            valueColor: totalAllocated == evaluation.principalCents
                ? semantic.success
                : semantic.textPrimary,
            emphasize: true,
          ),
          if (isManual && remainingUnalloc != 0)
            _summaryRow(
              context,
              remainingUnalloc > 0 ? 'Unallocated' : 'Over-allocated by',
              FinanceUiFormatters.formatEtbCents(remainingUnalloc.abs()),
              valueColor: semantic.error,
              emphasize: true,
            ),
          if (isManual && widget.onApplyOldestFirstToManual != null) ...[
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Align(
              alignment: Alignment.centerLeft,
              child: DaywellButton(
                label: 'Fill oldest-first',
                variant: DaywellButtonVariant.text,
                size: DaywellButtonSize.compact,
                onPressed: _handleApplyOldestFirst,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLoanAllocationRow(
    BuildContext context,
    SmsEligibleDebtRow row, {
    required bool isManual,
    required int autoAllocatedCents,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final rawInput = widget.manualInputsByDebtId[row.debt.id] ?? '';
    final manualParsed = rawInput.trim().isEmpty
        ? 0
        : (FinanceUiFormatters.parseEtbToCents(rawInput.trim()) ?? -1);
    final appliedCents = isManual
        ? (manualParsed >= 0 ? manualParsed : 0)
        : autoAllocatedCents;
    final overLoan = isManual && manualParsed > row.outstandingCents;
    final remainingAfter = row.outstandingCents - appliedCents;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _smsDebtLabel(row.debt),
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: semantic.textPrimary,
                    ),
                  ),
                  Text(
                    '${row.originDate} · Remaining '
                    '${FinanceUiFormatters.formatEtbCents(row.outstandingCents)}',
                    style: textTheme.labelSmall?.copyWith(
                      color: semantic.textMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            if (!isManual) ...[
              const SizedBox(width: SharedDesignTokens.spacingXs),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    appliedCents > 0
                        ? '- ${FinanceUiFormatters.formatEtbCents(appliedCents)}'
                        : '0.00 ETB',
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: appliedCents > 0
                          ? semantic.tint
                          : semantic.textMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    remainingAfter == 0
                        ? 'Settled'
                        : 'Left ${FinanceUiFormatters.formatEtbCents(remainingAfter)}',
                    style: textTheme.labelSmall?.copyWith(
                      color: semantic.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        if (isManual) ...[
          const SizedBox(height: SharedDesignTokens.spacingXxs),
          Row(
            children: [
              Expanded(
                child: KeyedSubtree(
                  key: ValueKey<String>(
                    'sms_manual_alloc_sync_${row.debt.id}_$_manualFillRevision',
                  ),
                  child: DaywellTextField(
                    key: ValueKey<String>('sms_manual_alloc_${row.debt.id}'),
                    initialValue: rawInput,
                    label: 'Allocate (ETB)',
                    hintText: '0.00',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (val) =>
                        widget.onManualInputChanged(row.debt.id, val),
                  ),
                ),
              ),
              const SizedBox(width: SharedDesignTokens.spacingSm),
              Text(
                overLoan
                    ? 'Over balance'
                    : (remainingAfter == 0
                        ? 'Settled'
                        : 'Left '
                            '${FinanceUiFormatters.formatEtbCents(remainingAfter)}'),
                style: textTheme.labelSmall?.copyWith(
                  color: overLoan ? semantic.error : semantic.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _summaryRow(
    BuildContext context,
    String label,
    String value, {
    Color? valueColor,
    bool emphasize = false,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: textTheme.bodySmall?.copyWith(
              color: semantic.textSecondary,
              fontWeight: emphasize ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          Text(
            value,
            style: textTheme.bodySmall?.copyWith(
              color: valueColor ?? semantic.textPrimary,
              fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact read-only card showing how an approved multi-loan SMS settlement
/// was allocated across individual loans.
class SmsApprovedLoanAllocationsCard extends StatelessWidget {
  final List<SettlementAllocationModel> allocations;
  final List<DebtModel> debts;

  const SmsApprovedLoanAllocationsCard({
    super.key,
    required this.allocations,
    required this.debts,
  });

  @override
  Widget build(BuildContext context) {
    if (allocations.length < 2) return const SizedBox.shrink();
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final debtById = <String, DebtModel>{
      for (final d in debts) d.id: d,
    };

    return Container(
      key: const ValueKey<String>('sms_approved_loan_allocations_card'),
      padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
      decoration: BoxDecoration(
        color: semantic.surfaceSubtle,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        border: Border.all(color: semantic.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Allocated across ${allocations.length} loans',
            style: textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: semantic.textSecondary,
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          for (var i = 0; i < allocations.length; i++) ...[
            Builder(
              builder: (_) {
                final alloc = allocations[i];
                final debt = debtById[alloc.debtId];
                final label = debt != null
                    ? _smsDebtLabel(debt)
                    : 'Settled loan';
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: semantic.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: SharedDesignTokens.spacingXs),
                    Text(
                      FinanceUiFormatters.formatEtbCents(alloc.allocatedCents),
                      style: textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: semantic.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                );
              },
            ),
            if (i < allocations.length - 1)
              const SizedBox(height: SharedDesignTokens.spacingXxs),
          ],
        ],
      ),
    );
  }
}
