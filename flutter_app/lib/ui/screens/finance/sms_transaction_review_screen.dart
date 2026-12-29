import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/finance_contracts.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../widgets/finance/finance_modal_theme.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/finance/finance_transaction_detail_sheet.dart';
import '../../widgets/finance/sms_debt_allocation_section.dart';
import '../../widgets/finance/sms_review_edit_sheets.dart';
import '../../widgets/finance/sms_vertical_split_editor.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_formatters.dart';

/// Canonical Stage 2C unified SMS transaction review screen.
///
/// Serves both:
/// - **Phone / full-screen route** via [open] (`pushFinanceRoute`), preserving
///   the underlying Inbox route's segment, filters, and scroll position.
/// - **Wide embedded workspace** via [embedded] `= true`, eliminating the old
///   read-only -> Edit -> inline editor transition while preserving calm
///   grouped sections, direct editing, fee transparency, matched-transfer
///   pairing, duplicate/counterpart safeguards, and unsaved-change protection.
class SmsTransactionReviewScreen extends StatefulWidget {
  final FinanceController controller;
  final String draftId;
  final String? counterpartDraftId;
  final bool embedded;
  final VoidCallback? onClose;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;
  final ValueChanged<String>? onActionMessage;

  const SmsTransactionReviewScreen({
    super.key,
    required this.controller,
    required this.draftId,
    this.counterpartDraftId,
    this.embedded = false,
    this.onClose,
    this.onOpenPeopleBalances,
    this.onActionMessage,
  });

  /// Pushes the canonical full-screen review route onto the Finance navigator
  /// while leaving the SMS Inbox route mounted underneath.
  static Future<void> open(
    BuildContext context, {
    required FinanceController controller,
    required String draftId,
    String? counterpartDraftId,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
    ValueChanged<String>? onActionMessage,
  }) {
    return pushFinanceRoute<void>(
      context: context,
      builder: (routeContext) => SmsTransactionReviewScreen(
        controller: controller,
        draftId: draftId,
        counterpartDraftId: counterpartDraftId,
        embedded: false,
        onClose: () {
          final nav = Navigator.of(routeContext);
          if (nav.canPop()) {
            nav.pop();
          }
        },
        onOpenPeopleBalances: onOpenPeopleBalances,
        onActionMessage: onActionMessage,
      ),
    );
  }

  @override
  State<SmsTransactionReviewScreen> createState() =>
      _SmsTransactionReviewScreenState();
}

