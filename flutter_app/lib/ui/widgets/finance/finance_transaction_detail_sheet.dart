import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../screens/finance/finance_composer_sheet.dart';
import '../../screens/finance/finance_formatters.dart';
import '../../screens/finance/people_balances_sheets.dart';
import '../shared_ui_widgets.dart';
import 'finance_shared_widgets.dart';

/// Reusable Stage 2C unified transaction detail sheet for all Finance entry
/// points (Transactions, Dashboard, Accounts, SMS Approved, People & Balances).
class FinanceTransactionDetailSheet {
  const FinanceTransactionDetailSheet._();

  static String formatVmCents(UnifiedTransactionViewModel vm, int cents) {
    if (vm.isEtb) return FinanceUiFormatters.formatEtbCents(cents);
    return FinanceUiFormatters.formatCurrencyCents(
      cents,
      currencyCode: vm.currencyCode,
    );
  }

  static String formatVmSignedAmount(UnifiedTransactionViewModel vm) {
    if (vm.isMixedCurrency) {
      if (vm.mixedCurrencyLegSummaries.isNotEmpty) {
        return vm.mixedCurrencyLegSummaries
            .map(
              (leg) => FinanceUiFormatters.formatCurrencyCents(
                leg.amountCents,
                currencyCode: leg.currencyCode,
              ),
            )
            .join(' / ');
      }
      return 'Mixed (${vm.touchedCurrencies.join(' / ')})';
    }
    final base = formatVmCents(vm, vm.amountCents);
    return switch (vm.direction) {
      UnifiedFinancialDirection.inflow => '+$base',
      UnifiedFinancialDirection.outflow => '-$base',
      UnifiedFinancialDirection.internalTransfer ||
      UnifiedFinancialDirection.nonCash =>
        base,
    };
  }

  static Color amountColor(
    DaywellSemanticColors semantic,
    UnifiedTransactionViewModel vm,
  ) {
    if (vm.isVoided || vm.isSuperseded) return semantic.textMuted;
    if (vm.status == UnifiedTransactionStatus.needsCurrencyReview) {
      return semantic.warning;
    }
    return switch (vm.direction) {
      UnifiedFinancialDirection.inflow => semantic.income,
      UnifiedFinancialDirection.outflow => semantic.expense,
      UnifiedFinancialDirection.internalTransfer => semantic.transfer,
      UnifiedFinancialDirection.nonCash => semantic.textPrimary,
    };
  }

  static DebtTimelineItem? findDebtTimelineItem(
    FinanceController controller,
    String debtId,
  ) {
    final summary = controller.peopleBalancesSummary;
    for (final p in summary.people) {
      for (final candidate in [
        ...p.activeEtbDebts,
        ...p.settledOrClosedDebts,
        ...p.excludedHistoricalOrNonEtbDebts,
      ]) {
        if (candidate.debt.id == debtId) return candidate;
      }
    }
    for (final candidate in [
      ...summary.unassignedEtbRecords,
      ...summary.unassignedReceivables,
      ...summary.excludedHistoricalOrNonEtbDebts,
    ]) {
      if (candidate.debt.id == debtId) return candidate;
    }
    return null;
  }

