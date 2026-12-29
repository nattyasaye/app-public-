import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/finance_contracts.dart';
import '../../screens/finance/finance_formatters.dart';
import '../../screens/finance/people_balances_sheets.dart';
import '../shared_ui_widgets.dart';
import 'finance_modal_theme.dart';
import 'finance_shared_widgets.dart';

/// Concise, consistent Stage 2C label for each supported SMS transaction type.
String smsReviewChoiceLabel(SmsApprovalClassification classification) {
  return switch (classification) {
    SmsApprovalClassification.expense => 'Expense',
    SmsApprovalClassification.income => 'Income',
    SmsApprovalClassification.transfer => 'Transfer',
    SmsApprovalClassification.lend => 'Lend',
    SmsApprovalClassification.borrow => 'Borrow',
    SmsApprovalClassification.repayDebt => 'Pay back debt',
    SmsApprovalClassification.collectRepayment => 'Collect repayment',
    SmsApprovalClassification.unknown => 'Choose type',
  };
}

/// Concise label describing the account role for a transaction type.
String smsReviewAccountRoleLabel(SmsApprovalClassification classification) {
  return switch (classification) {
    SmsApprovalClassification.transfer => 'From account',
    SmsApprovalClassification.income ||
    SmsApprovalClassification.collectRepayment =>
      'Deposit into',
    SmsApprovalClassification.borrow => 'Receive into',
    SmsApprovalClassification.lend => 'Lend from',
    SmsApprovalClassification.expense ||
    SmsApprovalClassification.repayDebt ||
    SmsApprovalClassification.unknown =>
      'Paid from',
  };
}

/// Canonical mutable-free review edit buffer for Stage 2C direct editing.
///
/// Tracks user edits independently from persisted drafts so Cancel discards
/// cleanly, Save writes valid edits via `updateSmsDraftReview`, Approve applies
/// the exact edited values, and dirty-state detection compares against the
/// initial snapshot.
class SmsReviewDraftBuffer {
  final SmsApprovalClassification? finalClassification;
  final SmsSuggestedTransactionType? finalType;
  final String? accountId;
  final String? destinationAccountId;
  final String? categoryId;
  final String? partyId;
  final String? dueDate;
  final String? debtId;
  final DebtAllocationStrategy debtAllocationStrategy;
  final Map<String, String> manualDebtInputs;
  final String feeInput;
  final bool feeIncludedInSmsAmount;
  final bool feeModeExplicitlyChosen;
  final String principalInput;
  final bool principalManuallyEdited;
  final String feeCategoryId;
  final CalendarDate occurrenceDate;
  final String description;
  final String payee;
  final List<SmsSplitAllocationModel>? splitAllocations;
  final bool finalPortionManualOverride;

  const SmsReviewDraftBuffer({
    this.finalClassification,
    required this.finalType,
    required this.accountId,
    required this.destinationAccountId,
    required this.categoryId,
    this.partyId,
    this.dueDate,
    this.debtId,
    this.debtAllocationStrategy = DebtAllocationStrategy.oldestFirst,
    this.manualDebtInputs = const <String, String>{},
    required this.feeInput,
    required this.feeIncludedInSmsAmount,
    this.feeModeExplicitlyChosen = true,
    required this.principalInput,
    this.principalManuallyEdited = false,
    required this.feeCategoryId,
    required this.occurrenceDate,
    required this.description,
    required this.payee,
    this.splitAllocations,
    this.finalPortionManualOverride = false,
  });

  SmsApprovalClassification get effectiveClassification {
    if (finalClassification != null &&
        finalClassification != SmsApprovalClassification.unknown) {
      return finalClassification!;
    }
    if (finalType != null && finalType != SmsSuggestedTransactionType.unknown) {
      return SmsApprovalClassification.fromSuggestedType(finalType!);
    }
    return SmsApprovalClassification.unknown;
  }

  bool get isSplitActive =>
      effectiveClassification == SmsApprovalClassification.expense &&
      splitAllocations != null &&
      splitAllocations!.isNotEmpty;

  SmsReviewDraftBuffer copyWith({
    SmsApprovalClassification? finalClassification,
    bool clearFinalClassification = false,
    SmsSuggestedTransactionType? finalType,
    String? accountId,
    bool clearAccountId = false,
    String? destinationAccountId,
    bool clearDestinationAccountId = false,
    String? categoryId,
    bool clearCategoryId = false,
    String? partyId,
    bool clearPartyId = false,
    String? dueDate,
    bool clearDueDate = false,
    String? debtId,
    bool clearDebtId = false,
    DebtAllocationStrategy? debtAllocationStrategy,
    Map<String, String>? manualDebtInputs,
    bool clearManualDebtInputs = false,
    String? feeInput,
    bool? feeIncludedInSmsAmount,
    bool? feeModeExplicitlyChosen,
    String? principalInput,
    bool? principalManuallyEdited,
    String? feeCategoryId,
    CalendarDate? occurrenceDate,
    String? description,
    String? payee,
    List<SmsSplitAllocationModel>? splitAllocations,
    bool clearSplitAllocations = false,
    bool? finalPortionManualOverride,
  }) {
    final nextClassification = clearFinalClassification
        ? null
        : (finalClassification ??
            (finalType != null
                ? SmsApprovalClassification.fromSuggestedType(finalType)
                : this.finalClassification));
    final nextFinalType = clearFinalClassification
        ? null
        : (finalType ??
            nextClassification?.baseSuggestedType ??
            this.finalType);
    return SmsReviewDraftBuffer(
      finalClassification: nextClassification,
      finalType: nextFinalType,
      accountId: clearAccountId ? null : (accountId ?? this.accountId),
      destinationAccountId: clearDestinationAccountId
          ? null
          : (destinationAccountId ?? this.destinationAccountId),
      categoryId: clearCategoryId ? null : (categoryId ?? this.categoryId),
      partyId: clearPartyId ? null : (partyId ?? this.partyId),
      dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
      debtId: clearDebtId ? null : (debtId ?? this.debtId),
      debtAllocationStrategy:
          debtAllocationStrategy ?? this.debtAllocationStrategy,
      manualDebtInputs: clearManualDebtInputs
          ? const <String, String>{}
          : (manualDebtInputs ?? this.manualDebtInputs),
      feeInput: feeInput ?? this.feeInput,
      feeIncludedInSmsAmount:
          feeIncludedInSmsAmount ?? this.feeIncludedInSmsAmount,
      feeModeExplicitlyChosen:
          feeModeExplicitlyChosen ?? this.feeModeExplicitlyChosen,
      principalInput: principalInput ?? this.principalInput,
      principalManuallyEdited:
          principalManuallyEdited ?? this.principalManuallyEdited,
      feeCategoryId: feeCategoryId ?? this.feeCategoryId,
      occurrenceDate: occurrenceDate ?? this.occurrenceDate,
      description: description ?? this.description,
      payee: payee ?? this.payee,
      splitAllocations: clearSplitAllocations
          ? null
          : (splitAllocations ?? this.splitAllocations),
      finalPortionManualOverride: clearSplitAllocations
          ? false
          : (finalPortionManualOverride ?? this.finalPortionManualOverride),
    );
  }