class _SmsTransactionReviewScreenState
    extends State<SmsTransactionReviewScreen> {
  SmsReviewDraftBuffer? _baseline;
  SmsReviewDraftBuffer? _buffer;
  String? _initializedDraftId;
  String? _errorMessage;
  bool _isBusy = false;
  bool _allowPopOnce = false;
  bool _isPromptingDiscard = false;
  SmsSplitUndoSnapshot? _splitUndoSnapshot;
  SmsReviewDraftBuffer? _preCollapseSplitBuffer;
  bool _moreDetailsExpanded = false;
  int _selectedSplitIndex = 0;
  Map<String, int>? _eligibleDebtBaseline;
  String? _eligibleDebtBaselineKey;

  @override
  void initState() {
    super.initState();
    _syncBufferFromController(force: true);
  }

  @override
  void didUpdateWidget(covariant SmsTransactionReviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draftId != widget.draftId ||
        oldWidget.counterpartDraftId != widget.counterpartDraftId) {
      _errorMessage = null;
      _splitUndoSnapshot = null;
      _preCollapseSplitBuffer = null;
      _moreDetailsExpanded = false;
      _selectedSplitIndex = 0;
      _allowPopOnce = false;
      _eligibleDebtBaseline = null;
      _eligibleDebtBaselineKey = null;
      _syncBufferFromController(force: true);
    }
  }

  bool get _isDirty {
    if (_baseline == null || _buffer == null) return false;
    return _buffer!.hasChangesFrom(_baseline!);
  }

  ({
    List<AccountModel> spendable,
    List<AccountModel> transferable,
  }) _accountPools(FinanceModuleState state) {
    final activeEtb = state.accounts
        .where(DoubleEntryEngine.isActiveVerifiedEtbAccount)
        .toList(growable: false);
    final spendable = activeEtb
        .where(
          (a) =>
              (a.type == AccountType.asset &&
                  !a.subType.isSavingsVault &&
                  a.subType != AccountSubType.receivable) ||
              (a.type == AccountType.liability &&
                  a.subType == AccountSubType.creditCard),
        )
        .toList(growable: false);
    final transferable = activeEtb
        .where(
          (a) =>
              (a.type == AccountType.asset &&
                  a.subType != AccountSubType.receivable) ||
              (a.type == AccountType.liability &&
                  a.subType == AccountSubType.creditCard),
        )
        .toList(growable: false);
    return (spendable: spendable, transferable: transferable);
  }

  List<DebtModel> _eligibleSettlementDebts(
    FinanceModuleState state, {
    required DebtType debtType,
  }) {
    final active = state.debts
        .where(
          (d) =>
              d.status == DebtStatus.active &&
              d.outstandingCents > 0 &&
              d.debtType == debtType &&
              DoubleEntryEngine.isEtb(d.currencyCode),
        )
        .toList(growable: false);
    if (active.isEmpty) return const <DebtModel>[];
    final hasLedger =
        state.journalEntries.isNotEmpty && state.postings.isNotEmpty;
    if (!hasLedger) return active;
    final classes = DoubleEntryEngine.classifyAllEntries(
      entries: state.journalEntries,
      postings: state.postings,
      accounts: state.accounts,
    );
    return active
        .where((d) => classes[d.originEntryId]?.isEligibleEtb ?? false)
        .toList(growable: false);
  }

  MatchedPendingTransferPair? _resolveMatchedPair(
    FinanceModuleState state,
    FinanceSmsDraftModel draft,
  ) {
    if (draft.status != SmsDraftStatus.needsReview || draft.isNonLedgerNotice) {
      return null;
    }
    final pairResult =
        FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
      drafts: state.smsDrafts,
      accounts: state.accounts,
    );
    final pairs = pairResult.pairs;
    if (widget.counterpartDraftId != null) {
      for (final p in pairs) {
        if ((p.primaryDraft.id == draft.id &&
                p.counterpartDraft.id == widget.counterpartDraftId) ||
            (p.counterpartDraft.id == draft.id &&
                p.primaryDraft.id == widget.counterpartDraftId)) {
          return p;
        }
      }
      return null;
    }
    for (final p in pairs) {
      if (p.primaryDraft.id == draft.id || p.counterpartDraft.id == draft.id) {
        return p;
      }
    }
    return null;
  }

  SmsReviewDraftBuffer _buildInitialBuffer(
    FinanceSmsDraftModel draft,
    FinanceModuleState state, {
    MatchedPendingTransferPair? pair,
  }) {
    final pools = _accountPools(state);
    final activeParties =
        state.parties.where((p) => !p.isArchived).toList(growable: false);

    final rawClass = draft.effectiveClassification;
    final SmsApprovalClassification? initialClass;
    if (pair != null && pair.primaryDraft.id == draft.id) {
      initialClass = SmsApprovalClassification.transfer;
    } else if (rawClass != SmsApprovalClassification.unknown &&
        rawClass.isAllowedForDirection(draft.direction)) {
      initialClass = rawClass;
    } else if (draft.suggestedType == SmsSuggestedTransactionType.expense ||
        draft.suggestedType == SmsSuggestedTransactionType.income ||
        draft.suggestedType == SmsSuggestedTransactionType.transfer) {
      initialClass =
          SmsApprovalClassification.fromSuggestedType(draft.suggestedType);
    } else {
      initialClass = null;
    }

    final initialType = initialClass?.baseSuggestedType;
    final pool = initialClass == SmsApprovalClassification.transfer
        ? pools.transferable
        : pools.spendable;
    final safeAcc = (pair != null &&
            pair.sourceAccountId != null &&
            pools.transferable.any((a) => a.id == pair.sourceAccountId))
        ? pair.sourceAccountId
        : FinanceReconciliationHelper.resolveSafeDraftAccountSelection(
            draft,
            pool,
          );

    final String? safeDest;
    if (initialClass == SmsApprovalClassification.transfer) {
      if (pair != null &&
          pair.destinationAccountId != null &&
          pair.destinationAccountId != safeAcc &&
          pools.transferable.any((a) => a.id == pair.destinationAccountId)) {
        safeDest = pair.destinationAccountId;
      } else {
        safeDest =
            FinanceReconciliationHelper.resolveSafeTransferDestinationSelection(
          draft: draft,
          sourceAccountId: safeAcc,
          accounts: state.accounts,
          transferableAccounts: pools.transferable,
        );
      }
    } else {
      safeDest = null;
    }

    final catType = initialType == SmsSuggestedTransactionType.income
        ? 'income'
        : 'expense';
    final catPool = state.categories
        .where((c) => !c.isArchived && c.type == catType)
        .toList(growable: false);
    final safeCat = draft.suggestedCategoryId != null &&
            catPool.any((c) => c.id == draft.suggestedCategoryId)
        ? draft.suggestedCategoryId
        : (catPool.isNotEmpty
            ? catPool.first.id
            : (catType == 'income' ? 'cat-other-inc' : 'cat-other-exp'));

    final feeCategoryItems = FinanceUiFormatters.buildFeeCategoryDropdownItems(
      state.categories,
      preserveCategoryId: draft.reviewedFeeCategoryId,
    );
    final safeFeeCat = (draft.reviewedFeeCategoryId != null &&
            feeCategoryItems.any((i) => i.value == draft.reviewedFeeCategoryId))
        ? draft.reviewedFeeCategoryId!
        : SystemControlAccounts.feeCategoryId;

    final safePartyId = draft.reviewedPartyId != null &&
            activeParties.any((p) => p.id == draft.reviewedPartyId)
        ? draft.reviewedPartyId
        : null;
    final parsedDue = draft.reviewedDueDate != null &&
            draft.reviewedDueDate!.trim().isNotEmpty
        ? CalendarDate.tryParse(draft.reviewedDueDate!.trim())?.toIsoString()
        : null;

    final debtPool = switch (initialClass) {
      SmsApprovalClassification.repayDebt =>
        _eligibleSettlementDebts(state, debtType: DebtType.payable),
      SmsApprovalClassification.collectRepayment =>
        _eligibleSettlementDebts(state, debtType: DebtType.receivable),
      _ => const <DebtModel>[],
    };
    final safeDebtId = draft.reviewedDebtId != null &&
            debtPool.any((d) => d.id == draft.reviewedDebtId)
        ? draft.reviewedDebtId
        : null;
    final initialDebtStrategy =
        draft.reviewedDebtAllocationStrategy == 'manual'
            ? DebtAllocationStrategy.manual
            : DebtAllocationStrategy.oldestFirst;
    final initialManualDebtInputs = <String, String>{
      if (draft.reviewedManualDebtAllocations != null)
        for (final item in draft.reviewedManualDebtAllocations!)
          item.debtId: FinanceUiFormatters.formatCentsAsInput(
            item.allocatedCents,
          ),
    };
    final isInitialSettlement =
        initialClass == SmsApprovalClassification.repayDebt ||
            initialClass == SmsApprovalClassification.collectRepayment;
    final safeSettlementPartyId = isInitialSettlement &&
            draft.reviewedPartyId != null &&
            draft.reviewedPartyId!.trim().isNotEmpty
        ? draft.reviewedPartyId!.trim()
        : null;

    final parsedSavedDate = draft.reviewedOccurrenceDateIso != null
        ? SharedDateFormatter.tryParseFlexibleToCalendarDate(
            draft.reviewedOccurrenceDateIso!,
          )
        : null;

    final effectiveFeeCents = draft.effectiveFeeCents;
    final isCreditFeeOutside =
        initialClass == SmsApprovalClassification.borrow ||
            initialClass == SmsApprovalClassification.collectRepayment;
    final feeIncluded = isCreditFeeOutside
        ? false
        : FinanceSmsParsers.shouldInitialFeeIncludedInSmsAmount(draft);
    final isManualFeeOnNoFeeDebit = !isCreditFeeOutside &&
        initialClass != SmsApprovalClassification.income &&
        effectiveFeeCents > 0 &&
        draft.totalFeesCents == 0 &&
        draft.reviewedPrincipalCents == null;

    final savedSplits = initialClass == SmsApprovalClassification.expense &&
            draft.reviewedSplitAllocations != null &&
            draft.reviewedSplitAllocations!.isNotEmpty
        ? FinanceSmsParsers.normalizeSplitFeeOwnership(
            allocations: draft.reviewedSplitAllocations!,
            feeCents: effectiveFeeCents,
          )
        : null;
    final targetTotal = draft.effectivePrincipalCents + effectiveFeeCents;
    final savedTotal =
        savedSplits?.fold<int>(0, (sum, s) => sum + s.amountCents) ?? 0;

    return SmsReviewDraftBuffer(
      finalClassification: initialClass,
      finalType: initialType,
      accountId: safeAcc,
      destinationAccountId: safeDest,
      categoryId: safeCat,
      partyId: isInitialSettlement
          ? (safeDebtId == null ? safeSettlementPartyId : null)
          : safePartyId,
      dueDate: parsedDue,
      debtId: safeDebtId,
      debtAllocationStrategy: initialDebtStrategy,
      manualDebtInputs: initialManualDebtInputs,
      feeInput: effectiveFeeCents > 0
          ? FinanceUiFormatters.formatCentsAsInput(effectiveFeeCents)
          : '',
      feeIncludedInSmsAmount: feeIncluded,
      feeModeExplicitlyChosen: !isManualFeeOnNoFeeDebit,
      principalInput: draft.effectivePrincipalCents > 0
          ? FinanceUiFormatters.formatCentsAsInput(
              draft.effectivePrincipalCents)
          : '',
      feeCategoryId: safeFeeCat,
      occurrenceDate: parsedSavedDate ??
          FinanceSmsParsers.resolveDefaultDraftOccurrenceDate(draft),
      description: draft.reviewedDescription ??
          FinanceSmsParsers.buildDefaultDraftDescription(draft),
      payee: draft.reviewedPayee ?? (draft.counterpartyName ?? ''),
      splitAllocations: savedSplits,
      finalPortionManualOverride: savedSplits != null &&
          savedSplits.length >= 2 &&
          savedTotal != targetTotal,
    );
  }

  void _syncBufferFromController({bool force = false}) {
    final state = widget.controller.state;
    final draft =
        state.smsDrafts.where((d) => d.id == widget.draftId).firstOrNull;
    if (draft == null) return;
    if (!force && _initializedDraftId == draft.id && _buffer != null) {
      return;
    }
    final pair = _resolveMatchedPair(state, draft);
    final effectiveDraft = pair != null ? pair.primaryDraft : draft;
    final initial = _buildInitialBuffer(effectiveDraft, state, pair: pair);
    _initializedDraftId = draft.id;
    _baseline = initial;
    _buffer = initial;
  }

  SmsReviewDraftBuffer _syncSplitWithAmounts(
    FinanceSmsDraftModel draft,
    SmsReviewDraftBuffer next,
  ) {
    if (!next.isSplitActive) return next;
    final resolved = resolveSmsReviewAmounts(draft: draft, buffer: next);
    if (!resolved.valid) return next;
    final normalized = FinanceSmsParsers.normalizeSplitFeeOwnership(
      allocations: next.splitAllocations!,
      feeCents: resolved.feeCents,
    );
    if (normalized.length < 2) {
      return next.copyWith(splitAllocations: normalized);
    }
    final principals = [
      for (final row in normalized)
        FinanceSmsParsers.extractSplitPrincipalCents(row, resolved.feeCents),
    ];
    final lastIdx = normalized.length - 1;
    var others = 0;
    for (var i = 0; i < lastIdx; i++) {
      others += principals[i];
    }
    final rem = resolved.principalCents - others;
    principals[lastIdx] = rem < 0 ? 0 : rem;
    final ownerIdx = FinanceSmsParsers.findSplitFeeOwnerIndex(
      normalized,
      resolved.feeCents,
    );
    final synced = FinanceSmsParsers.buildSplitAllocationsFromPrincipals(
      allocations: normalized,
      principalCentsList: principals,
      feeCents: resolved.feeCents,
      feeOwnerIndex: ownerIdx >= 0 ? ownerIdx : null,
    );
    return next.copyWith(splitAllocations: synced);
  }

  String _accountName(
      List<AccountModel> accounts, String? id, String fallback) {
    if (id == null || id.trim().isEmpty) return fallback;
    for (final a in accounts) {
      if (a.id == id) return a.name;
    }
    return fallback;
  }

  String _categoryName(
    List<TransactionCategoryModel> categories,
    String? id,
  ) {
    if (id == null || id.trim().isEmpty) return 'Select category';
    final exact = categories.where((c) => c.id == id).firstOrNull;
    if (exact != null) {
      return exact.isArchived ? '${exact.name} (Archived)' : exact.name;
    }
    return DoubleEntryEngine.resolveCategoryDisplayName(categories, id);
  }

  String _partyName(List<PartyModel> parties, String? id) {
    if (id == null || id.trim().isEmpty) return 'Select person';
    for (final p in parties) {
      if (p.id == id) return p.name;
    }
    return 'Select person';
  }

  void _discardEdits() {
    if (_baseline == null) return;
    setState(() {
      _buffer = _baseline;
      _errorMessage = null;
      _splitUndoSnapshot = null;
      _preCollapseSplitBuffer = null;
    });
  }

  void _popNow() {
    _allowPopOnce = true;
    if (widget.onClose != null) {
      widget.onClose!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleBackNavigation(FinanceSmsDraftModel? draft) async {
    if (_isBusy || _isPromptingDiscard) return;
    if (!_isDirty || draft == null) {
      _popNow();
      return;
    }
    _isPromptingDiscard = true;
    try {
      final action = await showFinanceUnsavedChangesDialog(
        context,
        title: 'Unsaved Changes',
        message:
            'You have unsaved edits to this SMS draft. Save before leaving?',
        showSave: true,
        saveLabel: 'Save',
        discardLabel: 'Discard',
        cancelLabel: 'Cancel',
      );
      if (!mounted) return;
      switch (action) {
        case DaywellUnsavedChangesAction.save:
          final ok = await _saveEdits(draft);
          if (ok && mounted) _popNow();
        case DaywellUnsavedChangesAction.discard:
          _discardEdits();
          _popNow();
        case DaywellUnsavedChangesAction.cancel:
          break;
      }
    } finally {
      _isPromptingDiscard = false;
    }
  }

  Future<bool> _saveEdits(FinanceSmsDraftModel draft) async {
    final values = _buffer;
    if (values == null) return false;
    final selectedClass = values.effectiveClassification;
    if (selectedClass != SmsApprovalClassification.unknown &&
        !selectedClass.isAllowedForDirection(draft.direction)) {
      setState(() {
        _errorMessage =
            '"${smsReviewChoiceLabel(selectedClass)}" is not valid for a ${draft.direction.dbValue} SMS.';
      });
      return false;
    }

    final isTransfer = selectedClass == SmsApprovalClassification.transfer;
    final isNewDebt = selectedClass.isNewDebtClassification;
    final isSettlement = selectedClass.isSettlementClassification;
    final isDebt = selectedClass.isDebtClassification;

    final cleanDue = values.dueDate?.trim() ?? '';
    String? parsedDueIso;
    if (isNewDebt && cleanDue.isNotEmpty) {
      final parsedDue = CalendarDate.tryParse(cleanDue);
      if (parsedDue == null) {
        setState(() {
          _errorMessage = 'Enter a valid due date in YYYY-MM-DD format.';
        });
        return false;
      }
      parsedDueIso = parsedDue.toIsoString();
    }

    final resolved = resolveSmsReviewAmounts(draft: draft, buffer: values);
    if (!resolved.valid) {
      setState(() {
        _errorMessage = resolved.error ?? 'Check amount and fee values.';
      });
      return false;
    }

    final cleanDesc = values.description.trim().isEmpty
        ? FinanceSmsParsers.buildDefaultDraftDescription(draft)
        : values.description.trim();
    final cleanPayee = values.payee.trim();
    final includePayee = !isTransfer && !isDebt && cleanPayee.isNotEmpty;
    final clearDest = values.destinationAccountId == null ||
        values.destinationAccountId!.trim().isEmpty;
    final clearCat = isTransfer ||
        isDebt ||
        values.categoryId == null ||
        values.categoryId!.trim().isEmpty;
    final cleanPartyId = values.partyId?.trim();
    final cleanDebtId = values.debtId?.trim();
    final isMultiLoanSettlement = isSettlement &&
        (cleanDebtId == null || cleanDebtId.isEmpty) &&
        cleanPartyId != null &&
        cleanPartyId.isNotEmpty;
    final keepParty = (isNewDebt || isMultiLoanSettlement) &&
        cleanPartyId != null &&
        cleanPartyId.isNotEmpty;
    final keepDebt =
        isSettlement && cleanDebtId != null && cleanDebtId.isNotEmpty;
    final savedManualDebtAllocs = isMultiLoanSettlement &&
            values.debtAllocationStrategy == DebtAllocationStrategy.manual
        ? <SmsDebtAllocationModel>[
            for (final entry in values.manualDebtInputs.entries)
              if ((FinanceUiFormatters.parseEtbToCents(entry.value.trim()) ??
                      0) >
                  0)
                SmsDebtAllocationModel(
                  debtId: entry.key,
                  allocatedCents: FinanceUiFormatters.parseEtbToCents(
                    entry.value.trim(),
                  )!,
                ),
          ]
        : null;

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    final updated = await widget.controller.updateSmsDraftReview(
      draftId: draft.id,
      suggestedType: selectedClass.baseSuggestedType,
      reviewedClassification: selectedClass != SmsApprovalClassification.unknown
          ? selectedClass
          : null,
      clearReviewedClassification:
          selectedClass == SmsApprovalClassification.unknown,
      reviewedPartyId: keepParty ? cleanPartyId : null,
      clearReviewedPartyId: !keepParty,
      reviewedDueDate: isNewDebt ? parsedDueIso : null,
      clearReviewedDueDate: !isNewDebt || parsedDueIso == null,
      reviewedDebtId: keepDebt ? cleanDebtId : null,
      clearReviewedDebtId: !keepDebt,
      reviewedDebtAllocationStrategy: isMultiLoanSettlement
          ? (values.debtAllocationStrategy == DebtAllocationStrategy.manual
              ? 'manual'
              : 'oldest_first')
          : null,
      clearReviewedDebtAllocationStrategy: !isMultiLoanSettlement,
      reviewedManualDebtAllocations: savedManualDebtAllocs,
      clearReviewedManualDebtAllocations:
          !isMultiLoanSettlement ||
              values.debtAllocationStrategy != DebtAllocationStrategy.manual ||
              (savedManualDebtAllocs?.isEmpty ?? true),
      suggestedAccountId: values.accountId,
      clearSuggestedAccountId:
          values.accountId == null || values.accountId!.trim().isEmpty,
      suggestedCategoryId: (isTransfer || isDebt) ? null : values.categoryId,
      clearSuggestedCategoryId: clearCat,
      reviewedDestinationAccountId: values.destinationAccountId,
      clearReviewedDestinationAccountId: clearDest,
      reviewedFeeCategoryId:
          resolved.feeCents > 0 ? values.feeCategoryId : null,
      clearReviewedFeeCategoryId: resolved.feeCents <= 0,
      reviewedPrincipalCents: resolved.principalCents != draft.principalCents
          ? resolved.principalCents
          : null,
      clearReviewedPrincipalCents:
          resolved.principalCents == draft.principalCents,
      reviewedFeeCents:
          (resolved.feeCents != draft.totalFeesCents || draft.hasAmountMismatch)
              ? resolved.feeCents
              : null,
      clearReviewedFeeCents:
          resolved.feeCents == draft.totalFeesCents && !draft.hasAmountMismatch,
      reviewedOccurrenceDateIso: values.occurrenceDate.toIsoString(),
      reviewedDescription: cleanDesc,
      reviewedPayee: includePayee ? cleanPayee : null,
      clearReviewedPayee: !includePayee,
      reviewedSplitAllocations:
          selectedClass == SmsApprovalClassification.expense &&
                  values.isSplitActive
              ? FinanceSmsParsers.normalizeSplitFeeOwnership(
                  allocations: values.splitAllocations!,
                  feeCents: resolved.feeCents,
                )
              : null,
      clearReviewedSplitAllocations:
          selectedClass != SmsApprovalClassification.expense ||
              !values.isSplitActive,
    );

    if (!mounted) return false;
    setState(() {
      _isBusy = false;
      if (updated == null) {
        _errorMessage =
            widget.controller.state.errorMessage ?? 'Could not save edits.';
        return;
      }
      _baseline = values.copyWith(description: cleanDesc);
      _buffer = _baseline;
      _splitUndoSnapshot = null;
      _preCollapseSplitBuffer = null;
    });

    if (updated != null) {
      showFinanceSnackBar(context, message: 'Changes saved.');
      return true;
    }
    return false;
  }

  Future<void> _approveDraft(
    FinanceSmsDraftModel draft, {
    FinanceSmsDraftModel? counterpart,
  }) async {
    final values = _buffer;
    if (values == null || _isBusy) return;

    final selectedClass = values.effectiveClassification;
    if (selectedClass == SmsApprovalClassification.unknown ||
        !selectedClass.isAllowedForDirection(draft.direction)) {
      setState(() {
        _errorMessage = switch (draft.direction) {
          SmsDirection.outgoing =>
            'Choose Expense, Transfer, Lend, or Pay back debt before approving.',
          SmsDirection.incoming =>
            'Choose Income, Transfer, Borrow, or Collect repayment before approving.',
          SmsDirection.uncertain =>
            'Choose a transaction type before approving.',
        };
      });
      return;
    }

    final selectedType = selectedClass.baseSuggestedType;
    final isTransfer = selectedClass == SmsApprovalClassification.transfer;
    final isNewDebt = selectedClass.isNewDebtClassification;
    final isSettlement = selectedClass.isSettlementClassification;
    final isDebt = selectedClass.isDebtClassification;

    if (values.accountId == null || values.accountId!.trim().isEmpty) {
      setState(() => _errorMessage = 'Select an account before approving.');
      return;
    }
    if (isTransfer &&
        (values.destinationAccountId == null ||
            values.destinationAccountId!.trim().isEmpty ||
            values.destinationAccountId == values.accountId)) {
      setState(() {
        _errorMessage =
            'Select a different destination account for this transfer.';
      });
      return;
    }

    final liveState = widget.controller.state;
    String? cleanPartyId;
    String? parsedDueIso;
    if (isNewDebt) {
      final candidate = values.partyId?.trim() ?? '';
      final matched = candidate.isEmpty
          ? null
          : liveState.parties
              .where((p) => p.id == candidate && !p.isArchived)
              .firstOrNull;
      if (matched == null) {
        setState(() {
          _errorMessage = selectedClass == SmsApprovalClassification.lend
              ? 'Select or create the person receiving the money.'
              : 'Select or create the person or organization you borrowed from.';
        });
        return;
      }
      cleanPartyId = matched.id;
      final cleanDue = values.dueDate?.trim() ?? '';
      if (cleanDue.isNotEmpty) {
        final parsed = CalendarDate.tryParse(cleanDue);
        if (parsed == null) {
          setState(() {
            _errorMessage = 'Enter a valid due date in YYYY-MM-DD format.';
          });
          return;
        }
        parsedDueIso = parsed.toIsoString();
      }
    }

    final resolved = resolveSmsReviewAmounts(draft: draft, buffer: values);
    if (!resolved.valid) {
      setState(() {
        _errorMessage = resolved.error ?? 'Check amount and fee values.';
      });
      return;
    }

    String? cleanDebtId;
    String? settlementPartyId;
    DebtAllocationStrategy? settlementStrategy;
    List<ManualDebtAllocationInput>? settlementManualAllocs;
    var isMultiLoanApproval = false;
    if (isSettlement) {
      final expectedType = selectedClass == SmsApprovalClassification.repayDebt
          ? DebtType.payable
          : DebtType.receivable;
      final candidateDebt = values.debtId?.trim() ?? '';
      final candidateParty = values.partyId?.trim() ?? '';
      if (candidateDebt.isEmpty && candidateParty.isNotEmpty) {
        isMultiLoanApproval = true;
        final eval = evaluateSmsMultiLoanSelection(
          state: liveState,
          partyId: candidateParty,
          debtType: expectedType,
          principalCents: resolved.principalCents,
          strategy: values.debtAllocationStrategy,
          manualInputsByDebtId: values.manualDebtInputs,
          baselineSnapshot: _eligibleDebtBaseline,
        );
        if (!eval.canApprove) {
          setState(() {
            _errorMessage = eval.errorMessage ??
                'Verify the loan allocation before approving.';
          });
          return;
        }
        settlementPartyId = candidateParty;
        settlementStrategy = eval.isMultiLoan
            ? values.debtAllocationStrategy
            : DebtAllocationStrategy.oldestFirst;
        if (eval.isMultiLoan &&
            values.debtAllocationStrategy == DebtAllocationStrategy.manual) {
          settlementManualAllocs = eval.manualInputs;
        }
      } else {
        final pool = _eligibleSettlementDebts(liveState, debtType: expectedType);
        final matched = candidateDebt.isEmpty
            ? null
            : pool.where((d) => d.id == candidateDebt).firstOrNull;
        if (matched == null) {
          setState(() {
            _errorMessage = selectedClass == SmsApprovalClassification.repayDebt
                ? 'Select the payable debt you are repaying.'
                : 'Select the receivable debt you are collecting.';
          });
          return;
        }
        if (resolved.principalCents > matched.outstandingCents) {
          setState(() {
            _errorMessage =
                'Settlement amount (${FinanceUiFormatters.formatEtbCents(resolved.principalCents)}) exceeds remaining balance (${FinanceUiFormatters.formatEtbCents(matched.outstandingCents)}).';
          });
          return;
        }
        cleanDebtId = matched.id;
      }
    }

    final activeSplit = selectedClass == SmsApprovalClassification.expense &&
            values.isSplitActive
        ? FinanceSmsParsers.normalizeSplitFeeOwnership(
            allocations: values.splitAllocations!,
            feeCents: resolved.feeCents,
          )
        : null;
    if (activeSplit != null) {
      if (activeSplit.length == 1 &&
          activeSplit.first.type != SmsSplitAllocationType.personalExpense) {
        final singleLabel = smsSplitAllocationTypeLabel(activeSplit.first.type);
        setState(() {
          _errorMessage =
              'Only one $singleLabel allocation remains. Add another allocation or explicitly switch the transaction type before approving.';
        });
        return;
      }
      final principalSum = activeSplit.fold<int>(
        0,
        (sum, row) =>
            sum +
            FinanceSmsParsers.extractSplitPrincipalCents(
              row,
              resolved.feeCents,
            ),
      );
      if (principalSum != resolved.principalCents) {
        setState(() {
          _errorMessage =
              'Split principals must equal ${FinanceUiFormatters.formatEtbCents(resolved.principalCents)} before approving.';
        });
        return;
      }
      final feeOwnerCount = activeSplit.where((a) => a.feeAssigned).length;
      if (resolved.feeCents > 0 && feeOwnerCount != 1) {
        setState(() {
          _errorMessage =
              'Exactly one allocation must include the transaction fee.';
        });
        return;
      }
      final check = FinanceSmsParsers.validateSmsSplitAllocations(
        originalCents: resolved.totalOutflowCents,
        feeCents: resolved.feeCents,
        allocations: activeSplit,
        sourceAccountId: values.accountId,
        accounts: liveState.accounts,
        categories: liveState.categories,
        parties: liveState.parties,
      );
      if (!check.isValid) {
        setState(() => _errorMessage = check.errors.first);
        return;
      }
    }

    // Hard block if already recorded as an approved transfer counterpart.
    final matchedApproved = isDebt
        ? null
        : FinanceReconciliationHelper.findMatchedApprovedTransferCounterpart(
            draft: draft.copyWith(
              reviewedClassification: selectedClass,
              reviewedPrincipalCents: resolved.principalCents,
              reviewedFeeCents: resolved.feeCents,
            ),
            allDrafts: liveState.smsDrafts,
            accounts: liveState.accounts,
            entries: liveState.journalEntries,
            postings: liveState.postings,
            selectedAccountId: values.accountId,
          );
    if (matchedApproved != null) {
      setState(() {
        _errorMessage =
            'Already recorded by an approved ${matchedApproved.approvedDraft.provider.displayName} transfer. Ignore this alert instead.';
      });
      return;
    }

    // Duplicate / unconfirmed counterpart check.
    final isConfirmedPairTransfer = counterpart != null &&
        selectedClass == SmsApprovalClassification.transfer;
    if (!isConfirmedPairTransfer) {
      final issueCheck = FinanceReconciliationHelper.classifyDraftIssues(
        draft: draft,
        allDrafts: liveState.smsDrafts,
        selectedType: selectedType,
        selectedClassification: selectedClass,
        selectedAccountId: values.accountId,
        selectedDestinationAccountId: values.destinationAccountId,
        selectedPartyId: isMultiLoanApproval ? settlementPartyId : cleanPartyId,
        selectedDebtId: cleanDebtId,
        hasMultiLoanAllocation: isMultiLoanApproval,
        selectedPrincipalCentsOverride: resolved.principalCents,
        accounts: liveState.accounts,
        parties: liveState.parties,
        debts: liveState.debts,
        entries: liveState.journalEntries,
        postings: liveState.postings,
        nowUtc: DateTime.now().toUtc(),
      );
      if (issueCheck.severity == SmsDraftReviewSeverity.duplicateOrPair) {
        final pairMessage = issueCheck.possiblePairOrDuplicateTitle ??
            'This alert looks like a possible duplicate. Approve anyway?';
        final choice = await _showDuplicateConfirmDialog(
          context,
          message: pairMessage,
        );
        if (!mounted || choice == null || choice == _DupChoice.cancel) return;
        if (choice == _DupChoice.ignore) {
          await _ignoreDraft(draft);
          return;
        }
      }
    }

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    final cleanDesc = values.description.trim().isEmpty
        ? FinanceSmsParsers.buildDefaultDraftDescription(draft)
        : values.description.trim();
    final entry = await widget.controller.approveSmsDraft(
      draftId: draft.id,
      finalType: selectedType,
      finalClassification: selectedClass,
      accountId: values.accountId!,
      destinationAccountId: isTransfer ? values.destinationAccountId : null,
      partyId: isNewDebt
          ? cleanPartyId
          : (isMultiLoanApproval ? settlementPartyId : null),
      dueDate: isNewDebt ? parsedDueIso : null,
      debtId: isSettlement && !isMultiLoanApproval ? cleanDebtId : null,
      debtAllocationStrategy: isMultiLoanApproval ? settlementStrategy : null,
      manualDebtAllocations:
          isMultiLoanApproval ? settlementManualAllocs : null,
      categoryId: (isTransfer || isDebt) ? null : values.categoryId,
      feeCategoryId: resolved.feeCents > 0 ? values.feeCategoryId : null,
      occurrenceDate: values.occurrenceDate,
      description: cleanDesc,
      payee: !isTransfer && !isDebt && values.payee.trim().isNotEmpty
          ? values.payee.trim()
          : null,
      principalCentsOverride: resolved.principalCents,
      feeCentsOverride: resolved.feeCents,
      splitAllocations: activeSplit,
    );

    if (!mounted) return;
    if (entry == null) {
      setState(() {
        _isBusy = false;
        _errorMessage =
            widget.controller.state.errorMessage ?? 'Could not approve draft.';
      });
      return;
    }

    final message = counterpart != null
        ? 'Transfer saved (${FinanceUiFormatters.formatEtbCents(resolved.principalCents)}).'
        : 'Saved ${smsReviewChoiceLabel(selectedClass)} (${FinanceUiFormatters.formatEtbCents(resolved.principalCents)}).';
    setState(() => _isBusy = false);
    widget.onActionMessage?.call(message);
    showFinanceSnackBar(context,
        message: message, tone: DaywellStatusTone.success);
    _popNow();
  }

  Future<void> _ignoreDraft(
    FinanceSmsDraftModel draft, {
    FinanceSmsDraftModel? counterpart,
  }) async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    final ok = counterpart != null
        ? ((await widget.controller
                    .dismissSmsDrafts([draft.id, counterpart.id]))
                ?.isNotEmpty ??
            false)
        : (await widget.controller.dismissSmsDraft(draft.id) != null);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _isBusy = false;
        _errorMessage =
            widget.controller.state.errorMessage ?? 'Could not ignore alert.';
      });
      return;
    }
    final msg = counterpart != null
        ? 'Ignored both transfer alerts.'
        : 'Ignored ${draft.provider.displayName} alert.';
    setState(() => _isBusy = false);
    widget.onActionMessage?.call(msg);
    showFinanceSnackBar(context, message: msg, tone: DaywellStatusTone.info);
    _popNow();
  }

  Future<void> _restoreDraft(FinanceSmsDraftModel draft) async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    final restored = await widget.controller.restoreSmsDraft(draft.id);
    if (!mounted) return;
    setState(() => _isBusy = false);
    if (restored == null) {
      setState(() {
        _errorMessage =
            widget.controller.state.errorMessage ?? 'Could not restore draft.';
      });
      return;
    }
    _syncBufferFromController(force: true);
    showFinanceSnackBar(
      context,
      message: 'Restored to Needs Review.',
      tone: DaywellStatusTone.info,
    );
  }

  Future<void> _inspectApprovedEntry(String entryId) {
    return FinanceTransactionDetailSheet.show(
      context,
      controller: widget.controller,
      initialEntryId: entryId,
      onOpenPeopleBalances: widget.onOpenPeopleBalances,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final state = widget.controller.state;
        final rawDraft =
            state.smsDrafts.where((d) => d.id == widget.draftId).firstOrNull;
        final pair =
            rawDraft != null ? _resolveMatchedPair(state, rawDraft) : null;
        final draft = pair != null ? pair.primaryDraft : rawDraft;
        final counterpart = pair?.counterpartDraft;

        if (draft != null && _initializedDraftId != draft.id) {
          _syncBufferFromController(force: true);
        }

        final semantic = context.daywellColors;
        final metrics = context.daywellMetrics;
        final hairline = context.daywellHairline;

        final String navTitle = pair != null
            ? 'Matched Transfer'
            : switch (draft?.status) {
                SmsDraftStatus.approved => 'Approved SMS',
                SmsDraftStatus.dismissed => 'Ignored SMS',
                SmsDraftStatus.unrecognized => 'SMS Notice',
                SmsDraftStatus.needsReview || null => 'Review Transaction',
              };

        final canPop = _allowPopOnce || !_isDirty;
        final double screenWidth = MediaQuery.sizeOf(context).width;
        final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final bool showDirtyInlineBar = draft != null &&
            draft.status == SmsDraftStatus.needsReview &&
            !draft.isNonLedgerNotice &&
            _isDirty;
        final bool moveDirtyActionsBelowBar =
            showDirtyInlineBar && (screenWidth < 360.0 || textScale >= 1.3);

        final navBar = DaywellNavBar.finance(
          includeSafeAreaTop: !widget.embedded,
          leading: DaywellIconButton(
            key: const ValueKey<String>('sms_review_back_btn'),
            icon: DaywellIcons.back,
            tooltip: 'Back',
            semanticLabel: 'Back',
            onPressed: () => unawaited(_handleBackNavigation(draft)),
          ),
          title: navTitle,
          actions: [
            if (draft != null &&
                draft.status == SmsDraftStatus.needsReview &&
                !draft.isNonLedgerNotice) ...[
              if (_isDirty && !moveDirtyActionsBelowBar) ...[
                DaywellButton.finance(
                  key: const ValueKey<String>('sms_review_cancel_edits_btn'),
                  label: 'Cancel',
                  variant: DaywellFinanceButtonVariant.plain,
                  size: DaywellFinanceButtonSize.small,
                  onPressed: _isBusy ? null : _discardEdits,
                ),
                DaywellButton.finance(
                  key: const ValueKey<String>('sms_review_save_btn'),
                  label: 'Save',
                  variant: DaywellFinanceButtonVariant.plain,
                  size: DaywellFinanceButtonSize.small,
                  isLoading: _isBusy,
                  onPressed:
                      _isBusy ? null : () => unawaited(_saveEdits(draft)),
                ),
              ],
              DaywellIconButton(
                key: const ValueKey<String>('sms_review_original_sms_btn'),
                icon: DaywellIcons.sms,
                tooltip:
                    pair != null ? 'Original SMS messages' : 'Original SMS',
                semanticLabel: pair != null
                    ? 'View original SMS messages'
                    : 'Original SMS',
                onPressed: () => unawaited(
                  showSmsOriginalMessageSheet(
                    context: context,
                    primaryDraft: draft,
                    counterpartDraft: counterpart,
                  ),
                ),
              ),
            ],
          ],
          bottom: moveDirtyActionsBelowBar
              ? Row(
                  children: [
                    Expanded(
                      child: DaywellButton.finance(
                        key: const ValueKey<String>(
                          'sms_review_cancel_edits_btn',
                        ),
                        label: 'Cancel',
                        variant: DaywellFinanceButtonVariant.gray,
                        size: DaywellFinanceButtonSize.small,
                        fullWidth: true,
                        onPressed: _isBusy ? null : _discardEdits,
                      ),
                    ),
                    SizedBox(width: metrics.spacingSm),
                    Expanded(
                      child: DaywellButton.finance(
                        key: const ValueKey<String>('sms_review_save_btn'),
                        label: 'Save',
                        variant: DaywellFinanceButtonVariant.tinted,
                        size: DaywellFinanceButtonSize.small,
                        fullWidth: true,
                        isLoading: _isBusy,
                        onPressed:
                            _isBusy ? null : () => unawaited(_saveEdits(draft)),
                      ),
                    ),
                  ],
                )
              : null,
        );

        final bodyContent = draft == null
            ? _buildUnavailableBody(context)
            : _buildDraftBody(
                context,
                state: state,
                draft: draft,
                pair: pair,
                counterpart: counterpart,
              );

        final bottomBar = draft != null
            ? _buildBottomActionBar(
                context,
                state: state,
                draft: draft,
                pair: pair,
                counterpart: counterpart,
                hairline: hairline,
                semantic: semantic,
                metrics: metrics,
              )
            : null;

        final contentColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            navBar,
            Expanded(child: bodyContent),
            if (bottomBar != null) bottomBar,
          ],
        );

        return FinanceThemeScope(
          child: PopScope<Object?>(
            canPop: canPop,
            onPopInvokedWithResult: (bool didPop, Object? _) {
              if (!didPop && !_allowPopOnce) {
                unawaited(_handleBackNavigation(draft));
              }
            },
            child: widget.embedded
                ? ColoredBox(
                    color: semantic.groupedBackground,
                    child: contentColumn,
                  )
                : Scaffold(
                    backgroundColor: semantic.groupedBackground,
                    body: contentColumn,
                  ),
          ),
        );
      },
    );
  }

  Widget _buildUnavailableBody(BuildContext context) {
    final metrics = context.daywellMetrics;
    return ListView(
      padding: EdgeInsets.all(metrics.screenMarginHorizontal),
      children: [
        const DaywellStatusBanner.financeCompact(
          tone: DaywellStatusTone.warning,
          title: 'Draft unavailable',
          message: 'This SMS draft is no longer available.',
        ),
        SizedBox(height: metrics.spacingMd),
        DaywellButton.finance(
          label: 'Back',
          variant: DaywellFinanceButtonVariant.filled,
          onPressed: _popNow,
        ),
      ],
    );
  }

  Widget _buildDraftBody(
    BuildContext context, {
    required FinanceModuleState state,
    required FinanceSmsDraftModel draft,
    required MatchedPendingTransferPair? pair,
    required FinanceSmsDraftModel? counterpart,
  }) {
    if (draft.status == SmsDraftStatus.needsReview &&
        !draft.isNonLedgerNotice) {
      return _buildEditableReviewBody(
        context,
        state: state,
        draft: draft,
        pair: pair,
        counterpart: counterpart,
      );
    }
    return _buildReadOnlyLifecycleBody(
      context,
      state: state,
      draft: draft,
    );
  }

  Widget _buildEditableReviewBody(
    BuildContext context, {
    required FinanceModuleState state,
    required FinanceSmsDraftModel draft,
    required MatchedPendingTransferPair? pair,
    required FinanceSmsDraftModel? counterpart,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final values = _buffer ?? _buildInitialBuffer(draft, state, pair: pair);
    final pools = _accountPools(state);
    final effectiveClass = values.effectiveClassification;
    final isTransfer = effectiveClass == SmsApprovalClassification.transfer;
    final isIncome = effectiveClass == SmsApprovalClassification.income;
    final isExpense = effectiveClass == SmsApprovalClassification.expense;
    final isLend = effectiveClass == SmsApprovalClassification.lend;
    final isBorrow = effectiveClass == SmsApprovalClassification.borrow;
    final isRepay = effectiveClass == SmsApprovalClassification.repayDebt;
    final isCollect =
        effectiveClass == SmsApprovalClassification.collectRepayment;
    final isNewDebt = isLend || isBorrow;
    final isSettlement = isRepay || isCollect;
    final isCreditFeeOutside = isBorrow || isCollect;

    final resolved = resolveSmsReviewAmounts(draft: draft, buffer: values);
    final issues = FinanceReconciliationHelper.classifyDraftIssues(
      draft: draft,
      allDrafts: state.smsDrafts,
      selectedType: values.finalType,
      selectedClassification: effectiveClass,
      selectedAccountId: values.accountId,
      selectedDestinationAccountId: values.destinationAccountId,
      selectedPartyId: values.partyId,
      selectedDebtId: values.debtId,
      selectedPrincipalCentsOverride: resolved.principalCents,
      accounts: state.accounts,
      parties: state.parties,
      debts: state.debts,
      entries: state.journalEntries,
      postings: state.postings,
      nowUtc: DateTime.now().toUtc(),
    );

    final allowedTypes = SmsApprovalClassification.allowedForDirection(
      draft.direction,
    );
    final accountPool = isTransfer ? pools.transferable : pools.spendable;
    final destPool = pools.transferable
        .where((a) => a.id != values.accountId)
        .toList(growable: false);
    final activeParties =
        state.parties.where((p) => !p.isArchived).toList(growable: false);
    final debtPool = isRepay
        ? _eligibleSettlementDebts(state, debtType: DebtType.payable)
        : (isCollect
            ? _eligibleSettlementDebts(state, debtType: DebtType.receivable)
            : const <DebtModel>[]);
    final selectedDebt = isSettlement && values.debtId != null
        ? debtPool.where((d) => d.id == values.debtId).firstOrNull
        : null;
    final isMultiLoanSelected = isSettlement &&
        values.debtId == null &&
        values.partyId != null &&
        values.partyId!.trim().isNotEmpty;
    final multiLoanDebtType = isRepay ? DebtType.payable : DebtType.receivable;
    final multiLoanBaselineKey = isMultiLoanSelected
        ? '${values.partyId!.trim()}|${multiLoanDebtType.name}'
        : null;
    if (multiLoanBaselineKey != null &&
        multiLoanBaselineKey != _eligibleDebtBaselineKey) {
      final initialRows = resolveSmsEligibleDebtsForParty(
        state,
        partyId: values.partyId,
        debtType: multiLoanDebtType,
      );
      _eligibleDebtBaselineKey = multiLoanBaselineKey;
      _eligibleDebtBaseline = smsEligibleDebtSnapshot(initialRows);
    } else if (multiLoanBaselineKey == null &&
        _eligibleDebtBaselineKey != null) {
      _eligibleDebtBaselineKey = null;
      _eligibleDebtBaseline = null;
    }
    final multiLoanEval = isMultiLoanSelected
        ? evaluateSmsMultiLoanSelection(
            state: state,
            partyId: values.partyId,
            debtType: multiLoanDebtType,
            principalCents: resolved.principalCents,
            strategy: values.debtAllocationStrategy,
            manualInputsByDebtId: values.manualDebtInputs,
            baselineSnapshot: _eligibleDebtBaseline,
          )
        : null;
    final selectedMultiLoanPartyName = isMultiLoanSelected
        ? (state.parties
                .where((p) => p.id == values.partyId)
                .firstOrNull
                ?.name ??
            'Selected person')
        : null;
    final isOverpayment = selectedDebt != null &&
        resolved.principalCents > selectedDebt.outstandingCents;

    final headline = values.description.trim().isNotEmpty
        ? values.description.trim()
        : FinanceSmsParsers.buildDefaultDraftDescription(draft);
    final amountPrefix =
        isIncome || isBorrow || isCollect ? '+' : (isTransfer ? '' : '−');
    final amountTone = isIncome || isBorrow || isCollect
        ? FinanceAmountTone.income
        : (isTransfer ? FinanceAmountTone.transfer : FinanceAmountTone.expense);
    final principalText =
        FinanceUiFormatters.formatEtbCents(resolved.principalCents);
    final feeText = FinanceUiFormatters.formatEtbCents(resolved.feeCents);
    final totalLabel = isIncome
        ? 'Total received'
        : (isCreditFeeOutside ? 'Your bank fee' : 'Total deducted');
    final totalText =
        FinanceUiFormatters.formatEtbCents(resolved.totalOutflowCents);
    final feeModeHint = isCreditFeeOutside
        ? 'Separate expense'
        : (values.feeIncludedInSmsAmount
            ? 'Included in SMS total'
            : 'Charged on top');
    final compactRowPadding = EdgeInsets.symmetric(
      horizontal: metrics.spacingMd,
      vertical: metrics.spacingSm,
    );
    final isSplitMode = isExpense && values.isSplitActive;
    final hasPayeeField = !isTransfer && !isNewDebt && !isSettlement;
    final hasFeeField = !isIncome;
    final hasDueDateField = isNewDebt;
    final hasHiddenOptionalFields =
        (hasPayeeField && values.payee.trim().isEmpty) ||
            (hasFeeField && resolved.feeCents == 0) ||
            (hasDueDateField && values.dueDate == null) ||
            isSplitMode;
    final optionalLabels = <String>[
      if (isSplitMode) 'Date',
      if (hasPayeeField && (values.payee.trim().isEmpty || isSplitMode))
        isIncome ? 'Sender' : 'Merchant',
      if (!isSplitMode && hasFeeField && resolved.feeCents == 0) 'Fee',
      if (hasDueDateField && values.dueDate == null) 'Due date',
    ];
    final showPayeeRow = hasPayeeField &&
        (values.payee.trim().isNotEmpty || _moreDetailsExpanded);
    final showFeeRow =
        hasFeeField && (resolved.feeCents > 0 || _moreDetailsExpanded);
    final showDueDateRow =
        hasDueDateField && (values.dueDate != null || _moreDetailsExpanded);
    final showMoreDetailsToggle = hasHiddenOptionalFields &&
        (!_moreDetailsExpanded || optionalLabels.isNotEmpty);

    Future<void> editType() async {
      final picked = await showSmsTypePickerSheet(
        context: context,
        allowedTypes: allowedTypes,
        selected: effectiveClass,
      );
      if (picked == null || !mounted) return;
      _applyClassificationChange(draft, state, pools, picked);
    }

    Future<void> editDescription() async {
      final picked = await showSmsTextEditSheet(
        context: context,
        title: 'Description',
        label: 'Description',
        initialValue: values.description,
        hintText: 'What was this for?',
        allowEmpty: false,
      );
      if (picked == null || !mounted) return;
      setState(() {
        _buffer = values.copyWith(description: picked);
        _errorMessage = null;
      });
    }

    Future<void> editPayee() async {
      final picked = await showSmsTextEditSheet(
        context: context,
        title: isIncome ? 'Sender' : 'Merchant',
        label: isIncome ? 'Sender name' : 'Merchant name',
        initialValue: values.payee,
        allowEmpty: true,
      );
      if (picked == null || !mounted) return;
      setState(() {
        _buffer = values.copyWith(payee: picked);
        _errorMessage = null;
      });
    }

    Future<void> editDate() async {
      final picked = await FinanceUiFormatters.pickCalendarDate(
        context,
        initialDate: values.occurrenceDate,
      );
      if (picked == null || !mounted) return;
      setState(() {
        _buffer = values.copyWith(occurrenceDate: picked);
        _errorMessage = null;
      });
    }

    Future<void> editAccount() async {
      final picked = await showSmsAccountPickerSheet(
        context: context,
        title: smsReviewAccountRoleLabel(effectiveClass),
        accounts: accountPool,
        selectedAccountId: values.accountId,
      );
      if (picked == null || !mounted) return;
      setState(() {
        final nextDest = isTransfer
            ? FinanceReconciliationHelper
                .resolveTransferDestinationOnSourceChange(
                draft: draft,
                nextSourceAccountId: picked,
                currentDestinationAccountId: values.destinationAccountId,
                accounts: state.accounts,
                transferableAccounts: pools.transferable,
              )
            : values.destinationAccountId;
        _buffer = values.copyWith(
          accountId: picked,
          destinationAccountId: nextDest,
          clearDestinationAccountId: nextDest == null,
        );
        _errorMessage = null;
      });
    }

    Future<void> editDueDate() async {
      final currentDue = values.dueDate != null
          ? CalendarDate.tryParse(values.dueDate!)
          : null;
      final picked = await FinanceUiFormatters.pickCalendarDate(
        context,
        initialDate: currentDue ?? values.occurrenceDate,
      );
      if (picked == null || !mounted) return;
      setState(() {
        _buffer = values.copyWith(dueDate: picked.toIsoString());
        _errorMessage = null;
      });
    }

    Widget buildInlineHeroTrigger({
      required Key key,
      required String semanticLabel,
      required VoidCallback onTap,
      required Widget child,
      double minHeight = 48.0,
    }) {
      return Semantics(
        button: true,
        label: semanticLabel,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(metrics.smallRadius),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.spacingXs,
                  vertical: metrics.spacingXxs,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 1.0,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final heroEyebrowText = pair != null
        ? 'Matched transfer · ${pair.primaryDraft.provider.displayName} → ${pair.counterpartDraft.provider.displayName}'
        : '${draft.provider.displayName} · ${smsReviewChoiceLabel(effectiveClass)}';

    final coreAccountName = _accountName(
      state.accounts,
      values.accountId,
      'Select account',
    );

    final bottomPadding =
        MediaQuery.viewInsetsOf(context).bottom + metrics.spacingMd;

    return ListView(
      key: ValueKey<String>('sms_review_list_${draft.id}'),
      padding: EdgeInsets.fromLTRB(
        metrics.screenMarginHorizontal,
        metrics.spacingXs,
        metrics.screenMarginHorizontal,
        bottomPadding,
      ),
      children: [
        // 1. Directly Editable Calm Hero Summary (or Compact Parent Summary in Split Mode)
        if (isSplitMode)
          DaywellGroupedSection.finance(
            key: const ValueKey<String>('sms_review_split_parent_summary'),
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.spacingCompact,
                  vertical: metrics.spacingXs,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final stackHeader = constraints.maxWidth < 300 ||
                            MediaQuery.textScalerOf(context).scale(14) >= 20;
                        final descTrigger = buildInlineHeroTrigger(
                          key: const ValueKey<String>(
                            'sms_review_description_trigger',
                          ),
                          semanticLabel: 'Edit description: $headline',
                          onTap: () => unawaited(editDescription()),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  headline,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: DaywellTypography.subhead(
                                    color: semantic.labelPrimary,
                                  ).copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                              SizedBox(width: metrics.spacingXs),
                              Icon(
                                DaywellIcons.edit,
                                size: DaywellIconSize.xs,
                                color: semantic.labelTertiary,
                              ),
                            ],
                          ),
                        );
                        final amountSummary = Padding(
                          key: const ValueKey<String>(
                            'sms_review_split_amount_summary',
                          ),
                          padding: EdgeInsets.symmetric(
                            horizontal: metrics.spacingXs,
                            vertical: metrics.spacingXxs,
                          ),
                          child: Column(
                            crossAxisAlignment: stackHeader
                                ? CrossAxisAlignment.start
                                : CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FinanceAmountText(
                                text: principalText,
                                tone: amountTone,
                                maxLines: stackHeader ? 2 : 1,
                              ),
                              if (resolved.feeCents > 0)
                                Text(
                                  'Fee $feeText · Total $totalText',
                                  textAlign: stackHeader
                                      ? TextAlign.start
                                      : TextAlign.end,
                                  style: DaywellTypography.withTabularFigures(
                                    DaywellTypography.caption2(
                                      color: semantic.labelSecondary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                        if (stackHeader) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              descTrigger,
                              amountSummary,
                            ],
                          );
                        }
                        final double maxAmountWidth =
                            (constraints.maxWidth * 0.62)
                                .clamp(0.0, constraints.maxWidth);
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(child: descTrigger),
                            SizedBox(width: metrics.spacingXs),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: maxAmountWidth,
                              ),
                              child: amountSummary,
                            ),
                          ],
                        );
                      },
                    ),
                    Divider(
                      height: context.daywellHairline,
                      thickness: context.daywellHairline,
                      color: semantic.separator,
                    ),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: metrics.spacingSm,
                      children: [
                        buildInlineHeroTrigger(
                          key: const ValueKey<String>(
                            'sms_review_account_row',
                          ),
                          semanticLabel: 'Change account: $coreAccountName',
                          onTap: () => unawaited(editAccount()),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  coreAccountName,
                                  overflow: TextOverflow.ellipsis,
                                  style: DaywellTypography.footnote(
                                    color: values.accountId == null
                                        ? semantic.warning
                                        : semantic.labelSecondary,
                                  ).copyWith(fontWeight: FontWeight.w500),
                                ),
                              ),
                              SizedBox(width: metrics.spacingXxs),
                              Icon(
                                DaywellIcons.chevronRight,
                                size: DaywellIconSize.xs,
                                color: semantic.labelTertiary,
                              ),
                            ],
                          ),
                        ),
                        buildInlineHeroTrigger(
                          key: const ValueKey<String>(
                            'sms_review_type_trigger',
                          ),
                          semanticLabel:
                              'Change transaction type: ${smsReviewChoiceLabel(effectiveClass)}',
                          onTap: () => unawaited(editType()),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  '${draft.provider.displayName} · ${smsReviewChoiceLabel(effectiveClass)}',
                                  overflow: TextOverflow.ellipsis,
                                  style: DaywellTypography.caption1(
                                    color: semantic.labelSecondary,
                                  ),
                                ),
                              ),
                              Icon(
                                DaywellIcons.expandMore,
                                size: DaywellIconSize.xs,
                                color: semantic.labelTertiary,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          )
        else
          Padding(
            padding: EdgeInsets.only(bottom: metrics.spacingSm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                buildInlineHeroTrigger(
                  key: const ValueKey<String>('sms_review_type_trigger'),
                  semanticLabel:
                      'Change transaction type: ${smsReviewChoiceLabel(effectiveClass)}',
                  onTap: () => unawaited(editType()),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          heroEyebrowText,
                          style: DaywellTypography.footnote(
                            color: semantic.labelSecondary,
                          ).copyWith(fontWeight: FontWeight.w500),
                        ),
                      ),
                      SizedBox(width: metrics.spacingXxs),
                      Icon(
                        DaywellIcons.expandMore,
                        size: DaywellIconSize.xs,
                        color: semantic.labelTertiary,
                      ),
                    ],
                  ),
                ),
                buildInlineHeroTrigger(
                  key: const ValueKey<String>('sms_review_description_trigger'),
                  semanticLabel: 'Edit description: $headline',
                  onTap: () => unawaited(editDescription()),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          headline,
                          style: DaywellTypography.title3(
                            color: semantic.labelPrimary,
                          ).copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      SizedBox(width: metrics.spacingXs),
                      Icon(
                        DaywellIcons.edit,
                        size: DaywellIconSize.xs,
                        color: semantic.labelTertiary,
                      ),
                    ],
                  ),
                ),
                buildInlineHeroTrigger(
                  key: const ValueKey<String>('sms_review_amount_trigger'),
                  semanticLabel:
                      'Edit amount and fee: $principalText${!isIncome && resolved.feeCents > 0 ? ', fee $feeText, $totalLabel $totalText' : ''}',
                  onTap: () => _openAmountAndFeeEditor(
                    draft,
                    state,
                    focusFee: false,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Flexible(
                            child: FinanceAmountText(
                              text: '$amountPrefix$principalText',
                              tone: amountTone,
                              isHero: true,
                              maxLines: 2,
                            ),
                          ),
                          SizedBox(width: metrics.spacingXs),
                          Icon(
                            DaywellIcons.edit,
                            size: DaywellIconSize.xs,
                            color: semantic.labelTertiary,
                          ),
                        ],
                      ),
                      if (!isIncome && resolved.feeCents > 0) ...[
                        SizedBox(height: metrics.spacingXxs),
                        Text(
                          isCreditFeeOutside
                              ? 'Separate bank fee: $feeText'
                              : 'Fee $feeText ($feeModeHint) · $totalLabel $totalText',
                          style: DaywellTypography.withTabularFigures(
                            DaywellTypography.footnote(
                              color: semantic.labelSecondary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

        // 2. Concise Blocking / Warning Banners (only when actionable)
        if (_errorMessage != null) ...[
          DaywellStatusBanner.financeCompact(
            tone: DaywellStatusTone.error,
            message: _errorMessage!,
            onDismiss: () => setState(() => _errorMessage = null),
          ),
          SizedBox(height: metrics.spacingSm),
        ],
        if (issues.isMatchedApprovedTransferCounterpart) ...[
          DaywellStatusBanner.financeCompact(
            tone: DaywellStatusTone.warning,
            title: 'Already recorded',
            message:
                'This matches an approved transfer. Ignore it to avoid a duplicate.',
            actionLabel:
                issues.linkedApprovedEntryId != null ? 'Open Transfer' : null,
            onActionPressed: issues.linkedApprovedEntryId != null
                ? () => unawaited(
                      _inspectApprovedEntry(issues.linkedApprovedEntryId!),
                    )
                : null,
          ),
          SizedBox(height: metrics.spacingSm),
        ] else if (pair == null &&
            issues.severity == SmsDraftReviewSeverity.duplicateOrPair) ...[
          DaywellStatusBanner.financeCompact(
            tone: DaywellStatusTone.warning,
            title: 'Possible duplicate',
            message: issues.possiblePairOrDuplicateTitle ??
                'Another alert with the same amount exists nearby.',
          ),
          SizedBox(height: metrics.spacingSm),
        ],

        // 3. Matched Transfer Both-Sides Summary
        if (pair != null && counterpart != null) ...[
          DaywellGroupedSection.finance(
            title: 'Matched alerts',
            footerText: 'Approving creates 1 transfer between these accounts.',
            children: [
              DaywellListRow(
                contentPadding: compactRowPadding,
                leadingIcon: DaywellIcons.expenseArrow,
                leadingIconColor: semantic.expense,
                title: 'Outgoing · ${pair.primaryDraft.provider.displayName}',
                subtitle: pair.primaryDraft.transactionReference ??
                    SharedDateFormatter.formatDual(
                      FinanceSmsParsers.resolveDefaultDraftOccurrenceDate(
                        pair.primaryDraft,
                      ),
                      useAmharic: false,
                    ),
                trailingValue: FinanceUiFormatters.formatEtbCents(
                  pair.primaryDraft.effectivePrincipalCents,
                ),
                showChevron: true,
                onTap: () => unawaited(
                  showSmsOriginalMessageSheet(
                    context: context,
                    primaryDraft: pair.primaryDraft,
                    counterpartDraft: counterpart,
                  ),
                ),
              ),
              DaywellListRow(
                contentPadding: compactRowPadding,
                leadingIcon: DaywellIcons.incomeArrow,
                leadingIconColor: semantic.income,
                title: 'Incoming · ${counterpart.provider.displayName}',
                subtitle: counterpart.transactionReference ??
                    SharedDateFormatter.formatDual(
                      FinanceSmsParsers.resolveDefaultDraftOccurrenceDate(
                        counterpart,
                      ),
                      useAmharic: false,
                    ),
                trailingValue: FinanceUiFormatters.formatEtbCents(
                  counterpart.effectivePrincipalCents,
                ),
                showChevron: true,
                onTap: () => unawaited(
                  showSmsOriginalMessageSheet(
                    context: context,
                    primaryDraft: pair.primaryDraft,
                    counterpartDraft: counterpart,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: metrics.spacingSm),
        ],

        // 4. Consolidated Core Card (ordinary mode: required fields + non-empty optional + More details)
        if (!isSplitMode) ...[
          DaywellGroupedSection.finance(
            children: [
              DaywellListRow(
                key: const ValueKey<String>('sms_review_account_row'),
                contentPadding: compactRowPadding,
                title: smsReviewAccountRoleLabel(effectiveClass),
                trailingValue: coreAccountName,
                trailingValueColor:
                    values.accountId == null ? semantic.warning : null,
                showChevron: true,
                onTap: () => unawaited(editAccount()),
              ),
              if (isTransfer)
                DaywellListRow(
                  key: const ValueKey<String>('sms_review_destination_row'),
                  contentPadding: compactRowPadding,
                  title: 'To account',
                  trailingValue: _accountName(
                    state.accounts,
                    values.destinationAccountId,
                    'Select destination',
                  ),
                  trailingValueColor: values.destinationAccountId == null
                      ? semantic.warning
                      : null,
                  showChevron: true,
                  onTap: () async {
                    final picked = await showSmsAccountPickerSheet(
                      context: context,
                      title: 'To account',
                      accounts: destPool,
                      selectedAccountId: values.destinationAccountId,
                    );
                    if (picked == null || !mounted) return;
                    setState(() {
                      _buffer = values.copyWith(destinationAccountId: picked);
                      _errorMessage = null;
                    });
                  },
                ),
              if (!isTransfer && !isNewDebt && !isSettlement)
                DaywellListRow(
                  key: const ValueKey<String>('sms_review_category_row'),
                  contentPadding: compactRowPadding,
                  title: 'Category',
                  trailingValue: _categoryName(
                    state.categories,
                    values.categoryId,
                  ),
                  showChevron: true,
                  onTap: () async {
                    final picked = await showSmsCategoryPickerSheet(
                      context: context,
                      title: 'Category',
                      categories: state.categories,
                      type: isIncome ? 'income' : 'expense',
                      selectedCategoryId: values.categoryId,
                    );
                    if (picked == null || !mounted) return;
                    setState(() {
                      _buffer = values.copyWith(categoryId: picked);
                      _errorMessage = null;
                    });
                  },
                ),
              if (isNewDebt)
                DaywellListRow(
                  key: const ValueKey<String>('sms_review_person_row'),
                  contentPadding: compactRowPadding,
                  title: isLend ? 'Person' : 'Lender',
                  trailingValue: _partyName(activeParties, values.partyId),
                  trailingValueColor:
                      values.partyId == null ? semantic.warning : null,
                  showChevron: true,
                  onTap: () async {
                    final picked = await showSmsPersonPickerSheet(
                      context: context,
                      controller: widget.controller,
                      title: isLend ? 'Person receiving money' : 'Lender',
                      activeParties: activeParties,
                      selectedPartyId: values.partyId,
                    );
                    if (picked == null || !mounted) return;
                    setState(() {
                      _buffer = values.copyWith(partyId: picked);
                      _errorMessage = null;
                    });
                  },
                ),
              if (isSettlement) ...[
                DaywellListRow(
                  key: const ValueKey<String>('sms_review_debt_row'),
                  contentPadding: compactRowPadding,
                  title: isRepay ? 'Payable debt' : 'Receivable debt',
                  trailingValue: selectedDebt != null
                      ? smsReviewDebtPartyLabel(selectedDebt, state.parties)
                      : (isMultiLoanSelected
                          ? (selectedMultiLoanPartyName ?? 'Selected person')
                          : 'Select debt'),
                  trailingValueColor:
                      selectedDebt == null && !isMultiLoanSelected
                          ? semantic.warning
                          : null,
                  subtitle: selectedDebt != null
                      ? 'Remaining ${FinanceUiFormatters.formatEtbCents(selectedDebt.outstandingCents)}'
                      : (multiLoanEval != null &&
                              multiLoanEval.eligibleRows.isNotEmpty
                          ? '${multiLoanEval.eligibleRows.length} eligible loans'
                          : null),
                  showChevron: true,
                  onTap: () async {
                    final picked = await showSmsSettlementTargetPickerSheet(
                      context: context,
                      title: isRepay ? 'Payable Debt' : 'Receivable Debt',
                      eligibleDebts: debtPool,
                      parties: state.parties,
                      selectedPartyId:
                          isMultiLoanSelected ? values.partyId : null,
                      selectedDebtId: values.debtId,
                      isRepay: isRepay,
                    );
                    if (picked == null || !mounted) return;
                    if (picked.isPersonSelection) {
                      final nextRows = resolveSmsEligibleDebtsForParty(
                        state,
                        partyId: picked.partyId,
                        debtType: multiLoanDebtType,
                      );
                      setState(() {
                        _eligibleDebtBaselineKey =
                            '${picked.partyId}|${multiLoanDebtType.name}';
                        _eligibleDebtBaseline =
                            smsEligibleDebtSnapshot(nextRows);
                        _buffer = values.copyWith(
                          partyId: picked.partyId,
                          clearDebtId: true,
                          debtAllocationStrategy:
                              DebtAllocationStrategy.oldestFirst,
                          clearManualDebtInputs: true,
                        );
                        _errorMessage = null;
                      });
                    } else {
                      setState(() {
                        _eligibleDebtBaselineKey = null;
                        _eligibleDebtBaseline = null;
                        _buffer = values.copyWith(
                          debtId: picked.debtId,
                          clearPartyId: true,
                          debtAllocationStrategy:
                              DebtAllocationStrategy.oldestFirst,
                          clearManualDebtInputs: true,
                        );
                        _errorMessage = null;
                      });
                    }
                  },
                ),
                if (selectedDebt != null)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.spacingMd,
                      vertical: metrics.spacingSm,
                    ),
                    child: FinanceMetricRow(
                      label: isOverpayment
                          ? 'Exceeds remaining by'
                          : 'Remaining after',
                      value: isOverpayment
                          ? FinanceUiFormatters.formatEtbCents(
                              resolved.principalCents -
                                  selectedDebt.outstandingCents,
                            )
                          : FinanceUiFormatters.formatEtbCents(
                              selectedDebt.outstandingCents -
                                  resolved.principalCents,
                            ),
                      valueColor: isOverpayment ? semantic.error : null,
                      emphasize: true,
                    ),
                  )
                else if (multiLoanEval != null)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.spacingMd,
                      vertical: metrics.spacingSm,
                    ),
                    child: SmsMultiLoanAllocationCard(
                      evaluation: multiLoanEval,
                      partyName: selectedMultiLoanPartyName ?? 'Person',
                      manualInputsByDebtId: values.manualDebtInputs,
                      onStrategyChanged: (next) {
                        if (next == values.debtAllocationStrategy) return;
                        setState(() {
                          _buffer = values.copyWith(
                            debtAllocationStrategy: next,
                          );
                          _errorMessage = null;
                        });
                      },
                      onManualInputChanged: (debtId, rawVal) {
                        setState(() {
                          final nextInputs = Map<String, String>.from(
                            values.manualDebtInputs,
                          );
                          if (rawVal.trim().isEmpty) {
                            nextInputs.remove(debtId);
                          } else {
                            nextInputs[debtId] = rawVal;
                          }
                          _buffer = values.copyWith(
                            manualDebtInputs: nextInputs,
                          );
                          _errorMessage = null;
                        });
                      },
                      onApplyOldestFirstToManual:
                          multiLoanEval.eligibleRows.length >= 2 &&
                                  resolved.principalCents > 0 &&
                                  resolved.principalCents <=
                                      multiLoanEval.totalEligibleCents
                              ? () {
                                  try {
                                    final autoPlan = DoubleEntryEngine
                                        .planDebtSettlementAllocations(
                                      partyId: values.partyId!,
                                      debtType: multiLoanDebtType,
                                      repaymentPrincipalCents:
                                          resolved.principalCents,
                                      debts: state.debts,
                                      entries: state.journalEntries,
                                      postings: state.postings,
                                      accounts: state.accounts,
                                      existingAllocations:
                                          state.settlementAllocations,
                                      strategy:
                                          DebtAllocationStrategy.oldestFirst,
                                    );
                                    final nextInputs = <String, String>{
                                      for (final alloc in autoPlan.allocations)
                                        alloc.debt.id: FinanceUiFormatters
                                            .formatCentsAsInput(
                                          alloc.allocatedCents,
                                        ),
                                    };
                                    setState(() {
                                      _buffer = values.copyWith(
                                        manualDebtInputs: nextInputs,
                                      );
                                      _errorMessage = null;
                                    });
                                  } on DoubleEntryValidationError {
                                    // Keep current manual values intact.
                                  }
                                }
                              : null,
                    ),
                  ),
              ],
              DaywellListRow(
                key: const ValueKey<String>('sms_review_date_row'),
                contentPadding: compactRowPadding,
                title: 'Date',
                trailingValue: SharedDateFormatter.formatDual(
                  values.occurrenceDate,
                  useAmharic: false,
                ),
                showChevron: true,
                onTap: () => unawaited(editDate()),
              ),
              if (showPayeeRow)
                DaywellListRow(
                  key: const ValueKey<String>('sms_review_payee_row'),
                  contentPadding: compactRowPadding,
                  title: isIncome ? 'Sender' : 'Merchant',
                  trailingValue: values.payee.trim().isNotEmpty
                      ? values.payee.trim()
                      : 'Add',
                  trailingValueColor: values.payee.trim().isEmpty
                      ? semantic.labelTertiary
                      : null,
                  showChevron: true,
                  onTap: () => unawaited(editPayee()),
                ),
              if (showFeeRow)
                DaywellListRow(
                  key: const ValueKey<String>('sms_review_fee_row'),
                  contentPadding: compactRowPadding,
                  title: 'Transaction fee',
                  subtitle: resolved.feeCents > 0 ? feeModeHint : null,
                  trailingValue: resolved.feeCents > 0 ? feeText : 'None',
                  trailingValueColor:
                      resolved.feeCents == 0 ? semantic.labelTertiary : null,
                  showChevron: true,
                  onTap: () =>
                      _openAmountAndFeeEditor(draft, state, focusFee: true),
                ),
              if (showDueDateRow)
                DaywellListRow(
                  key: const ValueKey<String>('sms_review_due_date_row'),
                  contentPadding: compactRowPadding,
                  title: 'Due date',
                  trailingValue: values.dueDate != null
                      ? (CalendarDate.tryParse(values.dueDate!) != null
                          ? SharedDateFormatter.formatDual(
                              CalendarDate.parse(values.dueDate!),
                              useAmharic: false,
                            )
                          : values.dueDate!)
                      : 'Optional',
                  trailingValueColor:
                      values.dueDate == null ? semantic.labelTertiary : null,
                  showChevron: true,
                  onTap: () => unawaited(editDueDate()),
                ),
              if (showMoreDetailsToggle)
                DaywellListRow(
                  key: const ValueKey<String>('sms_review_more_details_toggle'),
                  contentPadding: compactRowPadding,
                  title:
                      _moreDetailsExpanded ? 'Fewer details' : 'More details',
                  trailingValue:
                      !_moreDetailsExpanded && optionalLabels.isNotEmpty
                          ? optionalLabels.join(', ')
                          : null,
                  trailingValueColor: semantic.labelTertiary,
                  trailing: Icon(
                    _moreDetailsExpanded
                        ? DaywellIcons.expandLess
                        : DaywellIcons.expandMore,
                    size: DaywellIconSize.sm,
                    color: semantic.labelTertiary,
                  ),
                  onTap: () => setState(
                    () => _moreDetailsExpanded = !_moreDetailsExpanded,
                  ),
                ),
            ],
          ),
        ],

        if (isOverpayment) ...[
          SizedBox(height: metrics.spacingSm),
          const DaywellStatusBanner.financeCompact(
            tone: DaywellStatusTone.error,
            message:
                'Amount exceeds remaining debt balance. Adjust principal or fee mode before approving.',
          ),
        ],

        // 5. Split Transaction Section (vertical allocation editor when active)
        if (isExpense) ...[
          SizedBox(height: metrics.spacingSm),
          _buildSplitAccessSection(
            context,
            state: state,
            draft: draft,
            values: values,
            resolved: resolved,
            destAccounts: pools.transferable
                .where((a) => a.id != values.accountId)
                .toList(growable: false),
            activeParties: activeParties,
          ),
        ],

        // 6. In split mode, keep optional Date / Merchant / Fee behind More details
        if (isSplitMode) ...[
          SizedBox(height: metrics.spacingSm),
          DaywellGroupedSection.finance(
            children: [
              DaywellListRow(
                key: const ValueKey<String>('sms_review_more_details_toggle'),
                contentPadding: compactRowPadding,
                title: _moreDetailsExpanded ? 'Fewer details' : 'More details',
                trailingValue:
                    !_moreDetailsExpanded && optionalLabels.isNotEmpty
                        ? optionalLabels.join(', ')
                        : null,
                trailingValueColor: semantic.labelTertiary,
                trailing: Icon(
                  _moreDetailsExpanded
                      ? DaywellIcons.expandLess
                      : DaywellIcons.expandMore,
                  size: DaywellIconSize.sm,
                  color: semantic.labelTertiary,
                ),
                onTap: () => setState(
                  () => _moreDetailsExpanded = !_moreDetailsExpanded,
                ),
              ),
              if (_moreDetailsExpanded) ...[
                DaywellListRow(
                  key: const ValueKey<String>('sms_review_date_row'),
                  contentPadding: compactRowPadding,
                  title: 'Date',
                  trailingValue: SharedDateFormatter.formatDual(
                    values.occurrenceDate,
                    useAmharic: false,
                  ),
                  showChevron: true,
                  onTap: () => unawaited(editDate()),
                ),
                DaywellListRow(
                  key: const ValueKey<String>('sms_review_payee_row'),
                  contentPadding: compactRowPadding,
                  title: 'Merchant',
                  trailingValue: values.payee.trim().isNotEmpty
                      ? values.payee.trim()
                      : 'Add',
                  trailingValueColor: values.payee.trim().isEmpty
                      ? semantic.labelTertiary
                      : null,
                  showChevron: true,
                  onTap: () => unawaited(editPayee()),
                ),
              ],
            ],
          ),
        ],

        // 7. Secondary Matched Pair Action (Ignore only the counterpart)
        if (pair != null && counterpart != null) ...[
          SizedBox(height: metrics.spacingSm),
          Align(
            alignment: AlignmentDirectional.center,
            child: DaywellButton.finance(
              key: const ValueKey<String>('sms_review_ignore_counterpart_btn'),
              label: 'Ignore ${counterpart.provider.displayName} alert only',
              variant: DaywellFinanceButtonVariant.plain,
              size: DaywellFinanceButtonSize.small,
              onPressed:
                  _isBusy ? null : () => unawaited(_ignoreDraft(counterpart)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSplitAccessSection(
    BuildContext context, {
    required FinanceModuleState state,
    required FinanceSmsDraftModel draft,
    required SmsReviewDraftBuffer values,
    required SmsReviewResolvedAmounts resolved,
    required List<AccountModel> destAccounts,
    required List<PartyModel> activeParties,
  }) {
    final metrics = context.daywellMetrics;
    final feeCatName = _categoryName(state.categories, values.feeCategoryId);

    void restoreFromUndo() {
      final snapshot = _splitUndoSnapshot;
      if (snapshot == null) return;
      setState(() {
        final base = snapshot.restoredSplitFromAutoCollapse &&
                _preCollapseSplitBuffer != null
            ? _preCollapseSplitBuffer!
            : (_buffer ?? values);
        _buffer = base.copyWith(
          splitAllocations: snapshot.allocations,
          finalPortionManualOverride: snapshot.finalPortionManualOverride,
        );
        _splitUndoSnapshot = null;
        _preCollapseSplitBuffer = null;
        _errorMessage = null;
      });
    }

    Future<void> openInitialSplitSheet() async {
      final defaultCat = values.categoryId ??
          SystemControlAccounts.canonicalDefaultExpenseCategoryId;
      final res = await showSmsSplitAllocationSheet(
        context,
        controller: widget.controller,
        draftId: draft.id,
        isNew: true,
        isInitialSplit: true,
        initialAllocation: SmsSplitAllocationModel(
          id: 'split-2',
          type: SmsSplitAllocationType.personalExpense,
          amountCents: 0,
          occurrenceDate: values.occurrenceDate.toIsoString(),
          categoryId: defaultCat,
          feeAssigned: false,
        ),
        initialPrincipalCents: 0,
        allocationIndex: 1,
        totalAllocations: 2,
        principalTotalCents: resolved.principalCents,
        maxEditablePrincipalCents:
            resolved.principalCents > 1 ? resolved.principalCents - 1 : 0,
        isAutoCalculatedFinal: false,
        isOnlyFeeOwner: false,
        feeCents: resolved.feeCents,
        feeCategoryName: feeCatName,
        sourceAccountName: _accountName(state.accounts, values.accountId, ''),
        defaultOccurrenceDate: values.occurrenceDate,
        categories: state.categories,
        destAccounts: destAccounts,
        parties: activeParties,
        canRemove: false,
      );
      if (res == null ||
          res.action != SmsSplitAllocationSheetAction.save ||
          res.allocation == null ||
          !mounted) {
        return;
      }
      final added = res.allocation!;
      final secondPrincipal = res.principalCents ??
          FinanceSmsParsers.extractSplitPrincipalCents(
            added,
            resolved.feeCents,
          );
      final firstPrincipal = resolved.principalCents - secondPrincipal;
      final firstRow = SmsSplitAllocationModel(
        id: 'split-1',
        type: SmsSplitAllocationType.personalExpense,
        amountCents: firstPrincipal,
        occurrenceDate: values.occurrenceDate.toIsoString(),
        categoryId: defaultCat,
        description: values.description.trim().isEmpty
            ? null
            : values.description.trim(),
        feeAssigned: false,
      );
      final feeOwnerIdx =
          resolved.feeCents > 0 ? (res.assignFeeHere ? 1 : 0) : null;
      final built = FinanceSmsParsers.buildSplitAllocationsFromPrincipals(
        allocations: [firstRow, added],
        principalCentsList: [firstPrincipal, secondPrincipal],
        feeCents: resolved.feeCents,
        feeOwnerIndex: feeOwnerIdx,
      );
      setState(() {
        _buffer = (_buffer ?? values).copyWith(
          splitAllocations: built,
          finalPortionManualOverride: false,
        );
        _selectedSplitIndex = 0;
        _splitUndoSnapshot = null;
        _preCollapseSplitBuffer = null;
        _errorMessage = null;
      });
    }

    if (!values.isSplitActive) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_splitUndoSnapshot != null &&
              _splitUndoSnapshot!.restoredSplitFromAutoCollapse) ...[
            DaywellStatusBanner.finance(
              key: const ValueKey<String>('sms_split_auto_collapse_banner'),
              tone: DaywellStatusTone.info,
              message:
                  'Split turned off — kept your remaining personal expense.',
              actionLabel: 'Undo',
              onActionPressed: restoreFromUndo,
              onDismiss: () => setState(() {
                _splitUndoSnapshot = null;
                _preCollapseSplitBuffer = null;
              }),
            ),
            SizedBox(height: metrics.spacingSm),
          ],
          DaywellGroupedSection.finance(
            children: [
              DaywellListRow(
                key: const ValueKey<String>('sms_review_split_toggle_row'),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: metrics.spacingMd,
                  vertical: metrics.spacingSm,
                ),
                leadingIcon: DaywellIcons.split,
                title: 'Split transaction',
                showChevron: true,
                onTap: () => unawaited(openInitialSplitSheet()),
              ),
            ],
          ),
        ],
      );
    }

    final currentSplit = FinanceSmsParsers.normalizeSplitFeeOwnership(
      allocations: values.splitAllocations!,
      feeCents: resolved.feeCents,
    );
    final splitValidation = FinanceSmsParsers.validateSmsSplitAllocations(
      originalCents: resolved.totalOutflowCents,
      feeCents: resolved.feeCents,
      allocations: currentSplit,
      sourceAccountId: values.accountId,
      accounts: state.accounts,
      categories: state.categories,
      parties: state.parties,
    );

    void updateRows(
      List<SmsSplitAllocationModel> nextRows, {
      bool? finalPortionManualOverride,
    }) {
      setState(() {
        final latest = _buffer ?? values;
        _buffer = latest.copyWith(
          splitAllocations: nextRows,
          finalPortionManualOverride: finalPortionManualOverride,
        );
        _errorMessage = null;
      });
    }

    void handleRemoveAt(int idx) {
      final latest = _buffer ?? values;
      final existing = List<SmsSplitAllocationModel>.from(
        latest.splitAllocations ?? currentSplit,
      );
      if (idx < 0 || idx >= existing.length || existing.length <= 1) return;
      final removed = existing[idx];
      final removedLabel = (removed.description?.trim().isNotEmpty ?? false)
          ? removed.description!.trim()
          : smsSplitAllocationTypeLabel(removed.type);

      // Remove without redistributing amounts to sibling allocations.
      final remaining = <SmsSplitAllocationModel>[
        for (var i = 0; i < existing.length; i++)
          if (i != idx) existing[i],
      ];

      // One-allocation rule: ordinary personal expense collapses back to normal review.
      if (remaining.length == 1 &&
          remaining.single.type == SmsSplitAllocationType.personalExpense) {
        final single = remaining.single;
        final preservedPrincipalCents =
            FinanceSmsParsers.extractSplitPrincipalCents(
          single,
          resolved.feeCents,
        );
        final safePrincipalCents = preservedPrincipalCents > 0
            ? preservedPrincipalCents
            : single.amountCents;
        final parsedDate = (single.occurrenceDate != null &&
                single.occurrenceDate!.trim().isNotEmpty)
            ? CalendarDate.tryParse(single.occurrenceDate!.trim())
            : null;
        final preservedDesc = (single.description?.trim().isNotEmpty ?? false)
            ? single.description!.trim()
            : latest.description;
        final shouldManualPrincipal =
            safePrincipalCents != draft.effectivePrincipalCents ||
                latest.principalManuallyEdited;
        setState(() {
          _preCollapseSplitBuffer = latest;
          _splitUndoSnapshot = SmsSplitUndoSnapshot(
            label: removedLabel,
            allocations: existing,
            finalPortionManualOverride: latest.finalPortionManualOverride,
            restoredSplitFromAutoCollapse: true,
          );
          _selectedSplitIndex = 0;
          _buffer = latest.copyWith(
            clearSplitAllocations: true,
            categoryId: single.categoryId ?? latest.categoryId,
            description: preservedDesc,
            occurrenceDate: parsedDate ?? latest.occurrenceDate,
            principalInput: (safePrincipalCents / 100).toStringAsFixed(2),
            principalManuallyEdited: shouldManualPrincipal,
          );
          _errorMessage = null;
        });
        return;
      }

      final balancedRemaining =
          FinanceSmsParsers.removePrincipalSplitAllocation(
        allocations: existing,
        index: idx,
        principalTotalCents: resolved.principalCents,
        feeCents: resolved.feeCents,
      );
      final clampedIndex = _selectedSplitIndex.clamp(
        0,
        balancedRemaining.length - 1,
      );
      setState(() {
        _preCollapseSplitBuffer = null;
        _splitUndoSnapshot = SmsSplitUndoSnapshot(
          label: removedLabel,
          allocations: existing,
          finalPortionManualOverride: latest.finalPortionManualOverride,
        );
        _selectedSplitIndex = clampedIndex;
        _buffer = latest.copyWith(
          splitAllocations: balancedRemaining,
          finalPortionManualOverride: false,
        );
        _errorMessage = null;
      });
    }

    void convertSingleAllocation() {
      if (currentSplit.length != 1) return;
      final single = currentSplit.first;
      final latest = _buffer ?? values;
      final carriesFee = resolved.feeCents > 0 && single.feeAssigned;
      final principalCents = carriesFee
          ? (single.amountCents - resolved.feeCents)
          : single.amountCents;
      final safePrincipal =
          principalCents > 0 ? principalCents : single.amountCents;
      final parsedDate = (single.occurrenceDate != null &&
              single.occurrenceDate!.trim().isNotEmpty)
          ? CalendarDate.tryParse(single.occurrenceDate!.trim())
          : null;
      final desc = (single.description?.trim().isNotEmpty ?? false)
          ? single.description!.trim()
          : latest.description;

      setState(() {
        _splitUndoSnapshot = null;
        _preCollapseSplitBuffer = null;
        if (single.type == SmsSplitAllocationType.receivable) {
          _buffer = latest.copyWith(
            clearSplitAllocations: true,
            finalClassification: SmsApprovalClassification.lend,
            partyId: single.partyId,
            clearPartyId: single.partyId == null,
            dueDate: single.dueDate,
            clearDueDate: single.dueDate == null,
            clearCategoryId: true,
            clearDestinationAccountId: true,
            description: desc,
            occurrenceDate: parsedDate ?? latest.occurrenceDate,
            principalInput: (safePrincipal / 100).toStringAsFixed(2),
            principalManuallyEdited: true,
          );
        } else if (single.type == SmsSplitAllocationType.transfer) {
          _buffer = latest.copyWith(
            clearSplitAllocations: true,
            finalClassification: SmsApprovalClassification.transfer,
            destinationAccountId: single.destinationAccountId,
            clearDestinationAccountId: single.destinationAccountId == null,
            clearCategoryId: true,
            clearPartyId: true,
            clearDueDate: true,
            description: desc,
            occurrenceDate: parsedDate ?? latest.occurrenceDate,
            principalInput: (safePrincipal / 100).toStringAsFixed(2),
            principalManuallyEdited: true,
          );
        }
        _errorMessage = null;
      });
    }

    void addAllocationCard() {
      if (currentSplit.length >= FinanceSmsParsers.maxSmsSplitAllocations) {
        return;
      }
      final defaultCat = values.categoryId ??
          SystemControlAccounts.canonicalDefaultExpenseCategoryId;
      final existingPrincipals = [
        for (final row in currentSplit)
          FinanceSmsParsers.extractSplitPrincipalCents(row, resolved.feeCents),
      ];
      final existingSum = existingPrincipals.fold<int>(0, (s, p) => s + p);
      final remainder = resolved.principalCents - existingSum;
      final newPrincipal = remainder > 0 ? remainder : 0;
      final nextRows = FinanceSmsParsers.buildSplitAllocationsFromPrincipals(
        allocations: [
          ...currentSplit,
          SmsSplitAllocationModel(
            id: nextSmsSplitAllocationId(currentSplit),
            type: SmsSplitAllocationType.personalExpense,
            amountCents: newPrincipal,
            occurrenceDate: values.occurrenceDate.toIsoString(),
            categoryId: defaultCat,
            feeAssigned: false,
          ),
        ],
        principalCentsList: [...existingPrincipals, newPrincipal],
        feeCents: resolved.feeCents,
        feeOwnerIndex: FinanceSmsParsers.findSplitFeeOwnerIndex(
          currentSplit,
          resolved.feeCents,
        ),
      );
      setState(() {
        _splitUndoSnapshot = null;
        _preCollapseSplitBuffer = null;
        _selectedSplitIndex = nextRows.length - 1;
        _buffer = (_buffer ?? values).copyWith(
          splitAllocations: nextRows,
          finalPortionManualOverride: false,
        );
        _errorMessage = null;
      });
    }

    Future<void> openEditAllocationSheet(int idx) async {
      final row = currentSplit[idx];
      final currentOwnerIdx = FinanceSmsParsers.findSplitFeeOwnerIndex(
        currentSplit,
        resolved.feeCents,
      );
      final rowPrincipal = FinanceSmsParsers.extractSplitPrincipalCents(
        row,
        resolved.feeCents,
      );
      final isAutoCalcFinal =
          currentSplit.length >= 3 && idx == currentSplit.length - 1;
      final maxEditable = FinanceSmsParsers.computeMaxEditablePrincipalCents(
        allocations: currentSplit,
        targetIndex: idx,
        principalTotalCents: resolved.principalCents,
        feeCents: resolved.feeCents,
      );
      var otherEditableSum = 0;
      if (currentSplit.length >= 3 && idx < currentSplit.length - 1) {
        for (var i = 0; i < currentSplit.length - 1; i++) {
          if (i == idx) continue;
          otherEditableSum += FinanceSmsParsers.extractSplitPrincipalCents(
            currentSplit[i],
            resolved.feeCents,
          );
        }
      }
      setState(() => _selectedSplitIndex = idx);

      final res = await showSmsSplitAllocationSheet(
        context,
        controller: widget.controller,
        draftId: draft.id,
        isNew: false,
        initialAllocation: row.copyWith(
          feeAssigned: resolved.feeCents > 0 && idx == currentOwnerIdx,
        ),
        initialPrincipalCents: rowPrincipal,
        allocationIndex: idx,
        totalAllocations: currentSplit.length,
        principalTotalCents: resolved.principalCents,
        maxEditablePrincipalCents: maxEditable,
        isAutoCalculatedFinal: isAutoCalcFinal,
        isOnlyFeeOwner: resolved.feeCents > 0 && idx == currentOwnerIdx,
        feeCents: resolved.feeCents,
        feeCategoryName: feeCatName,
        sourceAccountName: _accountName(state.accounts, values.accountId, ''),
        otherEditablePrincipalsCents:
            currentSplit.length >= 3 && idx < currentSplit.length - 1
                ? otherEditableSum
                : null,
        defaultOccurrenceDate: values.occurrenceDate,
        categories: state.categories,
        destAccounts: destAccounts,
        parties: activeParties,
        canRemove: currentSplit.length > 1,
      );
      if (res == null || !mounted) return;
      if (res.action == SmsSplitAllocationSheetAction.remove) {
        handleRemoveAt(idx);
        return;
      }
      if (res.allocation == null) return;
      final edited = res.allocation!;
      final nextRowsWithMeta = <SmsSplitAllocationModel>[
        for (var i = 0; i < currentSplit.length; i++)
          i == idx ? edited : currentSplit[i],
      ];
      final nextOwnerIdx = resolved.feeCents > 0
          ? (res.assignFeeHere ? idx : currentOwnerIdx)
          : null;
      final nextPrincipal = isAutoCalcFinal
          ? rowPrincipal
          : (res.principalCents ??
              FinanceSmsParsers.extractSplitPrincipalCents(
                edited,
                resolved.feeCents,
              ));
      final applied = FinanceSmsParsers.applyPrincipalEditToSplitAllocations(
        allocations: nextRowsWithMeta,
        editedIndex: idx,
        newPrincipalCents: nextPrincipal,
        principalTotalCents: resolved.principalCents,
        feeCents: resolved.feeCents,
        feeOwnerIndex: nextOwnerIdx,
      );
      if (applied.error != null) {
        setState(() => _errorMessage = applied.error);
        return;
      }
      _splitUndoSnapshot = null;
      _preCollapseSplitBuffer = null;
      _selectedSplitIndex = idx.clamp(0, applied.allocations.length - 1);
      updateRows(applied.allocations, finalPortionManualOverride: false);
    }

    return SmsVerticalSplitEditor(
      draftId: draft.id,
      allocations: currentSplit,
      validation: splitValidation,
      feeCents: resolved.feeCents,
      feeIncludedInSmsAmount: values.feeIncludedInSmsAmount,
      feeCategoryName: feeCatName,
      smsTotalCents: resolved.smsTotalCents,
      totalOutflowCents: resolved.totalOutflowCents,
      principalTotalCents: resolved.principalCents,
      selectedIndex: _selectedSplitIndex.clamp(0, currentSplit.length - 1),
      onSelectedIndexChanged: (nextIdx) {
        if (!mounted) return;
        setState(() => _selectedSplitIndex = nextIdx);
      },
      sourceAccountName: _accountName(state.accounts, values.accountId, ''),
      defaultOccurrenceDate: values.occurrenceDate,
      categories: state.categories,
      destAccounts: destAccounts,
      parties: activeParties,
      undoSnapshot: _splitUndoSnapshot,
      onCancelSplit: () => setState(() {
        _buffer = values.copyWith(clearSplitAllocations: true);
        _selectedSplitIndex = 0;
        _splitUndoSnapshot = null;
        _preCollapseSplitBuffer = null;
        _errorMessage = null;
      }),
      onEditAllocation: (idx) => unawaited(openEditAllocationSheet(idx)),
      onAddAllocation: addAllocationCard,
      onAssignFee: (idx) {
        final nextRows = FinanceSmsParsers.normalizeSplitFeeOwnership(
          allocations: currentSplit,
          feeCents: resolved.feeCents,
          preferredOwnerIndex: idx,
        );
        updateRows(nextRows, finalPortionManualOverride: false);
      },
      onUndoRemoval: restoreFromUndo,
      onDismissUndo: () => setState(() {
        _splitUndoSnapshot = null;
        _preCollapseSplitBuffer = null;
      }),
      onConvertSingleAllocation: convertSingleAllocation,
    );
  }

  void _applyClassificationChange(
    FinanceSmsDraftModel draft,
    FinanceModuleState state,
    ({List<AccountModel> spendable, List<AccountModel> transferable}) pools,
    SmsApprovalClassification choice,
  ) {
    final latest = _buffer;
    if (latest == null) return;
    final nextIsTransfer = choice == SmsApprovalClassification.transfer;
    final nextIsIncome = choice == SmsApprovalClassification.income;
    final nextPool = nextIsTransfer ? pools.transferable : pools.spendable;
    final keptAcc =
        nextPool.any((a) => a.id == latest.accountId) ? latest.accountId : null;
    final nextCatType = nextIsIncome ? 'income' : 'expense';
    final nextCatPool = state.categories
        .where((c) => !c.isArchived && c.type == nextCatType)
        .toList(growable: false);
    final keptCat = nextCatPool.any((c) => c.id == latest.categoryId)
        ? latest.categoryId
        : (nextCatPool.isNotEmpty
            ? nextCatPool.first.id
            : (nextIsIncome ? 'cat-other-inc' : 'cat-other-exp'));
    final nextDest = nextIsTransfer
        ? FinanceReconciliationHelper.resolveTransferDestinationOnSourceChange(
            draft: draft,
            nextSourceAccountId: keptAcc,
            currentDestinationAccountId: latest.destinationAccountId,
            accounts: state.accounts,
            transferableAccounts: pools.transferable,
          )
        : null;
    final nextDebtPool = choice == SmsApprovalClassification.repayDebt
        ? _eligibleSettlementDebts(state, debtType: DebtType.payable)
        : (choice == SmsApprovalClassification.collectRepayment
            ? _eligibleSettlementDebts(state, debtType: DebtType.receivable)
            : const <DebtModel>[]);
    final keptDebt =
        nextDebtPool.any((d) => d.id == latest.debtId) ? latest.debtId : null;
    final nextIsSettlement = choice.isSettlementClassification;
    setState(() {
      if (!nextIsSettlement) {
        _eligibleDebtBaselineKey = null;
        _eligibleDebtBaseline = null;
      }
      _buffer = latest.copyWith(
        finalClassification: choice,
        finalType: choice.baseSuggestedType,
        accountId: keptAcc,
        clearAccountId: keptAcc == null,
        destinationAccountId: nextDest,
        clearDestinationAccountId: nextDest == null,
        debtId: keptDebt,
        clearDebtId: keptDebt == null,
        clearManualDebtInputs: !nextIsSettlement,
        debtAllocationStrategy: nextIsSettlement
            ? latest.debtAllocationStrategy
            : DebtAllocationStrategy.oldestFirst,
        categoryId: keptCat,
        feeIncludedInSmsAmount: (choice == SmsApprovalClassification.borrow ||
                choice == SmsApprovalClassification.collectRepayment)
            ? false
            : latest.feeIncludedInSmsAmount,
        feeModeExplicitlyChosen: (choice == SmsApprovalClassification.borrow ||
                choice == SmsApprovalClassification.collectRepayment ||
                choice == SmsApprovalClassification.income)
            ? true
            : latest.feeModeExplicitlyChosen,
        clearSplitAllocations: choice != SmsApprovalClassification.expense,
      );
      _errorMessage = null;
    });
  }

  Future<void> _openAmountAndFeeEditor(
    FinanceSmsDraftModel draft,
    FinanceModuleState state, {
    required bool focusFee,
  }) async {
    final latest = _buffer;
    if (latest == null) return;
    final result = await showSmsAmountAndFeeSheet(
      context: context,
      draft: draft,
      buffer: latest,
      categories: state.categories,
      focusFee: focusFee,
    );
    if (result == null || !mounted) return;
    setState(() {
      _buffer = _syncSplitWithAmounts(
        draft,
        latest.copyWith(
          principalInput: result.principalInput,
          principalManuallyEdited: result.principalManuallyEdited,
          feeInput: result.feeInput,
          feeIncludedInSmsAmount: result.feeIncludedInSmsAmount,
          feeModeExplicitlyChosen: result.feeModeExplicitlyChosen,
          feeCategoryId: result.feeCategoryId,
        ),
      );
      _errorMessage = null;
    });
  }

  Widget _buildReadOnlyLifecycleBody(
    BuildContext context, {
    required FinanceModuleState state,
    required FinanceSmsDraftModel draft,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isNotice =
        draft.status == SmsDraftStatus.unrecognized || draft.isNonLedgerNotice;
    final isApproved = draft.status == SmsDraftStatus.approved;
    final resolution = isApproved
        ? UnifiedTransactionPresenter.resolveApprovedSmsDrafts(
            drafts: <FinanceSmsDraftModel>[draft],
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
          )[draft.id]
        : null;
    final singleApprovedEntryId = (isApproved &&
            resolution != null &&
            resolution.hasAnyEntryReference &&
            !resolution.isSplit)
        ? (resolution.portions.single.resolvedEntryId ?? draft.approvedEntryId)
        : null;
    final multiLoanAllocs = singleApprovedEntryId != null
        ? state.settlementAllocations
            .where((a) => a.settlementEntryId == singleApprovedEntryId)
            .toList(growable: false)
        : const <SettlementAllocationModel>[];
    final headline = draft.reviewedDescription ??
        FinanceSmsParsers.buildDefaultDraftDescription(draft);

    return ListView(
      padding: EdgeInsets.fromLTRB(
        metrics.screenMarginHorizontal,
        metrics.spacingSm,
        metrics.screenMarginHorizontal,
        metrics.spacingLg,
      ),
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: metrics.spacingXs,
            vertical: metrics.spacingSm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${draft.provider.displayName} · ${isNotice ? 'Notice' : (isApproved ? 'Approved' : 'Ignored')}',
                style: DaywellTypography.footnote(
                  color: semantic.labelSecondary,
                ),
              ),
              SizedBox(height: metrics.spacingXxs),
              Text(
                headline,
                style: DaywellTypography.title3(color: semantic.labelPrimary)
                    .copyWith(fontWeight: FontWeight.w600),
              ),
              if (draft.effectivePrincipalCents > 0) ...[
                SizedBox(height: metrics.spacingXs),
                FinanceAmountText(
                  text: FinanceUiFormatters.formatEtbCents(
                    draft.effectivePrincipalCents,
                  ),
                  isHero: true,
                  isMuted: !isApproved,
                ),
              ],
            ],
          ),
        ),
        if (isNotice) ...[
          const DaywellStatusBanner.financeCompact(
            tone: DaywellStatusTone.info,
            message: 'Notices cannot be approved as ledger transactions.',
          ),
          SizedBox(height: metrics.spacingMd),
        ],
        if (_errorMessage != null) ...[
          DaywellStatusBanner.financeCompact(
            tone: DaywellStatusTone.error,
            message: _errorMessage!,
            onDismiss: () => setState(() => _errorMessage = null),
          ),
          SizedBox(height: metrics.spacingMd),
        ],
        if (isApproved &&
            resolution != null &&
            resolution.hasAnyEntryReference) ...[
          DaywellGroupedSection.finance(
            title: resolution.isSplit
                ? 'Created transactions (${resolution.portions.length})'
                : 'Ledger transaction',
            children: [
              for (final portion in resolution.portions)
                DaywellListRow(
                  key: ValueKey<String>(
                    'sms_review_approved_entry_${portion.resolvedEntryId ?? portion.portionIndex}',
                  ),
                  title: portion.vm?.title ?? 'Transaction unavailable',
                  subtitle: portion.available && portion.vm != null
                      ? portion.vm!.typeLabel
                      : 'This ledger entry is no longer available.',
                  trailingValue: portion.available && portion.vm != null
                      ? FinanceTransactionDetailSheet.formatVmSignedAmount(
                          portion.vm!,
                        )
                      : null,
                  showChevron:
                      portion.available && portion.resolvedEntryId != null,
                  onTap: portion.available && portion.resolvedEntryId != null
                      ? () => unawaited(
                            _inspectApprovedEntry(portion.resolvedEntryId!),
                          )
                      : null,
                ),
            ],
          ),
          if (multiLoanAllocs.length >= 2) ...[
            SizedBox(height: metrics.spacingSm),
            SmsApprovedLoanAllocationsCard(
              allocations: multiLoanAllocs,
              debts: state.debts,
            ),
          ],
          SizedBox(height: metrics.spacingMd),
        ],
        DaywellGroupedSection.finance(
          children: [
            DaywellListRow(
              key: const ValueKey<String>('sms_review_original_sms_row'),
              leadingIcon: DaywellIcons.sms,
              title: 'Original SMS',
              subtitle: draft.transactionReference?.trim().isNotEmpty == true
                  ? '${draft.provider.displayName} · Ref ${draft.transactionReference!.trim()}'
                  : draft.provider.displayName,
              showChevron: true,
              onTap: () => unawaited(
                showSmsOriginalMessageSheet(
                  context: context,
                  primaryDraft: draft,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget? _buildBottomActionBar(
    BuildContext context, {
    required FinanceModuleState state,
    required FinanceSmsDraftModel draft,
    required MatchedPendingTransferPair? pair,
    required FinanceSmsDraftModel? counterpart,
    required double hairline,
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
  }) {
    if (draft.status == SmsDraftStatus.approved) {
      return null;
    }

    Widget barContent;
    if (draft.status == SmsDraftStatus.unrecognized ||
        draft.isNonLedgerNotice) {
      barContent = DaywellButton.finance(
        key: const ValueKey<String>('sms_review_ignore_btn'),
        label: 'Ignore Notice',
        variant: DaywellFinanceButtonVariant.gray,
        fullWidth: true,
        isLoading: _isBusy,
        onPressed: _isBusy ? null : () => unawaited(_ignoreDraft(draft)),
      );
    } else if (draft.status == SmsDraftStatus.dismissed) {
      barContent = DaywellButton.finance(
        key: const ValueKey<String>('sms_review_restore_btn'),
        label: 'Restore to Inbox',
        variant: DaywellFinanceButtonVariant.filled,
        fullWidth: true,
        isLoading: _isBusy,
        onPressed: _isBusy ? null : () => unawaited(_restoreDraft(draft)),
      );
    } else {
      barContent = Row(
        children: [
          Expanded(
            child: DaywellButton.finance(
              key: const ValueKey<String>('sms_review_ignore_btn'),
              label: pair != null ? 'Ignore Both' : 'Ignore',
              variant: DaywellFinanceButtonVariant.gray,
              onPressed: _isBusy
                  ? null
                  : () => unawaited(
                        _ignoreDraft(draft, counterpart: counterpart),
                      ),
            ),
          ),
          SizedBox(width: metrics.spacingSm),
          Expanded(
            flex: 2,
            child: DaywellButton.finance(
              key: const ValueKey<String>('sms_review_approve_btn'),
              label: pair != null ? 'Approve Transfer' : 'Approve',
              variant: DaywellFinanceButtonVariant.filled,
              isLoading: _isBusy,
              onPressed: _isBusy
                  ? null
                  : () => unawaited(
                        _approveDraft(draft, counterpart: counterpart),
                      ),
            ),
          ),
        ],
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: semantic.groupedSecondaryBackground,
        border: Border(
          top: BorderSide(color: semantic.separator, width: hairline),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            metrics.screenMarginHorizontal,
            metrics.spacingSm,
            metrics.screenMarginHorizontal,
            metrics.spacingSm,
          ),
          child: barContent,
        ),
      ),
    );
  }

  Future<_DupChoice?> _showDuplicateConfirmDialog(
    BuildContext context, {
    required String message,
  }) {
    return showFinanceDialog<_DupChoice>(
      context: context,
      builder: (dialogCtx) {
        final semantic = dialogCtx.daywellColors;
        final metrics = dialogCtx.daywellMetrics;
        return Dialog(
          backgroundColor: semantic.groupedElevatedBackground,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(metrics.cardRadius),
          ),
          child: Padding(
            padding: EdgeInsets.all(metrics.spacingMd),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Possible duplicate or match',
                  style: DaywellTypography.headline(
                    color: semantic.labelPrimary,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
                SizedBox(height: metrics.spacingXs),
                Text(
                  message,
                  style: DaywellTypography.subhead(
                    color: semantic.labelSecondary,
                  ),
                ),
                SizedBox(height: metrics.spacingMd),
                DaywellButton.finance(
                  key: const ValueKey<String>('sms_dup_confirm_approve_btn'),
                  label: 'Confirm Approve',
                  variant: DaywellFinanceButtonVariant.filled,
                  fullWidth: true,
                  onPressed: () =>
                      Navigator.of(dialogCtx).pop(_DupChoice.approve),
                ),
                SizedBox(height: metrics.spacingXs),
                DaywellButton.finance(
                  key: const ValueKey<String>('sms_dup_ignore_btn'),
                  label: 'Ignore Instead',
                  variant: DaywellFinanceButtonVariant.gray,
                  fullWidth: true,
                  onPressed: () =>
                      Navigator.of(dialogCtx).pop(_DupChoice.ignore),
                ),
                SizedBox(height: metrics.spacingXxs),
                DaywellButton.finance(
                  key: const ValueKey<String>('sms_dup_cancel_btn'),
                  label: 'Cancel',
                  variant: DaywellFinanceButtonVariant.plain,
                  fullWidth: true,
                  onPressed: () =>
                      Navigator.of(dialogCtx).pop(_DupChoice.cancel),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

enum _DupChoice { cancel, ignore, approve }
