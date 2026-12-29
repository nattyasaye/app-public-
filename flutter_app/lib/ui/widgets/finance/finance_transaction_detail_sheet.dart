import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../screens/finance/finance_composer_sheet.dart';
import '../../screens/finance/finance_formatters.dart';
import '../../screens/finance/people_balances_sheets.dart';
import '../shared_ui_widgets.dart';
import 'finance_modal_theme.dart';
import 'finance_shared_widgets.dart';

/// Contextual long-press actions available on Finance ledger transaction rows.
enum FinanceTransactionContextAction {
  viewDetails,
  edit,
  duplicate,
  voidEntry,
}

/// Reusable Stage 4.3 unified transaction detail sheet for all Finance entry
/// points (Transactions, Dashboard, Accounts, SMS Approved, People & Balances).
class FinanceTransactionDetailSheet {
  const FinanceTransactionDetailSheet._();

  /// Returns whether a posted transaction can safely be duplicated into a new,
  /// unapproved manual draft without breaking debt, repayment, commitment,
  /// split, currency, or SMS provenance invariants.
  static bool canDuplicate(
    UnifiedTransactionViewModel vm,
    JournalEntryModel? entry,
  ) {
    if (entry == null) return false;
    if (vm.isVoided ||
        vm.isSuperseded ||
        vm.isLegacyReadOnly ||
        vm.isMixedCurrency ||
        !vm.isEtb) {
      return false;
    }
    if (vm.isSettlement ||
        vm.isRefundEntry ||
        vm.isSplitPortion ||
        vm.isManualSplit ||
        vm.isSmsDerived ||
        vm.splitGroup != null) {
      return false;
    }
    if (vm.debtId != null ||
        vm.linkedDebtIds.isNotEmpty ||
        vm.commitmentId != null) {
      return false;
    }
    return vm.transactionType == UnifiedTransactionType.expense ||
        vm.transactionType == UnifiedTransactionType.income ||
        vm.transactionType == UnifiedTransactionType.transfer;
  }

  /// Builds the exact status-gated contextual actions for a transaction row.
  static List<DaywellMenuAction<FinanceTransactionContextAction>>
      buildContextActions({
    required UnifiedTransactionViewModel vm,
    required JournalEntryModel? entry,
  }) {
    return [
      const DaywellMenuAction<FinanceTransactionContextAction>(
        value: FinanceTransactionContextAction.viewDetails,
        label: 'View details',
        icon: DaywellIcons.receipt,
      ),
      if (vm.canEdit && entry != null)
        const DaywellMenuAction<FinanceTransactionContextAction>(
          value: FinanceTransactionContextAction.edit,
          label: 'Edit Transaction',
          icon: DaywellIcons.edit,
        ),
      if (canDuplicate(vm, entry))
        const DaywellMenuAction<FinanceTransactionContextAction>(
          value: FinanceTransactionContextAction.duplicate,
          label: 'Duplicate as draft',
          subtitle: 'Opens a new draft for today',
          icon: DaywellIcons.copy,
        ),
      if (vm.canVoid && entry != null)
        const DaywellMenuAction<FinanceTransactionContextAction>(
          value: FinanceTransactionContextAction.voidEntry,
          label: 'Void Transaction',
          icon: DaywellIcons.voided,
          isDestructive: true,
        ),
    ];
  }

  /// Opens [FinanceComposerSheet] prefilled with safe everyday fields from [vm]
  /// as a completely separate, unapproved draft (`editingEntry: null`) dated
  /// today. Never silently posts or links back to [entry].
  static Future<bool?> openDuplicateDraft(
    BuildContext context, {
    required FinanceController controller,
    required UnifiedTransactionViewModel vm,
    required JournalEntryModel entry,
  }) {
    final entryPostings = controller.state.postings
        .where((p) => p.entryId == entry.id)
        .toList(growable: false);
    final resolvedDescription =
        DoubleEntryEngine.resolveDescriptionPreservingLegacyNote(
      description: entry.description,
      legacyNote: DoubleEntryEngine.resolveUnambiguousHistoricalPostingNote(
        entryPostings,
      ),
    );

    if (vm.transactionType == UnifiedTransactionType.transfer) {
      final cleanDesc = resolvedDescription
          .replaceFirst(RegExp(r'\s*\(Fee:\s*[0-9.,]+\s*ETB\)\s*$'), '')
          .trim();
      return FinanceComposerSheet.show(
        context,
        controller: controller,
        initialMode: FinanceComposerMode.transfer,
        initialDescription: cleanDesc.isEmpty ? null : cleanDesc,
        initialAmountText:
            FinanceUiFormatters.formatCentsAsInput(vm.principalCents),
        initialFeeText: vm.feeCents > 0
            ? FinanceUiFormatters.formatCentsAsInput(vm.feeCents)
            : '0',
        initialAccountId: vm.sourceAccountId,
        initialDestinationAccountId: vm.destinationAccountId,
        initialFeeCategoryId: vm.feeCategoryId,
      );
    }

    const payeeSep = ' — ';
    String? payee;
    var description = resolvedDescription.trim();
    final sepIdx = description.indexOf(payeeSep);
    if (sepIdx > 0) {
      payee = description.substring(0, sepIdx).trim();
      description = description.substring(sepIdx + payeeSep.length).trim();
    }

    final mode = vm.transactionType == UnifiedTransactionType.income
        ? FinanceComposerMode.income
        : FinanceComposerMode.expense;

    return FinanceComposerSheet.show(
      context,
      controller: controller,
      initialMode: mode,
      initialDescription: description.isEmpty ? null : description,
      initialPayee: (payee != null && payee.isNotEmpty) ? payee : null,
      initialAmountText:
          FinanceUiFormatters.formatCentsAsInput(vm.principalCents),
      initialFeeText: mode == FinanceComposerMode.expense && vm.feeCents > 0
          ? FinanceUiFormatters.formatCentsAsInput(vm.feeCents)
          : '0',
      initialAccountId: vm.primaryAccountId,
      initialCategoryId: vm.categoryId,
      initialFeeCategoryId:
          mode == FinanceComposerMode.expense ? vm.feeCategoryId : null,
    );
  }

  /// Presents a compact, native-feeling contextual action sheet for a Finance
  /// ledger transaction row and executes the chosen safe action.
  static Future<void> showContextActions(
    BuildContext context, {
    required FinanceController controller,
    required UnifiedTransactionViewModel vm,
    VoidCallback? onViewDetails,
    VoidCallback? onOpenSmsDrafts,
    void Function(String draftId)? onInspectSmsDraft,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
  }) async {
    final entry = controller.state.journalEntries
        .where((e) => e.id == vm.entryId)
        .firstOrNull;
    final actions = buildContextActions(vm: vm, entry: entry);
    if (actions.isEmpty) return;

    unawaited(HapticFeedback.mediumImpact());
    final selected =
        await showDaywellActionSheet<FinanceTransactionContextAction>(
      context: context,
      useFinanceTheme: true,
      title: vm.title,
      message: '${vm.typeLabel} · ${formatVmSignedAmount(vm)}',
      actions: actions,
    );
    if (selected == null || !context.mounted) return;

    switch (selected) {
      case FinanceTransactionContextAction.viewDetails:
        if (onViewDetails != null) {
          onViewDetails();
        } else {
          await show(
            context,
            controller: controller,
            initialEntryId: vm.entryId,
            onOpenSmsDrafts: onOpenSmsDrafts,
            onInspectSmsDraft: onInspectSmsDraft,
            onOpenPeopleBalances: onOpenPeopleBalances,
          );
        }
      case FinanceTransactionContextAction.edit:
        if (entry != null && vm.canEdit) {
          await FinanceComposerSheet.show(
            context,
            controller: controller,
            editingEntry: entry,
          );
        }
      case FinanceTransactionContextAction.duplicate:
        if (entry != null && canDuplicate(vm, entry)) {
          await openDuplicateDraft(
            context,
            controller: controller,
            vm: vm,
            entry: entry,
          );
        }
      case FinanceTransactionContextAction.voidEntry:
        if (entry != null && vm.canVoid) {
          await confirmVoidEntry(
            context,
            controller: controller,
            entry: entry,
          );
        }
    }
  }