  /// Returns `true` when any editable field differs from [baseline].
  bool hasChangesFrom(SmsReviewDraftBuffer baseline) {
    if (effectiveClassification != baseline.effectiveClassification) {
      return true;
    }
    if ((accountId ?? '') != (baseline.accountId ?? '')) return true;
    if ((destinationAccountId ?? '') != (baseline.destinationAccountId ?? '')) {
      return true;
    }
    if ((categoryId ?? '') != (baseline.categoryId ?? '')) return true;
    if ((partyId ?? '') != (baseline.partyId ?? '')) return true;
    if ((dueDate ?? '') != (baseline.dueDate ?? '')) return true;
    if ((debtId ?? '') != (baseline.debtId ?? '')) return true;
    if (debtAllocationStrategy != baseline.debtAllocationStrategy) return true;
    if (manualDebtInputs.length != baseline.manualDebtInputs.length) {
      return true;
    }
    for (final entry in manualDebtInputs.entries) {
      if ((baseline.manualDebtInputs[entry.key] ?? '').trim() !=
          entry.value.trim()) {
        return true;
      }
    }
    if (feeInput.trim() != baseline.feeInput.trim()) return true;
    if (feeIncludedInSmsAmount != baseline.feeIncludedInSmsAmount) {
      return true;
    }
    if (feeModeExplicitlyChosen != baseline.feeModeExplicitlyChosen) {
      return true;
    }
    if (principalInput.trim() != baseline.principalInput.trim()) return true;
    if (principalManuallyEdited != baseline.principalManuallyEdited) {
      return true;
    }
    if (feeCategoryId != baseline.feeCategoryId) return true;
    if (occurrenceDate.toIsoString() != baseline.occurrenceDate.toIsoString()) {
      return true;
    }
    if (description.trim() != baseline.description.trim()) return true;
    if (payee.trim() != baseline.payee.trim()) return true;
    if (finalPortionManualOverride != baseline.finalPortionManualOverride) {
      return true;
    }
    final a = splitAllocations ?? const <SmsSplitAllocationModel>[];
    final b = baseline.splitAllocations ?? const <SmsSplitAllocationModel>[];
    if (a.length != b.length) return true;
    for (var i = 0; i < a.length; i++) {
      final sa = a[i];
      final sb = b[i];
      if (sa.id != sb.id ||
          sa.type != sb.type ||
          sa.amountCents != sb.amountCents ||
          (sa.occurrenceDate ?? '') != (sb.occurrenceDate ?? '') ||
          (sa.dueDate ?? '') != (sb.dueDate ?? '') ||
          (sa.categoryId ?? '') != (sb.categoryId ?? '') ||
          (sa.destinationAccountId ?? '') != (sb.destinationAccountId ?? '') ||
          (sa.partyId ?? '') != (sb.partyId ?? '') ||
          (sa.description ?? '') != (sb.description ?? '') ||
          sa.feeAssigned != sb.feeAssigned) {
        return true;
      }
    }
    return false;
  }
}

/// Resolved live amount calculation returned by [resolveSmsReviewAmounts].
typedef SmsReviewResolvedAmounts = ({
  bool valid,
  String? error,
  int principalCents,
  int feeCents,
  int totalOutflowCents,
  bool differsFromSmsTotal,
  int smsTotalCents,
});

/// Thin adapter delegating all principal/fee reconciliation math directly to
/// [FinanceSmsParsers.resolveReviewedFeeAndPrincipal]. Zero duplicate math.
SmsReviewResolvedAmounts resolveSmsReviewAmounts({
  required FinanceSmsDraftModel draft,
  required SmsReviewDraftBuffer buffer,
}) {
  final classification = buffer.effectiveClassification;
  final smsTotalCents = FinanceSmsParsers.resolveFeeIncludedBaseCents(draft);
  final int? manualPrincipal;
  if (buffer.principalManuallyEdited) {
    final rawPrincipal = buffer.principalInput.trim();
    manualPrincipal = rawPrincipal.isEmpty
        ? null
        : FinanceSmsParsers.parseSmsAmountToCents(rawPrincipal);
    if (manualPrincipal == null || manualPrincipal <= 0) {
      return (
        valid: false,
        error: 'Enter a valid amount greater than zero in ETB.',
        principalCents: draft.effectivePrincipalCents,
        feeCents: 0,
        totalOutflowCents: draft.effectivePrincipalCents,
        differsFromSmsTotal: false,
        smsTotalCents: smsTotalCents,
      );
    }
  } else {
    manualPrincipal = null;
  }

  if (classification == SmsApprovalClassification.income) {
    final p = manualPrincipal ?? draft.effectivePrincipalCents;
    return (
      valid: p > 0,
      error: p <= 0 ? 'Amount must be greater than zero ETB.' : null,
      principalCents: p,
      feeCents: 0,
      totalOutflowCents: p,
      differsFromSmsTotal: p != smsTotalCents,
      smsTotalCents: smsTotalCents,
    );
  }

  final rawFee = buffer.feeInput.trim();
  final parsedFee =
      rawFee.isEmpty ? 0 : FinanceSmsParsers.parseSmsAmountToCents(rawFee);
  if (parsedFee == null || parsedFee < 0) {
    return (
      valid: false,
      error: 'Enter a valid non-negative fee in ETB.',
      principalCents: manualPrincipal ?? draft.principalCents,
      feeCents: 0,
      totalOutflowCents: manualPrincipal ?? draft.principalCents,
      differsFromSmsTotal: false,
      smsTotalCents: smsTotalCents,
    );
  }

  if (classification == SmsApprovalClassification.borrow ||
      classification == SmsApprovalClassification.collectRepayment) {
    final p = manualPrincipal ?? draft.effectivePrincipalCents;
    return (
      valid: p > 0,
      error: p <= 0 ? 'Amount must be greater than zero ETB.' : null,
      principalCents: p,
      feeCents: parsedFee,
      totalOutflowCents: parsedFee,
      differsFromSmsTotal: false,
      smsTotalCents: smsTotalCents,
    );
  }

  final resolved = FinanceSmsParsers.resolveReviewedFeeAndPrincipal(
    draft: draft,
    reviewedFeeCents: parsedFee,
    reviewedPrincipalCents: manualPrincipal,
    feeIncludedInSmsAmount: buffer.feeIncludedInSmsAmount,
    feeModeExplicitlyChosen: buffer.feeModeExplicitlyChosen,
  );
  return (
    valid: resolved.valid,
    error: resolved.error,
    principalCents: resolved.principalCents,
    feeCents: resolved.feeCents,
    totalOutflowCents: resolved.totalOutflowCents,
    differsFromSmsTotal: resolved.differsFromSmsTotal,
    smsTotalCents: resolved.smsTotalCents,
  );
}