  static Future<void> show(
    BuildContext context, {
    required FinanceController controller,
    required String initialEntryId,
    int? initialInspectManualPortionIndex,
    VoidCallback? onOpenSmsDrafts,
    void Function(String draftId)? onInspectSmsDraft,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
  }) async {
    var activeEntryId = initialEntryId;
    var activeManualPortionIndex = initialInspectManualPortionIndex;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return ListenableBuilder(
              listenable: controller,
              builder: (ctx, _) {
                final state = controller.state;
                final vm = UnifiedTransactionPresenter.presentEntry(
                  entryId: activeEntryId,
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
                if (vm == null) {
                  return Padding(
                    padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const DaywellStatusBanner(
                          message: 'This transaction is no longer available.',
                          tone: DaywellStatusTone.warning,
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingSm),
                        DaywellButton(
                          label: 'Close',
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                        ),
                      ],
                    ),
                  );
                }

                final directPortionModel = activeManualPortionIndex != null
                    ? UnifiedTransactionPresenter
                        .buildManualSplitPortionInspection(
                        vm,
                        activeManualPortionIndex,
                      )
                    : null;
                if (directPortionModel != null) {
                  return _buildManualSplitPortionContent(
                    ctx,
                    vm: vm,
                    model: directPortionModel,
                    onClose: () => Navigator.of(sheetCtx).pop(),
                    onBackToParent: () {
                      setSheetState(() {
                        activeManualPortionIndex = null;
                      });
                    },
                    onSelectSiblingPortion: (siblingIdx) {
                      setSheetState(() {
                        activeManualPortionIndex = siblingIdx;
                      });
                    },
                    onOpenPeopleBalances:
                        directPortionModel.canOpenInPeopleBalances &&
                                onOpenPeopleBalances != null
                            ? () {
                                Navigator.of(sheetCtx).pop();
                                onOpenPeopleBalances(
                                  partyId: directPortionModel.partyId,
                                  debtId: directPortionModel.debtId,
                                );
                              }
                            : null,
                  );
                }

                final entry = state.journalEntries
                    .where((e) => e.id == vm.entryId)
                    .firstOrNull;
                final semantic = ctx.daywellColors;
                final textTheme = Theme.of(ctx).textTheme;
                final amountDisplay = formatVmSignedAmount(vm);
                final resolvedAmountColor = amountColor(semantic, vm);

                final dateObj =
                    SharedDateFormatter.tryParseFlexibleToCalendarDate(
                  vm.occurrenceDate,
                );
                final dateText = dateObj != null
                    ? SharedDateFormatter.formatDual(dateObj, useAmharic: false)
                    : vm.occurrenceDate;

                final refundSummary = entry == null
                    ? null
                    : DoubleEntryEngine.getExpenseRefundSummary(
                        originalEntryId: entry.id,
                        entries: state.journalEntries,
                        postings: state.postings,
                        accounts: state.accounts,
                        debts: state.debts,
                        allocations: state.settlementAllocations,
                      );

                final assignableItem = vm.assignableDebtIds.isNotEmpty
                    ? findDebtTimelineItem(
                        controller,
                        vm.assignableDebtIds.first,
                      )
                    : null;
                final settleableItem = vm.settleableDebtIds.isNotEmpty
                    ? findDebtTimelineItem(
                        controller,
                        vm.settleableDebtIds.first,
                      )
                    : null;
                final editableDebtItem = vm.editableDebtIds.isNotEmpty
                    ? findDebtTimelineItem(
                        controller,
                        vm.editableDebtIds.first,
                      )
                    : null;

                return Padding(
                  padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Section A — Summary
                        Wrap(
                          spacing: SharedDesignTokens.spacingSm,
                          runSpacing: SharedDesignTokens.spacingXs,
                          children: [
                            DaywellStatusBadge(
                              label: vm.typeLabel,
                              tone: DaywellStatusTone.info,
                              showIcon: false,
                            ),
                            if (vm.isSuperseded)
                              const DaywellStatusBadge(
                                label: 'Superseded',
                                tone: DaywellStatusTone.info,
                                showIcon: false,
                              )
                            else if (vm.isVoided)
                              const DaywellStatusBadge(
                                label: 'Voided',
                                tone: DaywellStatusTone.error,
                                showIcon: false,
                              ),
                            if (vm.isCorrected && !vm.isSuperseded)
                              const DaywellStatusBadge(
                                label: 'Edited',
                                tone: DaywellStatusTone.success,
                                showIcon: false,
                              ),
                            if (vm.isRefundEntry)
                              const DaywellStatusBadge(
                                label: 'Refund',
                                tone: DaywellStatusTone.success,
                                showIcon: false,
                              )
                            else if (vm.isFullyRefunded)
                              const DaywellStatusBadge(
                                label: 'Refunded',
                                tone: DaywellStatusTone.success,
                                showIcon: false,
                              )
                            else if (vm.isPartiallyRefunded)
                              const DaywellStatusBadge(
                                label: 'Partial Refund',
                                tone: DaywellStatusTone.info,
                                showIcon: false,
                              ),
                          ],
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    vm.title,
                                    style: textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    dateText,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: semantic.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            DaywellIconButton(
                              icon: Icons.close,
                              tooltip: 'Close',
                              onPressed: () => Navigator.of(sheetCtx).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingSm),
                        DaywellCard(
                          color: semantic.surfaceSubtle,
                          borderColor: semantic.border,
                          padding: const EdgeInsets.all(
                            SharedDesignTokens.spacingCompact,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Amount',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: semantic.textMuted,
                                    ),
                                  ),
                                  Text(
                                    switch (vm.direction) {
                                      UnifiedFinancialDirection.inflow =>
                                        'Money In',
                                      UnifiedFinancialDirection.outflow =>
                                        'Money Out',
                                      UnifiedFinancialDirection
                                            .internalTransfer =>
                                        'Internal Transfer',
                                      UnifiedFinancialDirection.nonCash =>
                                        'Non-Cash Record',
                                    },
                                    style: textTheme.bodySmall?.copyWith(
                                      color: semantic.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              FinanceAmountText(
                                text: amountDisplay,
                                color: resolvedAmountColor,
                                isHero: true,
                                strikethrough: vm.isVoided || vm.isSuperseded,
                              ),
                            ],
                          ),
                        ),
                        if (vm.isSuperseded) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          const DaywellStatusBanner(
                            title: 'Superseded Entry',
                            message:
                                'Replaced by a newer entry. Audit history is preserved.',
                            tone: DaywellStatusTone.info,
                          ),
                        ] else if (vm.isVoided) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            title: 'Voided Entry',
                            message: vm.voidReason?.trim().isNotEmpty == true
                                ? vm.voidReason!
                                : 'Marked void',
                            tone: DaywellStatusTone.warning,
                          ),
                        ],
                        if (!vm.isVoided && vm.isLegacyReadOnly) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            title: vm.status ==
                                    UnifiedTransactionStatus.legacyNonEtb
                                ? 'Legacy (${vm.currencyCode ?? 'Non-ETB'}) · Read-Only'
                                : 'Legacy Record · Read-Only',
                            message: vm.currencyStatusReason ??
                                'Preserved with original amounts and excluded from ETB totals. Editing is disabled.',
                            tone: DaywellStatusTone.warning,
                          ),
                        ],

                        // Section B — Transaction Information
                        const SizedBox(height: SharedDesignTokens.spacingMd),
                        DaywellCard(
                          borderColor: semantic.divider,
                          padding: const EdgeInsets.all(
                            SharedDesignTokens.spacingCompact,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Transaction information',
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(
                                height: SharedDesignTokens.spacingXs,
                              ),
                              if ((vm.transactionType ==
                                          UnifiedTransactionType.transfer ||
                                      vm.transactionType ==
                                          UnifiedTransactionType
                                              .smsSplitTransfer) &&
                                  (vm.sourceAccountName != null ||
                                      vm.destinationAccountName != null)) ...[
                                if (vm.sourceAccountName != null)
                                  FinanceMetricRow(
                                    label: 'From account',
                                    value: vm.sourceAccountName!,
                                  ),
                                if (vm.destinationAccountName != null)
                                  FinanceMetricRow(
                                    label: 'To account',
                                    value: vm.destinationAccountName!,
                                  ),
                              ] else if (vm.accountsDisplayLabel != null)
                                FinanceMetricRow(
                                  label: vm.involvedAccounts.length > 1
                                      ? 'Accounts'
                                      : 'Account',
                                  value: vm.accountsDisplayLabel!,
                                ),
                              if (vm.accountMovementDate != vm.occurrenceDate)
                                FinanceMetricRow(
                                  label: 'Account movement',
                                  value: vm.accountMovementDate,
                                ),
                              if (vm.categoryName != null)
                                FinanceMetricRow(
                                  label: 'Category',
                                  value: vm.categoryName!,
                                ),
                              if (vm.counterpartyName != null ||
                                  vm.isUnassignedReceivable ||
                                  vm.debtId != null)
                                FinanceMetricRow(
                                  label: 'Person',
                                  value: vm.counterpartyName ??
                                      'Unassigned (To Identify)',
                                ),
                              if (vm.debtPrincipalCents != null)
                                FinanceMetricRow(
                                  label: 'Debt principal',
                                  value: formatVmCents(
                                    vm,
                                    vm.debtPrincipalCents!,
                                  ),
                                ),
                              if (vm.debtOutstandingCents != null)
                                FinanceMetricRow(
                                  label: 'Outstanding balance',
                                  value: formatVmCents(
                                    vm,
                                    vm.debtOutstandingCents!,
                                  ),
                                ),
                              if (vm.debtDueDate != null)
                                FinanceMetricRow(
                                  label: 'Due date',
                                  value: vm.debtDueDate!,
                                ),
                              if (vm.commitmentTitle != null)
                                FinanceMetricRow(
                                  label: 'Commitment',
                                  value: vm.commitmentTitle!,
                                ),
                              if (vm.personalExpenseCents != null &&
                                  vm.receivableCents != null) ...[
                                FinanceMetricRow(
                                  label: 'Personal expense',
                                  value: formatVmCents(
                                    vm,
                                    vm.personalExpenseCents!,
                                  ),
                                ),
                                FinanceMetricRow(
                                  label: 'Receivable portion',
                                  value: formatVmCents(
                                    vm,
                                    vm.receivableCents!,
                                  ),
                                ),
                              ],
                              if (vm.interestCents > 0 && !vm.isMixedCurrency)
                                FinanceMetricRow(
                                  label: 'Interest',
                                  value: formatVmCents(vm, vm.interestCents),
                                ),
                              if (vm.feeCents > 0 && !vm.isMixedCurrency)
                                FinanceMetricRow(
                                  label: (vm.transactionType ==
                                              UnifiedTransactionType.lend ||
                                          vm.transactionType ==
                                              UnifiedTransactionType.borrow ||
                                          vm.transactionType ==
                                              UnifiedTransactionType
                                                  .cashSettlement ||
                                          vm.transactionType ==
                                              UnifiedTransactionType
                                                  .smsSplitReceivable)
                                      ? 'Your bank fee'
                                      : 'Transaction fee',
                                  value: vm.feeCategoryName != null
                                      ? '${formatVmCents(vm, vm.feeCents)} (${vm.feeCategoryName})'
                                      : formatVmCents(vm, vm.feeCents),
                                ),
                              if (vm.description.trim().isNotEmpty &&
                                  vm.description != vm.title)
                                FinanceMetricRow(
                                  label: 'Description',
                                  value: vm.description,
                                ),
                              if (vm.legacyNote != null)
                                FinanceMetricRow(
                                  label: 'Note',
                                  value: vm.legacyNote!,
                                ),
                            ],
                          ),
                        ),

                        // Fee / Refund Breakdown Cards
                        if (vm.feeCents > 0 && !vm.isMixedCurrency) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          _buildFeeBreakdownCard(ctx, vm),
                        ],
                        if (vm.refundedCents > 0) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            tone: DaywellStatusTone.info,
                            message:
                                'Refunded so far: ${formatVmCents(vm, vm.refundedCents)} of ${formatVmCents(vm, vm.principalCents)} principal (${formatVmCents(vm, vm.remainingRefundableCents)} remaining refundable${vm.feeCents > 0 ? '; excludes ${formatVmCents(vm, vm.feeCents)} fee' : ''}).',
                          ),
                        ],

                        // Section C — Original Payment & Split Context
                        if (vm.smsContext != null || vm.splitGroup != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingMd),
                          _buildOriginalPaymentAndSplitCard(
                            ctx,
                            vm: vm,
                            onSelectSibling: (siblingEntryId) {
                              setSheetState(() {
                                activeEntryId = siblingEntryId;
                              });
                            },
                            onInspectManualPortion: (portionIndex) {
                              _showManualSplitPortionSheet(
                                ctx,
                                parentSheetCtx: sheetCtx,
                                vm: vm,
                                portionIndex: portionIndex,
                                onOpenPeopleBalances: onOpenPeopleBalances,
                              );
                            },
                            onOpenSmsDrafts: onOpenSmsDrafts != null
                                ? () {
                                    Navigator.of(sheetCtx).pop();
                                    onOpenSmsDrafts();
                                  }
                                : null,
                            onInspectSmsDraft: onInspectSmsDraft != null
                                ? (draftId) {
                                    Navigator.of(sheetCtx).pop();
                                    onInspectSmsDraft(draftId);
                                  }
                                : null,
                          ),
                        ],

                        if (!vm.isVoided &&
                            !vm.isLegacyReadOnly &&
                            !vm.canEdit &&
                            vm.editDisabledReason != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            title: 'Direct Correction Unavailable',
                            message: vm.editDisabledReason!,
                            tone: DaywellStatusTone.info,
                          ),
                        ],

                        // Section D — Contextual Actions
                        const SizedBox(height: SharedDesignTokens.spacingMd),
                        Wrap(
                          spacing: SharedDesignTokens.spacingSm,
                          runSpacing: SharedDesignTokens.spacingSm,
                          children: [
                            if (vm.canOpenInPeopleBalances &&
                                onOpenPeopleBalances != null)
                              DaywellButton(
                                label: 'Open in People & Balances',
                                leadingIcon: Icons.people_outline,
                                variant: DaywellButtonVariant.outlined,
                                onPressed: () {
                                  Navigator.of(sheetCtx).pop();
                                  onOpenPeopleBalances(
                                    partyId: vm.partyId,
                                    debtId: vm.debtId,
                                  );
                                },
                              ),
                            if (vm.canAssignPerson && assignableItem != null)
                              DaywellButton(
                                label: 'Assign Person',
                                leadingIcon: Icons.person_add_outlined,
                                variant: DaywellButtonVariant.secondary,
                                onPressed: () =>
                                    PeopleBalancesSheets.showAssignPersonSheet(
                                  ctx,
                                  controller: controller,
                                  item: assignableItem,
                                ),
                              ),
                            if (vm.canSettle && settleableItem != null)
                              DaywellButton(
                                label: 'Settle',
                                leadingIcon: Icons.payments_outlined,
                                variant: DaywellButtonVariant.primary,
                                onPressed: () => PeopleBalancesSheets
                                    .showCashSettlementSheet(
                                  ctx,
                                  controller: controller,
                                  item: settleableItem,
                                ),
                              ),
                            if (vm.canEditDebtInfo && editableDebtItem != null)
                              DaywellButton(
                                label: 'Edit Debt Information',
                                leadingIcon: Icons.edit_note_outlined,
                                variant: DaywellButtonVariant.outlined,
                                onPressed: () => PeopleBalancesSheets
                                    .showEditDebtMetadataSheet(
                                  ctx,
                                  controller: controller,
                                  item: editableDebtItem,
                                ),
                              ),
                            if (vm.canEdit && entry != null)
                              DaywellButton(
                                label: 'Correct / Edit',
                                leadingIcon: Icons.edit_outlined,
                                variant: DaywellButtonVariant.secondary,
                                onPressed: () {
                                  Navigator.of(sheetCtx).pop();
                                  FinanceComposerSheet.show(
                                    context,
                                    controller: controller,
                                    editingEntry: entry,
                                  );
                                },
                              ),
                            if (vm.canRefund &&
                                entry != null &&
                                refundSummary != null)
                              DaywellButton(
                                label: 'Refund Expense',
                                leadingIcon: Icons.undo_outlined,
                                variant: DaywellButtonVariant.outlined,
                                onPressed: () async {
                                  Navigator.of(sheetCtx).pop();
                                  if (!context.mounted) return;
                                  await _openExpenseRefundSheet(
                                    context,
                                    controller: controller,
                                    entry: entry,
                                    summary: refundSummary,
                                  );
                                },
                              ),
                            if (vm.canVoid && entry != null)
                              DaywellButton(
                                label: 'Void Entry',
                                leadingIcon: Icons.block,
                                variant: DaywellButtonVariant.destructive,
                                onPressed: () async {
                                  Navigator.of(sheetCtx).pop();
                                  if (!context.mounted) return;
                                  await _promptVoidReason(
                                    context,
                                    controller: controller,
                                    entry: entry,
                                  );
                                },
                              )
                            else if (vm.canRestore && entry != null)
                              DaywellButton(
                                label: 'Restore Entry',
                                leadingIcon: Icons.restore,
                                variant: DaywellButtonVariant.primary,
                                onPressed: () async {
                                  Navigator.of(sheetCtx).pop();
                                  await controller.unvoidJournalEntry(entry.id);
                                  final err = controller.state.errorMessage;
                                  if (err != null && context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(err)),
                                    );
                                  }
                                },
                              )
                            else if (vm.isVoided &&
                                vm.restoreDisabledReason != null)
                              Text(
                                vm.restoreDisabledReason!,
                                style: textTheme.bodySmall?.copyWith(
                                  color: semantic.textMuted,
                                ),
                              ),
                          ],
                        ),

                        // Section E — Accounting Details (Collapsed by Default)
                        const SizedBox(height: SharedDesignTokens.spacingMd),
                        ExpansionTile(
                          initiallyExpanded: false,
                          tilePadding: EdgeInsets.zero,
                          childrenPadding: const EdgeInsets.only(
                            top: SharedDesignTokens.spacingXs,
                          ),
                          title: Text(
                            'Accounting details',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Text(
                            '${vm.accountingLines.length} balanced debit/credit line(s)',
                            style: textTheme.bodySmall?.copyWith(
                              color: semantic.textSecondary,
                            ),
                          ),
                          children: [
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Padding(
                                padding: const EdgeInsets.only(
                                  bottom: SharedDesignTokens.spacingXs,
                                ),
                                child: Text(
                                  'Entry ID: ${vm.entryId} · Type: ${vm.rawEntryType.name}'
                                  '${vm.correctionLineageIds.length > 1 || vm.supersededByEntryId != null ? '\nLineage: ${vm.correctionLineageIds.join(' → ')}${vm.supersededByEntryId != null ? ' (Superseded by ${vm.supersededByEntryId})' : ''}' : ''}',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: semantic.textMuted,
                                  ),
                                ),
                              ),
                            ),
                            for (final line in vm.accountingLines) ...[
                              DaywellCard(
                                borderColor: semantic.divider,
                                padding: const EdgeInsets.all(
                                  SharedDesignTokens.spacingCompact,
                                ),
                                child: Row(
                                  children: [
                                    DaywellStatusBadge(
                                      label: line.direction ==
                                              PostingDirection.debit
                                          ? 'DR'
                                          : 'CR',
                                      tone: line.direction ==
                                              PostingDirection.debit
                                          ? DaywellStatusTone.info
                                          : DaywellStatusTone.success,
                                      showIcon: false,
                                    ),
                                    const SizedBox(
                                      width: SharedDesignTokens.spacingSm,
                                    ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            line.accountName,
                                            style:
                                                textTheme.bodyMedium?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          if (line.categoryName != null ||
                                              line.isFeePosting)
                                            Text(
                                              [
                                                if (line.categoryName != null)
                                                  line.categoryName!,
                                                if (line.isFeePosting) 'Fee',
                                              ].join(' · '),
                                              style:
                                                  textTheme.bodySmall?.copyWith(
                                                color: semantic.textSecondary,
                                              ),
                                            ),
                                          if (line.note != null &&
                                              line.note!.isNotEmpty)
                                            Text(
                                              line.note!,
                                              style:
                                                  textTheme.bodySmall?.copyWith(
                                                color: semantic.textMuted,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    FinanceAmountText(
                                      text: line.currencyCode == 'ETB'
                                          ? FinanceUiFormatters.formatEtbCents(
                                              line.amountCents,
                                            )
                                          : FinanceUiFormatters
                                              .formatCurrencyCents(
                                              line.amountCents,
                                              currencyCode: line.currencyCode,
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(
                                height: SharedDesignTokens.spacingXs,
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  static Widget _buildFeeBreakdownCard(
    BuildContext context,
    UnifiedTransactionViewModel vm,
  ) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;

    if (vm.transactionType == UnifiedTransactionType.transfer ||
        vm.transactionType == UnifiedTransactionType.smsSplitTransfer) {
      return DaywellCard(
        borderColor: semantic.divider,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Transfer Fee Breakdown',
              style:
                  textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            FinanceMetricRow(
              label: 'Destination credited',
              value: formatVmCents(vm, vm.principalCents),
            ),
            FinanceMetricRow(
              label: 'Transfer fee',
              value: formatVmCents(vm, vm.feeCents),
            ),
            Divider(color: semantic.divider),
            FinanceMetricRow(
              label: 'Source debited',
              value: formatVmCents(vm, vm.totalOutflowCents),
              emphasize: true,
            ),
          ],
        ),
      );
    }

    if (vm.transactionType == UnifiedTransactionType.lend ||
        vm.transactionType == UnifiedTransactionType.smsSplitReceivable) {
      return DaywellCard(
        borderColor: semantic.divider,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Receivable & Transfer Fee Breakdown',
              style:
                  textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            FinanceMetricRow(
              label: 'Friend owes',
              value: formatVmCents(vm, vm.principalCents),
            ),
            FinanceMetricRow(
              label: 'Your personal bank fee',
              value: formatVmCents(vm, vm.feeCents),
            ),
            Divider(color: semantic.divider),
            FinanceMetricRow(
              label: 'Bank debited',
              value: formatVmCents(vm, vm.totalOutflowCents),
              emphasize: true,
            ),
          ],
        ),
      );
    }

    if (vm.transactionType == UnifiedTransactionType.borrow) {
      return DaywellCard(
        borderColor: semantic.divider,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Payable & Bank Fee Breakdown',
              style:
                  textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            FinanceMetricRow(
              label: 'Borrowed principal (debt)',
              value: formatVmCents(vm, vm.principalCents),
            ),
            FinanceMetricRow(
              label: 'Your personal bank fee',
              value: formatVmCents(vm, vm.feeCents),
            ),
            Divider(color: semantic.divider),
            FinanceMetricRow(
              label: 'Net cash impact',
              value: formatVmCents(vm, vm.principalCents - vm.feeCents),
              emphasize: true,
            ),
          ],
        ),
      );
    }

    if (vm.transactionType == UnifiedTransactionType.cashSettlement) {
      final isOutflow = vm.direction == UnifiedFinancialDirection.outflow;
      return DaywellCard(
        borderColor: semantic.divider,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isOutflow
                  ? 'Debt Repayment & Bank Fee Breakdown'
                  : 'Repayment Collection & Bank Fee Breakdown',
              style:
                  textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            FinanceMetricRow(
              label: isOutflow
                  ? 'Debt principal repaid'
                  : 'Receivable principal collected',
              value: formatVmCents(vm, vm.principalCents),
            ),
            FinanceMetricRow(
              label: 'Your personal bank fee',
              value: formatVmCents(vm, vm.feeCents),
            ),
            Divider(color: semantic.divider),
            FinanceMetricRow(
              label: isOutflow ? 'Bank debited' : 'Net cash impact',
              value: formatVmCents(
                vm,
                isOutflow
                    ? vm.totalOutflowCents
                    : vm.principalCents + vm.interestCents - vm.feeCents,
              ),
              emphasize: true,
            ),
          ],
        ),
      );
    }

    if (vm.direction == UnifiedFinancialDirection.outflow) {
      return DaywellCard(
        borderColor: semantic.divider,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Expense Fee Breakdown',
              style:
                  textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            FinanceMetricRow(
              label: 'Principal',
              value: formatVmCents(vm, vm.principalCents),
            ),
            FinanceMetricRow(
              label: 'Fee',
              value: formatVmCents(vm, vm.feeCents),
            ),
            Divider(color: semantic.divider),
            FinanceMetricRow(
              label: 'Total deduction',
              value: formatVmCents(vm, vm.totalOutflowCents),
              emphasize: true,
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  static Widget _buildOriginalPaymentAndSplitCard(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
    required ValueChanged<String> onSelectSibling,
    ValueChanged<int>? onInspectManualPortion,
    VoidCallback? onOpenSmsDrafts,
    void Function(String draftId)? onInspectSmsDraft,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final sms = vm.smsContext;
    final split = vm.splitGroup;

    return DaywellCard(
      borderColor: semantic.border,
      padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Original payment & split context',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (sms != null && onInspectSmsDraft != null)
                DaywellButton(
                  label: 'Open SMS Draft',
                  variant: DaywellButtonVariant.text,
                  size: DaywellButtonSize.compact,
                  onPressed: () => onInspectSmsDraft(sms.draftId),
                )
              else if (sms != null && onOpenSmsDrafts != null)
                DaywellButton(
                  label: 'SMS Drafts',
                  variant: DaywellButtonVariant.text,
                  size: DaywellButtonSize.compact,
                  onPressed: onOpenSmsDrafts,
                ),
            ],
          ),
          if (sms != null) ...[
            const SizedBox(height: SharedDesignTokens.spacingXs),
            FinanceMetricRow(
              label: 'SMS provider',
              value: sms.providerDisplayName,
            ),
            if (sms.transactionDateIso != null)
              FinanceMetricRow(
                label: 'SMS date',
                value: sms.transactionDateIso!,
              ),
            FinanceMetricRow(
              label: 'Original payment',
              value: sms.parsedFeeCents > 0
                  ? '${FinanceUiFormatters.formatEtbCents(sms.parsedTotalCents)} (Principal ${FinanceUiFormatters.formatEtbCents(sms.parsedPrincipalCents)} + Fee ${FinanceUiFormatters.formatEtbCents(sms.parsedFeeCents)})'
                  : FinanceUiFormatters.formatEtbCents(sms.parsedTotalCents),
            ),
            if (sms.transactionReference != null)
              FinanceMetricRow(
                label: 'Reference',
                value: sms.transactionReference!,
              ),
            if (sms.rawSmsText != null && sms.rawSmsText!.isNotEmpty)
              ExpansionTile(
                initiallyExpanded: false,
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(
                  bottom: SharedDesignTokens.spacingXs,
                ),
                title: Text(
                  'Original SMS message',
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: semantic.textSecondary,
                  ),
                ),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SelectableText(
                      sms.rawSmsText!,
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                  ),
                ],
              )
            else
              Padding(
                padding: const EdgeInsets.only(
                  top: SharedDesignTokens.spacingXs,
                ),
                child: Text(
                  'Original SMS text is unavailable for this entry.',
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textMuted,
                  ),
                ),
              ),
          ],
          if (split != null) ...[
            if (sms != null) Divider(color: semantic.divider),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    split.kind == UnifiedSplitGroupKind.smsSplit
                        ? 'Split portions (${split.portionIndex + 1} of ${split.totalPortions})'
                        : 'Manual split portions (${split.portions.length})',
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  'Total ${formatVmCents(vm, split.totalOutflowCents)}',
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            if (split.kind == UnifiedSplitGroupKind.manualSplit) ...[
              const SizedBox(height: 2),
              Text(
                'Tap any portion to inspect its allocation details.',
                style: textTheme.labelSmall?.copyWith(
                  color: semantic.textMuted,
                ),
              ),
            ],
            const SizedBox(height: SharedDesignTokens.spacingXs),
            for (final portion in split.portions) ...[
              _buildSplitPortionTile(
                context,
                vm: vm,
                portion: portion,
                onSelectSibling: onSelectSibling,
                onInspectManualPortion: onInspectManualPortion,
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
            ],
            if (split.hasUnavailableSiblings)
              Text(
                'Some sibling entries in this split could not be resolved.',
                style:
                    textTheme.labelSmall?.copyWith(color: semantic.textMuted),
              ),
          ],
        ],
      ),
    );
  }

  static Widget _buildSplitPortionTile(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
    required UnifiedSplitPortionSummary portion,
    required ValueChanged<String> onSelectSibling,
    ValueChanged<int>? onInspectManualPortion,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final isManualSplit =
        vm.splitGroup?.kind == UnifiedSplitGroupKind.manualSplit;
    final isManualInspectable =
        isManualSplit && portion.available && onInspectManualPortion != null;
    final isSmsNavigable = !isManualSplit &&
        portion.available &&
        portion.entryId != null &&
        !portion.isCurrentEntry;
    final isInteractive = isManualInspectable || isSmsNavigable;
    final subtitleParts = <String>[
      portion.typeLabel,
      if (portion.categoryName != null) portion.categoryName!,
      if (portion.partyName != null) portion.partyName!,
      if (portion.isUnassignedReceivable) 'Unassigned',
      if (portion.feeCents > 0) 'Fee ${formatVmCents(vm, portion.feeCents)}',
    ];
    final subtitle = portion.available
        ? subtitleParts.join(' · ')
        : 'Unavailable — original sibling entry could not be resolved';
    final amountText = formatVmCents(vm, portion.principalCents);

    return Semantics(
      button: isInteractive,
      label: isInteractive ? '${portion.title}, $amountText' : null,
      child: Material(
        color: (!isManualSplit && portion.isCurrentEntry)
            ? semantic.surfaceSubtle
            : semantic.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          side: BorderSide(
            color: (!isManualSplit && portion.isCurrentEntry)
                ? Theme.of(context).colorScheme.primary
                : semantic.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: isManualInspectable
              ? () => onInspectManualPortion(portion.portionIndex)
              : (isSmsNavigable
                  ? () => onSelectSibling(portion.entryId!)
                  : null),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SharedDesignTokens.spacingSm,
                vertical: SharedDesignTokens.spacingXs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          portion.title,
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          subtitle,
                          style: textTheme.labelSmall?.copyWith(
                            color: semantic.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  if (!isManualSplit &&
                      portion.status == UnifiedTransactionStatus.voided) ...[
                    const DaywellStatusBadge(
                      label: 'Voided',
                      tone: DaywellStatusTone.error,
                      showIcon: false,
                    ),
                    const SizedBox(width: SharedDesignTokens.spacingXs),
                  ] else if (!isManualSplit &&
                      portion.status ==
                          UnifiedTransactionStatus.superseded) ...[
                    const DaywellStatusBadge(
                      label: 'Superseded',
                      tone: DaywellStatusTone.info,
                      showIcon: false,
                    ),
                    const SizedBox(width: SharedDesignTokens.spacingXs),
                  ],
                  FinanceAmountText(
                    text: amountText,
                    strikethrough: portion.status ==
                            UnifiedTransactionStatus.voided ||
                        portion.status == UnifiedTransactionStatus.superseded,
                  ),
                  if (!isManualSplit && portion.isCurrentEntry) ...[
                    const SizedBox(width: SharedDesignTokens.spacingXs),
                    const DaywellStatusBadge(
                      label: 'Current',
                      tone: DaywellStatusTone.info,
                      showIcon: false,
                    ),
                  ] else if (!portion.available) ...[
                    const SizedBox(width: SharedDesignTokens.spacingXs),
                    const DaywellStatusBadge(
                      label: 'Unavailable',
                      tone: DaywellStatusTone.warning,
                      showIcon: false,
                    ),
                  ] else if (isInteractive) ...[
                    const SizedBox(width: SharedDesignTokens.spacingXs),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: semantic.textMuted,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _debtStatusLabel(DebtStatus status) {
    return switch (status) {
      DebtStatus.active => 'Active',
      DebtStatus.settled => 'Settled',
      DebtStatus.writtenOff => 'Written Off',
      DebtStatus.voided => 'Voided',
    };
  }

  static Future<void> _showManualSplitPortionSheet(
    BuildContext context, {
    required BuildContext parentSheetCtx,
    required UnifiedTransactionViewModel vm,
    required int portionIndex,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
  }) async {
    var activePortionIndex = portionIndex;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (portionCtx) {
        return StatefulBuilder(
          builder: (portionCtx, setPortionState) {
            final model =
                UnifiedTransactionPresenter.buildManualSplitPortionInspection(
              vm,
              activePortionIndex,
            );
            if (model == null) {
              return Padding(
                padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const DaywellStatusBanner(
                      message: 'This split portion is no longer available.',
                      tone: DaywellStatusTone.warning,
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                    DaywellButton(
                      label: 'Back to Parent Transaction',
                      onPressed: () => Navigator.of(portionCtx).pop(),
                    ),
                  ],
                ),
              );
            }

            return _buildManualSplitPortionContent(
              portionCtx,
              vm: vm,
              model: model,
              onClose: () => Navigator.of(portionCtx).pop(),
              onBackToParent: () => Navigator.of(portionCtx).pop(),
              onSelectSiblingPortion: (siblingIdx) {
                setPortionState(() {
                  activePortionIndex = siblingIdx;
                });
              },
              onOpenPeopleBalances:
                  model.canOpenInPeopleBalances && onOpenPeopleBalances != null
                      ? () {
                          Navigator.of(portionCtx).pop();
                          if (parentSheetCtx.mounted) {
                            Navigator.of(parentSheetCtx).pop();
                          }
                          onOpenPeopleBalances(
                            partyId: model.partyId,
                            debtId: model.debtId,
                          );
                        }
                      : null,
            );
          },
        );
      },
    );
  }

  static Widget _buildManualSplitPortionContent(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
    required UnifiedManualSplitPortionInspection model,
    required VoidCallback onClose,
    required VoidCallback onBackToParent,
    required ValueChanged<int> onSelectSiblingPortion,
    VoidCallback? onOpenPeopleBalances,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final dateObj = SharedDateFormatter.tryParseFlexibleToCalendarDate(
      model.parentOccurrenceDate,
    );
    final dateText = dateObj != null
        ? SharedDateFormatter.formatDual(dateObj, useAmharic: false)
        : model.parentOccurrenceDate;
    final dueDateObj = model.debtDueDate != null
        ? SharedDateFormatter.tryParseFlexibleToCalendarDate(model.debtDueDate!)
        : null;
    final dueDateText = model.debtDueDate != null
        ? (dueDateObj != null
            ? SharedDateFormatter.formatDual(dueDateObj, useAmharic: false)
            : model.debtDueDate!)
        : null;
    final portionAmountText = formatVmCents(vm, model.portionAmountCents);
    final parentTotalText = formatVmCents(vm, model.parentTotalOutflowCents);
    final heroAmountColor = (model.isVoided || model.isSuperseded)
        ? semantic.textMuted
        : semantic.expense;

    return Padding(
      padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: SharedDesignTokens.spacingSm,
              runSpacing: SharedDesignTokens.spacingXs,
              children: [
                const DaywellStatusBadge(
                  label: 'Manual Split Allocation',
                  tone: DaywellStatusTone.info,
                  showIcon: false,
                ),
                DaywellStatusBadge(
                  label: model.allocationTypeLabel,
                  tone: DaywellStatusTone.info,
                  showIcon: false,
                ),
                if (model.isSuperseded)
                  const DaywellStatusBadge(
                    label: 'Superseded',
                    tone: DaywellStatusTone.info,
                    showIcon: false,
                  )
                else if (model.isVoided)
                  const DaywellStatusBadge(
                    label: 'Voided',
                    tone: DaywellStatusTone.error,
                    showIcon: false,
                  ),
              ],
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        model.title,
                        style: textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Portion ${model.portionNumber} of ${model.totalPortions} · Allocation within manual split',
                        style: textTheme.bodySmall?.copyWith(
                          color: semantic.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                DaywellIconButton(
                  icon: Icons.close,
                  tooltip: 'Close portion detail',
                  onPressed: onClose,
                ),
              ],
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
            DaywellCard(
              color: semantic.surfaceSubtle,
              borderColor: semantic.border,
              padding: const EdgeInsets.all(
                SharedDesignTokens.spacingCompact,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Allocated amount',
                          style: textTheme.labelSmall?.copyWith(
                            color: semantic.textMuted,
                          ),
                        ),
                        Text(
                          'Portion of $parentTotalText parent transaction',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  FinanceAmountText(
                    text: portionAmountText,
                    color: heroAmountColor,
                    isHero: true,
                    strikethrough: model.isVoided || model.isSuperseded,
                  ),
                ],
              ),
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
            DaywellStatusBanner(
              title: 'Allocation Within Parent Transaction',
              message:
                  'This $portionAmountText portion is an allocation inside "${model.parentTitle}" ($parentTotalText total), not a separate ledger entry. Edits, refunds, settlements, and voids apply on the parent transaction.',
              tone: DaywellStatusTone.info,
            ),
            const SizedBox(height: SharedDesignTokens.spacingMd),
            DaywellCard(
              borderColor: semantic.divider,
              padding: const EdgeInsets.all(
                SharedDesignTokens.spacingCompact,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Allocation details',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  FinanceMetricRow(
                    label: 'Allocation type',
                    value: model.allocationTypeLabel,
                  ),
                  if (model.allocationKind ==
                      UnifiedManualSplitAllocationKind.personalExpense)
                    FinanceMetricRow(
                      label: 'Category',
                      value: model.categoryName ?? 'Not specified',
                    )
                  else ...[
                    FinanceMetricRow(
                      label: 'Person',
                      value: model.personDisplayLabel ??
                          'Unassigned (To Identify)',
                    ),
                    if (model.debtStatus != null)
                      FinanceMetricRow(
                        label: 'Debt status',
                        value: _debtStatusLabel(model.debtStatus!),
                      ),
                    if (model.debtOutstandingCents != null)
                      FinanceMetricRow(
                        label: 'Outstanding balance',
                        value: formatVmCents(
                          vm,
                          model.debtOutstandingCents!,
                        ),
                      ),
                    if (dueDateText != null)
                      FinanceMetricRow(
                        label: 'Due date',
                        value: dueDateText,
                      ),
                  ],
                  if (model.description != null)
                    FinanceMetricRow(
                      label: 'Description',
                      value: model.description!,
                    ),
                ],
              ),
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
            DaywellCard(
              borderColor: semantic.divider,
              padding: const EdgeInsets.all(
                SharedDesignTokens.spacingCompact,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Parent manual split transaction',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  FinanceMetricRow(
                    label: 'Parent transaction',
                    value: model.parentTitle,
                  ),
                  FinanceMetricRow(
                    label: 'Date',
                    value: dateText,
                  ),
                  FinanceMetricRow(
                    label: 'Parent total',
                    value: parentTotalText,
                    emphasize: true,
                  ),
                  if (model.parentFeeCents > 0 && !model.isMixedCurrency)
                    FinanceMetricRow(
                      label: 'Parent transaction fee',
                      value:
                          '${formatVmCents(vm, model.parentFeeCents)}${model.parentFeeCategoryName != null ? ' (${model.parentFeeCategoryName})' : ''} · Applied on parent',
                    ),
                  if (model.parentAccountLabel != null)
                    FinanceMetricRow(
                      label: 'Paid from',
                      value: model.parentAccountLabel!,
                    ),
                  if (model.parentDescription != null)
                    FinanceMetricRow(
                      label: 'Parent description',
                      value: model.parentDescription!,
                    ),
                ],
              ),
            ),
            if (model.siblingPortions.length > 1) ...[
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DaywellCard(
                borderColor: semantic.border,
                padding: const EdgeInsets.all(
                  SharedDesignTokens.spacingCompact,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Other portions in this split (${model.siblingPortions.length})',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          'Total $parentTotalText',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textMuted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    for (final sib in model.siblingPortions) ...[
                      _buildManualSiblingSwitcherTile(
                        context,
                        vm: vm,
                        portion: sib,
                        isViewing: sib.portionIndex == model.portionIndex,
                        onSelect: () =>
                            onSelectSiblingPortion(sib.portionIndex),
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                    ],
                  ],
                ),
              ),
            ],
            if (onOpenPeopleBalances != null) ...[
              const SizedBox(height: SharedDesignTokens.spacingMd),
              DaywellButton(
                label: 'Open in People & Balances',
                variant: DaywellButtonVariant.outlined,
                leadingIcon: Icons.people_outline,
                fullWidth: true,
                onPressed: onOpenPeopleBalances,
              ),
            ],
            const SizedBox(height: SharedDesignTokens.spacingSm),
            DaywellButton(
              label: 'Back to Parent Transaction',
              variant: DaywellButtonVariant.outlined,
              leadingIcon: Icons.arrow_back,
              fullWidth: true,
              onPressed: onBackToParent,
            ),
          ],
        ),
      ),
    );
  }

  static Widget _buildManualSiblingSwitcherTile(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
    required UnifiedSplitPortionSummary portion,
    required bool isViewing,
    required VoidCallback onSelect,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final isInteractive = !isViewing && portion.available;
    final amountText = formatVmCents(vm, portion.principalCents);
    final subtitle = <String>[
      portion.typeLabel,
      if (portion.categoryName != null) portion.categoryName!,
      if (portion.partyName != null) portion.partyName!,
      if (portion.isUnassignedReceivable) 'Unassigned',
    ].join(' · ');

    return Semantics(
      button: isInteractive,
      label: isInteractive ? '${portion.title}, $amountText' : null,
      child: Material(
        color: isViewing ? semantic.surfaceSubtle : semantic.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          side: BorderSide(
            color: isViewing
                ? Theme.of(context).colorScheme.primary
                : semantic.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: isInteractive ? onSelect : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SharedDesignTokens.spacingSm,
                vertical: SharedDesignTokens.spacingXs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          portion.title,
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          subtitle,
                          style: textTheme.labelSmall?.copyWith(
                            color: semantic.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  FinanceAmountText(text: amountText),
                  if (isViewing) ...[
                    const SizedBox(width: SharedDesignTokens.spacingXs),
                    const DaywellStatusBadge(
                      label: 'Viewing',
                      tone: DaywellStatusTone.info,
                      showIcon: false,
                    ),
                  ] else if (isInteractive) ...[
                    const SizedBox(width: SharedDesignTokens.spacingXs),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: semantic.textMuted,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Future<void> _promptVoidReason(
    BuildContext context, {
    required FinanceController controller,
    required JournalEntryModel entry,
  }) async {
    final reasonCtrl = TextEditingController();
    Widget buildDialog(BuildContext dialogCtx) {
      return AlertDialog(
        scrollable: true,
        title: const Text('Void Ledger Entry'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Voiding "${entry.description}" reverses its balance effect without deleting audit history.',
            ),
            const SizedBox(height: SharedDesignTokens.spacingCompact),
            DaywellTextField(
              controller: reasonCtrl,
              label: 'Void Reason',
              hintText: 'e.g. Duplicate entry or cancelled payment',
            ),
          ],
        ),
        actions: [
          DaywellButton(
            label: 'Cancel',
            variant: DaywellButtonVariant.text,
            size: DaywellButtonSize.compact,
            onPressed: () => Navigator.of(dialogCtx).pop(),
          ),
          DaywellButton(
            label: 'Void',
            variant: DaywellButtonVariant.destructive,
            size: DaywellButtonSize.compact,
            onPressed: () async {
              final reason = reasonCtrl.text.trim().isEmpty
                  ? 'Voided by user'
                  : reasonCtrl.text.trim();
              Navigator.of(dialogCtx).pop();
              await controller.voidJournalEntry(entry.id, reason);
              final err = controller.state.errorMessage;
              if (err != null && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(err)),
                );
              }
            },
          ),
        ],
      );
    }

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => FinanceModalDisposeScope(
        disposables: [reasonCtrl],
        child: buildDialog(dialogCtx),
      ),
    );
  }

  static Future<void> _openExpenseRefundSheet(
    BuildContext context, {
    required FinanceController controller,
    required JournalEntryModel entry,
    required ExpenseRefundSummary summary,
  }) async {
    final state = controller.state;
    final spendableAccounts = state.activeEtbSpendableAccounts;
    if (spendableAccounts.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No active ETB liquid or credit card account available to receive the refund.',
            ),
          ),
        );
      }
      return;
    }

    String selectedAccountId = spendableAccounts.any(
      (a) => a.id == summary.originalAccountId,
    )
        ? summary.originalAccountId!
        : spendableAccounts.first.id;
    final amountCtrl = TextEditingController(
      text: FinanceUiFormatters.formatCentsAsInput(
        summary.remainingRefundableCents,
      ),
    );
    final minDate = SharedDateFormatter.parseFlexibleToCalendarDate(
      summary.originalOccurrenceDate ?? entry.occurrenceDate,
    );
    var refundDate = CalendarDate.today();
    if (refundDate.jdn < minDate.jdn) {
      refundDate = minDate;
    }
    String? validationError;
    var isSaving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) {
        final body = StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final semantic = sheetCtx.daywellColors;
            final textTheme = Theme.of(sheetCtx).textTheme;

            return Padding(
              padding: EdgeInsets.only(
                left: SharedDesignTokens.spacingMd,
                right: SharedDesignTokens.spacingMd,
                top: SharedDesignTokens.spacingMd,
                bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom +
                    SharedDesignTokens.spacingMd,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Refund Expense',
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        DaywellIconButton(
                          icon: Icons.close,
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    Text(
                      '${DoubleEntryEngine.resolveDescriptionPreservingLegacyNote(description: entry.description, legacyNote: DoubleEntryEngine.resolveUnambiguousHistoricalPostingNote(state.postings.where((p) => p.entryId == entry.id).toList()))} · Remaining refundable: ${FinanceUiFormatters.formatEtbCents(summary.remainingRefundableCents)}',
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                    if (summary.originalFeeCents > 0) ...[
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      DaywellStatusBanner(
                        tone: DaywellStatusTone.info,
                        message:
                            'Maximum normal refund is principal only (${FinanceUiFormatters.formatEtbCents(summary.originalAmountCents)}). Bank fee (${FinanceUiFormatters.formatEtbCents(summary.originalFeeCents)}) is excluded.',
                      ),
                    ],
                    if (validationError != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      DaywellStatusBanner(
                        message: validationError!,
                        tone: DaywellStatusTone.error,
                        onDismiss: () =>
                            setSheetState(() => validationError = null),
                      ),
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellDropdownField<String>(
                      label: 'Refund To Account',
                      value: selectedAccountId,
                      items: [
                        for (final acc in spendableAccounts)
                          DropdownMenuItem(
                            value: acc.id,
                            child: Text(
                              '${acc.name} (${FinanceUiFormatters.formatEtbCents(state.getAccountBalanceCents(acc))})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setSheetState(() => selectedAccountId = val);
                        }
                      },
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      controller: amountCtrl,
                      label: 'Refund Amount (ETB)',
                      hintText: '0.00',
                      isRequired: true,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Refund Date: ${SharedDateFormatter.formatDual(refundDate, useAmharic: false)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                        DaywellButton(
                          label: 'Pick Date',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: () async {
                            final picked =
                                await FinanceUiFormatters.pickCalendarDate(
                              sheetCtx,
                              initialDate: refundDate,
                              firstDate: minDate,
                            );
                            if (picked != null && sheetCtx.mounted) {
                              setSheetState(() => refundDate = picked);
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    DaywellButton(
                      label: 'Record Expense Refund',
                      leadingIcon: Icons.undo_outlined,
                      isLoading: isSaving,
                      fullWidth: true,
                      onPressed: isSaving
                          ? null
                          : () async {
                              final refundCents =
                                  FinanceUiFormatters.parseEtbToCents(
                                amountCtrl.text,
                              );
                              if (refundCents == null || refundCents <= 0) {
                                setSheetState(() {
                                  validationError =
                                      'Enter a refund amount greater than 0.';
                                });
                                return;
                              }
                              if (refundCents >
                                  summary.remainingRefundableCents) {
                                setSheetState(() {
                                  validationError =
                                      'Refund exceeds remaining refundable balance (${FinanceUiFormatters.formatEtbCents(summary.remainingRefundableCents)}).';
                                });
                                return;
                              }
                              setSheetState(() {
                                isSaving = true;
                                validationError = null;
                              });
                              final created =
                                  await controller.recordExpenseRefund(
                                originalEntryId: entry.id,
                                refundAccountId: selectedAccountId,
                                refundCents: refundCents,
                                date: refundDate,
                              );
                              if (!sheetCtx.mounted) return;
                              if (created == null) {
                                setSheetState(() {
                                  isSaving = false;
                                  validationError =
                                      controller.state.errorMessage ??
                                          'Could not record refund.';
                                });
                                return;
                              }
                              Navigator.of(sheetCtx).pop();
                            },
                    ),
                  ],
                ),
              ),
            );
          },
        );
        return FinanceModalDisposeScope(
          disposables: [amountCtrl],
          child: body,
        );
      },
    );
  }
}