  /// Opens the accounting-safe void confirmation sheet for [entry].
  static Future<void> confirmVoidEntry(
    BuildContext context, {
    required FinanceController controller,
    required JournalEntryModel entry,
  }) {
    return _promptVoidReason(
      context,
      controller: controller,
      entry: entry,
    );
  }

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
    return switch (vm.displayDirection) {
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
    if (vm.isVoided || vm.isSuperseded) return semantic.labelTertiary;
    if (vm.status == UnifiedTransactionStatus.needsCurrencyReview) {
      return semantic.warning;
    }
    return switch (vm.displayDirection) {
      UnifiedFinancialDirection.inflow => semantic.income,
      UnifiedFinancialDirection.outflow => semantic.expense,
      UnifiedFinancialDirection.internalTransfer => semantic.transfer,
      UnifiedFinancialDirection.nonCash => semantic.labelPrimary,
    };
  }

  static IconData _directionIcon(UnifiedTransactionViewModel vm) {
    if (vm.isVoided || vm.isSuperseded) return DaywellIcons.voided;
    if (vm.status == UnifiedTransactionStatus.needsCurrencyReview) {
      return DaywellIcons.warning;
    }
    if (vm.transactionType == UnifiedTransactionType.thirdPartyPaidExpense) {
      return DaywellIcons.people;
    }
    if (vm.transactionType == UnifiedTransactionType.receivableSettledExpense) {
      return DaywellIcons.receipt;
    }
    return switch (vm.displayDirection) {
      UnifiedFinancialDirection.inflow => DaywellIcons.incomeArrow,
      UnifiedFinancialDirection.outflow => DaywellIcons.expenseArrow,
      UnifiedFinancialDirection.internalTransfer => DaywellIcons.transfer,
      UnifiedFinancialDirection.nonCash => DaywellIcons.receipt,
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
    var showOriginalSms = false;
    var showAccountingDetails = false;

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.large,
      scrollableBuilder: (sheetCtx, scrollController) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return ListenableBuilder(
              listenable: controller,
              builder: (ctx, _) {
                final metrics = ctx.daywellMetrics;
                final semantic = ctx.daywellColors;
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
                  return ListView(
                    controller: scrollController,
                    shrinkWrap: true,
                    padding: EdgeInsets.all(metrics.screenMarginHorizontal),
                    children: [
                      const DaywellStatusBanner.finance(
                        message: 'This transaction is no longer available.',
                        tone: DaywellStatusTone.warning,
                      ),
                      SizedBox(height: metrics.spacingMd),
                      DaywellButton.finance(
                        label: 'Close',
                        variant: DaywellFinanceButtonVariant.tinted,
                        fullWidth: true,
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  );
                }

                final portionIndexSnapshot = activeManualPortionIndex;
                final directPortionModel = portionIndexSnapshot != null
                    ? UnifiedTransactionPresenter
                        .buildManualSplitPortionInspection(
                        vm,
                        portionIndexSnapshot,
                      )
                    : null;
                if (directPortionModel != null) {
                  return _buildManualSplitPortionContent(
                    ctx,
                    scrollController: scrollController,
                    vm: vm,
                    model: directPortionModel,
                    onClose: () => Navigator.of(sheetCtx).pop(),
                    onBackToParent: () {
                      setSheetState(() {
                        activeManualPortionIndex = null;
                        showOriginalSms = false;
                        showAccountingDetails = false;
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
                final amountDisplay = formatVmSignedAmount(vm);
                final resolvedAmountColor = amountColor(semantic, vm);
                final directionIcon = _directionIcon(vm);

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

                final directionLabel = switch (vm.transactionType) {
                  UnifiedTransactionType.thirdPartyPaidExpense =>
                    'Non-Cash · Paid by Other',
                  UnifiedTransactionType.receivableSettledExpense =>
                    'Non-Cash · Receivable Offset',
                  _ => switch (vm.displayDirection) {
                      UnifiedFinancialDirection.inflow => 'Money In',
                      UnifiedFinancialDirection.outflow => 'Money Out',
                      UnifiedFinancialDirection.internalTransfer =>
                        'Internal Transfer',
                      UnifiedFinancialDirection.nonCash => 'Non-Cash Record',
                    },
                };

                final infoRows = _buildTransactionInfoRows(vm);

                return ListView(
                  controller: scrollController,
                  padding: EdgeInsets.fromLTRB(
                    metrics.screenMarginHorizontal,
                    metrics.spacingXs,
                    metrics.screenMarginHorizontal,
                    metrics.spacingXl,
                  ),
                  children: [
                    // Section A — Summary & Header
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if ((vm.isCorrected && !vm.isSuperseded) ||
                                  vm.isRefundEntry ||
                                  vm.isFullyRefunded ||
                                  vm.isPartiallyRefunded) ...[
                                Wrap(
                                  spacing: metrics.spacingXs,
                                  runSpacing: metrics.spacingXxs,
                                  children: [
                                    if (vm.isCorrected && !vm.isSuperseded)
                                      DaywellStatusBadge.financeStatus(
                                        kind: DaywellFinanceStatusKind.approved,
                                        label: 'Edited',
                                        icon: DaywellIcons.edit,
                                        compact: true,
                                      ),
                                    if (vm.isRefundEntry)
                                      DaywellStatusBadge.financeStatus(
                                        kind:
                                            DaywellFinanceStatusKind.completed,
                                        label: 'Refund',
                                        icon: DaywellIcons.undo,
                                        compact: true,
                                      )
                                    else if (vm.isFullyRefunded)
                                      DaywellStatusBadge.financeStatus(
                                        kind:
                                            DaywellFinanceStatusKind.completed,
                                        label: 'Refunded',
                                        icon: DaywellIcons.checkCircleOutline,
                                        compact: true,
                                      )
                                    else if (vm.isPartiallyRefunded)
                                      DaywellStatusBadge.financeStatus(
                                        kind: DaywellFinanceStatusKind.info,
                                        label: 'Partial Refund',
                                        icon: DaywellIcons.undo,
                                        compact: true,
                                      ),
                                  ],
                                ),
                                SizedBox(height: metrics.spacingSm),
                              ],
                              Semantics(
                                header: true,
                                child: Text(
                                  vm.title,
                                  style: DaywellTypography.title2(
                                    color: semantic.labelPrimary,
                                  ).copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              SizedBox(height: metrics.spacingXxs),
                              Text(
                                dateText,
                                style: DaywellTypography.footnote(
                                  color: semantic.labelSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (canDuplicate(vm, entry))
                          DaywellIconButton(
                            key: const ValueKey<String>(
                              'tx_detail_more_actions_btn',
                            ),
                            icon: DaywellIcons.moreActions,
                            tooltip: 'More actions',
                            semanticLabel: 'More actions',
                            onPressed: () async {
                              if (entry == null) return;
                              final chosen = await showDaywellActionSheet<
                                  FinanceTransactionContextAction>(
                                context: ctx,
                                useFinanceTheme: true,
                                title: vm.title,
                                actions: const [
                                  DaywellMenuAction<
                                      FinanceTransactionContextAction>(
                                    value: FinanceTransactionContextAction
                                        .duplicate,
                                    label: 'Duplicate as draft',
                                    subtitle: 'Opens a new draft for today',
                                    icon: DaywellIcons.copy,
                                  ),
                                ],
                              );
                              if (chosen ==
                                      FinanceTransactionContextAction
                                          .duplicate &&
                                  sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop();
                                if (!context.mounted) return;
                                await openDuplicateDraft(
                                  context,
                                  controller: controller,
                                  vm: vm,
                                  entry: entry,
                                );
                              }
                            },
                          ),
                        DaywellIconButton(
                          icon: DaywellIcons.close,
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                        ),
                      ],
                    ),
                    SizedBox(height: metrics.spacingCompact),
                    _buildHeroAmountSection(
                      ctx,
                      directionIcon: directionIcon,
                      directionColor: resolvedAmountColor,
                      primarySubtitle: directionLabel,
                      amountLabel: vm.typeLabel,
                      amountDisplay: amountDisplay,
                      strikethrough: vm.isVoided || vm.isSuperseded,
                    ),
                    if (vm.isSuperseded) ...[
                      SizedBox(height: metrics.spacingCompact),
                      const DaywellStatusBanner.finance(
                        title: 'Superseded Entry',
                        message:
                            'Replaced by a newer entry. Audit history is preserved.',
                        tone: DaywellStatusTone.info,
                      ),
                    ] else if (vm.isVoided) ...[
                      SizedBox(height: metrics.spacingCompact),
                      DaywellStatusBanner.finance(
                        title: 'Voided Entry',
                        message: vm.voidReason?.trim().isNotEmpty == true
                            ? vm.voidReason!
                            : 'Marked void',
                        tone: DaywellStatusTone.warning,
                      ),
                    ],
                    if (!vm.isVoided && vm.isLegacyReadOnly) ...[
                      SizedBox(height: metrics.spacingCompact),
                      DaywellStatusBanner.finance(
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
                    if (infoRows.isNotEmpty) ...[
                      SizedBox(height: metrics.spacingMd),
                      DaywellGroupedSection(
                        title: 'Transaction information',
                        showSeparators: true,
                        separatorIndent: metrics.spacingMd,
                        cardPadding: EdgeInsets.symmetric(
                          horizontal: metrics.spacingMd,
                          vertical: metrics.spacingXs,
                        ),
                        children: infoRows,
                      ),
                    ],

                    // Fee / Refund Breakdown Sections
                    if (_showsFeeBreakdownCard(vm)) ...[
                      SizedBox(height: metrics.spacingMd),
                      _buildFeeBreakdownCard(ctx, vm),
                    ],
                    if (vm.refundedCents > 0) ...[
                      SizedBox(height: metrics.spacingCompact),
                      DaywellStatusBanner.finance(
                        tone: DaywellStatusTone.info,
                        message:
                            'Refunded so far: ${formatVmCents(vm, vm.refundedCents)} of ${formatVmCents(vm, vm.principalCents)} principal (${formatVmCents(vm, vm.remainingRefundableCents)} remaining refundable${vm.feeCents > 0 ? '; excludes ${formatVmCents(vm, vm.feeCents)} fee' : ''}).',
                      ),
                    ],

                    // Section C — Original Payment & Split Context
                    if (vm.smsContext != null || vm.splitGroup != null) ...[
                      SizedBox(height: metrics.spacingMd),
                      _buildOriginalPaymentAndSplitSection(
                        ctx,
                        vm: vm,
                        showOriginalSms: showOriginalSms,
                        onToggleOriginalSms: () {
                          setSheetState(() {
                            showOriginalSms = !showOriginalSms;
                          });
                        },
                        onSelectSibling: (siblingEntryId) {
                          setSheetState(() {
                            activeEntryId = siblingEntryId;
                            showOriginalSms = false;
                            showAccountingDetails = false;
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
                      SizedBox(height: metrics.spacingCompact),
                      DaywellStatusBanner.finance(
                        title: 'Direct Correction Unavailable',
                        message: vm.editDisabledReason!,
                        tone: DaywellStatusTone.info,
                      ),
                    ],

                    // Section D — Contextual Actions
                    if (_hasAnyContextualAction(
                      vm,
                      entry: entry,
                      refundSummary: refundSummary,
                      assignableItem: assignableItem,
                      settleableItem: settleableItem,
                      editableDebtItem: editableDebtItem,
                      onOpenPeopleBalances: onOpenPeopleBalances,
                    )) ...[
                      SizedBox(height: metrics.spacingMd),
                      Wrap(
                        spacing: metrics.spacingSm,
                        runSpacing: metrics.spacingSm,
                        children: [
                          if (vm.canOpenInPeopleBalances &&
                              onOpenPeopleBalances != null)
                            DaywellButton.finance(
                              label: 'Open in People & Balances',
                              leadingIcon: DaywellIcons.people,
                              variant: DaywellFinanceButtonVariant.gray,
                              onPressed: () {
                                Navigator.of(sheetCtx).pop();
                                onOpenPeopleBalances(
                                  partyId: vm.partyId,
                                  debtId: vm.debtId,
                                );
                              },
                            ),
                          if (vm.canAssignPerson && assignableItem != null)
                            DaywellButton.finance(
                              label: 'Assign Person',
                              leadingIcon: DaywellIcons.personAdd,
                              variant: DaywellFinanceButtonVariant.tinted,
                              onPressed: () =>
                                  PeopleBalancesSheets.showAssignPersonSheet(
                                ctx,
                                controller: controller,
                                item: assignableItem,
                              ),
                            ),
                          if (vm.canSettle && settleableItem != null)
                            DaywellButton.finance(
                              label: 'Settle',
                              leadingIcon: DaywellIcons.payments,
                              variant: DaywellFinanceButtonVariant.filled,
                              onPressed: () =>
                                  PeopleBalancesSheets.showCashSettlementSheet(
                                ctx,
                                controller: controller,
                                item: settleableItem,
                              ),
                            ),
                          if (vm.canEditDebtInfo && editableDebtItem != null)
                            DaywellButton.finance(
                              label: 'Edit Debt Information',
                              leadingIcon: DaywellIcons.editNote,
                              variant: DaywellFinanceButtonVariant.gray,
                              onPressed: () => PeopleBalancesSheets
                                  .showEditDebtMetadataSheet(
                                ctx,
                                controller: controller,
                                item: editableDebtItem,
                              ),
                            ),
                          if (vm.canEdit && entry != null)
                            DaywellButton.finance(
                              label: 'Edit Transaction',
                              leadingIcon: DaywellIcons.edit,
                              variant: DaywellFinanceButtonVariant.tinted,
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
                            DaywellButton.finance(
                              label: 'Refund Expense',
                              leadingIcon: DaywellIcons.undo,
                              variant: DaywellFinanceButtonVariant.gray,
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
                            DaywellButton.finance(
                              label: 'Void Transaction',
                              leadingIcon: DaywellIcons.voided,
                              variant: DaywellFinanceButtonVariant.destructive,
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
                            DaywellButton.finance(
                              label: 'Restore Entry',
                              leadingIcon: DaywellIcons.restore,
                              variant: DaywellFinanceButtonVariant.filled,
                              onPressed: () async {
                                Navigator.of(sheetCtx).pop();
                                await controller.unvoidJournalEntry(entry.id);
                                final err = controller.state.errorMessage;
                                if (err != null && context.mounted) {
                                  showFinanceSnackBar(context, message: err);
                                }
                              },
                            )
                          else if (vm.isVoided &&
                              vm.restoreDisabledReason != null)
                            Text(
                              vm.restoreDisabledReason!,
                              style: DaywellTypography.footnote(
                                color: semantic.labelTertiary,
                              ),
                            ),
                        ],
                      ),
                    ],

                    // Section E — Accounting Details (Collapsed by Default)
                    SizedBox(height: metrics.spacingMd),
                    FinanceCollapsibleCard(
                      title: 'Accounting details',
                      subtitle:
                          '${vm.accountingLines.length} balanced debit/credit line(s)',
                      leadingIcon: DaywellIcons.receipt,
                      isExpanded: showAccountingDetails,
                      onToggle: () {
                        setSheetState(() {
                          showAccountingDetails = !showAccountingDetails;
                        });
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Entry ID: ${vm.entryId} · Type: ${vm.rawEntryType.name}'
                            '${vm.correctionLineageIds.length > 1 || vm.supersededByEntryId != null ? '\nLineage: ${vm.correctionLineageIds.join(' → ')}${vm.supersededByEntryId != null ? ' (Superseded by ${vm.supersededByEntryId})' : ''}' : ''}',
                            style: DaywellTypography.caption1(
                              color: semantic.labelSecondary,
                            ),
                          ),
                          if (vm.accountingLines.isNotEmpty) ...[
                            SizedBox(height: metrics.spacingSm),
                            DaywellGroupedSection(
                              backgroundColor:
                                  semantic.groupedElevatedBackground,
                              showSeparators: true,
                              children: [
                                for (final line in vm.accountingLines)
                                  _buildAccountingLineRow(ctx, line),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  static bool _hasAnyContextualAction(
    UnifiedTransactionViewModel vm, {
    required JournalEntryModel? entry,
    required ExpenseRefundSummary? refundSummary,
    required DebtTimelineItem? assignableItem,
    required DebtTimelineItem? settleableItem,
    required DebtTimelineItem? editableDebtItem,
    required void Function({String? partyId, String? debtId})?
        onOpenPeopleBalances,
  }) {
    return (vm.canOpenInPeopleBalances && onOpenPeopleBalances != null) ||
        (vm.canAssignPerson && assignableItem != null) ||
        (vm.canSettle && settleableItem != null) ||
        (vm.canEditDebtInfo && editableDebtItem != null) ||
        (vm.canEdit && entry != null) ||
        (vm.canRefund && entry != null && refundSummary != null) ||
        (vm.canVoid && entry != null) ||
        (vm.canRestore && entry != null) ||
        (vm.isVoided && vm.restoreDisabledReason != null);
  }

  static Widget _buildHeroAmountSection(
    BuildContext context, {
    required IconData directionIcon,
    required Color directionColor,
    required String primarySubtitle,
    required String amountLabel,
    required String amountDisplay,
    required bool strikethrough,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    final Widget iconBadge = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: directionColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(metrics.smallRadius),
        border: Border.all(
          color: directionColor.withValues(alpha: 0.24),
          width: hairline,
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        directionIcon,
        size: DaywellIconSize.md,
        color: directionColor,
      ),
    );

    final Widget labelBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          amountLabel,
          style: DaywellTypography.caption1(color: semantic.labelSecondary),
        ),
        SizedBox(height: metrics.spacingXxs),
        Text(
          primarySubtitle,
          style: DaywellTypography.subhead(
            color: semantic.labelPrimary,
          ).copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );

    final Widget amountWidget = FinanceAmountText(
      text: amountDisplay,
      color: directionColor,
      isHero: true,
      strikethrough: strikethrough,
    );

    return DaywellGroupedSection(
      showSeparators: false,
      cardPadding: EdgeInsets.all(metrics.spacingMd),
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(1.0);
            final stackHero = constraints.maxWidth < 460.0 || textScale >= 1.5;
            if (stackHero) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      iconBadge,
                      SizedBox(width: metrics.spacingCompact),
                      Expanded(child: labelBlock),
                    ],
                  ),
                  SizedBox(height: metrics.spacingSm),
                  amountWidget,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                iconBadge,
                SizedBox(width: metrics.spacingCompact),
                Expanded(child: labelBlock),
                SizedBox(width: metrics.spacingSm),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.55,
                  ),
                  child: amountWidget,
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  static List<Widget> _buildTransactionInfoRows(
    UnifiedTransactionViewModel vm,
  ) {
    final rows = <Widget>[];
    const rowPadding = EdgeInsets.symmetric(vertical: 8);

    if ((vm.transactionType == UnifiedTransactionType.transfer ||
            vm.transactionType == UnifiedTransactionType.smsSplitTransfer) &&
        (vm.sourceAccountName != null || vm.destinationAccountName != null)) {
      if (vm.sourceAccountName != null) {
        rows.add(
          FinanceMetricRow(
            label: 'From account',
            value: vm.sourceAccountName!,
            padding: rowPadding,
          ),
        );
      }
      if (vm.destinationAccountName != null) {
        rows.add(
          FinanceMetricRow(
            label: 'To account',
            value: vm.destinationAccountName!,
            padding: rowPadding,
          ),
        );
      }
    } else if (vm.accountsDisplayLabel != null) {
      rows.add(
        FinanceMetricRow(
          label: vm.involvedAccounts.length > 1 ? 'Accounts' : 'Account',
          value: vm.accountsDisplayLabel!,
          padding: rowPadding,
        ),
      );
    }
    if (vm.accountMovementDate != vm.occurrenceDate) {
      rows.add(
        FinanceMetricRow(
          label: 'Account movement',
          value: vm.accountMovementDate,
          padding: rowPadding,
        ),
      );
    }
    if (vm.categoryName != null) {
      rows.add(
        FinanceMetricRow(
          label: 'Category',
          value: vm.categoryName!,
          padding: rowPadding,
        ),
      );
    }
    if (vm.counterpartyName != null ||
        vm.isUnassignedReceivable ||
        vm.debtId != null) {
      rows.add(
        FinanceMetricRow(
          label: 'Person',
          value: vm.counterpartyName ?? 'Unassigned (To Identify)',
          padding: rowPadding,
        ),
      );
    }
    if (vm.debtPrincipalCents != null) {
      rows.add(
        FinanceMetricRow(
          label: 'Debt principal',
          value: formatVmCents(vm, vm.debtPrincipalCents!),
          padding: rowPadding,
        ),
      );
    }
    if (vm.debtOutstandingCents != null) {
      rows.add(
        FinanceMetricRow(
          label: 'Outstanding balance',
          value: formatVmCents(vm, vm.debtOutstandingCents!),
          padding: rowPadding,
        ),
      );
    }
    if (vm.debtDueDate != null) {
      rows.add(
        FinanceMetricRow(
          label: 'Due date',
          value: vm.debtDueDate!,
          padding: rowPadding,
        ),
      );
    }
    if (vm.commitmentTitle != null) {
      rows.add(
        FinanceMetricRow(
          label: 'Commitment',
          value: vm.commitmentTitle!,
          padding: rowPadding,
        ),
      );
    }
    if (vm.personalExpenseCents != null && vm.receivableCents != null) {
      rows.add(
        FinanceMetricRow(
          label: 'Personal expense',
          value: formatVmCents(vm, vm.personalExpenseCents!),
          padding: rowPadding,
        ),
      );
      rows.add(
        FinanceMetricRow(
          label: 'Receivable portion',
          value: formatVmCents(vm, vm.receivableCents!),
          padding: rowPadding,
        ),
      );
    }
    if (vm.interestCents > 0 &&
        !vm.isMixedCurrency &&
        !(vm.transactionType == UnifiedTransactionType.cashSettlement &&
            _showsFeeBreakdownCard(vm))) {
      rows.add(
        FinanceMetricRow(
          label: 'Interest',
          value: formatVmCents(vm, vm.interestCents),
          padding: rowPadding,
        ),
      );
    }
    if (vm.feeCents > 0 && !vm.isMixedCurrency && !_showsFeeBreakdownCard(vm)) {
      rows.add(
        FinanceMetricRow(
          label: (vm.transactionType == UnifiedTransactionType.lend ||
                  vm.transactionType == UnifiedTransactionType.borrow ||
                  vm.transactionType == UnifiedTransactionType.cashSettlement ||
                  vm.transactionType ==
                      UnifiedTransactionType.smsSplitReceivable)
              ? 'Your bank fee'
              : 'Transaction fee',
          value: vm.feeCategoryName != null
              ? '${formatVmCents(vm, vm.feeCents)} (${vm.feeCategoryName})'
              : formatVmCents(vm, vm.feeCents),
          padding: rowPadding,
        ),
      );
    }
    if (vm.description.trim().isNotEmpty && vm.description != vm.title) {
      rows.add(
        FinanceMetricRow(
          label: 'Description',
          value: vm.description,
          padding: rowPadding,
        ),
      );
    }
    if (vm.legacyNote != null) {
      rows.add(
        FinanceMetricRow(
          label: 'Note',
          value: vm.legacyNote!,
          padding: rowPadding,
        ),
      );
    }

    return rows;
  }

  static Widget _buildAccountingLineRow(
    BuildContext context,
    UnifiedAccountingLine line,
  ) {
    final amountStr = line.currencyCode == 'ETB'
        ? FinanceUiFormatters.formatEtbCents(line.amountCents)
        : FinanceUiFormatters.formatCurrencyCents(
            line.amountCents,
            currencyCode: line.currencyCode,
          );
    final subtitleParts = <String>[
      if (line.categoryName != null) line.categoryName!,
      if (line.isFeePosting) 'Fee',
    ];
    final subtitle = subtitleParts.isEmpty ? null : subtitleParts.join(' · ');

    return DaywellListRow(
      leading: DaywellStatusBadge.finance(
        label: line.direction == PostingDirection.debit ? 'DR' : 'CR',
        tone: line.direction == PostingDirection.debit
            ? DaywellStatusTone.info
            : DaywellStatusTone.success,
        icon: line.direction == PostingDirection.debit
            ? DaywellIcons.arrowDown
            : DaywellIcons.arrowUp,
        compact: true,
      ),
      title: line.accountName,
      subtitle: subtitle,
      supportingText:
          (line.note != null && line.note!.isNotEmpty) ? line.note : null,
      trailing: FinanceAmountText(text: amountStr),
    );
  }

  static bool _showsFeeBreakdownCard(UnifiedTransactionViewModel vm) {
    if (vm.feeCents <= 0 || vm.isMixedCurrency) return false;
    return vm.transactionType == UnifiedTransactionType.transfer ||
        vm.transactionType == UnifiedTransactionType.smsSplitTransfer ||
        vm.transactionType == UnifiedTransactionType.lend ||
        vm.transactionType == UnifiedTransactionType.smsSplitReceivable ||
        vm.transactionType == UnifiedTransactionType.borrow ||
        vm.transactionType == UnifiedTransactionType.cashSettlement ||
        vm.displayDirection == UnifiedFinancialDirection.outflow;
  }

  static String _feeRowLabel(String base, UnifiedTransactionViewModel vm) {
    final category = vm.feeCategoryName?.trim();
    if (category != null && category.isNotEmpty) {
      return '$base ($category)';
    }
    return base;
  }

  static Widget _buildFeeBreakdownCard(
    BuildContext context,
    UnifiedTransactionViewModel vm,
  ) {
    final metrics = context.daywellMetrics;
    const rowPadding = EdgeInsets.symmetric(vertical: 8);

    Widget buildGrouped({
      required String title,
      required List<Widget> rows,
    }) {
      return DaywellGroupedSection(
        title: title,
        showSeparators: true,
        separatorIndent: metrics.spacingMd,
        cardPadding: EdgeInsets.symmetric(
          horizontal: metrics.spacingMd,
          vertical: metrics.spacingXs,
        ),
        children: rows,
      );
    }

    if (vm.transactionType == UnifiedTransactionType.transfer ||
        vm.transactionType == UnifiedTransactionType.smsSplitTransfer) {
      return buildGrouped(
        title: 'Transfer Fee Breakdown',
        rows: [
          FinanceMetricRow(
            label: 'Destination credited',
            value: formatVmCents(vm, vm.principalCents),
            padding: rowPadding,
          ),
          FinanceMetricRow(
            label: _feeRowLabel('Transfer fee', vm),
            value: formatVmCents(vm, vm.feeCents),
            padding: rowPadding,
          ),
          FinanceMetricRow(
            label: 'Source debited',
            value: formatVmCents(vm, vm.totalOutflowCents),
            emphasize: true,
            padding: rowPadding,
          ),
        ],
      );
    }

    if (vm.transactionType == UnifiedTransactionType.lend ||
        vm.transactionType == UnifiedTransactionType.smsSplitReceivable) {
      return buildGrouped(
        title: 'Receivable & Transfer Fee Breakdown',
        rows: [
          FinanceMetricRow(
            label: 'Friend owes',
            value: formatVmCents(vm, vm.principalCents),
            padding: rowPadding,
          ),
          FinanceMetricRow(
            label: _feeRowLabel('Your personal bank fee', vm),
            value: formatVmCents(vm, vm.feeCents),
            padding: rowPadding,
          ),
          FinanceMetricRow(
            label: 'Bank debited',
            value: formatVmCents(vm, vm.totalOutflowCents),
            emphasize: true,
            padding: rowPadding,
          ),
        ],
      );
    }

    if (vm.transactionType == UnifiedTransactionType.borrow) {
      return buildGrouped(
        title: 'Payable & Bank Fee Breakdown',
        rows: [
          FinanceMetricRow(
            label: 'Borrowed principal (debt)',
            value: formatVmCents(vm, vm.principalCents),
            padding: rowPadding,
          ),
          FinanceMetricRow(
            label: _feeRowLabel('Your personal bank fee', vm),
            value: formatVmCents(vm, vm.feeCents),
            padding: rowPadding,
          ),
          FinanceMetricRow(
            label: 'Net cash impact',
            value: formatVmCents(vm, vm.principalCents - vm.feeCents),
            emphasize: true,
            padding: rowPadding,
          ),
        ],
      );
    }

    if (vm.transactionType == UnifiedTransactionType.cashSettlement) {
      final isOutflow = vm.direction == UnifiedFinancialDirection.outflow;
      return buildGrouped(
        title: isOutflow
            ? 'Debt Repayment & Bank Fee Breakdown'
            : 'Repayment Collection & Bank Fee Breakdown',
        rows: [
          FinanceMetricRow(
            label: isOutflow
                ? 'Debt principal repaid'
                : 'Receivable principal collected',
            value: formatVmCents(vm, vm.principalCents),
            padding: rowPadding,
          ),
          if (vm.interestCents > 0)
            FinanceMetricRow(
              label: isOutflow ? 'Interest paid' : 'Interest received',
              value: formatVmCents(vm, vm.interestCents),
              padding: rowPadding,
            ),
          FinanceMetricRow(
            label: _feeRowLabel('Your personal bank fee', vm),
            value: formatVmCents(vm, vm.feeCents),
            padding: rowPadding,
          ),
          FinanceMetricRow(
            label: isOutflow ? 'Bank debited' : 'Net cash impact',
            value: formatVmCents(
              vm,
              isOutflow
                  ? vm.totalOutflowCents
                  : vm.principalCents + vm.interestCents - vm.feeCents,
            ),
            emphasize: true,
            padding: rowPadding,
          ),
        ],
      );
    }

    if (vm.displayDirection == UnifiedFinancialDirection.outflow) {
      return buildGrouped(
        title: 'Expense Fee Breakdown',
        rows: [
          FinanceMetricRow(
            label: 'Principal',
            value: formatVmCents(vm, vm.principalCents),
            padding: rowPadding,
          ),
          FinanceMetricRow(
            label: _feeRowLabel('Fee', vm),
            value: formatVmCents(vm, vm.feeCents),
            padding: rowPadding,
          ),
          FinanceMetricRow(
            label: 'Total deduction',
            value: formatVmCents(vm, vm.totalOutflowCents),
            emphasize: true,
            padding: rowPadding,
          ),
        ],
      );
    }

    return const SizedBox.shrink();
  }

  static Widget _buildOriginalPaymentAndSplitSection(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
    required bool showOriginalSms,
    required VoidCallback onToggleOriginalSms,
    required ValueChanged<String> onSelectSibling,
    ValueChanged<int>? onInspectManualPortion,
    VoidCallback? onOpenSmsDrafts,
    void Function(String draftId)? onInspectSmsDraft,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final sms = vm.smsContext;
    final split = vm.splitGroup;
    const rowPadding = EdgeInsets.symmetric(vertical: 8);

    Widget? smsAction;
    if (sms != null && onInspectSmsDraft != null) {
      smsAction = DaywellButton.finance(
        label: 'Open SMS Draft',
        variant: DaywellFinanceButtonVariant.plain,
        size: DaywellFinanceButtonSize.small,
        onPressed: () => onInspectSmsDraft(sms.draftId),
      );
    } else if (sms != null && onOpenSmsDrafts != null) {
      smsAction = DaywellButton.finance(
        label: 'SMS Drafts',
        variant: DaywellFinanceButtonVariant.plain,
        size: DaywellFinanceButtonSize.small,
        onPressed: onOpenSmsDrafts,
      );
    }

    final smsRows = <Widget>[
      if (sms != null) ...[
        FinanceMetricRow(
          label: 'SMS provider',
          value: sms.providerDisplayName,
          padding: rowPadding,
        ),
        if (sms.transactionDateIso != null)
          FinanceMetricRow(
            label: 'SMS date',
            value: sms.transactionDateIso!,
            padding: rowPadding,
          ),
        FinanceMetricRow(
          label: 'Original payment',
          value: (sms.parsedFeeCents > 0 &&
                  !(_showsFeeBreakdownCard(vm) &&
                      vm.splitGroup == null &&
                      sms.parsedPrincipalCents == vm.principalCents &&
                      sms.parsedFeeCents == vm.feeCents))
              ? '${FinanceUiFormatters.formatEtbCents(sms.parsedTotalCents)} (Principal ${FinanceUiFormatters.formatEtbCents(sms.parsedPrincipalCents)} + Fee ${FinanceUiFormatters.formatEtbCents(sms.parsedFeeCents)})'
              : FinanceUiFormatters.formatEtbCents(sms.parsedTotalCents),
          padding: rowPadding,
        ),
        if (sms.transactionReference != null)
          FinanceMetricRow(
            label: 'Reference',
            value: sms.transactionReference!,
            padding: rowPadding,
          ),
      ],
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Original payment & split context',
          trailing: smsAction,
        ),
        if (sms != null) ...[
          SizedBox(height: metrics.spacingSm),
          DaywellGroupedSection(
            showSeparators: true,
            separatorIndent: metrics.spacingMd,
            cardPadding: EdgeInsets.symmetric(
              horizontal: metrics.spacingMd,
              vertical: metrics.spacingXs,
            ),
            children: smsRows,
          ),
          SizedBox(height: metrics.spacingSm),
          if (sms.rawSmsText != null && sms.rawSmsText!.isNotEmpty)
            FinanceCollapsibleCard(
              title: 'Original SMS message',
              leadingIcon: DaywellIcons.sms,
              isExpanded: showOriginalSms,
              onToggle: onToggleOriginalSms,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SelectableText(
                  sms.rawSmsText!,
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
              ),
            )
          else
            const DaywellStatusBanner.finance(
              tone: DaywellStatusTone.info,
              icon: DaywellIcons.sms,
              message: 'Original SMS text is unavailable for this entry.',
            ),
        ],
        if (split != null) ...[
          SizedBox(height: metrics.spacingMd),
          DaywellGroupedSection(
            title: split.kind == UnifiedSplitGroupKind.smsSplit
                ? 'Split portions (${split.portionIndex + 1} of ${split.totalPortions})'
                : 'Manual split portions (${split.portions.length})',
            subtitle: split.kind == UnifiedSplitGroupKind.manualSplit
                ? 'Tap any portion to inspect its allocation details.'
                : null,
            headerTrailing: Text(
              'Total ${formatVmCents(vm, split.totalOutflowCents)}',
              style: DaywellTypography.withTabularFigures(
                DaywellTypography.caption1(color: semantic.labelSecondary),
              ),
            ),
            footerText: split.hasUnavailableSiblings
                ? 'Some sibling entries in this split could not be resolved.'
                : null,
            showSeparators: true,
            children: [
              for (final portion in split.portions)
                _buildSplitPortionTile(
                  context,
                  vm: vm,
                  portion: portion,
                  onSelectSibling: onSelectSibling,
                  onInspectManualPortion: onInspectManualPortion,
                ),
            ],
          ),
        ],
      ],
    );
  }

  static Widget _buildSplitPortionTile(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
    required UnifiedSplitPortionSummary portion,
    required ValueChanged<String> onSelectSibling,
    ValueChanged<int>? onInspectManualPortion,
  }) {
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
    final isStrikethrough = portion.status == UnifiedTransactionStatus.voided ||
        portion.status == UnifiedTransactionStatus.superseded;

    final statusBadges = <Widget>[
      if (!isManualSplit && portion.status == UnifiedTransactionStatus.voided)
        const DaywellStatusBadge.finance(
          label: 'Voided',
          tone: DaywellStatusTone.error,
          icon: DaywellIcons.voided,
          compact: true,
        )
      else if (!isManualSplit &&
          portion.status == UnifiedTransactionStatus.superseded)
        const DaywellStatusBadge.finance(
          label: 'Superseded',
          tone: DaywellStatusTone.info,
          icon: DaywellIcons.history,
          compact: true,
        ),
      if (!isManualSplit && portion.isCurrentEntry)
        const DaywellStatusBadge.finance(
          label: 'Current',
          tone: DaywellStatusTone.info,
          icon: DaywellIcons.checkCircleOutline,
          compact: true,
        )
      else if (!portion.available)
        const DaywellStatusBadge.finance(
          label: 'Unavailable',
          tone: DaywellStatusTone.warning,
          icon: DaywellIcons.warning,
          compact: true,
        ),
    ];

    return DaywellListRow(
      title: portion.title,
      subtitle: subtitle,
      selected: !isManualSplit && portion.isCurrentEntry,
      semanticLabel: isInteractive ? '${portion.title}, $amountText' : null,
      trailing: FinanceAmountText(
        text: amountText,
        strikethrough: isStrikethrough,
      ),
      statusIndicator: statusBadges.isEmpty
          ? null
          : Wrap(
              spacing: 4,
              runSpacing: 4,
              children: statusBadges,
            ),
      showChevron: isInteractive,
      onTap: isManualInspectable
          ? () => onInspectManualPortion(portion.portionIndex)
          : (isSmsNavigable ? () => onSelectSibling(portion.entryId!) : null),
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

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.large,
      scrollableBuilder: (portionCtx, scrollController) {
        final metrics = portionCtx.daywellMetrics;
        return StatefulBuilder(
          builder: (portionCtx, setPortionState) {
            final model =
                UnifiedTransactionPresenter.buildManualSplitPortionInspection(
              vm,
              activePortionIndex,
            );
            if (model == null) {
              return ListView(
                controller: scrollController,
                shrinkWrap: true,
                padding: EdgeInsets.all(metrics.screenMarginHorizontal),
                children: [
                  const DaywellStatusBanner.finance(
                    message: 'This split portion is no longer available.',
                    tone: DaywellStatusTone.warning,
                  ),
                  SizedBox(height: metrics.spacingMd),
                  DaywellButton.finance(
                    label: 'Back to Parent Transaction',
                    variant: DaywellFinanceButtonVariant.tinted,
                    fullWidth: true,
                    onPressed: () => Navigator.of(portionCtx).pop(),
                  ),
                ],
              );
            }

            return _buildManualSplitPortionContent(
              portionCtx,
              scrollController: scrollController,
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
    required ScrollController scrollController,
    required UnifiedTransactionViewModel vm,
    required UnifiedManualSplitPortionInspection model,
    required VoidCallback onClose,
    required VoidCallback onBackToParent,
    required ValueChanged<int> onSelectSiblingPortion,
    VoidCallback? onOpenPeopleBalances,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    const rowPadding = EdgeInsets.symmetric(vertical: 8);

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
        ? semantic.labelTertiary
        : semantic.expense;
    final heroIcon = (model.isVoided || model.isSuperseded)
        ? DaywellIcons.voided
        : DaywellIcons.split;

    return ListView(
      controller: scrollController,
      padding: EdgeInsets.fromLTRB(
        metrics.screenMarginHorizontal,
        metrics.spacingXs,
        metrics.screenMarginHorizontal,
        metrics.spacingXl,
      ),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: metrics.spacingXs,
                    runSpacing: metrics.spacingXxs,
                    children: [
                      const DaywellStatusBadge.finance(
                        label: 'Manual Split Allocation',
                        tone: DaywellStatusTone.info,
                        icon: DaywellIcons.split,
                        compact: true,
                      ),
                      DaywellStatusBadge.finance(
                        label: model.allocationTypeLabel,
                        tone: DaywellStatusTone.info,
                        icon: DaywellIcons.category,
                        compact: true,
                      ),
                      if (model.isSuperseded)
                        const DaywellStatusBadge.finance(
                          label: 'Superseded',
                          tone: DaywellStatusTone.info,
                          icon: DaywellIcons.history,
                          compact: true,
                        )
                      else if (model.isVoided)
                        const DaywellStatusBadge.finance(
                          label: 'Voided',
                          tone: DaywellStatusTone.error,
                          icon: DaywellIcons.voided,
                          compact: true,
                        ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingSm),
                  Semantics(
                    header: true,
                    child: Text(
                      model.title,
                      style: DaywellTypography.title2(
                        color: semantic.labelPrimary,
                      ).copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  SizedBox(height: metrics.spacingXxs),
                  Text(
                    'Portion ${model.portionNumber} of ${model.totalPortions} · Allocation within manual split',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
            DaywellIconButton(
              icon: DaywellIcons.close,
              tooltip: 'Close portion detail',
              onPressed: onClose,
            ),
          ],
        ),
        SizedBox(height: metrics.spacingCompact),
        _buildHeroAmountSection(
          context,
          directionIcon: heroIcon,
          directionColor: heroAmountColor,
          primarySubtitle: 'Portion of $parentTotalText parent transaction',
          amountLabel: 'Allocated amount',
          amountDisplay: portionAmountText,
          strikethrough: model.isVoided || model.isSuperseded,
        ),
        SizedBox(height: metrics.spacingCompact),
        DaywellStatusBanner.finance(
          title: 'Allocation Within Parent Transaction',
          message:
              'This $portionAmountText portion is an allocation inside "${model.parentTitle}" ($parentTotalText total), not a separate ledger entry. Edits, refunds, settlements, and voids apply on the parent transaction.',
          tone: DaywellStatusTone.info,
        ),
        SizedBox(height: metrics.spacingMd),
        DaywellGroupedSection(
          title: 'Allocation details',
          showSeparators: true,
          separatorIndent: metrics.spacingMd,
          cardPadding: EdgeInsets.symmetric(
            horizontal: metrics.spacingMd,
            vertical: metrics.spacingXs,
          ),
          children: [
            FinanceMetricRow(
              label: 'Allocation type',
              value: model.allocationTypeLabel,
              padding: rowPadding,
            ),
            if (model.allocationKind ==
                UnifiedManualSplitAllocationKind.personalExpense)
              FinanceMetricRow(
                label: 'Category',
                value: model.categoryName ?? 'Not specified',
                padding: rowPadding,
              )
            else ...[
              FinanceMetricRow(
                label: 'Person',
                value: model.personDisplayLabel ?? 'Unassigned (To Identify)',
                padding: rowPadding,
              ),
              if (model.debtStatus != null)
                FinanceMetricRow(
                  label: 'Debt status',
                  value: _debtStatusLabel(model.debtStatus!),
                  padding: rowPadding,
                ),
              if (model.debtOutstandingCents != null)
                FinanceMetricRow(
                  label: 'Outstanding balance',
                  value: formatVmCents(vm, model.debtOutstandingCents!),
                  padding: rowPadding,
                ),
              if (dueDateText != null)
                FinanceMetricRow(
                  label: 'Due date',
                  value: dueDateText,
                  padding: rowPadding,
                ),
            ],
            if (model.description != null)
              FinanceMetricRow(
                label: 'Description',
                value: model.description!,
                padding: rowPadding,
              ),
          ],
        ),
        SizedBox(height: metrics.spacingMd),
        DaywellGroupedSection(
          title: 'Parent manual split transaction',
          showSeparators: true,
          separatorIndent: metrics.spacingMd,
          cardPadding: EdgeInsets.symmetric(
            horizontal: metrics.spacingMd,
            vertical: metrics.spacingXs,
          ),
          children: [
            FinanceMetricRow(
              label: 'Parent transaction',
              value: model.parentTitle,
              padding: rowPadding,
            ),
            FinanceMetricRow(
              label: 'Date',
              value: dateText,
              padding: rowPadding,
            ),
            FinanceMetricRow(
              label: 'Parent total',
              value: parentTotalText,
              emphasize: true,
              padding: rowPadding,
            ),
            if (model.parentFeeCents > 0 && !model.isMixedCurrency)
              FinanceMetricRow(
                label: 'Parent transaction fee',
                value:
                    '${formatVmCents(vm, model.parentFeeCents)}${model.parentFeeCategoryName != null ? ' (${model.parentFeeCategoryName})' : ''} · Applied on parent',
                padding: rowPadding,
              ),
            if (model.parentAccountLabel != null)
              FinanceMetricRow(
                label: 'Paid from',
                value: model.parentAccountLabel!,
                padding: rowPadding,
              ),
            if (model.parentDescription != null)
              FinanceMetricRow(
                label: 'Parent description',
                value: model.parentDescription!,
                padding: rowPadding,
              ),
          ],
        ),
        if (model.siblingPortions.length > 1) ...[
          SizedBox(height: metrics.spacingMd),
          DaywellGroupedSection(
            title:
                'Other portions in this split (${model.siblingPortions.length})',
            headerTrailing: Text(
              'Total $parentTotalText',
              style: DaywellTypography.withTabularFigures(
                DaywellTypography.caption1(color: semantic.labelSecondary),
              ),
            ),
            showSeparators: true,
            children: [
              for (final sib in model.siblingPortions)
                _buildManualSiblingSwitcherTile(
                  context,
                  vm: vm,
                  portion: sib,
                  isViewing: sib.portionIndex == model.portionIndex,
                  onSelect: () => onSelectSiblingPortion(sib.portionIndex),
                ),
            ],
          ),
        ],
        if (onOpenPeopleBalances != null) ...[
          SizedBox(height: metrics.spacingMd),
          DaywellButton.finance(
            label: 'Open in People & Balances',
            variant: DaywellFinanceButtonVariant.tinted,
            leadingIcon: DaywellIcons.people,
            fullWidth: true,
            onPressed: onOpenPeopleBalances,
          ),
        ],
        SizedBox(height: metrics.spacingSm),
        DaywellButton.finance(
          label: 'Back to Parent Transaction',
          variant: DaywellFinanceButtonVariant.gray,
          leadingIcon: DaywellIcons.back,
          fullWidth: true,
          onPressed: onBackToParent,
        ),
      ],
    );
  }

  static Widget _buildManualSiblingSwitcherTile(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
    required UnifiedSplitPortionSummary portion,
    required bool isViewing,
    required VoidCallback onSelect,
  }) {
    final isInteractive = !isViewing && portion.available;
    final amountText = formatVmCents(vm, portion.principalCents);
    final subtitle = <String>[
      portion.typeLabel,
      if (portion.categoryName != null) portion.categoryName!,
      if (portion.partyName != null) portion.partyName!,
      if (portion.isUnassignedReceivable) 'Unassigned',
    ].join(' · ');

    return DaywellListRow(
      title: portion.title,
      subtitle: subtitle,
      selected: isViewing,
      semanticLabel: isInteractive ? '${portion.title}, $amountText' : null,
      trailing: FinanceAmountText(text: amountText),
      statusIndicator: isViewing
          ? const DaywellStatusBadge.finance(
              label: 'Viewing',
              tone: DaywellStatusTone.info,
              icon: DaywellIcons.checkCircleOutline,
              compact: true,
            )
          : null,
      showChevron: isInteractive,
      onTap: isInteractive ? onSelect : null,
    );
  }

  static Future<void> _promptVoidReason(
    BuildContext context, {
    required FinanceController controller,
    required JournalEntryModel entry,
  }) async {
    final reasonCtrl = TextEditingController();
    var isVoiding = false;

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      hasUnsavedChanges: () => !isVoiding && reasonCtrl.text.trim().isNotEmpty,
      builder: (sheetCtx) {
        return FinanceModalDisposeScope(
          disposables: [reasonCtrl],
          child: StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
              final semantic = sheetCtx.daywellColors;
              final metrics = sheetCtx.daywellMetrics;

              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  metrics.screenMarginHorizontal,
                  metrics.spacingXs,
                  metrics.screenMarginHorizontal,
                  metrics.spacingLg,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              'Void Ledger Entry',
                              style: DaywellTypography.title3(
                                color: semantic.labelPrimary,
                              ).copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                        DaywellIconButton(
                          icon: DaywellIcons.close,
                          tooltip: 'Close',
                          onPressed: isVoiding
                              ? null
                              : () => Navigator.of(sheetCtx).maybePop(),
                        ),
                      ],
                    ),
                    SizedBox(height: metrics.spacingXs),
                    Text(
                      'Voiding "${entry.description}" reverses its balance effect without deleting audit history.',
                      style: DaywellTypography.footnote(
                        color: semantic.labelSecondary,
                      ),
                    ),
                    SizedBox(height: metrics.spacingMd),
                    DaywellTextField.finance(
                      controller: reasonCtrl,
                      label: 'Void Reason',
                      hintText: 'e.g. Duplicate entry or cancelled payment',
                      style: DaywellFinanceTextFieldStyle.filled,
                      enabled: !isVoiding,
                    ),
                    SizedBox(height: metrics.spacingMd),
                    Row(
                      children: [
                        Expanded(
                          child: DaywellButton.finance(
                            label: 'Cancel',
                            variant: DaywellFinanceButtonVariant.gray,
                            enabled: !isVoiding,
                            fullWidth: true,
                            onPressed: () {
                              reasonCtrl.clear();
                              Navigator.of(sheetCtx).pop();
                            },
                          ),
                        ),
                        SizedBox(width: metrics.spacingSm),
                        Expanded(
                          child: DaywellButton.finance(
                            label: 'Void',
                            variant: DaywellFinanceButtonVariant.destructive,
                            isLoading: isVoiding,
                            fullWidth: true,
                            onPressed: isVoiding
                                ? null
                                : () async {
                                    var reason = reasonCtrl.text.trim();
                                    if (reason.isEmpty) {
                                      reason = 'Voided by user';
                                    }
                                    setSheetState(() => isVoiding = true);
                                    Navigator.of(sheetCtx).pop();
                                    await controller.voidJournalEntry(
                                      entry.id,
                                      reason,
                                    );
                                    final err = controller.state.errorMessage;
                                    if (err != null && context.mounted) {
                                      showFinanceSnackBar(
                                        context,
                                        message: err,
                                      );
                                    }
                                  },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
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
        showFinanceSnackBar(
          context,
          message:
              'No active ETB liquid or credit card account available to receive the refund.',
        );
      }
      return;
    }

    final initialAccountId = spendableAccounts.any(
      (a) => a.id == summary.originalAccountId,
    )
        ? summary.originalAccountId!
        : spendableAccounts.first.id;
    String selectedAccountId = initialAccountId;
    final initialAmountText = FinanceUiFormatters.formatCentsAsInput(
      summary.remainingRefundableCents,
    );
    final amountCtrl = TextEditingController(text: initialAmountText);
    final minDate = SharedDateFormatter.parseFlexibleToCalendarDate(
      summary.originalOccurrenceDate ?? entry.occurrenceDate,
    );
    var initialRefundDate = CalendarDate.today();
    if (initialRefundDate.jdn < minDate.jdn) {
      initialRefundDate = minDate;
    }
    var refundDate = initialRefundDate;
    String? validationError;
    var isSaving = false;
    var isSaved = false;

    bool isDirty() {
      if (isSaving || isSaved) return false;
      return selectedAccountId != initialAccountId ||
          amountCtrl.text != initialAmountText ||
          refundDate.jdn != initialRefundDate.jdn;
    }

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      hasUnsavedChanges: isDirty,
      builder: (sheetCtx) {
        return FinanceModalDisposeScope(
          disposables: [amountCtrl],
          child: StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
              final semantic = sheetCtx.daywellColors;
              final metrics = sheetCtx.daywellMetrics;
              final resolvedDesc =
                  DoubleEntryEngine.resolveDescriptionPreservingLegacyNote(
                description: entry.description,
                legacyNote:
                    DoubleEntryEngine.resolveUnambiguousHistoricalPostingNote(
                  state.postings.where((p) => p.entryId == entry.id).toList(),
                ),
              );

              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  metrics.screenMarginHorizontal,
                  metrics.spacingXs,
                  metrics.screenMarginHorizontal,
                  metrics.spacingLg,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              'Refund Expense',
                              style: DaywellTypography.title3(
                                color: semantic.labelPrimary,
                              ).copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                        DaywellIconButton(
                          icon: DaywellIcons.close,
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(sheetCtx).maybePop(),
                        ),
                      ],
                    ),
                    SizedBox(height: metrics.spacingXxs),
                    Text(
                      '$resolvedDesc · Remaining refundable: ${FinanceUiFormatters.formatEtbCents(summary.remainingRefundableCents)}',
                      style: DaywellTypography.footnote(
                        color: semantic.labelSecondary,
                      ),
                    ),
                    if (summary.originalFeeCents > 0) ...[
                      SizedBox(height: metrics.spacingCompact),
                      DaywellStatusBanner.finance(
                        tone: DaywellStatusTone.info,
                        message:
                            'Maximum normal refund is principal only (${FinanceUiFormatters.formatEtbCents(summary.originalAmountCents)}). Bank fee (${FinanceUiFormatters.formatEtbCents(summary.originalFeeCents)}) is excluded.',
                      ),
                    ],
                    if (validationError != null) ...[
                      SizedBox(height: metrics.spacingCompact),
                      DaywellStatusBanner.finance(
                        message: validationError!,
                        tone: DaywellStatusTone.error,
                        onDismiss: () =>
                            setSheetState(() => validationError = null),
                      ),
                    ],
                    SizedBox(height: metrics.spacingMd),
                    DaywellGroupedSection(
                      showSeparators: true,
                      children: [
                        DaywellDropdownField<String>.finance(
                          label: 'Refund To Account',
                          value: selectedAccountId,
                          style: DaywellFinanceDropdownStyle.borderless,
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
                        DaywellTextField.finance(
                          controller: amountCtrl,
                          label: 'Refund Amount (ETB)',
                          hintText: '0.00',
                          isRequired: true,
                          style: DaywellFinanceTextFieldStyle.borderless,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                        ),
                        DaywellDatePickerField.finance(
                          label: 'Refund Date',
                          value: refundDate,
                          firstDate: minDate,
                          showDualCalendar: true,
                          useAmharic: false,
                          style: DaywellFinancePickerStyle.borderless,
                          onChanged: (picked) {
                            if (picked != null && sheetCtx.mounted) {
                              setSheetState(() => refundDate = picked);
                            }
                          },
                        ),
                      ],
                    ),
                    SizedBox(height: metrics.spacingMd),
                    DaywellButton.finance(
                      label: 'Record Expense Refund',
                      leadingIcon: DaywellIcons.undo,
                      variant: DaywellFinanceButtonVariant.filled,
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
                              isSaved = true;
                              Navigator.of(sheetCtx).pop();
                            },
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}