/// Focused transaction-type picker sheet respecting SMS direction rules.
Future<SmsApprovalClassification?> showSmsTypePickerSheet({
  required BuildContext context,
  required List<SmsApprovalClassification> allowedTypes,
  required SmsApprovalClassification selected,
}) {
  return showDaywellSheet<SmsApprovalClassification>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.fit,
    builder: (sheetCtx) {
      final metrics = sheetCtx.daywellMetrics;
      final semantic = sheetCtx.daywellColors;
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          metrics.spacingMd,
          metrics.spacingXs,
          metrics.spacingMd,
          metrics.spacingLg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SheetHeader(
              title: 'Transaction Type',
              onClose: () => Navigator.of(sheetCtx).pop(),
            ),
            SizedBox(height: metrics.spacingSm),
            DaywellGroupedSection.finance(
              children: [
                for (final choice in allowedTypes)
                  DaywellListRow(
                    key: ValueKey<String>('sms_type_option_${choice.name}'),
                    leadingIcon: _iconForClassification(choice),
                    leadingIconColor: choice == selected
                        ? semantic.tint
                        : semantic.labelSecondary,
                    title: smsReviewChoiceLabel(choice),
                    subtitle: _shortHintForClassification(choice),
                    trailing: choice == selected
                        ? Icon(
                            DaywellIcons.check,
                            size: DaywellIconSize.sm,
                            color: semantic.tint,
                          )
                        : null,
                    onTap: () => Navigator.of(sheetCtx).pop(choice),
                  ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

IconData _iconForClassification(SmsApprovalClassification c) {
  return switch (c) {
    SmsApprovalClassification.expense => DaywellIcons.expenseArrow,
    SmsApprovalClassification.income => DaywellIcons.incomeArrow,
    SmsApprovalClassification.transfer => DaywellIcons.transfer,
    SmsApprovalClassification.lend => DaywellIcons.handshake,
    SmsApprovalClassification.borrow => DaywellIcons.handshake,
    SmsApprovalClassification.repayDebt => DaywellIcons.payments,
    SmsApprovalClassification.collectRepayment => DaywellIcons.payments,
    SmsApprovalClassification.unknown => DaywellIcons.info,
  };
}

String? _shortHintForClassification(SmsApprovalClassification c) {
  return switch (c) {
    SmsApprovalClassification.lend => 'Records a receivable in People',
    SmsApprovalClassification.borrow => 'Records a payable in People',
    SmsApprovalClassification.repayDebt => 'Settles an existing payable',
    SmsApprovalClassification.collectRepayment =>
      'Settles an existing receivable',
    _ => null,
  };
}

/// Focused account picker sheet for source, deposit, or transfer destination.
Future<String?> showSmsAccountPickerSheet({
  required BuildContext context,
  required String title,
  required List<AccountModel> accounts,
  required String? selectedAccountId,
}) {
  return showDaywellSheet<String>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.medium,
    scrollableBuilder: (sheetCtx, scrollController) {
      final metrics = sheetCtx.daywellMetrics;
      final semantic = sheetCtx.daywellColors;
      return ListView(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(
          metrics.spacingMd,
          metrics.spacingXs,
          metrics.spacingMd,
          metrics.spacingLg,
        ),
        children: [
          _SheetHeader(
            title: title,
            onClose: () => Navigator.of(sheetCtx).pop(),
          ),
          SizedBox(height: metrics.spacingSm),
          if (accounts.isEmpty)
            const DaywellStatusBanner.financeCompact(
              tone: DaywellStatusTone.warning,
              message: 'No active ETB accounts available.',
            )
          else
            DaywellGroupedSection.finance(
              children: [
                for (final acc in accounts)
                  DaywellListRow(
                    key: ValueKey<String>('sms_account_option_${acc.id}'),
                    leadingIcon: FinanceUiFormatters.accountSubTypeIcon(
                      acc.subType,
                    ),
                    leadingIconColor: acc.id == selectedAccountId
                        ? semantic.tint
                        : semantic.labelSecondary,
                    title: acc.name,
                    subtitle: FinanceUiFormatters.accountSubTypeLabel(
                      acc.subType,
                    ),
                    trailing: acc.id == selectedAccountId
                        ? Icon(
                            DaywellIcons.check,
                            size: DaywellIconSize.sm,
                            color: semantic.tint,
                          )
                        : null,
                    onTap: () => Navigator.of(sheetCtx).pop(acc.id),
                  ),
              ],
            ),
        ],
      );
    },
  );
}

/// Focused category picker sheet (also supports fee categories and preserved
/// archived categories).
Future<String?> showSmsCategoryPickerSheet({
  required BuildContext context,
  required String title,
  required List<TransactionCategoryModel> categories,
  required String type,
  required String? selectedCategoryId,
  bool includeFeeFallback = false,
}) {
  final options = <({String id, String label, bool isArchived})>[];
  final filtered =
      categories.where((c) => c.type == type && !c.isArchived).toList()
        ..sort((a, b) {
          final cmp = a.sortOrder.compareTo(b.sortOrder);
          return cmp != 0 ? cmp : a.name.compareTo(b.name);
        });

  if (includeFeeFallback &&
      !filtered.any((c) => c.id == SystemControlAccounts.feeCategoryId)) {
    options.add((
      id: SystemControlAccounts.feeCategoryId,
      label: 'Financial Fees',
      isArchived: false,
    ));
  }

  final parents = filtered
      .where(
          (c) => c.parentId == null || !filtered.any((p) => p.id == c.parentId))
      .toList(growable: false);
  for (final parent in parents) {
    options.add((id: parent.id, label: parent.name, isArchived: false));
    for (final child in filtered.where((c) => c.parentId == parent.id)) {
      options.add((
        id: child.id,
        label: '${parent.name} · ${child.name}',
        isArchived: false,
      ));
    }
  }

  final preserved = selectedCategoryId?.trim();
  if (preserved != null &&
      preserved.isNotEmpty &&
      !options.any((o) => o.id == preserved)) {
    final exact = categories.where((c) => c.id == preserved).firstOrNull;
    final label = exact != null
        ? (exact.isArchived ? '${exact.name} (Archived)' : exact.name)
        : DoubleEntryEngine.resolveCategoryDisplayName(categories, preserved);
    options.add((id: preserved, label: label, isArchived: true));
  }

  return showDaywellSheet<String>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.medium,
    scrollableBuilder: (sheetCtx, scrollController) {
      final metrics = sheetCtx.daywellMetrics;
      final semantic = sheetCtx.daywellColors;
      return ListView(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(
          metrics.spacingMd,
          metrics.spacingXs,
          metrics.spacingMd,
          metrics.spacingLg,
        ),
        children: [
          _SheetHeader(
            title: title,
            onClose: () => Navigator.of(sheetCtx).pop(),
          ),
          SizedBox(height: metrics.spacingSm),
          DaywellGroupedSection.finance(
            children: [
              for (final option in options)
                DaywellListRow(
                  key: ValueKey<String>('sms_category_option_${option.id}'),
                  title: option.label,
                  trailing: option.id == selectedCategoryId
                      ? Icon(
                          DaywellIcons.check,
                          size: DaywellIconSize.sm,
                          color: semantic.tint,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetCtx).pop(option.id),
                ),
            ],
          ),
        ],
      );
    },
  );
}

/// Focused person picker sheet with inline `+ New person` creation.
Future<String?> showSmsPersonPickerSheet({
  required BuildContext context,
  required FinanceController controller,
  required String title,
  required List<PartyModel> activeParties,
  required String? selectedPartyId,
}) {
  return showDaywellSheet<String>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.medium,
    scrollableBuilder: (sheetCtx, scrollController) {
      final metrics = sheetCtx.daywellMetrics;
      final semantic = sheetCtx.daywellColors;
      return ListView(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(
          metrics.spacingMd,
          metrics.spacingXs,
          metrics.spacingMd,
          metrics.spacingLg,
        ),
        children: [
          _SheetHeader(
            title: title,
            onClose: () => Navigator.of(sheetCtx).pop(),
          ),
          SizedBox(height: metrics.spacingSm),
          DaywellGroupedSection.finance(
            footerText: 'SMS names are never assigned automatically.',
            children: [
              DaywellListRow(
                key: const ValueKey<String>('sms_person_create_new'),
                leadingIcon: DaywellIcons.personAdd,
                leadingIconColor: semantic.tint,
                title: 'New person',
                showChevron: true,
                onTap: () async {
                  final created = await PeopleBalancesSheets.showPartyFormSheet(
                    sheetCtx,
                    controller: controller,
                  );
                  if (created != null && sheetCtx.mounted) {
                    Navigator.of(sheetCtx).pop(created.id);
                  }
                },
              ),
              for (final party in activeParties)
                DaywellListRow(
                  key: ValueKey<String>('sms_person_option_${party.id}'),
                  title: party.name,
                  trailing: party.id == selectedPartyId
                      ? Icon(
                          DaywellIcons.check,
                          size: DaywellIconSize.sm,
                          color: semantic.tint,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetCtx).pop(party.id),
                ),
            ],
          ),
        ],
      );
    },
  );
}

/// Focused debt picker sheet for Pay back debt and Collect repayment.
Future<String?> showSmsDebtPickerSheet({
  required BuildContext context,
  required String title,
  required List<DebtModel> eligibleDebts,
  required List<PartyModel> parties,
  required String? selectedDebtId,
  required bool isRepay,
}) {
  return showDaywellSheet<String>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.medium,
    scrollableBuilder: (sheetCtx, scrollController) {
      final metrics = sheetCtx.daywellMetrics;
      final semantic = sheetCtx.daywellColors;
      return ListView(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(
          metrics.spacingMd,
          metrics.spacingXs,
          metrics.spacingMd,
          metrics.spacingLg,
        ),
        children: [
          _SheetHeader(
            title: title,
            onClose: () => Navigator.of(sheetCtx).pop(),
          ),
          SizedBox(height: metrics.spacingSm),
          if (eligibleDebts.isEmpty)
            DaywellStatusBanner.financeCompact(
              tone: DaywellStatusTone.warning,
              message: isRepay
                  ? 'No active ETB payable debts found. Repayments only settle an existing debt.'
                  : 'No active ETB receivable debts found. Collections only settle an existing receivable.',
            )
          else
            DaywellGroupedSection.finance(
              footerText: 'Settlements never create a new debt.',
              children: [
                for (final debt in eligibleDebts)
                  DaywellListRow(
                    key: ValueKey<String>('sms_debt_option_${debt.id}'),
                    title: smsReviewDebtPartyLabel(debt, parties),
                    subtitle: debt.description?.trim().isNotEmpty == true
                        ? debt.description!.trim()
                        : null,
                    trailingValue: FinanceUiFormatters.formatEtbCents(
                      debt.outstandingCents,
                    ),
                    trailingSubtitle: 'Remaining',
                    trailingAccessory: debt.id == selectedDebtId
                        ? Icon(
                            DaywellIcons.check,
                            size: DaywellIconSize.sm,
                            color: semantic.tint,
                          )
                        : null,
                    onTap: () => Navigator.of(sheetCtx).pop(debt.id),
                  ),
              ],
            ),
        ],
      );
    },
  );
}

/// Selected target returned by [showSmsSettlementTargetPickerSheet].
class SmsSettlementTarget {
  final String? partyId;
  final String? debtId;

  const SmsSettlementTarget({
    this.partyId,
    this.debtId,
  });

  bool get isPersonSelection => partyId != null && debtId == null;
}

/// Picker sheet supporting both person-level multi-loan settlement and
/// single-loan selection for Pay back debt / Collect repayment.
Future<SmsSettlementTarget?> showSmsSettlementTargetPickerSheet({
  required BuildContext context,
  required String title,
  required List<DebtModel> eligibleDebts,
  required List<PartyModel> parties,
  required String? selectedPartyId,
  required String? selectedDebtId,
  required bool isRepay,
}) {
  final countByParty = <String, int>{};
  final totalByParty = <String, int>{};
  for (final debt in eligibleDebts) {
    final pid = debt.partyId?.trim() ?? '';
    if (pid.isEmpty) continue;
    countByParty[pid] = (countByParty[pid] ?? 0) + 1;
    totalByParty[pid] = (totalByParty[pid] ?? 0) + debt.outstandingCents;
  }
  final multiLoanParties = parties
      .where((p) => (countByParty[p.id] ?? 0) >= 2)
      .toList(growable: false);

  return showDaywellSheet<SmsSettlementTarget>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.medium,
    scrollableBuilder: (sheetCtx, scrollController) {
      final metrics = sheetCtx.daywellMetrics;
      final semantic = sheetCtx.daywellColors;
      return ListView(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(
          metrics.spacingMd,
          metrics.spacingXs,
          metrics.spacingMd,
          metrics.spacingLg,
        ),
        children: [
          _SheetHeader(
            title: title,
            onClose: () => Navigator.of(sheetCtx).pop(),
          ),
          SizedBox(height: metrics.spacingSm),
          if (eligibleDebts.isEmpty)
            DaywellStatusBanner.financeCompact(
              tone: DaywellStatusTone.warning,
              message: isRepay
                  ? 'No active ETB payable debts found. Repayments only settle an existing debt.'
                  : 'No active ETB receivable debts found. Collections only settle an existing receivable.',
            )
          else ...[
            if (multiLoanParties.isNotEmpty) ...[
              DaywellGroupedSection.finance(
                headerText: 'By person (multi-loan)',
                footerText:
                    'Allocate across multiple loans for the same person '
                    '(oldest first or manual).',
                children: [
                  for (final party in multiLoanParties)
                    DaywellListRow(
                      key: ValueKey<String>(
                        'sms_settlement_party_option_${party.id}',
                      ),
                      title: party.name,
                      subtitle: '${countByParty[party.id]} eligible loans',
                      trailingValue: FinanceUiFormatters.formatEtbCents(
                        totalByParty[party.id] ?? 0,
                      ),
                      trailingSubtitle: 'Total remaining',
                      trailingAccessory:
                          selectedDebtId == null && selectedPartyId == party.id
                              ? Icon(
                                  DaywellIcons.check,
                                  size: DaywellIconSize.sm,
                                  color: semantic.tint,
                                )
                              : null,
                      onTap: () => Navigator.of(sheetCtx).pop(
                        SmsSettlementTarget(partyId: party.id),
                      ),
                    ),
                ],
              ),
              SizedBox(height: metrics.spacingSm),
            ],
            DaywellGroupedSection.finance(
              headerText:
                  multiLoanParties.isNotEmpty ? 'Specific loan' : null,
              footerText: 'Settlements never create a new debt.',
              children: [
                for (final debt in eligibleDebts)
                  DaywellListRow(
                    key: ValueKey<String>('sms_debt_option_${debt.id}'),
                    title: smsReviewDebtPartyLabel(debt, parties),
                    subtitle: debt.description?.trim().isNotEmpty == true
                        ? debt.description!.trim()
                        : null,
                    trailingValue: FinanceUiFormatters.formatEtbCents(
                      debt.outstandingCents,
                    ),
                    trailingSubtitle: 'Remaining',
                    trailingAccessory: debt.id == selectedDebtId
                        ? Icon(
                            DaywellIcons.check,
                            size: DaywellIconSize.sm,
                            color: semantic.tint,
                          )
                        : null,
                    onTap: () => Navigator.of(sheetCtx).pop(
                      SmsSettlementTarget(
                        partyId: debt.partyId,
                        debtId: debt.id,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      );
    },
  );
}

String smsReviewDebtPartyLabel(DebtModel debt, List<PartyModel> parties) {
  final partyId = debt.partyId?.trim();
  if (partyId != null && partyId.isNotEmpty) {
    for (final p in parties) {
      if (p.id == partyId && p.name.trim().isNotEmpty) {
        return p.name.trim();
      }
    }
  }
  return debt.debtType == DebtType.receivable
      ? 'Unassigned receivable'
      : 'Unassigned payable';
}

/// Focused text editor sheet for Description or Merchant/Sender fields.
Future<String?> showSmsTextEditSheet({
  required BuildContext context,
  required String title,
  required String label,
  required String initialValue,
  String? hintText,
  String? helperText,
  bool allowEmpty = true,
  int maxLines = 2,
}) {
  return showDaywellSheet<String>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.fit,
    builder: (sheetCtx) => _SmsTextEditSheetBody(
      title: title,
      label: label,
      initialValue: initialValue,
      hintText: hintText,
      helperText: helperText,
      allowEmpty: allowEmpty,
      maxLines: maxLines,
    ),
  );
}

class _SmsTextEditSheetBody extends StatefulWidget {
  final String title;
  final String label;
  final String initialValue;
  final String? hintText;
  final String? helperText;
  final bool allowEmpty;
  final int maxLines;

  const _SmsTextEditSheetBody({
    required this.title,
    required this.label,
    required this.initialValue,
    this.hintText,
    this.helperText,
    required this.allowEmpty,
    required this.maxLines,
  });

  @override
  State<_SmsTextEditSheetBody> createState() => _SmsTextEditSheetBodyState();
}

class _SmsTextEditSheetBodyState extends State<_SmsTextEditSheetBody> {
  late final TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _done() {
    final trimmed = _ctrl.text.trim();
    if (!widget.allowEmpty && trimmed.isEmpty) {
      setState(() => _error = 'Enter a value.');
      return;
    }
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final metrics = context.daywellMetrics;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        metrics.spacingMd,
        metrics.spacingXs,
        metrics.spacingMd,
        metrics.spacingLg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetHeader(
            title: widget.title,
            onClose: () => Navigator.of(context).pop(),
          ),
          SizedBox(height: metrics.spacingMd),
          DaywellTextField.finance(
            key: const ValueKey<String>('sms_text_edit_field'),
            controller: _ctrl,
            label: widget.label,
            hintText: widget.hintText,
            helperText: widget.helperText,
            errorText: _error,
            autofocus: true,
            minLines: 1,
            maxLines: widget.maxLines,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onFieldSubmitted: (_) => _done(),
          ),
          SizedBox(height: metrics.spacingMd),
          Row(
            children: [
              Expanded(
                child: DaywellButton.finance(
                  label: 'Cancel',
                  variant: DaywellFinanceButtonVariant.gray,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
              SizedBox(width: metrics.spacingSm),
              Expanded(
                child: DaywellButton.finance(
                  label: 'Done',
                  variant: DaywellFinanceButtonVariant.filled,
                  onPressed: _done,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Updated principal/fee state returned from [showSmsAmountAndFeeSheet].
class SmsAmountAndFeeResult {
  final String principalInput;
  final bool principalManuallyEdited;
  final String feeInput;
  final bool feeIncludedInSmsAmount;
  final bool feeModeExplicitlyChosen;
  final String feeCategoryId;

  const SmsAmountAndFeeResult({
    required this.principalInput,
    required this.principalManuallyEdited,
    required this.feeInput,
    required this.feeIncludedInSmsAmount,
    required this.feeModeExplicitlyChosen,
    required this.feeCategoryId,
  });
}

/// Dedicated Stage 2C Amount & Fee editing sheet.
///
/// Clearly distinguishes Principal, Transaction fee, and Total deducted (or
/// received), supports explicit fee modes (`Included in SMS total` vs
/// `Charged on top`), shows live reconciliation math via
/// [FinanceSmsParsers.resolveReviewedFeeAndPrincipal], preserves detected fee
/// breakdowns, and keeps fees strictly as the user's personal expense.
Future<SmsAmountAndFeeResult?> showSmsAmountAndFeeSheet({
  required BuildContext context,
  required FinanceSmsDraftModel draft,
  required SmsReviewDraftBuffer buffer,
  required List<TransactionCategoryModel> categories,
  bool focusFee = false,
}) {
  return showDaywellSheet<SmsAmountAndFeeResult>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.large,
    scrollableBuilder: (sheetCtx, scrollController) {
      return _SmsAmountAndFeeSheetBody(
        draft: draft,
        initialBuffer: buffer,
        categories: categories,
        scrollController: scrollController,
        focusFee: focusFee,
      );
    },
  );
}

class _SmsAmountAndFeeSheetBody extends StatefulWidget {
  final FinanceSmsDraftModel draft;
  final SmsReviewDraftBuffer initialBuffer;
  final List<TransactionCategoryModel> categories;
  final ScrollController scrollController;
  final bool focusFee;

  const _SmsAmountAndFeeSheetBody({
    required this.draft,
    required this.initialBuffer,
    required this.categories,
    required this.scrollController,
    required this.focusFee,
  });

  @override
  State<_SmsAmountAndFeeSheetBody> createState() =>
      _SmsAmountAndFeeSheetBodyState();
}

class _SmsAmountAndFeeSheetBodyState extends State<_SmsAmountAndFeeSheetBody> {
  late final TextEditingController _principalCtrl;
  late final TextEditingController _feeCtrl;
  late bool _principalManuallyEdited;
  late bool _feeIncludedInSmsAmount;
  late bool _feeModeExplicitlyChosen;
  late bool _requiresExplicitFeeModeChoice;
  late String _feeCategoryId;
  String? _submitError;

  SmsApprovalClassification get _classification =>
      widget.initialBuffer.effectiveClassification;

  bool get _isIncome => _classification == SmsApprovalClassification.income;

  bool get _isCreditFeeOutside =>
      _classification == SmsApprovalClassification.borrow ||
      _classification == SmsApprovalClassification.collectRepayment;

  bool get _isDebt => _classification.isDebtClassification;

  @override
  void initState() {
    super.initState();
    _principalCtrl = TextEditingController(
      text: widget.initialBuffer.principalInput,
    );
    _feeCtrl = TextEditingController(text: widget.initialBuffer.feeInput);
    _principalManuallyEdited = widget.initialBuffer.principalManuallyEdited;
    _feeIncludedInSmsAmount = _isCreditFeeOutside
        ? false
        : widget.initialBuffer.feeIncludedInSmsAmount;
    _feeModeExplicitlyChosen = widget.initialBuffer.feeModeExplicitlyChosen;
    final initialFeeCents = FinanceSmsParsers.parseSmsAmountToCents(
          widget.initialBuffer.feeInput,
        ) ??
        0;
    _requiresExplicitFeeModeChoice = !_isIncome &&
        !_isCreditFeeOutside &&
        widget.draft.totalFeesCents == 0 &&
        !_principalManuallyEdited &&
        (initialFeeCents <= 0 || !widget.initialBuffer.feeModeExplicitlyChosen);
    _feeCategoryId = widget.initialBuffer.feeCategoryId;
  }

  @override
  void dispose() {
    _principalCtrl.dispose();
    _feeCtrl.dispose();
    super.dispose();
  }

  SmsReviewDraftBuffer get _liveBuffer => widget.initialBuffer.copyWith(
        principalInput: _principalCtrl.text,
        principalManuallyEdited: _principalManuallyEdited,
        feeInput: _isIncome ? '' : _feeCtrl.text,
        feeIncludedInSmsAmount:
            _isCreditFeeOutside ? false : _feeIncludedInSmsAmount,
        feeModeExplicitlyChosen: _feeModeExplicitlyChosen,
        feeCategoryId: _feeCategoryId,
      );

  void _syncDerivedPrincipalText() {
    if (_principalManuallyEdited) return;
    final resolved = resolveSmsReviewAmounts(
      draft: widget.draft,
      buffer: _liveBuffer,
    );
    if (!resolved.valid) return;
    final nextText = FinanceUiFormatters.formatCentsAsInput(
      resolved.principalCents,
    );
    if (_principalCtrl.text != nextText) {
      _principalCtrl.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: nextText.length),
      );
    }
  }

  String _feeCategoryName() {
    final exact =
        widget.categories.where((c) => c.id == _feeCategoryId).firstOrNull;
    if (exact != null) {
      return exact.isArchived ? '${exact.name} (Archived)' : exact.name;
    }
    return DoubleEntryEngine.resolveCategoryDisplayName(
      widget.categories,
      _feeCategoryId,
    );
  }

  void _apply() {
    final resolved = resolveSmsReviewAmounts(
      draft: widget.draft,
      buffer: _liveBuffer,
    );
    if (!resolved.valid) {
      setState(() {
        _submitError = resolved.error ?? 'Check amount and fee values.';
      });
      return;
    }
    Navigator.of(context).pop(
      SmsAmountAndFeeResult(
        principalInput: _principalCtrl.text.trim(),
        principalManuallyEdited: _principalManuallyEdited,
        feeInput: _isIncome ? '' : _feeCtrl.text.trim(),
        feeIncludedInSmsAmount:
            _isCreditFeeOutside ? false : _feeIncludedInSmsAmount,
        feeModeExplicitlyChosen: _feeModeExplicitlyChosen,
        feeCategoryId: _feeCategoryId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final resolved = resolveSmsReviewAmounts(
      draft: widget.draft,
      buffer: _liveBuffer,
    );
    final hasDetectedBreakdown = widget.draft.serviceFeeCents > 0 ||
        widget.draft.vatCents > 0 ||
        widget.draft.otherChargesCents > 0;
    final showFeeModeToggle =
        !_isIncome && !_isCreditFeeOutside && resolved.feeCents > 0;
    final totalLabel = _isIncome
        ? 'Total received'
        : (_isCreditFeeOutside ? 'Your bank fee' : 'Total deducted');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            metrics.spacingMd,
            metrics.spacingXs,
            metrics.spacingSm,
            metrics.spacingXs,
          ),
          child: _SheetHeader(
            title: _isIncome ? 'Amount' : 'Amount & Fee',
            onClose: () => Navigator.of(context).pop(),
          ),
        ),
        Expanded(
          child: ListView(
            controller: widget.scrollController,
            padding: EdgeInsets.fromLTRB(
              metrics.spacingMd,
              metrics.spacingXs,
              metrics.spacingMd,
              metrics.spacingMd + bottomInset,
            ),
            children: [
              DaywellTextField.finance(
                key: const ValueKey<String>('sms_fee_sheet_principal_field'),
                controller: _principalCtrl,
                label: 'Principal (ETB)',
                hintText: '0.00',
                autofocus: !widget.focusFee,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {
                  _principalManuallyEdited = true;
                  _submitError = null;
                }),
              ),
              if (!_isIncome) ...[
                SizedBox(height: metrics.spacingCompact),
                DaywellTextField.finance(
                  key: const ValueKey<String>('sms_fee_sheet_fee_field'),
                  controller: _feeCtrl,
                  label: 'Transaction fee (ETB)',
                  hintText: '0.00',
                  autofocus: widget.focusFee,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (raw) => setState(() {
                    _submitError = null;
                    final parsedFee = raw.trim().isEmpty
                        ? 0
                        : FinanceSmsParsers.parseSmsAmountToCents(raw.trim());
                    if (_requiresExplicitFeeModeChoice &&
                        !_principalManuallyEdited &&
                        parsedFee != null &&
                        parsedFee > 0) {
                      _feeModeExplicitlyChosen = false;
                    }
                    _syncDerivedPrincipalText();
                  }),
                ),
              ],
              if (showFeeModeToggle) ...[
                SizedBox(height: metrics.spacingCompact),
                Text(
                  'How does this fee apply?',
                  style:
                      DaywellTypography.footnote(color: semantic.labelSecondary)
                          .copyWith(fontWeight: FontWeight.w500),
                ),
                SizedBox(height: metrics.spacingXs),
                DaywellSegmentedControl<bool>.finance(
                  options: const [
                    DaywellSegmentOption<bool>(
                      key: ValueKey<String>('sms_fee_mode_included'),
                      value: true,
                      label: 'Included in SMS total',
                    ),
                    DaywellSegmentOption<bool>(
                      key: ValueKey<String>('sms_fee_mode_on_top'),
                      value: false,
                      label: 'Charged on top',
                    ),
                  ],
                  selectedValue:
                      _feeModeExplicitlyChosen ? _feeIncludedInSmsAmount : null,
                  onChanged: (bool included) {
                    setState(() {
                      _feeIncludedInSmsAmount = included;
                      _feeModeExplicitlyChosen = true;
                      _requiresExplicitFeeModeChoice = false;
                      _principalManuallyEdited = false;
                      _submitError = null;
                      _syncDerivedPrincipalText();
                    });
                  },
                ),
              ],
              if (!_isIncome && hasDetectedBreakdown) ...[
                SizedBox(height: metrics.spacingCompact),
                DaywellGroupedSection.finance(
                  title: 'Detected SMS breakdown',
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: metrics.spacingMd,
                        vertical: metrics.spacingSm,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.draft.serviceFeeCents > 0)
                            FinanceMetricRow(
                              label: 'Service charge',
                              value: FinanceUiFormatters.formatEtbCents(
                                widget.draft.serviceFeeCents,
                              ),
                            ),
                          if (widget.draft.vatCents > 0)
                            FinanceMetricRow(
                              label: 'VAT',
                              value: FinanceUiFormatters.formatEtbCents(
                                widget.draft.vatCents,
                              ),
                            ),
                          if (widget.draft.otherChargesCents > 0)
                            FinanceMetricRow(
                              label: 'Other charges',
                              value: FinanceUiFormatters.formatEtbCents(
                                widget.draft.otherChargesCents,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
              SizedBox(height: metrics.spacingCompact),
              DaywellGroupedSection.finance(
                showSeparators: !_isIncome && resolved.feeCents > 0,
                footerText: (!_isIncome && resolved.feeCents > 0 && _isDebt)
                    ? 'Fees are always your personal expense and never increase debt or receivable principal.'
                    : (!_isIncome && resolved.feeCents > 0)
                        ? 'Fees are recorded as your personal expense.'
                        : null,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.spacingMd,
                      vertical: metrics.spacingSm,
                    ),
                    child: FinanceMetricRow(
                      label: totalLabel,
                      value: FinanceUiFormatters.formatEtbCents(
                        resolved.totalOutflowCents,
                      ),
                      emphasize: true,
                      showDivider: false,
                    ),
                  ),
                  if (!_isIncome && resolved.feeCents > 0)
                    DaywellListRow(
                      key: const ValueKey<String>('sms_fee_category_row'),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: metrics.spacingMd,
                        vertical: metrics.spacingSm,
                      ),
                      title: 'Fee category',
                      trailingValue: _feeCategoryName(),
                      showChevron: true,
                      onTap: () async {
                        final picked = await showSmsCategoryPickerSheet(
                          context: context,
                          title: 'Fee Category',
                          categories: widget.categories,
                          type: 'expense',
                          selectedCategoryId: _feeCategoryId,
                          includeFeeFallback: true,
                        );
                        if (picked != null && mounted) {
                          setState(() => _feeCategoryId = picked);
                        }
                      },
                    ),
                ],
              ),
              if (!_isIncome &&
                  _feeIncludedInSmsAmount &&
                  resolved.valid &&
                  resolved.differsFromSmsTotal &&
                  !_isCreditFeeOutside) ...[
                SizedBox(height: metrics.spacingSm),
                DaywellStatusBanner.financeCompact(
                  tone: DaywellStatusTone.warning,
                  message:
                      'Principal + fee differs from the SMS total (${FinanceUiFormatters.formatEtbCents(resolved.smsTotalCents)}).',
                ),
              ],
              if (_submitError != null ||
                  (!resolved.valid && resolved.error != null)) ...[
                SizedBox(height: metrics.spacingSm),
                DaywellStatusBanner.financeCompact(
                  tone: DaywellStatusTone.error,
                  message: _submitError ?? resolved.error!,
                ),
              ],
            ],
          ),
        ),
        Container(
          key: const ValueKey<String>('sms_fee_sheet_pinned_footer'),
          decoration: BoxDecoration(
            color: semantic.groupedElevatedBackground,
            border: Border(
              top: BorderSide(color: semantic.separator, width: hairline),
            ),
          ),
          padding: EdgeInsets.fromLTRB(
            metrics.spacingMd,
            metrics.spacingSm,
            metrics.spacingMd,
            metrics.spacingSm,
          ),
          child: Row(
            children: [
              Expanded(
                child: DaywellButton.finance(
                  key: const ValueKey<String>('sms_fee_sheet_cancel_btn'),
                  label: 'Cancel',
                  variant: DaywellFinanceButtonVariant.gray,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
              SizedBox(width: metrics.spacingSm),
              Expanded(
                child: DaywellButton.finance(
                  key: const ValueKey<String>('sms_fee_sheet_done_btn'),
                  label: 'Done',
                  variant: DaywellFinanceButtonVariant.filled,
                  onPressed: _apply,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Compact in-flow sheet showing complete original SMS text and metadata
/// (and both alerts when reviewing a matched transfer pair).
Future<void> showSmsOriginalMessageSheet({
  required BuildContext context,
  required FinanceSmsDraftModel primaryDraft,
  FinanceSmsDraftModel? counterpartDraft,
}) {
  return showDaywellSheet<void>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.medium,
    scrollableBuilder: (sheetCtx, scrollController) {
      final metrics = sheetCtx.daywellMetrics;
      final semantic = sheetCtx.daywellColors;

      Widget buildMessageBlock(
        String sectionTitle,
        FinanceSmsDraftModel draft,
      ) {
        final feeNote = draft.totalFeesCents > 0
            ? FinanceSmsParsers.formatFeeBreakdownNote(draft, 'Fees')
            : null;
        return DaywellGroupedSection.finance(
          title: sectionTitle,
          children: [
            Padding(
              padding: EdgeInsets.all(metrics.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SelectableText(
                    draft.rawSmsText,
                    style: DaywellTypography.subhead(
                      color: semantic.labelPrimary,
                    ),
                  ),
                  SizedBox(height: metrics.spacingSm),
                  FinanceMetricRow(
                    label: 'Sender / Provider',
                    value: draft.counterpartyName?.trim().isNotEmpty == true
                        ? '${draft.provider.displayName} · ${draft.counterpartyName!.trim()}'
                        : draft.provider.displayName,
                  ),
                  if (draft.accountHint?.trim().isNotEmpty == true)
                    FinanceMetricRow(
                      label: 'Account hint',
                      value: draft.accountHint!.trim(),
                    ),
                  FinanceMetricRow(
                    label: 'Received',
                    value: _formatTimestamp(draft.receivedAtUtc),
                  ),
                  if (draft.transactionTimestampUtc != null)
                    FinanceMetricRow(
                      label: 'Event time',
                      value: _formatTimestamp(draft.transactionTimestampUtc!),
                    ),
                  if (draft.transactionReference?.trim().isNotEmpty == true)
                    FinanceMetricRow(
                      label: 'Reference',
                      value: draft.transactionReference!.trim(),
                    ),
                  if (draft.receiptUrl?.trim().isNotEmpty == true)
                    FinanceMetricRow(
                      label: 'Receipt',
                      value: draft.receiptUrl!.trim(),
                    ),
                  if (feeNote != null)
                    FinanceMetricRow(
                      label: 'Detected fees',
                      value: feeNote,
                    ),
                  if (draft.parseNotes?.trim().isNotEmpty == true)
                    FinanceMetricRow(
                      label: 'Note',
                      value: draft.parseNotes!.trim(),
                    ),
                  SizedBox(height: metrics.spacingXs),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: DaywellButton.finance(
                      label: 'Copy SMS',
                      leadingIcon: DaywellIcons.copy,
                      variant: DaywellFinanceButtonVariant.plain,
                      size: DaywellFinanceButtonSize.small,
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: draft.rawSmsText),
                        );
                        showFinanceSnackBar(
                          sheetCtx,
                          message: 'Original SMS copied.',
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      }

      return ListView(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(
          metrics.spacingMd,
          metrics.spacingXs,
          metrics.spacingMd,
          metrics.spacingLg,
        ),
        children: [
          _SheetHeader(
            title: counterpartDraft != null
                ? 'Original SMS Messages'
                : 'Original SMS',
            onClose: () => Navigator.of(sheetCtx).pop(),
          ),
          SizedBox(height: metrics.spacingSm),
          buildMessageBlock(
            counterpartDraft != null
                ? 'Outgoing · ${primaryDraft.provider.displayName}'
                : primaryDraft.provider.displayName,
            primaryDraft,
          ),
          if (counterpartDraft != null) ...[
            SizedBox(height: metrics.spacingMd),
            buildMessageBlock(
              'Incoming · ${counterpartDraft.provider.displayName}',
              counterpartDraft,
            ),
          ],
        ],
      );
    },
  );
}

String _formatTimestamp(DateTime utc) {
  final addis = LocalDateTime.fromUtcInstant(utc);
  final h = addis.hour.toString().padLeft(2, '0');
  final m = addis.minute.toString().padLeft(2, '0');
  return '${addis.date.toIsoString()} · $h:$m';
}

class _SheetHeader extends StatelessWidget {
  final String title;
  final VoidCallback onClose;

  const _SheetHeader({
    required this.title,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: DaywellTypography.headline(color: semantic.labelPrimary)
                  .copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        DaywellIconButton(
          icon: DaywellIcons.close,
          tooltip: 'Close',
          semanticLabel: 'Close',
          onPressed: onClose,
        ),
      ],
    );
  }
}
