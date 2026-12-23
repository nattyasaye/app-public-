import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/interfaces/platform_service_interfaces.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/finance_contracts.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../widgets/finance/finance_modal_theme.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/finance/finance_sms_split_carousel.dart';
import '../../widgets/finance/finance_transaction_detail_sheet.dart';
import '../../widgets/finance/sms_import_settings_sheets.dart';
import '../../widgets/finance/sms_inbox_row.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_formatters.dart';
import 'people_balances_sheets.dart';
import 'sms_transaction_review_screen.dart';

enum _SmsInboxSegment {
  needsReview('Needs Review'),
  notices('Notices'),
  history('History');

  final String label;
  const _SmsInboxSegment(this.label);
}

enum _SmsInboxMenuAction {
  search,
  filterProvider,
  scanNow,
  settings,
}

String _stage3b4aChoiceLabel(SmsApprovalClassification classification) {
  return switch (classification) {
    SmsApprovalClassification.expense => 'Ordinary expense',
    SmsApprovalClassification.income => 'Ordinary income',
    SmsApprovalClassification.transfer => 'Transfer',
    SmsApprovalClassification.lend => 'Lend money',
    SmsApprovalClassification.borrow => 'Borrow money',
    SmsApprovalClassification.repayDebt => 'Pay back debt',
    SmsApprovalClassification.collectRepayment => 'Collect repayment',
    SmsApprovalClassification.unknown => 'Needs Classification',
  };
}

class _DraftEditState {
  SmsApprovalClassification? finalClassification;
  SmsSuggestedTransactionType? finalType;
  String? accountId;
  String? destinationAccountId;
  String? categoryId;
  String? partyId;
  String? dueDate;
  String? debtId;
  String feeInput;
  bool feeIncludedInSmsAmount;
  bool feeModeExplicitlyChosen;
  String principalInput;
  bool principalManuallyEdited;
  String feeCategoryId;
  CalendarDate occurrenceDate;
  String description;
  String payee;
  List<SmsSplitAllocationModel>? splitAllocations;
  bool finalPortionManualOverride;

  _DraftEditState({
    this.finalClassification,
    required this.finalType,
    required this.accountId,
    required this.destinationAccountId,
    required this.categoryId,
    this.partyId,
    this.dueDate,
    this.debtId,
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
      splitAllocations != null;

  _DraftEditState copyWith({
    SmsApprovalClassification? finalClassification,
    bool clearFinalClassification = false,
    SmsSuggestedTransactionType? finalType,
    String? accountId,
    bool clearAccountId = false,
    String? destinationAccountId,
    bool clearDestinationAccountId = false,
    String? categoryId,
    String? partyId,
    bool clearPartyId = false,
    String? dueDate,
    bool clearDueDate = false,
    String? debtId,
    bool clearDebtId = false,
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
    return _DraftEditState(
      finalClassification: nextClassification,
      finalType: nextFinalType,
      accountId: clearAccountId ? null : (accountId ?? this.accountId),
      destinationAccountId: clearDestinationAccountId
          ? null
          : (destinationAccountId ?? this.destinationAccountId),
      categoryId: categoryId ?? this.categoryId,
      partyId: clearPartyId ? null : (partyId ?? this.partyId),
      dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
      debtId: clearDebtId ? null : (debtId ?? this.debtId),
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
}

class _InSheetActionBanner {
  final DaywellStatusTone tone;
  final String message;
  final String? undoDraftId;
  final List<String> undoDraftIds;
  final String? counterpartIgnoreDraftId;
  final String? counterpartIgnoreLabel;

  const _InSheetActionBanner({
    required this.tone,
    required this.message,
    this.undoDraftId,
    this.undoDraftIds = const <String>[],
    this.counterpartIgnoreDraftId,
    this.counterpartIgnoreLabel,
  });

  List<String> get effectiveUndoDraftIds {
    if (undoDraftIds.isNotEmpty) return undoDraftIds;
    if (undoDraftId != null && undoDraftId!.trim().isNotEmpty) {
      return <String>[undoDraftId!.trim()];
    }
    return const <String>[];
  }
}

/// Presentation modes supported by [FinanceSmsDraftsSheet].
enum FinanceSmsDraftsPresentationMode {
  modalSheet,
  embedded,
  fullScreen,
}

/// Stage 5 / Stage 4.9 Financial SMS Draft Review & Import Experience.
///
/// Enforces explicit user review and approval before creating any ledger entry.
/// Use [openReviewScreen] for the dedicated full-screen review experience
/// integrated with Transactions navigation.
class FinanceSmsDraftsSheet extends StatefulWidget {
  final FinanceController controller;
  final FinanceSmsDraftsPresentationMode presentationMode;
  final String? initialInspectDraftId;
  final bool startInSingleDraftReview;
  final VoidCallback? onBack;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const FinanceSmsDraftsSheet({
    super.key,
    required this.controller,
    this.presentationMode = FinanceSmsDraftsPresentationMode.modalSheet,
    this.initialInspectDraftId,
    this.startInSingleDraftReview = false,
    this.onBack,
    this.onOpenPeopleBalances,
  });

  static Future<void> show(
    BuildContext context, {
    required FinanceController controller,
    String? initialInspectDraftId,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
  }) {
    return showFinanceModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FinanceSmsDraftsSheet(
        controller: controller,
        initialInspectDraftId: initialInspectDraftId,
        onOpenPeopleBalances: onOpenPeopleBalances,
      ),
    );
  }

  /// Opens the dedicated full-screen SMS draft review screen within the
  /// Finance navigation stack (no modal bottom sheet).
  ///
  /// When [initialInspectDraftId] is provided and [startInSingleDraftReview] is
  /// `true` (default), opens directly into the focused single-draft review
  /// experience with in-place full-screen editing. Otherwise opens the
  /// full-screen SMS import & management view (`Scan & Paste`, `Inbox`,
  /// `Notices`, `Approved`, `Ignored`).
  static Future<void> openReviewScreen(
    BuildContext context, {
    required FinanceController controller,
    String? initialInspectDraftId,
    bool startInSingleDraftReview = true,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
  }) {
    if (startInSingleDraftReview && initialInspectDraftId != null) {
      return SmsTransactionReviewScreen.open(
        context,
        controller: controller,
        draftId: initialInspectDraftId,
        onOpenPeopleBalances: onOpenPeopleBalances,
      );
    }
    return pushFinanceRoute<void>(
      context: context,
      builder: (routeContext) => FinanceSmsDraftsSheet(
        controller: controller,
        presentationMode: FinanceSmsDraftsPresentationMode.fullScreen,
        initialInspectDraftId: initialInspectDraftId,
        startInSingleDraftReview: false,
        onBack: () => Navigator.of(routeContext).maybePop(),
        onOpenPeopleBalances: onOpenPeopleBalances,
      ),
    );
  }

  @override
  State<FinanceSmsDraftsSheet> createState() => _FinanceSmsDraftsSheetState();
}

class _FinanceSmsDraftsSheetState extends State<FinanceSmsDraftsSheet> {
  final TextEditingController _searchCtrl = TextEditingController();

  _SmsInboxSegment _segment = _SmsInboxSegment.needsReview;
  bool _showSearch = false;
  String _searchQuery = '';
  SmsProvider? _providerFilter;
  bool _openedReviewFromInbox = false;
  String? _globalError;
  _InSheetActionBanner? _actionBanner;
  final Map<String, String> _draftErrors = {};
  final Set<String> _expandedDetailsIds = <String>{};
  String? _editingDraftId;
  _DraftEditState? _workingEdit;
  int _editSessionNonce = 0;
  int _principalSyncNonce = 0;
  int _selectedSplitIndex = 0;
  String? _confirmDuplicateDraftId;
  bool _isBusy = false;
  String? _lastHandledInspectDraftId;
  bool _isDraftDetailOpen = false;
  String? _fullScreenReviewDraftId;
  bool _showFullScreenRawSms = false;
  bool _confirmDuplicateInFullScreen = false;
  String? _embeddedReviewDraftId;
  String? _embeddedReviewCounterpartId;

  bool get _isFullScreenMode =>
      widget.presentationMode == FinanceSmsDraftsPresentationMode.fullScreen;

  _SmsInboxSegment _segmentForDraftStatus(SmsDraftStatus status) {
    return switch (status) {
      SmsDraftStatus.needsReview => _SmsInboxSegment.needsReview,
      SmsDraftStatus.unrecognized => _SmsInboxSegment.notices,
      SmsDraftStatus.approved ||
      SmsDraftStatus.dismissed =>
        _SmsInboxSegment.history,
    };
  }

  void _applyInitialInspectDraft(String? draftId, {bool fromUpdate = false}) {
    if (draftId == null || draftId == _lastHandledInspectDraftId) return;
    _lastHandledInspectDraftId = draftId;
    final targetDraft = widget.controller.state.smsDrafts
        .where((d) => d.id == draftId)
        .firstOrNull;
    if (targetDraft != null) {
      final targetSegment = _segmentForDraftStatus(targetDraft.status);
      if (fromUpdate) {
        setState(() {
          _segment = targetSegment;
          if (_isFullScreenMode && widget.startInSingleDraftReview) {
            _fullScreenReviewDraftId = draftId;
            _openedReviewFromInbox = false;
            _showFullScreenRawSms = false;
            _confirmDuplicateInFullScreen = false;
          }
        });
      } else {
        _segment = targetSegment;
        if (_isFullScreenMode && widget.startInSingleDraftReview) {
          _fullScreenReviewDraftId = draftId;
          _openedReviewFromInbox = false;
          _showFullScreenRawSms = false;
          _confirmDuplicateInFullScreen = false;
        }
      }
    } else if (fromUpdate) {
      setState(() {
        if (_isFullScreenMode && widget.startInSingleDraftReview) {
          _fullScreenReviewDraftId = draftId;
          _openedReviewFromInbox = false;
        }
      });
    } else {
      if (_isFullScreenMode && widget.startInSingleDraftReview) {
        _fullScreenReviewDraftId = draftId;
        _openedReviewFromInbox = false;
      }
    }
    if (_isFullScreenMode && widget.startInSingleDraftReview) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isDraftDetailOpen) {
        unawaited(_openDraftDetail(context, draftId));
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _segment = _SmsInboxSegment.needsReview;
    _applyInitialInspectDraft(widget.initialInspectDraftId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(widget.controller.refreshSmsInboxStatus());
      }
    });
  }

  @override
  void didUpdateWidget(covariant FinanceSmsDraftsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialInspectDraftId != oldWidget.initialInspectDraftId) {
      _applyInitialInspectDraft(
        widget.initialInspectDraftId,
        fromUpdate: true,
      );
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<DebtModel> _eligibleSettlementDebts(
    FinanceModuleState state, {
    required DebtType debtType,
  }) {
    final activeDebts = state.debts
        .where(
          (d) =>
              d.status == DebtStatus.active &&
              d.outstandingCents > 0 &&
              d.debtType == debtType &&
              DoubleEntryEngine.isEtb(d.currencyCode),
        )
        .toList(growable: false);
    if (activeDebts.isEmpty) return const [];
    final hasLedgerIndex =
        state.journalEntries.isNotEmpty && state.postings.isNotEmpty;
    if (!hasLedgerIndex) return activeDebts;
    final entryClassifications = DoubleEntryEngine.classifyAllEntries(
      entries: state.journalEntries,
      postings: state.postings,
      accounts: state.accounts,
    );
    return activeDebts
        .where((d) =>
            entryClassifications[d.originEntryId]?.isEligibleEtb ?? false)
        .toList(growable: false);
  }

  String _debtPartyLabel(
    DebtModel debt,
    List<PartyModel> parties,
  ) {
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

  String _formatDebtOptionLabel(
    DebtModel debt,
    List<PartyModel> parties,
  ) {
    final parts = <String>[
      _debtPartyLabel(debt, parties),
      if (debt.description != null && debt.description!.trim().isNotEmpty)
        debt.description!.trim(),
      'Remaining ${FinanceUiFormatters.formatEtbCents(debt.outstandingCents)}',
    ];
    return parts.join(' · ');
  }

  _DraftEditState _buildEffectiveDraftValues(
    FinanceSmsDraftModel draft, {
    required List<AccountModel> allAccounts,
    required List<AccountModel> spendableAccounts,
    required List<AccountModel> transferableAccounts,
    required List<TransactionCategoryModel> categories,
    List<PartyModel>? parties,
    List<DebtModel>? debts,
  }) {
    final state = widget.controller.state;
    final activeParties = (parties ?? state.parties)
        .where((p) => !p.isArchived)
        .toList(growable: false);
    final rawClassification = draft.effectiveClassification;
    final SmsApprovalClassification? finalClassification = rawClassification !=
                SmsApprovalClassification.unknown &&
            rawClassification.isAllowedForDirection(draft.direction)
        ? rawClassification
        : (draft.suggestedType == SmsSuggestedTransactionType.expense ||
                draft.suggestedType == SmsSuggestedTransactionType.income ||
                draft.suggestedType == SmsSuggestedTransactionType.transfer)
            ? SmsApprovalClassification.fromSuggestedType(draft.suggestedType)
            : null;
    final SmsSuggestedTransactionType? finalType =
        finalClassification?.baseSuggestedType;

    final pool = finalClassification == SmsApprovalClassification.transfer
        ? transferableAccounts
        : spendableAccounts;
    final safeAcc =
        FinanceReconciliationHelper.resolveSafeDraftAccountSelection(
      draft,
      pool,
    );

    final String? safeDest;
    if (finalClassification == SmsApprovalClassification.transfer) {
      safeDest =
          FinanceReconciliationHelper.resolveSafeTransferDestinationSelection(
        draft: draft,
        sourceAccountId: safeAcc,
        accounts: allAccounts,
        transferableAccounts: transferableAccounts,
      );
    } else if (draft.reviewedDestinationAccountId != null &&
        transferableAccounts
            .any((a) => a.id == draft.reviewedDestinationAccountId)) {
      safeDest = draft.reviewedDestinationAccountId;
    } else {
      safeDest = null;
    }

    final catType =
        finalType == SmsSuggestedTransactionType.income ? 'income' : 'expense';
    final catPool = categories
        .where((c) => !c.isArchived && c.type == catType)
        .toList(growable: false);
    final safeCat = draft.suggestedCategoryId != null &&
            catPool.any((c) => c.id == draft.suggestedCategoryId)
        ? draft.suggestedCategoryId
        : (catPool.isNotEmpty
            ? catPool.first.id
            : (catType == 'income' ? 'cat-other-inc' : 'cat-other-exp'));

    final feeCategoryItems = FinanceUiFormatters.buildFeeCategoryDropdownItems(
      categories,
      preserveCategoryId: draft.reviewedFeeCategoryId,
    );
    final safeFeeCat = (draft.reviewedFeeCategoryId != null &&
            feeCategoryItems.any((i) => i.value == draft.reviewedFeeCategoryId))
        ? draft.reviewedFeeCategoryId!
        : SystemControlAccounts.feeCategoryId;

    // Never silently auto-assign a party or debt from SMS counterparty text.
    final safePartyId = draft.reviewedPartyId != null &&
            activeParties.any((p) => p.id == draft.reviewedPartyId)
        ? draft.reviewedPartyId
        : null;
    final parsedDueDate = draft.reviewedDueDate != null &&
            draft.reviewedDueDate!.trim().isNotEmpty
        ? CalendarDate.tryParse(draft.reviewedDueDate!.trim())?.toIsoString()
        : null;

    final eligibleSettlementPool = switch (finalClassification) {
      SmsApprovalClassification.repayDebt => debts != null
          ? debts
              .where(
                (d) =>
                    d.status == DebtStatus.active &&
                    d.outstandingCents > 0 &&
                    d.debtType == DebtType.payable &&
                    DoubleEntryEngine.isEtb(d.currencyCode),
              )
              .toList(growable: false)
          : _eligibleSettlementDebts(state, debtType: DebtType.payable),
      SmsApprovalClassification.collectRepayment => debts != null
          ? debts
              .where(
                (d) =>
                    d.status == DebtStatus.active &&
                    d.outstandingCents > 0 &&
                    d.debtType == DebtType.receivable &&
                    DoubleEntryEngine.isEtb(d.currencyCode),
              )
              .toList(growable: false)
          : _eligibleSettlementDebts(state, debtType: DebtType.receivable),
      _ => const <DebtModel>[],
    };
    final safeDebtId = draft.reviewedDebtId != null &&
            eligibleSettlementPool.any((d) => d.id == draft.reviewedDebtId)
        ? draft.reviewedDebtId
        : null;

    final parsedSavedDate = draft.reviewedOccurrenceDateIso != null
        ? SharedDateFormatter.tryParseFlexibleToCalendarDate(
            draft.reviewedOccurrenceDateIso!,
          )
        : null;

    final effectiveFeeCents = draft.effectiveFeeCents;
    final isCreditFeeOutside =
        finalClassification == SmsApprovalClassification.borrow ||
            finalClassification == SmsApprovalClassification.collectRepayment;
    final feeIncludedInSmsAmount = isCreditFeeOutside
        ? false
        : FinanceSmsParsers.shouldInitialFeeIncludedInSmsAmount(draft);
    final isManualFeeOnNoFeeDebit = !isCreditFeeOutside &&
        finalClassification != SmsApprovalClassification.income &&
        effectiveFeeCents > 0 &&
        draft.totalFeesCents == 0 &&
        draft.reviewedPrincipalCents == null;
    final feeModeExplicitlyChosen = !isManualFeeOnNoFeeDebit;
    final savedSplits =
        finalClassification == SmsApprovalClassification.expense &&
                draft.reviewedSplitAllocations != null &&
                draft.reviewedSplitAllocations!.isNotEmpty
            ? FinanceSmsParsers.ensureDefaultSplitFeeAssignment(
                draft.reviewedSplitAllocations!,
                effectiveFeeCents,
              )
            : null;
    final targetTotalOnLoad = draft.effectivePrincipalCents + effectiveFeeCents;
    final savedTotal =
        savedSplits?.fold<int>(0, (sum, s) => sum + s.amountCents) ?? 0;

    return _DraftEditState(
      finalClassification: finalClassification,
      finalType: finalType,
      accountId: safeAcc,
      destinationAccountId: safeDest,
      categoryId: safeCat,
      partyId: safePartyId,
      dueDate: parsedDueDate,
      debtId: safeDebtId,
      feeInput:
          effectiveFeeCents > 0 ? _formatCentsForInput(effectiveFeeCents) : '',
      feeIncludedInSmsAmount: feeIncludedInSmsAmount,
      feeModeExplicitlyChosen: feeModeExplicitlyChosen,
      principalInput: draft.effectivePrincipalCents > 0
          ? _formatCentsForInput(draft.effectivePrincipalCents)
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
          savedTotal != targetTotalOnLoad,
    );
  }

  _DraftEditState _syncSplitWithDraftAmounts(
    FinanceSmsDraftModel draft,
    _DraftEditState nextState,
  ) {
    if (!nextState.isSplitActive ||
        nextState.splitAllocations == null ||
        nextState.splitAllocations!.isEmpty) {
      return nextState;
    }
    final resolved = _resolveEditFeeAndPrincipal(draft, nextState);
    if (!resolved.valid) return nextState;
    var synced = FinanceSmsParsers.ensureDefaultSplitFeeAssignment(
      nextState.splitAllocations!,
      resolved.feeCents,
    );
    if (!nextState.finalPortionManualOverride && synced.length >= 2) {
      final lastIdx = synced.length - 1;
      var othersSum = 0;
      for (var i = 0; i < lastIdx; i++) {
        othersSum += synced[i].amountCents < 0 ? 0 : synced[i].amountCents;
      }
      final rem = resolved.totalOutflowCents - othersSum;
      final clampedRem = rem < 0 ? 0 : rem;
      if (synced[lastIdx].amountCents != clampedRem) {
        synced = [
          for (var i = 0; i < synced.length; i++)
            i == lastIdx
                ? synced[i].copyWith(amountCents: clampedRem)
                : synced[i],
        ];
      }
    }
    return nextState.copyWith(splitAllocations: synced);
  }

  ({
    bool valid,
    String? error,
    int principalCents,
    int feeCents,
    int totalOutflowCents,
    bool differsFromSmsTotal,
    int smsTotalCents,
  }) _resolveEditFeeAndPrincipal(
    FinanceSmsDraftModel draft,
    _DraftEditState state,
  ) {
    final classification = state.effectiveClassification;
    final smsTotalCents = FinanceSmsParsers.resolveFeeIncludedBaseCents(draft);
    final int? manualPrincipal;
    if (state.principalManuallyEdited) {
      final rawPrincipal = state.principalInput.trim();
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
        error: p <= 0 ? 'Draft amount must be greater than zero ETB.' : null,
        principalCents: p,
        feeCents: 0,
        totalOutflowCents: p,
        differsFromSmsTotal: p != smsTotalCents,
        smsTotalCents: smsTotalCents,
      );
    }
    final rawFee = state.feeInput.trim();
    final parsedFee =
        rawFee.isEmpty ? 0 : FinanceSmsParsers.parseSmsAmountToCents(rawFee);
    if (parsedFee == null || parsedFee < 0) {
      return (
        valid: false,
        error: 'Enter a valid non-negative transfer fee in ETB.',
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
        error: p <= 0 ? 'Draft amount must be greater than zero ETB.' : null,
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
      feeIncludedInSmsAmount: state.feeIncludedInSmsAmount,
      feeModeExplicitlyChosen: state.feeModeExplicitlyChosen,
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

  _DraftEditState _effectiveValuesFor(
    FinanceSmsDraftModel draft, {
    required List<AccountModel> allAccounts,
    required List<AccountModel> spendableAccounts,
    required List<AccountModel> transferableAccounts,
    required List<TransactionCategoryModel> categories,
  }) {
    if (_editingDraftId == draft.id && _workingEdit != null) {
      return _workingEdit!;
    }
    return _buildEffectiveDraftValues(
      draft,
      allAccounts: allAccounts,
      spendableAccounts: spendableAccounts,
      transferableAccounts: transferableAccounts,
      categories: categories,
    );
  }

  void _openEditor(
    FinanceSmsDraftModel draft, {
    required List<AccountModel> allAccounts,
    required List<AccountModel> spendableAccounts,
    required List<AccountModel> transferableAccounts,
    required List<TransactionCategoryModel> categories,
  }) {
    setState(() {
      _confirmDuplicateDraftId = null;
      _draftErrors.remove(draft.id);
      _editingDraftId = draft.id;
      _editSessionNonce++;
      _principalSyncNonce = 0;
      _selectedSplitIndex = 0;
      _workingEdit = _buildEffectiveDraftValues(
        draft,
        allAccounts: allAccounts,
        spendableAccounts: spendableAccounts,
        transferableAccounts: transferableAccounts,
        categories: categories,
      );
    });
  }

  void _cancelEditor() {
    setState(() {
      _editingDraftId = null;
      _workingEdit = null;
      _selectedSplitIndex = 0;
    });
  }

  static String _formatCentsForInput(int cents) {
    final safe = cents < 0 ? 0 : cents;
    return '${safe ~/ 100}.${(safe % 100).toString().padLeft(2, '0')}';
  }

  Widget _buildConfiguredSplitPortionsContent(
    BuildContext context, {
    required FinanceSmsDraftModel draft,
    required FinanceModuleState state,
  }) {
    final splits = draft.reviewedSplitAllocations ?? const [];
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final splitSumCents = splits.fold<int>(0, (sum, s) => sum + s.amountCents);
    final targetTotalCents = draft.effectiveTotalOutflowCents;
    final sumMatchesTarget = splitSumCents == targetTotalCents;

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final stackAmount = constraints.maxWidth < 300 || textScale >= 1.5;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < splits.length; i++) ...[
              if (i > 0)
                Divider(
                  height: SharedDesignTokens.spacingCompact,
                  color: semantic.divider,
                ),
              Builder(
                builder: (context) {
                  final split = splits[i];
                  final typeLabel = switch (split.type) {
                    SmsSplitAllocationType.personalExpense =>
                      'Personal expense',
                    SmsSplitAllocationType.receivable => 'Receivable',
                    SmsSplitAllocationType.transfer => 'Transfer',
                  };
                  final detailLabel = switch (split.type) {
                    SmsSplitAllocationType.personalExpense => state.categories
                            .where((c) => c.id == split.categoryId)
                            .firstOrNull
                            ?.name ??
                        'Uncategorized',
                    SmsSplitAllocationType.receivable => state.parties
                            .where((p) => p.id == split.partyId)
                            .firstOrNull
                            ?.name ??
                        'Select person',
                    SmsSplitAllocationType.transfer => _accountNameById(
                        state.accounts,
                        split.destinationAccountId,
                        'Select destination',
                      ),
                  };
                  final obligationNote =
                      split.type == SmsSplitAllocationType.receivable
                          ? 'Creates receivable'
                          : null;
                  final title = (split.description ?? '').trim().isNotEmpty
                      ? split.description!.trim()
                      : typeLabel;
                  final showFeeNote = split.feeAssigned &&
                      draft.effectiveFeeCents > 0 &&
                      split.type != SmsSplitAllocationType.receivable;
                  final amountText = Text(
                    FinanceUiFormatters.formatEtbCents(split.amountCents),
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: semantic.labelPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  );
                  final infoColumn = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: semantic.labelPrimary,
                        ),
                      ),
                      Text(
                        obligationNote != null
                            ? '$typeLabel · $detailLabel · $obligationNote'
                            : '$typeLabel · $detailLabel',
                        style: textTheme.bodySmall?.copyWith(
                          color: semantic.labelSecondary,
                        ),
                      ),
                      if (split.dueDate != null &&
                          split.dueDate!.trim().isNotEmpty)
                        Text(
                          'Due: ${split.dueDate!.trim()}',
                          style: textTheme.labelSmall?.copyWith(
                            color: semantic.textMuted,
                          ),
                        ),
                      if (showFeeNote)
                        Text(
                          'Includes your bank fee (${FinanceUiFormatters.formatEtbCents(draft.effectiveFeeCents)})',
                          style: textTheme.labelSmall?.copyWith(
                            color: semantic.textMuted,
                          ),
                        ),
                      if (stackAmount) ...[
                        const SizedBox(height: SharedDesignTokens.spacingXxs),
                        amountText,
                      ],
                    ],
                  );
                  if (stackAmount) {
                    return infoColumn;
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: infoColumn),
                      const SizedBox(width: SharedDesignTokens.spacingSm),
                      amountText,
                    ],
                  );
                },
              ),
            ],
            Divider(
              height: SharedDesignTokens.spacingCompact,
              color: semantic.divider,
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: SharedDesignTokens.spacingSm,
              runSpacing: SharedDesignTokens.spacingXxs,
              children: [
                Text(
                  'Split total · ${FinanceUiFormatters.formatEtbCents(splitSumCents)}',
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: sumMatchesTarget
                        ? semantic.labelPrimary
                        : semantic.warning,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  sumMatchesTarget
                      ? 'Matches SMS total (${FinanceUiFormatters.formatEtbCents(targetTotalCents)})'
                      : 'SMS total: ${FinanceUiFormatters.formatEtbCents(targetTotalCents)}',
                  style: textTheme.labelSmall?.copyWith(
                    color: sumMatchesTarget
                        ? semantic.labelSecondary
                        : semantic.warning,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  String _approvalEffectSummary({
    required FinanceSmsDraftModel draft,
    required UnifiedSmsDraftViewModel vm,
    required String accountLabel,
  }) {
    if (draft.reviewedSplitAllocations != null &&
        draft.reviewedSplitAllocations!.isNotEmpty) {
      return 'Creates ${draft.reviewedSplitAllocations!.length} linked transactions from this SMS';
    }
    return switch (vm.effectiveClassification) {
      SmsApprovalClassification.expense => vm.primaryAccountName != null
          ? 'Records expense from ${vm.primaryAccountName}'
          : 'Records expense from selected account',
      SmsApprovalClassification.income => vm.primaryAccountName != null
          ? 'Records income into ${vm.primaryAccountName}'
          : 'Records income into selected account',
      SmsApprovalClassification.transfer => vm.accountsDisplayLabel != null
          ? 'Moves funds: ${vm.accountsDisplayLabel}'
          : 'Moves funds between two accounts',
      SmsApprovalClassification.lend =>
        'Records receivable in People & Balances (fees excluded)',
      SmsApprovalClassification.borrow =>
        'Records payable in People & Balances (fees excluded)',
      SmsApprovalClassification.repayDebt =>
        'Reduces selected payable in People & Balances',
      SmsApprovalClassification.collectRepayment =>
        'Reduces selected receivable in People & Balances',
      SmsApprovalClassification.unknown =>
        'Choose type & account before approving ($accountLabel)',
    };
  }

  (String, DaywellStatusTone) _statusBadgeMeta(SmsDraftStatus status) {
    return switch (status) {
      SmsDraftStatus.needsReview => (
          'Pending · Not in balances',
          DaywellStatusTone.warning
        ),
      SmsDraftStatus.approved => ('Approved', DaywellStatusTone.success),
      SmsDraftStatus.dismissed => (
          'Ignored · Not in balances',
          DaywellStatusTone.info
        ),
      SmsDraftStatus.unrecognized => (
          'Notice · Not in balances',
          DaywellStatusTone.info
        ),
    };
  }

  Color _draftAmountColor(
    DaywellSemanticColors semantic,
    UnifiedSmsDraftViewModel vm,
  ) {
    if (vm.lifecycleStatus == UnifiedSmsDraftLifecycleStatus.dismissed) {
      return semantic.textMuted;
    }
    if (vm.isNonLedgerNotice ||
        vm.lifecycleStatus == UnifiedSmsDraftLifecycleStatus.notice) {
      return semantic.info;
    }
    return switch (vm.direction) {
      UnifiedFinancialDirection.inflow => semantic.income,
      UnifiedFinancialDirection.outflow => semantic.expense,
      UnifiedFinancialDirection.internalTransfer => semantic.transfer,
      UnifiedFinancialDirection.nonCash => semantic.textPrimary,
    };
  }

  Color _draftBorderColor(
    DaywellSemanticColors semantic,
    SmsDraftStatus status,
  ) {
    return switch (status) {
      SmsDraftStatus.needsReview => semantic.warning.withValues(alpha: 0.45),
      SmsDraftStatus.unrecognized => semantic.info.withValues(alpha: 0.45),
      SmsDraftStatus.approved || SmsDraftStatus.dismissed => semantic.divider,
    };
  }

  (String, DaywellStatusTone) _severityBadgeMeta(
    SmsDraftReviewSeverity severity,
  ) {
    return switch (severity) {
      SmsDraftReviewSeverity.actionRequired => (
          'Needs attention',
          DaywellStatusTone.warning,
        ),
      SmsDraftReviewSeverity.duplicateOrPair => (
          'Possible duplicate',
          DaywellStatusTone.warning,
        ),
      SmsDraftReviewSeverity.warning => (
          'Check total',
          DaywellStatusTone.warning,
        ),
      SmsDraftReviewSeverity.info => ('Est. date', DaywellStatusTone.info),
      SmsDraftReviewSeverity.ready => ('Ready', DaywellStatusTone.success),
    };
  }

  String _accountNameById(
    List<AccountModel> accounts,
    String? accountId,
    String fallback,
  ) {
    if (accountId == null) return fallback;
    return accounts.where((a) => a.id == accountId).firstOrNull?.name ??
        fallback;
  }

  String? _resolveNextTransferDestination({
    required FinanceSmsDraftModel draft,
    required String? nextSourceAccountId,
    required String? currentDestinationAccountId,
    required List<AccountModel> allAccounts,
    required List<AccountModel> transferableAccounts,
  }) {
    final nextDest =
        FinanceReconciliationHelper.resolveTransferDestinationOnSourceChange(
      draft: draft,
      nextSourceAccountId: nextSourceAccountId,
      currentDestinationAccountId: currentDestinationAccountId,
      accounts: allAccounts,
      transferableAccounts: transferableAccounts,
    );
    return nextDest;
  }

  String _warningBannerTitleFor(SmsDraftReviewIssueSummary issues) {
    if (issues.isMatchedApprovedTransferCounterpart) {
      return 'Already recorded by an approved transfer';
    }
    return switch (issues.severity) {
      SmsDraftReviewSeverity.duplicateOrPair =>
        'Possible duplicate or matching alert',
      SmsDraftReviewSeverity.info => 'Note',
      _ => 'Needs your input before approving',
    };
  }

  Future<bool> _persistLocalDraftEdits(
    FinanceSmsDraftModel draft,
    _DraftEditState values,
  ) async {
    final selectedClass = values.effectiveClassification;
    if (selectedClass != SmsApprovalClassification.unknown &&
        !selectedClass.isAllowedForDirection(draft.direction)) {
      setState(() {
        _draftErrors[draft.id] =
            'Classification "${_stage3b4aChoiceLabel(selectedClass)}" is not valid for a ${draft.direction.dbValue} SMS.';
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
          _draftErrors[draft.id] =
              'Enter a valid due date in YYYY-MM-DD format.';
        });
        return false;
      }
      parsedDueIso = parsedDue.toIsoString();
    }

    final resolvedAmounts = _resolveEditFeeAndPrincipal(draft, values);
    if (!resolvedAmounts.valid) {
      setState(() {
        _draftErrors[draft.id] =
            resolvedAmounts.error ?? 'Enter a valid transfer fee amount.';
      });
      return false;
    }
    final feesCents = resolvedAmounts.feeCents;
    final cleanDesc = values.description.trim().isEmpty
        ? FinanceSmsParsers.buildDefaultDraftDescription(draft)
        : values.description.trim();
    final cleanPayee = values.payee.trim();
    final includePayee = !isTransfer && !isDebt && cleanPayee.isNotEmpty;
    final clearDest = values.destinationAccountId == null ||
        values.destinationAccountId!.trim().isEmpty;
    final clearPayee = isTransfer || isDebt || cleanPayee.isEmpty;
    final clearCategory = isTransfer ||
        isDebt ||
        values.categoryId == null ||
        values.categoryId!.trim().isEmpty;
    final cleanPartyId = values.partyId?.trim();
    final keepParty =
        isNewDebt && cleanPartyId != null && cleanPartyId.isNotEmpty;
    final cleanDebtId = values.debtId?.trim();
    final keepDebt =
        isSettlement && cleanDebtId != null && cleanDebtId.isNotEmpty;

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
      suggestedAccountId: values.accountId,
      clearSuggestedAccountId:
          values.accountId == null || values.accountId!.trim().isEmpty,
      suggestedCategoryId: (isTransfer || isDebt) ? null : values.categoryId,
      clearSuggestedCategoryId: clearCategory,
      reviewedDestinationAccountId: values.destinationAccountId,
      clearReviewedDestinationAccountId: clearDest,
      reviewedFeeCategoryId: feesCents > 0 ? values.feeCategoryId : null,
      clearReviewedFeeCategoryId: feesCents <= 0,
      reviewedPrincipalCents:
          resolvedAmounts.principalCents != draft.principalCents
              ? resolvedAmounts.principalCents
              : null,
      clearReviewedPrincipalCents:
          resolvedAmounts.principalCents == draft.principalCents,
      reviewedFeeCents:
          (feesCents != draft.totalFeesCents || draft.hasAmountMismatch)
              ? feesCents
              : null,
      clearReviewedFeeCents:
          feesCents == draft.totalFeesCents && !draft.hasAmountMismatch,
      reviewedOccurrenceDateIso: values.occurrenceDate.toIsoString(),
      reviewedDescription: cleanDesc,
      reviewedPayee: includePayee ? cleanPayee : null,
      clearReviewedPayee: clearPayee,
      reviewedSplitAllocations:
          selectedClass == SmsApprovalClassification.expense &&
                  values.isSplitActive
              ? values.splitAllocations
              : null,
      clearReviewedSplitAllocations:
          selectedClass != SmsApprovalClassification.expense ||
              !values.isSplitActive ||
              (values.splitAllocations?.isEmpty ?? true),
    );
    if (!mounted) return false;
    if (updated == null) {
      setState(() {
        _draftErrors[draft.id] =
            widget.controller.state.errorMessage ?? 'Could not save edits.';
      });
      return false;
    }
    return true;
  }

  Future<void> _executeApprove(
    FinanceSmsDraftModel draft,
    _DraftEditState values, {
    FinanceSmsDraftModel? counterpart,
    bool saveEditsFirst = false,
    bool duplicateConfirmed = false,
  }) async {
    final selectedClass = values.effectiveClassification;
    if (selectedClass == SmsApprovalClassification.unknown ||
        !selectedClass.isAllowedForDirection(draft.direction)) {
      setState(() {
        _draftErrors[draft.id] = switch (draft.direction) {
          SmsDirection.outgoing =>
            'Choose Ordinary expense, Transfer, Lend money, or Pay back debt before approving.',
          SmsDirection.incoming =>
            'Choose Ordinary income, Transfer, Borrow money, or Collect repayment before approving.',
          SmsDirection.uncertain =>
            'Choose an allowed classification before approving.',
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
      setState(() {
        _draftErrors[draft.id] = 'Select an account before approving.';
      });
      return;
    }
    if (isTransfer &&
        (values.destinationAccountId == null ||
            values.destinationAccountId!.trim().isEmpty ||
            values.destinationAccountId == values.accountId)) {
      setState(() {
        _draftErrors[draft.id] =
            'Select a different destination account for this transfer.';
      });
      return;
    }

    final liveState = widget.controller.state;
    String? cleanPartyId;
    String? partyDisplayName;
    String? parsedDueIso;
    if (isNewDebt) {
      final candidatePartyId = values.partyId?.trim() ?? '';
      final matchedParty = candidatePartyId.isEmpty
          ? null
          : liveState.parties
              .where((p) => p.id == candidatePartyId && !p.isArchived)
              .firstOrNull;
      if (matchedParty == null) {
        setState(() {
          _draftErrors[draft.id] = selectedClass ==
                  SmsApprovalClassification.lend
              ? 'Select or create the person receiving the money before approving.'
              : 'Select or create the person or organization you borrowed from before approving.';
        });
        return;
      }
      cleanPartyId = matchedParty.id;
      partyDisplayName = matchedParty.name;
      final cleanDue = values.dueDate?.trim() ?? '';
      if (cleanDue.isNotEmpty) {
        final parsedDue = CalendarDate.tryParse(cleanDue);
        if (parsedDue == null) {
          setState(() {
            _draftErrors[draft.id] =
                'Enter a valid due date in YYYY-MM-DD format.';
          });
          return;
        }
        parsedDueIso = parsedDue.toIsoString();
      }
    }

    final resolvedAmounts = _resolveEditFeeAndPrincipal(draft, values);
    if (!resolvedAmounts.valid) {
      setState(() {
        _draftErrors[draft.id] =
            resolvedAmounts.error ?? 'Enter a valid transfer fee amount.';
      });
      return;
    }

    String? cleanDebtId;
    String? settlementDebtPartyLabel;
    if (isSettlement) {
      final expectedType = selectedClass == SmsApprovalClassification.repayDebt
          ? DebtType.payable
          : DebtType.receivable;
      final eligiblePool = _eligibleSettlementDebts(
        liveState,
        debtType: expectedType,
      );
      final candidateDebtId = values.debtId?.trim() ?? '';
      final matchedDebt = candidateDebtId.isEmpty
          ? null
          : eligiblePool.where((d) => d.id == candidateDebtId).firstOrNull;
      if (matchedDebt == null) {
        setState(() {
          _draftErrors[draft.id] = selectedClass ==
                  SmsApprovalClassification.repayDebt
              ? 'Select the outstanding payable debt you are repaying before approving.'
              : 'Select the outstanding receivable debt you are collecting before approving.';
        });
        return;
      }
      if (resolvedAmounts.principalCents > matchedDebt.outstandingCents) {
        setState(() {
          _draftErrors[draft.id] =
              'Settlement amount (${FinanceUiFormatters.formatEtbCents(resolvedAmounts.principalCents)}) exceeds remaining debt balance (${FinanceUiFormatters.formatEtbCents(matchedDebt.outstandingCents)}). Resolve before approving.';
        });
        return;
      }
      cleanDebtId = matchedDebt.id;
      settlementDebtPartyLabel =
          _debtPartyLabel(matchedDebt, liveState.parties);
    }

    final activeSplit = selectedClass == SmsApprovalClassification.expense &&
            values.splitAllocations != null &&
            values.splitAllocations!.isNotEmpty
        ? FinanceSmsParsers.ensureDefaultSplitFeeAssignment(
            values.splitAllocations!,
            resolvedAmounts.feeCents,
          )
        : null;
    if (activeSplit != null) {
      final splitCheck = FinanceSmsParsers.validateSmsSplitAllocations(
        originalCents: resolvedAmounts.totalOutflowCents,
        feeCents: resolvedAmounts.feeCents,
        allocations: activeSplit,
        sourceAccountId: values.accountId,
        accounts: liveState.accounts,
        categories: liveState.categories,
        parties: liveState.parties,
      );
      if (!splitCheck.isValid) {
        setState(() {
          _draftErrors[draft.id] = splitCheck.errors.first;
        });
        return;
      }
    }

    final matchedApproved = isDebt
        ? null
        : FinanceReconciliationHelper.findMatchedApprovedTransferCounterpart(
            draft: draft.copyWith(
              reviewedClassification: selectedClass,
              reviewedPrincipalCents: resolvedAmounts.principalCents,
              reviewedFeeCents: resolvedAmounts.feeCents,
            ),
            allDrafts: liveState.smsDrafts,
            accounts: liveState.accounts,
            entries: liveState.journalEntries,
            postings: liveState.postings,
            selectedAccountId: values.accountId,
          );
    if (matchedApproved != null) {
      setState(() {
        _draftErrors[draft.id] =
            'Already recorded by approved ${matchedApproved.approvedDraft.provider.displayName} transfer (${matchedApproved.approvedEntryId}). Ignore this alert instead of creating a duplicate.';
      });
      return;
    }

    final isConfirmedPendingPairTransfer = counterpart != null &&
        selectedClass == SmsApprovalClassification.transfer;
    if (!duplicateConfirmed && !isConfirmedPendingPairTransfer) {
      final issueCheck = FinanceReconciliationHelper.classifyDraftIssues(
        draft: draft,
        allDrafts: liveState.smsDrafts,
        selectedType: selectedType,
        selectedClassification: selectedClass,
        selectedAccountId: values.accountId,
        selectedDestinationAccountId: values.destinationAccountId,
        selectedPartyId: cleanPartyId,
        selectedDebtId: cleanDebtId,
        selectedPrincipalCentsOverride: resolvedAmounts.principalCents,
        accounts: liveState.accounts,
        parties: liveState.parties,
        debts: liveState.debts,
        entries: liveState.journalEntries,
        postings: liveState.postings,
        nowUtc: DateTime.now().toUtc(),
      );
      if (issueCheck.severity == SmsDraftReviewSeverity.duplicateOrPair) {
        final pairMessage = issueCheck.possiblePair != null
            ? 'This alert may match ${issueCheck.possiblePair!.provider.displayName} alert (${issueCheck.possiblePair!.transactionReference ?? issueCheck.possiblePair!.id}). Approving separately can create a duplicate transaction.'
            : 'This alert looks like a possible duplicate or matching transfer. Approve anyway?';
        final confirmed = await showFinanceDialog<bool>(
          context: context,
          builder: (dialogCtx) => AlertDialog(
            title: const Text('Possible duplicate or match'),
            content: Text(pairMessage),
            actions: [
              DaywellButton(
                label: 'Cancel',
                variant: DaywellButtonVariant.text,
                size: DaywellButtonSize.compact,
                onPressed: () => Navigator.of(dialogCtx).pop(false),
              ),
              DaywellButton(
                label: 'Ignore Instead',
                variant: DaywellButtonVariant.outlined,
                size: DaywellButtonSize.compact,
                onPressed: () {
                  Navigator.of(dialogCtx).pop(false);
                  _ignoreDraft(draft);
                },
              ),
              DaywellButton(
                label: 'Confirm Approve',
                variant: DaywellButtonVariant.primary,
                size: DaywellButtonSize.compact,
                onPressed: () => Navigator.of(dialogCtx).pop(true),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
    }

    setState(() {
      _isBusy = true;
      _draftErrors.remove(draft.id);
    });

    if (saveEditsFirst) {
      final savedOk = await _persistLocalDraftEdits(draft, values);
      if (!savedOk) {
        if (mounted) setState(() => _isBusy = false);
        return;
      }
    }

    final feesCents = resolvedAmounts.feeCents;
    final cleanDesc = values.description.trim().isEmpty
        ? FinanceSmsParsers.buildDefaultDraftDescription(draft)
        : values.description.trim();
    final entry = await widget.controller.approveSmsDraft(
      draftId: draft.id,
      finalType: selectedType,
      finalClassification: selectedClass,
      accountId: values.accountId!,
      destinationAccountId: isTransfer ? values.destinationAccountId : null,
      partyId: isNewDebt ? cleanPartyId : null,
      dueDate: isNewDebt ? parsedDueIso : null,
      debtId: isSettlement ? cleanDebtId : null,
      categoryId: (isTransfer || isDebt) ? null : values.categoryId,
      feeCategoryId: feesCents > 0 ? values.feeCategoryId : null,
      occurrenceDate: values.occurrenceDate,
      description: cleanDesc,
      payee: !isTransfer && !isDebt && values.payee.trim().isNotEmpty
          ? values.payee.trim()
          : null,
      principalCentsOverride: resolvedAmounts.principalCents,
      feeCentsOverride: feesCents,
      splitAllocations: activeSplit,
    );

    if (!mounted) return;
    setState(() {
      _isBusy = false;
      if (entry == null) {
        _draftErrors[draft.id] =
            widget.controller.state.errorMessage ?? 'Failed to save SMS draft.';
        return;
      }
      _confirmDuplicateDraftId = null;
      if (_editingDraftId == draft.id) {
        _editingDraftId = null;
        _workingEdit = null;
      }
      if (counterpart != null) {
        final otherLabel = counterpart.provider.displayName;
        _actionBanner = _InSheetActionBanner(
          tone: DaywellStatusTone.success,
          message:
              'Transfer saved (${FinanceUiFormatters.formatEtbCents(resolvedAmounts.principalCents)}). Matching $otherLabel alert is still in Inbox.',
          counterpartIgnoreDraftId: counterpart.id,
          counterpartIgnoreLabel: 'Ignore $otherLabel alert',
        );
      } else if (activeSplit != null && activeSplit.length > 1) {
        _actionBanner = _InSheetActionBanner(
          tone: DaywellStatusTone.success,
          message:
              'Saved ${activeSplit.length} ${draft.provider.displayName} transactions (${FinanceUiFormatters.formatEtbCents(resolvedAmounts.totalOutflowCents)}).',
        );
      } else if (selectedClass == SmsApprovalClassification.lend) {
        _actionBanner = _InSheetActionBanner(
          tone: DaywellStatusTone.success,
          message:
              'Saved ${draft.provider.displayName} loan to ${partyDisplayName ?? 'person'} (${FinanceUiFormatters.formatEtbCents(resolvedAmounts.principalCents)}) in People & Balances.',
        );
      } else if (selectedClass == SmsApprovalClassification.borrow) {
        _actionBanner = _InSheetActionBanner(
          tone: DaywellStatusTone.success,
          message:
              'Saved ${draft.provider.displayName} borrowing from ${partyDisplayName ?? 'person'} (${FinanceUiFormatters.formatEtbCents(resolvedAmounts.principalCents)}) in People & Balances.',
        );
      } else if (selectedClass == SmsApprovalClassification.repayDebt) {
        _actionBanner = _InSheetActionBanner(
          tone: DaywellStatusTone.success,
          message:
              'Recorded ${draft.provider.displayName} debt repayment to ${settlementDebtPartyLabel ?? 'person'} (${FinanceUiFormatters.formatEtbCents(resolvedAmounts.principalCents)}) in People & Balances.',
        );
      } else if (selectedClass == SmsApprovalClassification.collectRepayment) {
        _actionBanner = _InSheetActionBanner(
          tone: DaywellStatusTone.success,
          message:
              'Recorded ${draft.provider.displayName} repayment collection from ${settlementDebtPartyLabel ?? 'person'} (${FinanceUiFormatters.formatEtbCents(resolvedAmounts.principalCents)}) in People & Balances.',
        );
      } else {
        final typeLabel = _stage3b4aChoiceLabel(selectedClass);
        _actionBanner = _InSheetActionBanner(
          tone: DaywellStatusTone.success,
          message:
              'Saved ${draft.provider.displayName} $typeLabel (${FinanceUiFormatters.formatEtbCents(resolvedAmounts.principalCents)}).',
        );
      }
    });
  }

  Future<void> _ignoreDraft(
    FinanceSmsDraftModel draft, {
    String? customMessage,
  }) async {
    setState(() => _isBusy = true);
    final dismissed = await widget.controller.dismissSmsDraft(draft.id);
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      if (dismissed == null) {
        _draftErrors[draft.id] =
            widget.controller.state.errorMessage ?? 'Could not ignore draft.';
        return;
      }
      _confirmDuplicateDraftId = null;
      if (_editingDraftId == draft.id) {
        _editingDraftId = null;
        _workingEdit = null;
      }
      _actionBanner = _InSheetActionBanner(
        tone: DaywellStatusTone.info,
        message:
            customMessage ?? 'Ignored ${draft.provider.displayName} alert.',
        undoDraftId: draft.id,
      );
    });
  }

  Future<void> _ignoreDraftPair(
    FinanceSmsDraftModel primary,
    FinanceSmsDraftModel counterpart,
  ) async {
    setState(() => _isBusy = true);
    final dismissed =
        await widget.controller.dismissSmsDrafts([primary.id, counterpart.id]);
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      if (dismissed == null || dismissed.length < 2) {
        _draftErrors[primary.id] = widget.controller.state.errorMessage ??
            'Could not ignore both transfer alerts.';
        return;
      }
      _confirmDuplicateDraftId = null;
      if (_editingDraftId == primary.id || _editingDraftId == counterpart.id) {
        _editingDraftId = null;
        _workingEdit = null;
      }
      _actionBanner = _InSheetActionBanner(
        tone: DaywellStatusTone.info,
        message: 'Ignored both transfer alerts.',
        undoDraftIds: [primary.id, counterpart.id],
      );
    });
  }

  Future<void> _restoreDraft(String draftId) => _restoreDrafts([draftId]);

  Future<void> _restoreDrafts(List<String> draftIds) async {
    if (draftIds.isEmpty) return;
    setState(() => _isBusy = true);
    final restored = draftIds.length == 1
        ? (await widget.controller.restoreSmsDraft(draftIds.first) != null
            ? [draftIds.first]
            : null)
        : (await widget.controller
            .restoreSmsDrafts(draftIds)
            ?.map((d) => d.id)
            .toList(growable: false));
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      if (restored == null) {
        _globalError =
            widget.controller.state.errorMessage ?? 'Could not restore draft.';
        return;
      }
      _actionBanner = _InSheetActionBanner(
        tone: DaywellStatusTone.success,
        message: draftIds.length > 1
            ? 'Moved both alerts back to Inbox for review.'
            : 'Moved back to Inbox for review.',
      );
    });
  }

  Future<void> _showSmsDraftContextActions(
    BuildContext context, {
    required FinanceSmsDraftModel draft,
    required List<FinanceSmsDraftModel> allDrafts,
    UnifiedApprovedSmsResolution? approvedResolution,
    bool isLinkedCounterpart = false,
    String? linkedEntryId,
  }) async {
    final List<DaywellMenuAction<String>> actions;
    final String title = draft.provider.displayName;
    final String? resolvedEntryId = isLinkedCounterpart
        ? ((linkedEntryId != null && linkedEntryId.isNotEmpty)
            ? linkedEntryId
            : null)
        : (approvedResolution?.resolvedEntryId ?? draft.approvedEntryId);

    if (isLinkedCounterpart) {
      actions = [
        if (resolvedEntryId != null && resolvedEntryId.isNotEmpty)
          const DaywellMenuAction<String>(
            value: 'view_entry',
            label: 'View transaction',
            icon: DaywellIcons.receipt,
          ),
        const DaywellMenuAction<String>(
          value: 'view_sms',
          label: 'View original SMS',
          icon: DaywellIcons.sms,
        ),
      ];
    } else {
      switch (draft.status) {
        case SmsDraftStatus.needsReview:
          actions = const [
            DaywellMenuAction<String>(
              value: 'review',
              label: 'Review draft',
              icon: DaywellIcons.edit,
            ),
            DaywellMenuAction<String>(
              value: 'ignore',
              label: 'Ignore alert',
              icon: DaywellIcons.close,
              isDestructive: true,
            ),
          ];
        case SmsDraftStatus.unrecognized:
          actions = const [
            DaywellMenuAction<String>(
              value: 'review',
              label: 'View notice',
              icon: DaywellIcons.info,
            ),
            DaywellMenuAction<String>(
              value: 'ignore',
              label: 'Ignore notice',
              icon: DaywellIcons.close,
              isDestructive: true,
            ),
          ];
        case SmsDraftStatus.dismissed:
          actions = const [
            DaywellMenuAction<String>(
              value: 'review',
              label: 'View message',
              icon: DaywellIcons.sms,
            ),
            DaywellMenuAction<String>(
              value: 'restore',
              label: 'Restore to Inbox',
              icon: DaywellIcons.restore,
            ),
          ];
        case SmsDraftStatus.approved:
          actions = [
            if (resolvedEntryId != null && resolvedEntryId.isNotEmpty)
              const DaywellMenuAction<String>(
                value: 'view_entry',
                label: 'View transaction',
                icon: DaywellIcons.receipt,
              ),
            const DaywellMenuAction<String>(
              value: 'view_sms',
              label: 'View original SMS',
              icon: DaywellIcons.sms,
            ),
          ];
      }
    }

    if (actions.isEmpty) return;
    unawaited(HapticFeedback.mediumImpact());
    final selected = await showDaywellActionSheet<String>(
      context: context,
      useFinanceTheme: true,
      title: title,
      actions: actions,
    );
    if (selected == null || !mounted || !context.mounted) return;

    switch (selected) {
      case 'review':
      case 'view_sms':
        _openInboxDraft(context, draft);
      case 'ignore':
        if (draft.status == SmsDraftStatus.needsReview ||
            draft.status == SmsDraftStatus.unrecognized) {
          await _ignoreDraft(draft);
        }
      case 'restore':
        if (draft.status == SmsDraftStatus.dismissed) {
          await _restoreDraft(draft.id);
        }
      case 'view_entry':
        if (resolvedEntryId != null && resolvedEntryId.isNotEmpty) {
          await _inspectApprovedEntry(
            context,
            resolvedEntryId,
            onInspectSmsDraft: (targetDraftId) {
              if (!mounted) return;
              final target =
                  allDrafts.where((d) => d.id == targetDraftId).firstOrNull;
              if (target != null) {
                _openInboxDraft(context, target);
              }
            },
          );
        }
    }
  }

  Future<void> _showSmsPairContextActions(
    BuildContext context, {
    required MatchedPendingTransferPair pair,
    required String pairTitle,
  }) async {
    unawaited(HapticFeedback.mediumImpact());
    final selected = await showDaywellActionSheet<String>(
      context: context,
      useFinanceTheme: true,
      title: pairTitle,
      message: 'Matched transfer alerts',
      actions: const [
        DaywellMenuAction<String>(
          value: 'review',
          label: 'Review transfer',
          icon: DaywellIcons.transfer,
        ),
        DaywellMenuAction<String>(
          value: 'ignore_pair',
          label: 'Ignore both alerts',
          icon: DaywellIcons.close,
          isDestructive: true,
        ),
      ],
    );
    if (selected == null || !mounted || !context.mounted) return;
    switch (selected) {
      case 'review':
        _openInboxDraft(
          context,
          pair.primaryDraft,
          counterpartDraftId: pair.counterpartDraft.id,
        );
      case 'ignore_pair':
        await _ignoreDraftPair(pair.primaryDraft, pair.counterpartDraft);
    }
  }

  bool _hasActiveInboxFilters() =>
      _searchQuery.trim().isNotEmpty || _providerFilter != null;

  void _clearInboxFilters() {
    _searchCtrl.clear();
    setState(() {
      _searchQuery = '';
      _providerFilter = null;
      _showSearch = false;
    });
  }

  bool _matchesInboxFilters(
    FinanceSmsDraftModel draft,
    UnifiedSmsDraftViewModel? vm,
  ) {
    if (_providerFilter != null && draft.provider != _providerFilter) {
      return false;
    }
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    final formattedAmount = FinanceUiFormatters.formatEtbCents(
      draft.effectivePrincipalCents,
    ).toLowerCase();
    final fields = <String?>[
      vm?.title,
      vm?.description,
      draft.counterpartyName,
      draft.reviewedDescription,
      draft.reviewedPayee,
      draft.transactionReference,
      draft.provider.displayName,
      draft.rawSmsText,
      formattedAmount,
      vm?.accountsDisplayLabel,
      vm?.primaryAccountName,
      vm?.destinationAccountName,
    ];
    for (final value in fields) {
      if (value != null && value.toLowerCase().contains(q)) {
        return true;
      }
    }
    return false;
  }

  bool _pairMatchesInboxFilters(
    MatchedPendingTransferPair pair,
    UnifiedSmsDraftViewModel? primaryVm,
    UnifiedSmsDraftViewModel? counterpartVm,
  ) {
    return _matchesInboxFilters(pair.primaryDraft, primaryVm) ||
        _matchesInboxFilters(pair.counterpartDraft, counterpartVm);
  }

  String _shortDateForDraft(FinanceSmsDraftModel draft) {
    final parsed = draft.reviewedOccurrenceDateIso != null
        ? SharedDateFormatter.tryParseFlexibleToCalendarDate(
            draft.reviewedOccurrenceDateIso!,
          )
        : (draft.transactionDateIso != null
            ? CalendarDate.tryParse(draft.transactionDateIso!)
            : null);
    final resolved = parsed ??
        EthiopiaClock.toAddisLocalComponents(draft.receivedAtUtc).date;
    return SmsInboxRow.formatShortDateLabel(resolved);
  }

  String _inboxRowTitle(
    FinanceSmsDraftModel draft,
    UnifiedSmsDraftViewModel? vm,
  ) {
    if (draft.reviewedPayee != null && draft.reviewedPayee!.trim().isNotEmpty) {
      return draft.reviewedPayee!.trim();
    }
    if (vm != null && vm.title.trim().isNotEmpty) {
      return vm.title.trim();
    }
    if (draft.counterpartyName != null &&
        draft.counterpartyName!.trim().isNotEmpty) {
      return draft.counterpartyName!.trim();
    }
    return draft.provider.displayName;
  }

  String _formatSignedInboxAmount(
    UnifiedSmsDraftViewModel? vm,
    FinanceSmsDraftModel draft,
  ) {
    final cents = vm?.displayAmountCents ?? draft.effectivePrincipalCents;
    if (cents <= 0) return '';
    final formatted = FinanceUiFormatters.formatEtbCents(cents);
    if (vm == null) return formatted;
    return switch (vm.direction) {
      UnifiedFinancialDirection.inflow => '+$formatted',
      UnifiedFinancialDirection.outflow => '−$formatted',
      UnifiedFinancialDirection.internalTransfer ||
      UnifiedFinancialDirection.nonCash =>
        formatted,
    };
  }

  String _attentionSubtitleForDraft(
    FinanceSmsDraftModel draft,
    SmsDraftReviewIssueSummary issues,
    UnifiedSmsDraftViewModel? vm,
  ) {
    if (issues.isMatchedApprovedTransferCounterpart) {
      return 'Already recorded';
    }
    if (issues.missingAccount) return 'Select account';
    if (issues.missingDestination) return 'Select destination';
    if (issues.missingPerson) return 'Select person';
    if (issues.missingDebt) return 'Select debt';
    if (issues.debtOverpayment) return 'Exceeds remaining debt';
    if (issues.uncertainTypeOrDirection) return 'Confirm type';
    if (issues.possiblePairOrDuplicateTitle != null) {
      return 'Possible duplicate';
    }
    if (issues.amountMismatch) return 'Check total';
    if (issues.awaitingCounterpartMatch) return 'Awaiting counterpart';
    if (vm?.accountsDisplayLabel != null &&
        vm!.accountsDisplayLabel!.trim().isNotEmpty) {
      return vm.accountsDisplayLabel!.trim();
    }
    if (vm?.primaryAccountName != null &&
        vm!.primaryAccountName!.trim().isNotEmpty) {
      return vm.primaryAccountName!.trim();
    }
    return draft.provider.displayName;
  }

  String _readySubtitleForDraft(
    FinanceSmsDraftModel draft,
    UnifiedSmsDraftViewModel? vm,
  ) {
    final parts = <String>[
      if (vm?.accountsDisplayLabel != null &&
          vm!.accountsDisplayLabel!.trim().isNotEmpty)
        vm.accountsDisplayLabel!.trim()
      else if (vm?.primaryAccountName != null &&
          vm!.primaryAccountName!.trim().isNotEmpty)
        vm.primaryAccountName!.trim()
      else
        draft.provider.displayName,
      if (draft.effectiveFeeCents > 0)
        'Fee ${FinanceUiFormatters.formatEtbCents(draft.effectiveFeeCents)}',
    ];
    return parts.join(' · ');
  }

  String _providerShortLabel(SmsProvider provider) {
    return switch (provider) {
      SmsProvider.cbe => 'CBE',
      SmsProvider.telebirr => 'Telebirr',
      SmsProvider.boa => 'BOA',
      SmsProvider.unknown => 'SMS',
    };
  }

  String _pairTitle(
    MatchedPendingTransferPair pair,
    List<AccountModel> allAccounts,
  ) {
    final srcName = _accountNameById(
      allAccounts,
      pair.sourceAccountId,
      _providerShortLabel(pair.primaryDraft.provider),
    );
    final dstName = _accountNameById(
      allAccounts,
      pair.destinationAccountId,
      _providerShortLabel(pair.counterpartDraft.provider),
    );
    return '$srcName → $dstName';
  }

  String _pairSubtitle(MatchedPendingTransferPair pair) {
    final feeCents = pair.primaryDraft.effectiveFeeCents >
            pair.counterpartDraft.effectiveFeeCents
        ? pair.primaryDraft.effectiveFeeCents
        : pair.counterpartDraft.effectiveFeeCents;
    if (feeCents > 0) {
      return '2 alerts · Fee ${FinanceUiFormatters.formatEtbCents(feeCents)}';
    }
    return '2 alerts';
  }

  String _linkedCounterpartSubtitle(
    FinanceSmsDraftModel draft,
    MatchedApprovedTransferCounterpart linked,
    List<AccountModel> allAccounts,
  ) {
    final ref = linked.approvedDraft.transactionReference?.trim() ??
        draft.transactionReference?.trim();
    if (ref != null && ref.isNotEmpty) {
      return 'Already recorded · $ref';
    }
    final srcName = _accountNameById(allAccounts, linked.sourceAccountId, '');
    final dstName =
        _accountNameById(allAccounts, linked.destinationAccountId, '');
    if (srcName.isNotEmpty && dstName.isNotEmpty) {
      return 'Already recorded · $srcName → $dstName';
    }
    return 'Already recorded';
  }

  Future<void> _openImportAndScanSheet(BuildContext context) {
    return showSmsImportAndScanSheet(
      context: context,
      controller: widget.controller,
      onImportedNeedsReview: () {
        if (mounted) {
          setState(() => _segment = _SmsInboxSegment.needsReview);
        }
      },
      onImportedNotices: () {
        if (mounted) {
          setState(() => _segment = _SmsInboxSegment.notices);
        }
      },
    );
  }

  Future<void> _openProviderFilterSheet(BuildContext context) async {
    final res = await showSmsProviderFilterSheet(
      context: context,
      currentProvider: _providerFilter,
    );
    if (res != null && res.applied && mounted) {
      setState(() => _providerFilter = res.provider);
    }
  }

  Future<void> _openInboxMoreMenu(
    BuildContext context,
    FinanceModuleState state,
  ) async {
    final canScanNow =
        state.smsPermissionStatus == DeviceSmsPermissionStatus.granted;
    final action = await showDaywellActionSheet<_SmsInboxMenuAction>(
      context: context,
      useFinanceTheme: true,
      actions: [
        DaywellMenuAction(
          value: _SmsInboxMenuAction.search,
          label: 'Search SMS',
          icon: DaywellIcons.search,
        ),
        DaywellMenuAction(
          value: _SmsInboxMenuAction.filterProvider,
          label: 'Filter by Provider',
          subtitle: _providerFilter?.displayName ?? 'All Providers',
          icon: DaywellIcons.filter,
        ),
        if (canScanNow)
          DaywellMenuAction(
            value: _SmsInboxMenuAction.scanNow,
            label: state.isSmsScanning ? 'Scanning…' : 'Scan Inbox Now',
            icon: DaywellIcons.sync,
            enabled: !state.isSmsScanning,
          ),
        DaywellMenuAction(
          value: _SmsInboxMenuAction.settings,
          label: 'SMS Settings',
          icon: DaywellIcons.settings,
        ),
      ],
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case _SmsInboxMenuAction.search:
        setState(() => _showSearch = true);
      case _SmsInboxMenuAction.filterProvider:
        unawaited(_openProviderFilterSheet(context));
      case _SmsInboxMenuAction.scanNow:
        unawaited(widget.controller.scanSmsInboxNow());
      case _SmsInboxMenuAction.settings:
        unawaited(
          showSmsSettingsSheet(
            context: context,
            controller: widget.controller,
          ),
        );
    }
  }

  Future<void> _openMatchedPairSheet(
    BuildContext context, {
    required MatchedPendingTransferPair pair,
    required UnifiedSmsDraftViewModel? draftVm,
    required List<AccountModel> allAccounts,
    required List<AccountModel> spendableAccounts,
    required List<AccountModel> transferableAccounts,
    required List<TransactionCategoryModel> categories,
  }) {
    return showFinanceModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) {
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (ctx, _) {
            final liveState = widget.controller.state;
            final metrics = ctx.daywellMetrics;
            final primaryStillPending = liveState.smsDrafts.any(
              (d) =>
                  d.id == pair.primaryDraft.id &&
                  d.status == SmsDraftStatus.needsReview,
            );
            final counterpartStillPending = liveState.smsDrafts.any(
              (d) =>
                  d.id == pair.counterpartDraft.id &&
                  d.status == SmsDraftStatus.needsReview,
            );
            if (!primaryStillPending && !counterpartStillPending) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (sheetCtx.mounted && Navigator.of(sheetCtx).canPop()) {
                  Navigator.of(sheetCtx).pop();
                }
              });
            }
            return SingleChildScrollView(
              padding: EdgeInsets.only(
                left: metrics.spacingMd,
                right: metrics.spacingMd,
                top: metrics.spacingMd,
                bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom +
                    metrics.spacingLg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Matched Transfer',
                          style: DaywellTypography.headline(ctx),
                        ),
                      ),
                      DaywellIconButton(
                        icon: DaywellIcons.close,
                        tooltip: 'Close matched transfer',
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingSm),
                  _buildMatchedPairCard(
                    ctx,
                    pair: pair,
                    draftVm: draftVm,
                    allAccounts: liveState.accounts,
                    spendableAccounts: spendableAccounts,
                    transferableAccounts: transferableAccounts,
                    categories: liveState.categories,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _openInboxDraft(
    BuildContext context,
    FinanceSmsDraftModel draft, {
    String? counterpartDraftId,
  }) {
    final isWideEmbedded =
        widget.presentationMode == FinanceSmsDraftsPresentationMode.embedded &&
            MediaQuery.sizeOf(context).width >= 840;
    if (isWideEmbedded) {
      setState(() {
        _embeddedReviewDraftId = draft.id;
        _embeddedReviewCounterpartId = counterpartDraftId;
      });
      return;
    }
    unawaited(
      SmsTransactionReviewScreen.open(
        context,
        controller: widget.controller,
        draftId: draft.id,
        counterpartDraftId: counterpartDraftId,
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
      ),
    );
  }

  List<Widget> _buildInboxToolbarActions(
    BuildContext context,
    FinanceModuleState state,
  ) {
    return [
      DaywellIconButton(
        key: const ValueKey<String>('sms_inbox_add_btn'),
        icon: DaywellIcons.add,
        tooltip: 'Import & Scan',
        semanticLabel: 'Import and scan SMS',
        onPressed: () => unawaited(_openImportAndScanSheet(context)),
      ),
      DaywellIconButton(
        key: const ValueKey<String>('sms_inbox_more_btn'),
        icon: DaywellIcons.moreActions,
        tooltip: 'More SMS actions',
        semanticLabel: 'More SMS actions',
        onPressed: () => unawaited(_openInboxMoreMenu(context, state)),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final state = widget.controller.state;
        final semantic = context.daywellColors;
        final metrics = context.daywellMetrics;

        final activeEtbAccounts = state.accounts
            .where((a) => DoubleEntryEngine.isActiveVerifiedEtbAccount(a))
            .toList(growable: false);
        final spendableAccounts = activeEtbAccounts
            .where(
              (a) =>
                  (a.type == AccountType.asset &&
                      !a.subType.isSavingsVault &&
                      a.subType != AccountSubType.receivable) ||
                  (a.type == AccountType.liability &&
                      a.subType == AccountSubType.creditCard),
            )
            .toList(growable: false);
        final transferableAccounts = activeEtbAccounts
            .where(
              (a) =>
                  (a.type == AccountType.asset &&
                      a.subType != AccountSubType.receivable) ||
                  (a.type == AccountType.liability &&
                      a.subType == AccountSubType.creditCard),
            )
            .toList(growable: false);

        final drafts = state.smsDrafts;

        final editOverrides = <String, SmsDraftEditOverride>{};
        final classificationOverrides = <String, SmsApprovalClassification>{};
        if (_editingDraftId != null && _workingEdit != null) {
          editOverrides[_editingDraftId!] = (
            finalType: _workingEdit!.effectiveClassification.baseSuggestedType,
            accountId: _workingEdit!.accountId,
            destinationAccountId: _workingEdit!.destinationAccountId,
          );
          classificationOverrides[_editingDraftId!] =
              _workingEdit!.effectiveClassification;
        }

        final matchedRes =
            FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: drafts,
          accounts: state.accounts,
          editOverrides: editOverrides,
          classificationOverrides: classificationOverrides,
        );

        final linkedByDraftId = <String, MatchedApprovedTransferCounterpart>{};
        final linkedDrafts = <FinanceSmsDraftModel>[];
        final pendingSingles = <FinanceSmsDraftModel>[];
        for (final d in drafts) {
          if (d.status != SmsDraftStatus.needsReview ||
              d.isNonLedgerNotice ||
              matchedRes.pairedDraftIds.contains(d.id)) {
            continue;
          }
          final linked = FinanceReconciliationHelper
              .findMatchedApprovedTransferCounterpart(
            draft: d,
            allDrafts: drafts,
            accounts: state.accounts,
            entries: state.journalEntries,
            postings: state.postings,
          );
          if (linked != null) {
            linkedByDraftId[d.id] = linked;
            linkedDrafts.add(d);
          } else {
            pendingSingles.add(d);
          }
        }

        final checkFirstDrafts = <FinanceSmsDraftModel>[];
        final readyDrafts = <FinanceSmsDraftModel>[];
        final issuesByDraftId = <String, SmsDraftReviewIssueSummary>{};
        for (final d in pendingSingles) {
          final vals = _effectiveValuesFor(
            d,
            allAccounts: state.accounts,
            spendableAccounts: spendableAccounts,
            transferableAccounts: transferableAccounts,
            categories: state.categories,
          );
          final resolvedAmounts = _resolveEditFeeAndPrincipal(d, vals);
          final issues = FinanceReconciliationHelper.classifyDraftIssues(
            draft: d,
            allDrafts: drafts,
            selectedType: vals.finalType,
            selectedClassification: vals.effectiveClassification,
            selectedAccountId: vals.accountId,
            selectedDestinationAccountId: vals.destinationAccountId,
            selectedPartyId: vals.partyId,
            selectedDebtId: vals.debtId,
            selectedPrincipalCentsOverride: resolvedAmounts.valid
                ? resolvedAmounts.principalCents
                : d.effectivePrincipalCents,
            accounts: state.accounts,
            parties: state.parties,
            debts: state.debts,
            entries: state.journalEntries,
            postings: state.postings,
            nowUtc: DateTime.now().toUtc(),
          );
          issuesByDraftId[d.id] = issues;
          if (issues.severity == SmsDraftReviewSeverity.actionRequired ||
              issues.severity == SmsDraftReviewSeverity.duplicateOrPair ||
              issues.severity == SmsDraftReviewSeverity.warning ||
              !issues.canQuickApprove) {
            checkFirstDrafts.add(d);
          } else {
            readyDrafts.add(d);
          }
        }

        final noticeDrafts = drafts
            .where((d) => d.status == SmsDraftStatus.unrecognized)
            .toList(growable: false);
        final approvedDrafts = drafts
            .where((d) => d.status == SmsDraftStatus.approved)
            .toList(growable: false);
        final dismissedDrafts = drafts
            .where((d) => d.status == SmsDraftStatus.dismissed)
            .toList(growable: false);

        final needsReviewCount = checkFirstDrafts.length +
            matchedRes.pairs.length +
            readyDrafts.length;
        final noticesCount = noticeDrafts.length;
        final historyCount = approvedDrafts.length +
            linkedDrafts.length +
            dismissedDrafts.length;

        final draftVms = UnifiedTransactionPresenter.presentSmsDrafts(
          drafts: drafts,
          accounts: state.accounts,
          entries: state.journalEntries,
          postings: state.postings,
          categories: state.categories,
          parties: state.parties,
          debts: state.debts,
          allocations: state.settlementAllocations,
          commitments: state.commitments,
          commitmentSettlements: state.commitmentSettlements,
          smsDrafts: drafts,
        );
        final draftVmById = <String, UnifiedSmsDraftViewModel>{
          for (final vm in draftVms) vm.draftId: vm,
        };

        final visibleCheckFirst = checkFirstDrafts
            .where((d) => _matchesInboxFilters(d, draftVmById[d.id]))
            .toList(growable: false);
        final visiblePairs = matchedRes.pairs
            .where(
              (pair) => _pairMatchesInboxFilters(
                pair,
                draftVmById[pair.primaryDraft.id],
                draftVmById[pair.counterpartDraft.id],
              ),
            )
            .toList(growable: false);
        final visibleReady = readyDrafts
            .where((d) => _matchesInboxFilters(d, draftVmById[d.id]))
            .toList(growable: false);
        final visibleNotices = noticeDrafts
            .where((d) => _matchesInboxFilters(d, draftVmById[d.id]))
            .toList(growable: false);
        final visibleApproved = approvedDrafts
            .where((d) => _matchesInboxFilters(d, draftVmById[d.id]))
            .toList(growable: false);
        final visibleLinked = linkedDrafts
            .where((d) => _matchesInboxFilters(d, draftVmById[d.id]))
            .toList(growable: false);
        final visibleDismissed = dismissedDrafts
            .where((d) => _matchesInboxFilters(d, draftVmById[d.id]))
            .toList(growable: false);

        final approvedResolutions =
            _segment == _SmsInboxSegment.history && visibleApproved.isNotEmpty
                ? UnifiedTransactionPresenter.resolveApprovedSmsDrafts(
                    drafts: visibleApproved,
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
                  )
                : const <String, UnifiedApprovedSmsResolution>{};

        final hasFilters = _hasActiveInboxFilters();
        final visibleInboxHasItems = visibleCheckFirst.isNotEmpty ||
            visiblePairs.isNotEmpty ||
            visibleReady.isNotEmpty;
        final visibleHistoryHasItems = visibleApproved.isNotEmpty ||
            visibleLinked.isNotEmpty ||
            visibleDismissed.isNotEmpty;

        Widget buildSingleItem(
          FinanceSmsDraftModel draft, {
          required bool needsAttention,
          bool isMuted = false,
          String? subtitleOverride,
          String? amountOverride,
          VoidCallback? onTapOverride,
          VoidCallback? onLongPressOverride,
          UnifiedApprovedSmsResolution? approvedResolution,
        }) {
          final vm = draftVmById[draft.id];
          if (!_isFullScreenMode && _editingDraftId == draft.id) {
            return _buildSingleDraftCard(
              context,
              draft: draft,
              draftVm: vm,
              allDrafts: drafts,
              allAccounts: state.accounts,
              spendableAccounts: spendableAccounts,
              transferableAccounts: transferableAccounts,
              categories: state.categories,
              approvedResolution: approvedResolution,
            );
          }
          final issues = issuesByDraftId[draft.id];
          final subtitle = subtitleOverride ??
              (needsAttention && issues != null
                  ? _attentionSubtitleForDraft(draft, issues, vm)
                  : _readySubtitleForDraft(draft, vm));
          final amountText =
              amountOverride ?? _formatSignedInboxAmount(vm, draft);
          final VoidCallback openActions = onLongPressOverride ??
              () => unawaited(
                    _showSmsDraftContextActions(
                      context,
                      draft: draft,
                      allDrafts: state.smsDrafts,
                      approvedResolution: approvedResolution,
                    ),
                  );
          return SmsInboxRow(
            key: ValueKey<String>('sms_inbox_row_${draft.id}'),
            title: _inboxRowTitle(draft, vm),
            subtitle: subtitle,
            subtitleColor: needsAttention ? semantic.warning : null,
            amountText: amountText.isEmpty ? null : amountText,
            amountColor: isMuted
                ? semantic.labelTertiary
                : (vm != null ? _draftAmountColor(semantic, vm) : null),
            dateLabel: _shortDateForDraft(draft),
            needsAttention: needsAttention,
            attentionDotColor: semantic.warning,
            isMuted: isMuted,
            onTap: onTapOverride ?? () => _openInboxDraft(context, draft),
            onLongPress: openActions,
            customSemanticsActions: {
              const CustomSemanticsAction(label: 'More actions'): openActions,
            },
          );
        }

        Widget buildContent({
          required ScrollController? scrollController,
          required double bottomPadding,
          required bool showHeaderRow,
          required bool showCloseButton,
        }) {
          return FinanceThemeScope(
            child: Container(
              color: semantic.groupedBackground,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showHeaderRow)
                    Padding(
                      padding: EdgeInsets.only(
                        left: metrics.spacingMd,
                        right: metrics.spacingXs,
                        top: metrics.spacingSm,
                        bottom: metrics.spacingXs,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'SMS Inbox',
                              style: DaywellTypography.title2(
                                color: semantic.labelPrimary,
                              ),
                            ),
                          ),
                          ..._buildInboxToolbarActions(context, state),
                          if (showCloseButton)
                            DaywellIconButton(
                              icon: DaywellIcons.close,
                              tooltip: 'Close SMS Inbox',
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.spacingMd,
                      vertical: metrics.spacingXs,
                    ),
                    child: DaywellSegmentedControl.finance(
                      semanticLabel: 'SMS Inbox sections',
                      selectedValue: _segment,
                      onChanged: (next) => setState(() => _segment = next),
                      options: [
                        DaywellSegmentOption(
                          key: const ValueKey<String>(
                            'sms_segment_needs_review',
                          ),
                          value: _SmsInboxSegment.needsReview,
                          label: 'Needs Review ($needsReviewCount)',
                        ),
                        DaywellSegmentOption(
                          key: const ValueKey<String>('sms_segment_notices'),
                          value: _SmsInboxSegment.notices,
                          label: 'Notices ($noticesCount)',
                        ),
                        DaywellSegmentOption(
                          key: const ValueKey<String>('sms_segment_history'),
                          value: _SmsInboxSegment.history,
                          label: 'History ($historyCount)',
                        ),
                      ],
                    ),
                  ),
                  if (_showSearch)
                    Padding(
                      padding: EdgeInsets.only(
                        left: metrics.spacingMd,
                        right: metrics.spacingMd,
                        top: metrics.spacingXs,
                      ),
                      child: DaywellSearchField.finance(
                        key: const ValueKey<String>('sms_inbox_search_field'),
                        controller: _searchCtrl,
                        hintText: 'Search merchant, ref, or amount',
                        showCancelButton: true,
                        onChanged: (val) => setState(() => _searchQuery = val),
                        onCleared: () => setState(() => _searchQuery = ''),
                        onCancelled: () {
                          _searchCtrl.clear();
                          setState(() {
                            _searchQuery = '';
                            _showSearch = false;
                          });
                        },
                      ),
                    ),
                  if (_providerFilter != null)
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: metrics.spacingMd,
                        vertical: metrics.spacingXs,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Filtered by ${_providerFilter!.displayName}',
                              style: DaywellTypography.footnote(
                                context,
                                color: semantic.labelSecondary,
                              ),
                            ),
                          ),
                          DaywellButton.finance(
                            label: 'Clear',
                            variant: DaywellButtonVariant.text,
                            size: DaywellButtonSize.compact,
                            onPressed: () =>
                                setState(() => _providerFilter = null),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: ListView(
                      key: ValueKey<FinanceSmsDraftsPresentationMode>(
                        widget.presentationMode,
                      ),
                      controller: scrollController,
                      padding: EdgeInsets.only(
                        top: metrics.spacingSm,
                        bottom: bottomPadding,
                      ),
                      children: [
                        if (_globalError != null) ...[
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: metrics.spacingMd,
                            ),
                            child: DaywellStatusBanner.finance(
                              tone: DaywellStatusTone.error,
                              message: _globalError!,
                              onDismiss: () =>
                                  setState(() => _globalError = null),
                            ),
                          ),
                          SizedBox(height: metrics.spacingSm),
                        ],
                        if (_actionBanner != null) ...[
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: metrics.spacingMd,
                            ),
                            child: _buildActionBannerCard(
                              context,
                              _actionBanner!,
                              drafts,
                            ),
                          ),
                          SizedBox(height: metrics.spacingSm),
                        ],
                        if (_segment == _SmsInboxSegment.needsReview) ...[
                          if (!visibleInboxHasItems)
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: metrics.spacingMd,
                              ),
                              child: hasFilters
                                  ? DaywellEmptyState.finance(
                                      icon: DaywellIcons.search,
                                      message: 'No matching messages',
                                      subtitle:
                                          'Try clearing your search or provider filter.',
                                      actionLabel: 'Clear filters',
                                      onActionPressed: _clearInboxFilters,
                                    )
                                  : DaywellEmptyState.finance(
                                      icon: DaywellIcons.smsApproved,
                                      message: "You're all caught up",
                                      subtitle:
                                          'New CBE, Telebirr, and BOA alerts appear here before saving.',
                                      actionLabel: 'Import & Scan',
                                      onActionPressed: () => unawaited(
                                        _openImportAndScanSheet(context),
                                      ),
                                    ),
                            )
                          else ...[
                            if (visibleCheckFirst.isNotEmpty)
                              DaywellGroupedSection.finance(
                                title: 'Needs Attention',
                                children: [
                                  for (final draft in visibleCheckFirst)
                                    buildSingleItem(
                                      draft,
                                      needsAttention: true,
                                    ),
                                ],
                              ),
                            if (visiblePairs.isNotEmpty)
                              DaywellGroupedSection.finance(
                                title: 'Matched Transfers',
                                children: [
                                  for (final pair in visiblePairs)
                                    SmsInboxRow(
                                      key: ValueKey<String>(
                                        'sms_inbox_pair_${pair.primaryDraft.id}',
                                      ),
                                      title: _pairTitle(pair, state.accounts),
                                      subtitle: _pairSubtitle(pair),
                                      amountText:
                                          FinanceUiFormatters.formatEtbCents(
                                        pair.primaryDraft
                                            .effectivePrincipalCents,
                                      ),
                                      amountColor: semantic.transfer,
                                      dateLabel:
                                          _shortDateForDraft(pair.primaryDraft),
                                      onTap: () => _openInboxDraft(
                                        context,
                                        pair.primaryDraft,
                                        counterpartDraftId:
                                            pair.counterpartDraft.id,
                                      ),
                                      onLongPress: () => unawaited(
                                        _showSmsPairContextActions(
                                          context,
                                          pair: pair,
                                          pairTitle:
                                              _pairTitle(pair, state.accounts),
                                        ),
                                      ),
                                      customSemanticsActions: {
                                        const CustomSemanticsAction(
                                          label: 'More actions',
                                        ): () => unawaited(
                                              _showSmsPairContextActions(
                                                context,
                                                pair: pair,
                                                pairTitle: _pairTitle(
                                                  pair,
                                                  state.accounts,
                                                ),
                                              ),
                                            ),
                                      },
                                    ),
                                ],
                              ),
                            if (visibleReady.isNotEmpty)
                              DaywellGroupedSection.finance(
                                title: 'Ready',
                                children: [
                                  for (final draft in visibleReady)
                                    buildSingleItem(
                                      draft,
                                      needsAttention: false,
                                    ),
                                ],
                              ),
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: metrics.spacingLg,
                                vertical: metrics.spacingXs,
                              ),
                              child: Text(
                                'Amounts affect balances only after approval.',
                                style: DaywellTypography.footnote(
                                  context,
                                  color: semantic.labelTertiary,
                                ),
                              ),
                            ),
                          ],
                        ] else if (_segment == _SmsInboxSegment.notices) ...[
                          if (visibleNotices.isEmpty)
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: metrics.spacingMd,
                              ),
                              child: hasFilters
                                  ? DaywellEmptyState.finance(
                                      icon: DaywellIcons.search,
                                      message: 'No matching notices',
                                      subtitle:
                                          'Try clearing your search or provider filter.',
                                      actionLabel: 'Clear filters',
                                      onActionPressed: _clearInboxFilters,
                                    )
                                  : DaywellEmptyState.finance(
                                      icon: DaywellIcons.info,
                                      message: 'No bank notices',
                                      subtitle:
                                          'Non-transaction alerts and holds appear here.',
                                    ),
                            )
                          else
                            DaywellGroupedSection.finance(
                              title: 'Notices',
                              footerText:
                                  'Notices cannot be approved as ledger transactions.',
                              children: [
                                for (final draft in visibleNotices)
                                  buildSingleItem(
                                    draft,
                                    needsAttention: false,
                                    isMuted: true,
                                    subtitleOverride:
                                        '${draft.provider.displayName} · Notice',
                                    amountOverride: '',
                                  ),
                              ],
                            ),
                        ] else ...[
                          if (!visibleHistoryHasItems)
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: metrics.spacingMd,
                              ),
                              child: hasFilters
                                  ? DaywellEmptyState.finance(
                                      icon: DaywellIcons.search,
                                      message: 'No matching history',
                                      subtitle:
                                          'Try clearing your search or provider filter.',
                                      actionLabel: 'Clear filters',
                                      onActionPressed: _clearInboxFilters,
                                    )
                                  : DaywellEmptyState.finance(
                                      icon: DaywellIcons.history,
                                      message: 'No SMS history yet',
                                      subtitle:
                                          'Approved, linked, and ignored messages appear here.',
                                    ),
                            )
                          else ...[
                            if (visibleApproved.isNotEmpty)
                              DaywellGroupedSection.finance(
                                title: 'Approved',
                                children: [
                                  for (final draft in visibleApproved)
                                    buildSingleItem(
                                      draft,
                                      needsAttention: false,
                                      approvedResolution:
                                          approvedResolutions[draft.id],
                                    ),
                                ],
                              ),
                            if (visibleLinked.isNotEmpty)
                              DaywellGroupedSection.finance(
                                title: 'Linked',
                                footerText:
                                    'Counterpart alerts already recorded via an approved transfer.',
                                children: [
                                  for (final draft in visibleLinked)
                                    Builder(
                                      builder: (rowCtx) {
                                        final linked =
                                            linkedByDraftId[draft.id]!;
                                        return buildSingleItem(
                                          draft,
                                          needsAttention: false,
                                          isMuted: true,
                                          subtitleOverride:
                                              _linkedCounterpartSubtitle(
                                            draft,
                                            linked,
                                            state.accounts,
                                          ),
                                          onTapOverride: () {
                                            if (linked
                                                .approvedEntryId.isNotEmpty) {
                                              unawaited(
                                                _inspectApprovedEntry(
                                                  rowCtx,
                                                  linked.approvedEntryId,
                                                  onInspectSmsDraft:
                                                      (targetDraftId) {
                                                    if (!mounted) return;
                                                    final target = state
                                                        .smsDrafts
                                                        .where((d) =>
                                                            d.id ==
                                                            targetDraftId)
                                                        .firstOrNull;
                                                    if (target != null) {
                                                      _openInboxDraft(
                                                        context,
                                                        target,
                                                      );
                                                    }
                                                  },
                                                ),
                                              );
                                            } else {
                                              _openInboxDraft(rowCtx, draft);
                                            }
                                          },
                                          onLongPressOverride: () => unawaited(
                                            _showSmsDraftContextActions(
                                              rowCtx,
                                              draft: draft,
                                              allDrafts: state.smsDrafts,
                                              isLinkedCounterpart: true,
                                              linkedEntryId:
                                                  linked.approvedEntryId,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                ],
                              ),
                            if (visibleDismissed.isNotEmpty)
                              DaywellGroupedSection.finance(
                                title: 'Ignored',
                                footerText:
                                    'Ignored alerts stay protected from duplicate re-import and can be restored anytime.',
                                children: [
                                  for (final draft in visibleDismissed)
                                    buildSingleItem(
                                      draft,
                                      needsAttention: false,
                                      isMuted: true,
                                      subtitleOverride:
                                          '${draft.provider.displayName} · Ignored',
                                    ),
                                ],
                              ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        if (widget.presentationMode ==
            FinanceSmsDraftsPresentationMode.embedded) {
          final inboxView = buildContent(
            scrollController: null,
            bottomPadding: metrics.spacingLg,
            showHeaderRow: true,
            showCloseButton: false,
          );
          final embeddedId = _embeddedReviewDraftId;
          if (embeddedId == null) {
            return inboxView;
          }
          return IndexedStack(
            index: 1,
            children: [
              inboxView,
              SmsTransactionReviewScreen(
                key: ValueKey<String>(
                  'sms_embedded_review_${embeddedId}_${_embeddedReviewCounterpartId ?? ''}',
                ),
                controller: widget.controller,
                draftId: embeddedId,
                counterpartDraftId: _embeddedReviewCounterpartId,
                embedded: true,
                onClose: () => setState(() {
                  _embeddedReviewDraftId = null;
                  _embeddedReviewCounterpartId = null;
                }),
                onOpenPeopleBalances: widget.onOpenPeopleBalances,
              ),
            ],
          );
        }

        if (_isFullScreenMode) {
          return _buildFullScreenScaffold(
            context,
            state: state,
            spendableAccounts: spendableAccounts,
            transferableAccounts: transferableAccounts,
            listContentBuilder: (double bottomPadding) => buildContent(
              scrollController: null,
              bottomPadding: bottomPadding,
              showHeaderRow: false,
              showCloseButton: false,
            ),
          );
        }

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.92,
          minChildSize: 0.55,
          maxChildSize: 0.96,
          builder: (sheetContext, scrollController) => buildContent(
            scrollController: scrollController,
            bottomPadding: MediaQuery.viewInsetsOf(sheetContext).bottom +
                metrics.spacingLg,
            showHeaderRow: true,
            showCloseButton: true,
          ),
        );
      },
    );
  }

  void _handleFullScreenBack(BuildContext context) {
    if (_editingDraftId != null && _fullScreenReviewDraftId != null) {
      _cancelEditor();
      return;
    }
    if (_openedReviewFromInbox && _fullScreenReviewDraftId != null) {
      setState(() {
        _fullScreenReviewDraftId = null;
        _openedReviewFromInbox = false;
        _showFullScreenRawSms = false;
        _confirmDuplicateInFullScreen = false;
      });
      return;
    }
    if (widget.onBack != null) {
      widget.onBack!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Widget _buildFullScreenScaffold(
    BuildContext context, {
    required FinanceModuleState state,
    required List<AccountModel> spendableAccounts,
    required List<AccountModel> transferableAccounts,
    required Widget Function(double bottomPadding) listContentBuilder,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final bottomInset =
        MediaQuery.viewInsetsOf(context).bottom + metrics.spacingLg;
    final reviewDraftId = _fullScreenReviewDraftId;
    if (reviewDraftId != null) {
      return SmsTransactionReviewScreen(
        controller: widget.controller,
        draftId: reviewDraftId,
        embedded: false,
        onClose: () => _handleFullScreenBack(context),
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
      );
    }
    final String navTitle = 'SMS Inbox';
    const bool canPopRoute = true;

    return FinanceThemeScope(
      child: PopScope<Object?>(
        canPop: canPopRoute,
        onPopInvokedWithResult: (bool didPop, Object? _) {
          if (!didPop) {
            _handleFullScreenBack(context);
          }
        },
        child: Scaffold(
          backgroundColor: semantic.groupedBackground,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DaywellNavBar.finance(
                  includeSafeAreaTop: false,
                  leading: DaywellIconButton(
                    key: const ValueKey<String>('sms_review_back_btn'),
                    icon: DaywellIcons.back,
                    tooltip: 'Back',
                    semanticLabel: 'Back',
                    onPressed: () => _handleFullScreenBack(context),
                  ),
                  title: navTitle,
                  actions: _buildInboxToolbarActions(context, state),
                ),
                Expanded(
                  child: listContentBuilder(bottomInset),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFullScreenSingleDraftReview(
    BuildContext context, {
    required String draftId,
    required FinanceSmsDraftModel? draft,
    required FinanceModuleState state,
    required List<AccountModel> spendableAccounts,
    required List<AccountModel> transferableAccounts,
    required double bottomPadding,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final listPadding = EdgeInsets.fromLTRB(
      metrics.screenMarginHorizontal,
      metrics.spacingCompact,
      metrics.screenMarginHorizontal,
      bottomPadding,
    );

    if (draft == null) {
      return ListView(
        padding: listPadding,
        children: [
          const DaywellStatusBanner.financeCompact(
            tone: DaywellStatusTone.warning,
            title: 'Draft unavailable',
            message: 'This SMS draft is no longer available.',
          ),
          SizedBox(height: metrics.spacingMd),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: DaywellButton.finance(
              label: 'Back',
              variant: DaywellFinanceButtonVariant.filled,
              onPressed: () => _handleFullScreenBack(context),
            ),
          ),
        ],
      );
    }

    if (_editingDraftId == draft.id && _workingEdit != null) {
      return ListView(
        key: ValueKey<String>('sms_review_edit_${draft.id}'),
        padding: listPadding,
        children: [
          if (_actionBanner != null) ...[
            _buildActionBannerCard(context, _actionBanner!, state.smsDrafts),
            SizedBox(height: metrics.spacingSm),
          ],
          if (_draftErrors[draft.id] != null) ...[
            DaywellStatusBanner.finance(
              tone: DaywellStatusTone.error,
              message: _draftErrors[draft.id]!,
              onDismiss: () => setState(() => _draftErrors.remove(draft.id)),
            ),
            SizedBox(height: metrics.spacingSm),
          ],
          _buildInlineEditor(
            context,
            draft: draft,
            allAccounts: state.accounts,
            spendableAccounts: spendableAccounts,
            transferableAccounts: transferableAccounts,
            categories: state.categories,
          ),
        ],
      );
    }

    final values = _effectiveValuesFor(
      draft,
      allAccounts: state.accounts,
      spendableAccounts: spendableAccounts,
      transferableAccounts: transferableAccounts,
      categories: state.categories,
    );
    final vm = UnifiedTransactionPresenter.presentSmsDraft(
      draft: draft,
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
    final effectiveClass = values.effectiveClassification;
    final resolvedAmounts = _resolveEditFeeAndPrincipal(draft, values);
    final issues = FinanceReconciliationHelper.classifyDraftIssues(
      draft: draft,
      allDrafts: state.smsDrafts,
      selectedType: values.finalType,
      selectedClassification: effectiveClass,
      selectedAccountId: values.accountId,
      selectedDestinationAccountId: values.destinationAccountId,
      selectedPartyId: values.partyId,
      selectedDebtId: values.debtId,
      selectedPrincipalCentsOverride: resolvedAmounts.valid
          ? resolvedAmounts.principalCents
          : draft.effectivePrincipalCents,
      accounts: state.accounts,
      parties: state.parties,
      debts: state.debts,
      entries: state.journalEntries,
      postings: state.postings,
    );
    final hasBlockingIssue = !issues.canQuickApprove ||
        issues.isMatchedApprovedTransferCounterpart ||
        issues.missingPerson ||
        issues.missingDebt ||
        issues.debtOverpayment ||
        effectiveClass == SmsApprovalClassification.unknown ||
        !effectiveClass.isAllowedForDirection(draft.direction) ||
        values.accountId == null ||
        values.accountId!.trim().isEmpty ||
        (effectiveClass == SmsApprovalClassification.transfer &&
            (values.destinationAccountId == null ||
                values.destinationAccountId!.trim().isEmpty ||
                values.destinationAccountId == values.accountId));
    final (statusLabel, statusTone) = _statusBadgeMeta(draft.status);
    final signedAmount =
        UnifiedTransactionPresenter.formatDraftSignedAmount(vm);
    final amountColor = _draftAmountColor(semantic, vm);
    final dateObj =
        SharedDateFormatter.tryParseFlexibleToCalendarDate(vm.occurrenceDate);
    final dateText = dateObj != null
        ? SharedDateFormatter.formatDual(dateObj, useAmharic: false)
        : vm.occurrenceDate;
    final accountLabel = vm.accountsDisplayLabel ??
        'Unmatched · Select account before approving';
    final isDebtVm = vm.effectiveClassification.isDebtClassification;
    final isSettlementVm =
        vm.effectiveClassification.isSettlementClassification;
    final categoryLabel = isDebtVm
        ? switch (vm.effectiveClassification) {
            SmsApprovalClassification.lend => 'Lend money (Receivable)',
            SmsApprovalClassification.borrow => 'Borrow money (Payable)',
            SmsApprovalClassification.repayDebt =>
              'Pay back debt (Settling payable)',
            SmsApprovalClassification.collectRepayment =>
              'Collect repayment (Settling receivable)',
            _ => 'Debt',
          }
        : (vm.categoryName ??
            (vm.suggestedType == SmsSuggestedTransactionType.transfer
                ? 'Internal transfer'
                : 'Not categorized'));
    final counterpartyLabel = isDebtVm
        ? (vm.reviewedPartyName ?? 'Not selected (explicit selection required)')
        : (vm.counterpartyName ?? 'Not specified');
    final draftError = _draftErrors[draft.id];
    final canReview =
        draft.status == SmsDraftStatus.needsReview && !draft.isNonLedgerNotice;

    return ListView(
      key: ValueKey<String>('sms_review_detail_${draft.id}'),
      padding: listPadding,
      children: [
        if (_actionBanner != null) ...[
          _buildActionBannerCard(context, _actionBanner!, state.smsDrafts),
          SizedBox(height: metrics.spacingSm),
        ],
        DaywellCard.finance(
          padding: EdgeInsets.all(metrics.spacingMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: metrics.spacingXs,
                runSpacing: metrics.spacingXs,
                children: [
                  DaywellStatusBadge.finance(
                    label: statusLabel,
                    tone: statusTone,
                    showIcon: draft.status == SmsDraftStatus.approved,
                    compact: true,
                  ),
                  DaywellStatusBadge.finance(
                    label: '${vm.providerDisplayName} · ${vm.typeLabel}',
                    tone: DaywellStatusTone.info,
                    showIcon: false,
                    compact: true,
                    quiet: true,
                  ),
                  if (vm.hasReviewedSplits)
                    DaywellStatusBadge.finance(
                      label: 'Split (${vm.reviewedSplitCount})',
                      tone: DaywellStatusTone.info,
                      showIcon: false,
                      compact: true,
                    ),
                ],
              ),
              SizedBox(height: metrics.spacingSm),
              Text(
                vm.title,
                style: DaywellTypography.title3(color: semantic.labelPrimary)
                    .copyWith(fontWeight: FontWeight.w600),
              ),
              SizedBox(height: metrics.spacingXs),
              FinanceAmountText(
                text: signedAmount,
                color: amountColor,
                isHero: true,
              ),
              if (vm.feeCents > 0) ...[
                SizedBox(height: metrics.spacingXxs),
                Text(
                  vm.effectiveClassification ==
                              SmsApprovalClassification.borrow ||
                          vm.effectiveClassification ==
                              SmsApprovalClassification.collectRepayment
                      ? '+ ${FinanceUiFormatters.formatEtbCents(vm.feeCents)} your bank fee'
                      : '+ ${FinanceUiFormatters.formatEtbCents(vm.feeCents)} fee · Total ${FinanceUiFormatters.formatEtbCents(vm.totalOutflowCents)}',
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
              if (draft.status != SmsDraftStatus.approved) ...[
                SizedBox(height: metrics.spacingXxs),
                Text(
                  draft.status == SmsDraftStatus.dismissed
                      ? 'Ignored · Protected from duplicate re-import.'
                      : 'Suggested from SMS · Not in balances until approved.',
                  style: DaywellTypography.footnote(
                    color: semantic.labelTertiary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (issues.warnings.isNotEmpty &&
            (draft.status == SmsDraftStatus.needsReview ||
                draft.status == SmsDraftStatus.unrecognized)) ...[
          SizedBox(height: metrics.spacingSm),
          DaywellStatusBanner.finance(
            tone: issues.severity == SmsDraftReviewSeverity.info
                ? DaywellStatusTone.info
                : DaywellStatusTone.warning,
            title: _warningBannerTitleFor(issues),
            message: issues.warnings.join(' '),
            actionLabel: issues.isMatchedApprovedTransferCounterpart &&
                    issues.linkedApprovedEntryId != null
                ? 'Open Approved Transfer'
                : null,
            onActionPressed: issues.isMatchedApprovedTransferCounterpart &&
                    issues.linkedApprovedEntryId != null
                ? () => _inspectApprovedEntry(
                      context,
                      issues.linkedApprovedEntryId!,
                    )
                : null,
          ),
        ],
        if (draftError != null) ...[
          SizedBox(height: metrics.spacingSm),
          DaywellStatusBanner.finance(
            tone: DaywellStatusTone.error,
            message: draftError,
            onDismiss: () => setState(() => _draftErrors.remove(draft.id)),
          ),
        ],
        SizedBox(height: metrics.spacingCompact),
        DaywellGroupedSection.finance(
          title: 'Parsed Details',
          margin: EdgeInsets.only(bottom: metrics.spacingCompact),
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingCompact,
                vertical: metrics.spacingSm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FinanceMetricRow(
                    label: 'Date',
                    value:
                        vm.isDateEstimated ? '$dateText (Estimated)' : dateText,
                  ),
                  FinanceMetricRow(
                    label: 'Account',
                    value: accountLabel,
                  ),
                  FinanceMetricRow(
                    label: 'Category',
                    value: categoryLabel,
                  ),
                  if (isDebtVm || vm.counterpartyName != null)
                    FinanceMetricRow(
                      label: isDebtVm
                          ? switch (vm.effectiveClassification) {
                              SmsApprovalClassification.lend =>
                                'Person receiving money',
                              SmsApprovalClassification.borrow =>
                                'Borrowed from',
                              SmsApprovalClassification.repayDebt =>
                                'Repaying to',
                              SmsApprovalClassification.collectRepayment =>
                                'Collecting from',
                              _ => 'Person',
                            }
                          : 'Counterparty / Payee',
                      value: counterpartyLabel,
                    ),
                  if (isSettlementVm)
                    FinanceMetricRow(
                      label: 'Selected debt',
                      value: vm.reviewedDebtLabel ??
                          'Not selected (explicit selection required)',
                    ),
                  if (vm.reviewedDueDate != null)
                    FinanceMetricRow(
                      label: 'Due date',
                      value: vm.reviewedDueDate!,
                    ),
                  FinanceMetricRow(
                    label: 'Description',
                    value: vm.description,
                  ),
                  if (vm.feeCents > 0)
                    FinanceMetricRow(
                      label: isDebtVm ? 'Your bank fee' : 'Fee',
                      value: vm.feeCategoryName != null
                          ? '${FinanceUiFormatters.formatEtbCents(vm.feeCents)} (${vm.feeCategoryName})'
                          : FinanceUiFormatters.formatEtbCents(vm.feeCents),
                    ),
                  if (vm.reportedBalanceCents != null)
                    FinanceMetricRow(
                      label: 'Reported SMS balance',
                      value: FinanceUiFormatters.formatEtbCents(
                        vm.reportedBalanceCents!,
                      ),
                    ),
                  if (canReview && !issues.isMatchedApprovedTransferCounterpart)
                    FinanceMetricRow(
                      label: 'On approval',
                      value: _approvalEffectSummary(
                        draft: draft,
                        vm: vm,
                        accountLabel: accountLabel,
                      ),
                    ),
                  if (draft.status != SmsDraftStatus.needsReview)
                    FinanceMetricRow(
                      label: 'Status',
                      value: vm.lifecycleLabel,
                      emphasize: true,
                    ),
                ],
              ),
            ),
          ],
        ),
        if (draft.status != SmsDraftStatus.approved &&
            draft.reviewedSplitAllocations != null &&
            draft.reviewedSplitAllocations!.isNotEmpty) ...[
          DaywellGroupedSection.finance(
            title: 'Split Portions (${draft.reviewedSplitAllocations!.length})',
            margin: EdgeInsets.only(bottom: metrics.spacingCompact),
            children: [
              Padding(
                padding: EdgeInsets.all(metrics.spacingCompact),
                child: _buildConfiguredSplitPortionsContent(
                  context,
                  draft: draft,
                  state: state,
                ),
              ),
            ],
          ),
        ],
        FinanceCollapsibleCard(
          title: 'Original SMS & Source',
          subtitle: '${vm.providerDisplayName} · Tap to verify raw message',
          leadingIcon: DaywellIcons.sms,
          isExpanded: _showFullScreenRawSms,
          onToggle: () => setState(
            () => _showFullScreenRawSms = !_showFullScreenRawSms,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (draft.transactionTimestampUtc != null)
                Padding(
                  padding: EdgeInsets.only(bottom: metrics.spacingXxs),
                  child: Text(
                    'SMS Timestamp (UTC): ${draft.transactionTimestampUtc!.toUtc().toIso8601String()}',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.only(bottom: metrics.spacingXxs),
                child: Text(
                  'Received (UTC): ${draft.receivedAtUtc.toUtc().toIso8601String()}',
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
              ),
              if (draft.fingerprint.trim().isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(bottom: metrics.spacingXxs),
                  child: Text(
                    'Fingerprint: ${draft.fingerprint}',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  ),
                ),
              if (vm.transactionReference != null)
                Padding(
                  padding: EdgeInsets.only(bottom: metrics.spacingXxs),
                  child: Text(
                    'Reference: ${vm.transactionReference}',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  ),
                ),
              if (vm.receiptUrl != null)
                Padding(
                  padding: EdgeInsets.only(bottom: metrics.spacingXxs),
                  child: Text(
                    'Receipt URL: ${vm.receiptUrl}',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  ),
                ),
              if (vm.parseNotes != null)
                Padding(
                  padding: EdgeInsets.only(bottom: metrics.spacingXxs),
                  child: Text(
                    'Notes: ${vm.parseNotes}',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  ),
                ),
              SizedBox(height: metrics.spacingXs),
              Container(
                padding: EdgeInsets.all(metrics.spacingSm),
                decoration: BoxDecoration(
                  color: semantic.groupedBackground,
                  borderRadius: BorderRadius.circular(metrics.smallRadius),
                  border: Border.all(
                    color: semantic.separator,
                    width: context.daywellHairline,
                  ),
                ),
                child: SelectableText(
                  vm.rawSmsText,
                  style: DaywellTypography.footnote(
                    color: semantic.labelPrimary,
                  ).copyWith(fontFamily: 'monospace'),
                ),
              ),
            ],
          ),
        ),
        if (draft.status == SmsDraftStatus.approved) ...[
          SizedBox(height: metrics.spacingCompact),
          DaywellGroupedSection.finance(
            title: 'Posted Ledger Transaction',
            children: [
              Padding(
                padding: EdgeInsets.all(metrics.spacingCompact),
                child: _buildApprovedTransactionsSection(
                  context,
                  draft: draft,
                  resolution: vm.approvedResolution,
                ),
              ),
            ],
          ),
        ],
        if (_confirmDuplicateInFullScreen) ...[
          SizedBox(height: metrics.spacingCompact),
          DaywellStatusBanner.finance(
            tone: DaywellStatusTone.warning,
            title: 'Confirm possible duplicate',
            message: issues.possiblePairOrDuplicateTitle ??
                'Another draft with the same amount exists nearby.',
          ),
          SizedBox(height: metrics.spacingXs),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: metrics.spacingSm,
            runSpacing: metrics.spacingXs,
            children: [
              DaywellButton.finance(
                label: 'Cancel',
                variant: DaywellFinanceButtonVariant.plain,
                onPressed: () =>
                    setState(() => _confirmDuplicateInFullScreen = false),
              ),
              DaywellButton.finance(
                label: 'Ignore Instead',
                variant: DaywellFinanceButtonVariant.gray,
                onPressed: _isBusy
                    ? null
                    : () async {
                        setState(() => _confirmDuplicateInFullScreen = false);
                        await _ignoreDraft(draft);
                        if (!mounted || !context.mounted) return;
                        if (_fullScreenReviewDraftId == draft.id &&
                            _draftErrors[draft.id] == null) {
                          _handleFullScreenBack(context);
                        }
                      },
              ),
              DaywellButton.finance(
                label: 'Confirm Approve',
                variant: DaywellFinanceButtonVariant.filled,
                onPressed: _isBusy
                    ? null
                    : () async {
                        setState(() => _confirmDuplicateInFullScreen = false);
                        await _executeApprove(
                          draft,
                          values,
                          duplicateConfirmed: true,
                        );
                      },
              ),
            ],
          ),
        ],
        SizedBox(height: metrics.spacingLg),
        if (canReview) ...[
          if (!issues.isMatchedApprovedTransferCounterpart) ...[
            DaywellButton.finance(
              label: 'Approve & Record Transaction',
              variant: DaywellFinanceButtonVariant.filled,
              size: DaywellFinanceButtonSize.large,
              leadingIcon: DaywellIcons.check,
              fullWidth: true,
              isLoading: _isBusy,
              enabled: !hasBlockingIssue && !_isBusy,
              onPressed: () async {
                if (issues.severity == SmsDraftReviewSeverity.duplicateOrPair) {
                  setState(() => _confirmDuplicateInFullScreen = true);
                  return;
                }
                await _executeApprove(draft, values);
              },
            ),
            SizedBox(height: metrics.spacingSm),
          ],
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              final stackActions =
                  constraints.maxWidth < 300 || textScale >= 1.5;
              final editBtn = DaywellButton.finance(
                label: 'Edit',
                variant: DaywellFinanceButtonVariant.tinted,
                size: DaywellFinanceButtonSize.medium,
                leadingIcon: DaywellIcons.edit,
                fullWidth: stackActions,
                enabled: !_isBusy,
                onPressed: () => _openEditor(
                  draft,
                  allAccounts: state.accounts,
                  spendableAccounts: spendableAccounts,
                  transferableAccounts: transferableAccounts,
                  categories: state.categories,
                ),
              );
              final ignoreBtn = DaywellButton.finance(
                label: 'Ignore',
                variant: DaywellFinanceButtonVariant.gray,
                size: DaywellFinanceButtonSize.medium,
                fullWidth: stackActions,
                enabled: !_isBusy,
                onPressed: () async {
                  await _ignoreDraft(draft);
                  if (!mounted || !context.mounted) return;
                  if (_fullScreenReviewDraftId == draft.id &&
                      _draftErrors[draft.id] == null) {
                    _handleFullScreenBack(context);
                  }
                },
              );
              if (stackActions) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ignoreBtn,
                    SizedBox(height: metrics.spacingSm),
                    editBtn,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: editBtn),
                  SizedBox(width: metrics.spacingSm),
                  Expanded(child: ignoreBtn),
                ],
              );
            },
          ),
        ] else if (draft.status == SmsDraftStatus.unrecognized ||
            (draft.status == SmsDraftStatus.needsReview &&
                draft.isNonLedgerNotice)) ...[
          DaywellButton.finance(
            label: 'Ignore Notice',
            variant: DaywellFinanceButtonVariant.gray,
            size: DaywellFinanceButtonSize.medium,
            fullWidth: true,
            enabled: !_isBusy,
            onPressed: () async {
              await _ignoreDraft(draft);
              if (!mounted || !context.mounted) return;
              if (_fullScreenReviewDraftId == draft.id &&
                  _draftErrors[draft.id] == null) {
                _handleFullScreenBack(context);
              }
            },
          ),
        ] else if (draft.status == SmsDraftStatus.dismissed) ...[
          DaywellButton.finance(
            label: 'Restore to Needs Review',
            variant: DaywellFinanceButtonVariant.filled,
            size: DaywellFinanceButtonSize.large,
            leadingIcon: DaywellIcons.undo,
            fullWidth: true,
            isLoading: _isBusy,
            enabled: !_isBusy,
            onPressed: () => _restoreDraft(draft.id),
          ),
        ] else if (draft.status == SmsDraftStatus.approved &&
            vm.resolvedEntryId != null) ...[
          DaywellButton.finance(
            label: 'Open Transaction',
            variant: DaywellFinanceButtonVariant.filled,
            size: DaywellFinanceButtonSize.large,
            fullWidth: true,
            onPressed: () => unawaited(
              _inspectApprovedEntry(
                context,
                vm.resolvedEntryId!,
                onInspectSmsDraft: (targetDraftId) {
                  if (!mounted) return;
                  setState(() {
                    _fullScreenReviewDraftId = targetDraftId;
                    _showFullScreenRawSms = false;
                    _confirmDuplicateInFullScreen = false;
                  });
                },
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildActionBannerCard(
    BuildContext context,
    _InSheetActionBanner banner,
    List<FinanceSmsDraftModel> drafts,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final palette = DaywellStatusTonePalette.resolve(context, banner.tone);
    final counterpartId = banner.counterpartIgnoreDraftId;
    final counterpartDraft = counterpartId == null
        ? null
        : drafts.where((d) => d.id == counterpartId).firstOrNull;
    final canIgnoreCounterpart = counterpartDraft != null &&
        counterpartDraft.status == SmsDraftStatus.needsReview;
    final ignoreCta = banner.counterpartIgnoreLabel ?? 'Ignore matching alert';

    return DaywellCard(
      color: palette.background,
      borderColor: palette.border,
      padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              palette.defaultIcon,
              size: DaywellIconSize.md,
              color: palette.foreground,
            ),
          ),
          const SizedBox(width: SharedDesignTokens.spacingCompact),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  banner.message,
                  style: textTheme.bodySmall?.copyWith(
                    color: palette.foreground,
                  ),
                ),
                if (canIgnoreCounterpart ||
                    banner.effectiveUndoDraftIds.isNotEmpty) ...[
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Wrap(
                    spacing: SharedDesignTokens.spacingSm,
                    runSpacing: SharedDesignTokens.spacingXs,
                    children: [
                      if (canIgnoreCounterpart)
                        DaywellButton(
                          label: ignoreCta,
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: _isBusy
                              ? null
                              : () => _ignoreDraft(counterpartDraft),
                        ),
                      if (banner.effectiveUndoDraftIds.isNotEmpty)
                        DaywellButton(
                          label: 'Undo',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: _isBusy
                              ? null
                              : () =>
                                  _restoreDrafts(banner.effectiveUndoDraftIds),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          DaywellIconButton(
            icon: Icons.close,
            tooltip: 'Dismiss',
            iconSize: DaywellIconSize.md,
            foregroundColor: palette.foreground,
            onPressed: () => setState(() => _actionBanner = null),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailsDrawer(
    BuildContext context,
    FinanceSmsDraftModel draft,
  ) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final isExpanded = _expandedDetailsIds.contains(draft.id);
    final effPrincipalCents = draft.effectivePrincipalCents;
    final feesCents = draft.effectiveFeeCents;
    final smsOriginalTotalCents =
        FinanceSmsParsers.resolveFeeIncludedBaseCents(draft);
    final effTotalOutflowCents = draft.effectiveTotalOutflowCents;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: DaywellButton(
            label: isExpanded
                ? 'Hide details & original SMS'
                : 'Details & original SMS',
            variant: DaywellButtonVariant.text,
            size: DaywellButtonSize.compact,
            trailingIcon: isExpanded ? Icons.expand_less : Icons.expand_more,
            onPressed: () {
              setState(() {
                if (isExpanded) {
                  _expandedDetailsIds.remove(draft.id);
                } else {
                  _expandedDetailsIds.add(draft.id);
                }
              });
            },
          ),
        ),
        if (isExpanded)
          Container(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
            decoration: BoxDecoration(
              color: semantic.surfaceSubtle,
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
              border: Border.all(color: semantic.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (effPrincipalCents > 0)
                  _detailRow(
                    context,
                    'Principal',
                    FinanceUiFormatters.formatEtbCents(effPrincipalCents),
                  ),
                if (feesCents > 0) ...[
                  if (draft.reviewedFeeCents != null &&
                      draft.reviewedFeeCents != draft.totalFeesCents)
                    _detailRow(
                      context,
                      'Reviewed transfer fee',
                      FinanceUiFormatters.formatEtbCents(feesCents),
                    )
                  else ...[
                    if (draft.serviceFeeCents > 0)
                      _detailRow(
                        context,
                        'Service charge',
                        FinanceUiFormatters.formatEtbCents(
                          draft.serviceFeeCents,
                        ),
                      ),
                    if (draft.vatCents > 0)
                      _detailRow(
                        context,
                        'VAT (15%)',
                        FinanceUiFormatters.formatEtbCents(draft.vatCents),
                      ),
                    if (draft.otherChargesCents > 0)
                      _detailRow(
                        context,
                        'Other charges',
                        FinanceUiFormatters.formatEtbCents(
                          draft.otherChargesCents,
                        ),
                      ),
                  ],
                ],
                if (draft.totalAmountCents != null)
                  _detailRow(
                    context,
                    'SMS original deduction',
                    FinanceUiFormatters.formatEtbCents(smsOriginalTotalCents),
                  ),
                if (effTotalOutflowCents != smsOriginalTotalCents ||
                    draft.totalAmountCents == null)
                  _detailRow(
                    context,
                    'Total bank deduction',
                    FinanceUiFormatters.formatEtbCents(effTotalOutflowCents),
                  ),
                if (draft.reportedBalanceCents != null)
                  _detailRow(
                    context,
                    'SMS balance',
                    FinanceUiFormatters.formatEtbCents(
                      draft.reportedBalanceCents!,
                    ),
                  ),
                if (draft.accountHint != null)
                  _detailRow(context, 'Account hint', draft.accountHint!),
                if (draft.transactionReference != null)
                  _detailRow(context, 'Reference', draft.transactionReference!),
                if (draft.receiptUrl != null)
                  _detailRow(context, 'Receipt ref', draft.receiptUrl!),
                const SizedBox(height: SharedDesignTokens.spacingXs),
                Container(
                  padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
                  decoration: BoxDecoration(
                    color: semantic.card,
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                    border: Border.all(color: semantic.border),
                  ),
                  child: Text(
                    draft.rawSmsText,
                    style: textTheme.bodySmall?.copyWith(
                      color: semantic.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _detailRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: SharedDesignTokens.spacingXs),
      child: FinanceMetricRow(
        label: label,
        value: value,
        padding: EdgeInsets.zero,
      ),
    );
  }

  Widget _buildInlineEditor(
    BuildContext context, {
    required FinanceSmsDraftModel draft,
    required List<AccountModel> allAccounts,
    required List<AccountModel> spendableAccounts,
    required List<AccountModel> transferableAccounts,
    required List<TransactionCategoryModel> categories,
    FinanceSmsDraftModel? counterpart,
  }) {
    final working = _workingEdit;
    if (_editingDraftId != draft.id || working == null) {
      return const SizedBox.shrink();
    }
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final resolvedAmounts = _resolveEditFeeAndPrincipal(draft, working);
    final effPrincipalCents = resolvedAmounts.valid
        ? resolvedAmounts.principalCents
        : draft.effectivePrincipalCents;
    final feesCents = resolvedAmounts.valid
        ? resolvedAmounts.feeCents
        : draft.effectiveFeeCents;
    final totalReportedCents = resolvedAmounts.valid
        ? resolvedAmounts.totalOutflowCents
        : draft.effectiveTotalOutflowCents;
    final smsOriginalTotalCents =
        FinanceSmsParsers.resolveFeeIncludedBaseCents(draft);

    final effectiveClass = working.effectiveClassification;
    final isTransferEdit = effectiveClass == SmsApprovalClassification.transfer;
    final isIncomeEdit = effectiveClass == SmsApprovalClassification.income;
    final isLendEdit = effectiveClass == SmsApprovalClassification.lend;
    final isBorrowEdit = effectiveClass == SmsApprovalClassification.borrow;
    final isRepayEdit = effectiveClass == SmsApprovalClassification.repayDebt;
    final isCollectEdit =
        effectiveClass == SmsApprovalClassification.collectRepayment;
    final isNewDebtEdit = effectiveClass.isNewDebtClassification;
    final isSettlementEdit = effectiveClass.isSettlementClassification;
    final isDebtEdit = effectiveClass.isDebtClassification;
    final isCreditFeeOutsideEdit = isBorrowEdit || isCollectEdit;
    final allowedChoices =
        SmsApprovalClassification.allowedForDirection(draft.direction);

    final pool = isTransferEdit ? transferableAccounts : spendableAccounts;
    final catType = isIncomeEdit ? 'income' : 'expense';
    final categoryItems =
        FinanceUiFormatters.buildCategoryDropdownItemsWithPreserved(
      categories,
      type: catType,
      preserveCategoryId: working.categoryId,
    );
    final feeCategoryItems = FinanceUiFormatters.buildFeeCategoryDropdownItems(
      categories,
      preserveCategoryId: working.feeCategoryId,
    );
    final feeCategory =
        categories.where((c) => c.id == working.feeCategoryId).firstOrNull;
    final feeCatName = feeCategory?.name ?? 'Bank & Service Fees';

    final fromName =
        _accountNameById(allAccounts, working.accountId, 'Source account');
    final toName = _accountNameById(
      allAccounts,
      working.destinationAccountId,
      'Destination account',
    );
    final destAccounts = transferableAccounts
        .where((a) => a.id != working.accountId)
        .toList(growable: false);
    final hasValidDest =
        destAccounts.any((a) => a.id == working.destinationAccountId);
    final liveState = widget.controller.state;
    final activeParties =
        liveState.parties.where((p) => !p.isArchived).toList(growable: false);
    final hasValidSelectedParty = working.partyId != null &&
        activeParties.any((p) => p.id == working.partyId);
    final settlementDebtPool = isRepayEdit
        ? _eligibleSettlementDebts(liveState, debtType: DebtType.payable)
        : isCollectEdit
            ? _eligibleSettlementDebts(liveState, debtType: DebtType.receivable)
            : const <DebtModel>[];
    final matchedSelectedDebt = (isSettlementEdit && working.debtId != null)
        ? settlementDebtPool.where((d) => d.id == working.debtId).firstOrNull
        : null;
    final hasValidSelectedDebt = matchedSelectedDebt != null;
    final isSettlementOverpayment = matchedSelectedDebt != null &&
        effPrincipalCents > matchedSelectedDebt.outstandingCents;
    final matchedApprovedInEdit = isDebtEdit
        ? null
        : FinanceReconciliationHelper.findMatchedApprovedTransferCounterpart(
            draft: draft.copyWith(
              reviewedClassification: effectiveClass,
              reviewedPrincipalCents: effPrincipalCents,
              reviewedFeeCents: feesCents,
            ),
            allDrafts: liveState.smsDrafts,
            accounts: allAccounts,
            entries: liveState.journalEntries,
            postings: liveState.postings,
            selectedAccountId: working.accountId,
          );

    final principalText = FinanceUiFormatters.formatEtbCents(effPrincipalCents);
    final feeText = FinanceUiFormatters.formatEtbCents(feesCents);
    final totalDeductedText = FinanceUiFormatters.formatEtbCents(
      totalReportedCents,
    );
    final parsedDueDate =
        working.dueDate != null && working.dueDate!.trim().isNotEmpty
            ? CalendarDate.tryParse(working.dueDate!.trim())
            : null;
    final hasSmsFeeBreakdown = draft.serviceFeeCents > 0 ||
        draft.vatCents > 0 ||
        draft.otherChargesCents > 0;
    final isSmsDetectedFee = feesCents > 0 && feesCents == draft.totalFeesCents;

    return Container(
      padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      decoration: BoxDecoration(
        color: semantic.surfaceSubtle,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
        border: Border.all(color: semantic.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _detailRow(context, 'Principal', principalText),
              if (feesCents > 0 && !isIncomeEdit)
                _detailRow(context, 'Transaction fee', feeText),
              if (!isCreditFeeOutsideEdit && !isIncomeEdit)
                _detailRow(context, 'Total deducted', totalDeductedText),
              if (smsOriginalTotalCents != totalReportedCents ||
                  isCreditFeeOutsideEdit)
                Text(
                  isCreditFeeOutsideEdit
                      ? 'Original SMS credit: '
                          '${FinanceUiFormatters.formatEtbCents(
                          smsOriginalTotalCents,
                        )}'
                      : 'Original SMS total: '
                          '${FinanceUiFormatters.formatEtbCents(
                          smsOriginalTotalCents,
                        )}',
                  style: textTheme.labelSmall?.copyWith(
                    color: semantic.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const Divider(height: SharedDesignTokens.spacingMd),
          DaywellTextField(
            key: ValueKey(
              '${draft.id}-principal-$_editSessionNonce-$_principalSyncNonce',
            ),
            initialValue: working.principalInput,
            label: isCreditFeeOutsideEdit
                ? 'Principal (ETB · fees stay outside debt)'
                : 'Principal (ETB)',
            hintText: '0.00',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (val) {
              setState(() {
                final latest = _workingEdit ?? working;
                _workingEdit = _syncSplitWithDraftAmounts(
                  draft,
                  latest.copyWith(
                    principalInput: val,
                    principalManuallyEdited: true,
                  ),
                );
                _draftErrors.remove(draft.id);
              });
            },
          ),
          if (!resolvedAmounts.valid &&
              working.principalManuallyEdited &&
              resolvedAmounts.error != null) ...[
            const SizedBox(height: SharedDesignTokens.spacingXxs),
            Text(
              resolvedAmounts.error!,
              style: textTheme.bodySmall?.copyWith(color: semantic.error),
            ),
          ] else if (working.principalManuallyEdited &&
              feesCents > 0 &&
              !isCreditFeeOutsideEdit &&
              !isIncomeEdit) ...[
            const SizedBox(height: SharedDesignTokens.spacingXxs),
            Text(
              working.feeIncludedInSmsAmount &&
                      resolvedAmounts.differsFromSmsTotal
                  ? 'Principal ($principalText) + fee ($feeText) = '
                      '$totalDeductedText differs from original SMS total '
                      '(${FinanceUiFormatters.formatEtbCents(resolvedAmounts.smsTotalCents)}). '
                      'Keep this total or toggle "Fee is included in SMS total" '
                      'to recalculate from the SMS.'
                  : 'Your fee stays at $feeText (your personal expense). '
                      '${working.feeIncludedInSmsAmount ? 'Fee-inclusive mode stays on.' : 'Fee-on-top mode stays on.'}',
              style: textTheme.labelSmall?.copyWith(
                color: working.feeIncludedInSmsAmount &&
                        resolvedAmounts.differsFromSmsTotal
                    ? semantic.warning
                    : semantic.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: SharedDesignTokens.spacingSm),
          Text(
            'Classification',
            style: textTheme.labelMedium?.copyWith(
              color: semantic.textSecondary,
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          Wrap(
            spacing: SharedDesignTokens.spacingXs,
            runSpacing: SharedDesignTokens.spacingXs,
            children: [
              for (final choice in allowedChoices)
                ChoiceChip(
                  label: Text(_stage3b4aChoiceLabel(choice)),
                  selected: effectiveClass == choice,
                  onSelected: (selected) {
                    if (!selected) return;
                    final latest = _workingEdit ?? working;
                    final nextIsTransfer =
                        choice == SmsApprovalClassification.transfer;
                    final nextIsIncome =
                        choice == SmsApprovalClassification.income;
                    final nextPool = nextIsTransfer
                        ? transferableAccounts
                        : spendableAccounts;
                    final keptAcc =
                        nextPool.any((a) => a.id == latest.accountId)
                            ? latest.accountId
                            : null;
                    final nextCatType = nextIsIncome ? 'income' : 'expense';
                    final nextCatPool = categories
                        .where((c) => !c.isArchived && c.type == nextCatType)
                        .toList(growable: false);
                    final hasKeptCat =
                        nextCatPool.any((c) => c.id == latest.categoryId);
                    final fallbackCatId = nextCatPool.isNotEmpty
                        ? nextCatPool.first.id
                        : (nextIsIncome ? 'cat-other-inc' : 'cat-other-exp');
                    final keptCat =
                        hasKeptCat ? latest.categoryId : fallbackCatId;
                    final String? nextDest;
                    if (nextIsTransfer) {
                      nextDest = _resolveNextTransferDestination(
                        draft: draft,
                        nextSourceAccountId: keptAcc,
                        currentDestinationAccountId:
                            latest.destinationAccountId,
                        allAccounts: allAccounts,
                        transferableAccounts: transferableAccounts,
                      );
                    } else {
                      nextDest = latest.destinationAccountId;
                    }
                    final nextDebtPool = choice ==
                            SmsApprovalClassification.repayDebt
                        ? _eligibleSettlementDebts(
                            liveState,
                            debtType: DebtType.payable,
                          )
                        : choice == SmsApprovalClassification.collectRepayment
                            ? _eligibleSettlementDebts(
                                liveState,
                                debtType: DebtType.receivable,
                              )
                            : const <DebtModel>[];
                    final keptDebtId =
                        nextDebtPool.any((d) => d.id == latest.debtId)
                            ? latest.debtId
                            : null;
                    setState(() {
                      _workingEdit = latest.copyWith(
                        finalClassification: choice,
                        finalType: choice.baseSuggestedType,
                        accountId: keptAcc,
                        clearAccountId: keptAcc == null,
                        destinationAccountId: nextDest,
                        clearDestinationAccountId: nextDest == null,
                        debtId: keptDebtId,
                        clearDebtId: keptDebtId == null,
                        categoryId: keptCat,
                        feeIncludedInSmsAmount: (choice ==
                                    SmsApprovalClassification.borrow ||
                                choice ==
                                    SmsApprovalClassification.collectRepayment)
                            ? false
                            : latest.feeIncludedInSmsAmount,
                        feeModeExplicitlyChosen:
                            (choice == SmsApprovalClassification.borrow ||
                                    choice ==
                                        SmsApprovalClassification
                                            .collectRepayment ||
                                    choice == SmsApprovalClassification.income)
                                ? true
                                : latest.feeModeExplicitlyChosen,
                        clearSplitAllocations:
                            choice != SmsApprovalClassification.expense,
                      );
                      _draftErrors.remove(draft.id);
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          DaywellDropdownField<String>(
            label: isTransferEdit
                ? 'From account'
                : (isIncomeEdit || isCollectEdit)
                    ? 'Deposit into account'
                    : isBorrowEdit
                        ? 'Receive borrowed money into'
                        : isLendEdit
                            ? 'Lend from account'
                            : 'Paid from account',
            hintText:
                pool.isEmpty ? 'No active ETB account' : 'Select account...',
            value: pool.any((a) => a.id == working.accountId)
                ? working.accountId
                : null,
            items: [
              for (final acc in pool)
                DropdownMenuItem(
                  value: acc.id,
                  child: Text(acc.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (val) {
              setState(() {
                final latest = _workingEdit ?? working;
                final String? nextDest;
                if (latest.effectiveClassification ==
                    SmsApprovalClassification.transfer) {
                  nextDest = _resolveNextTransferDestination(
                    draft: draft,
                    nextSourceAccountId: val,
                    currentDestinationAccountId: latest.destinationAccountId,
                    allAccounts: allAccounts,
                    transferableAccounts: transferableAccounts,
                  );
                } else {
                  nextDest = latest.destinationAccountId;
                }
                final cleanedSplits = latest.splitAllocations
                    ?.map(
                      (row) => row.type == SmsSplitAllocationType.transfer &&
                              row.destinationAccountId == val
                          ? row.copyWith(clearDestinationAccountId: true)
                          : row,
                    )
                    .toList(growable: false);
                _workingEdit = latest.copyWith(
                  accountId: val,
                  clearAccountId: val == null || val.trim().isEmpty,
                  destinationAccountId: nextDest,
                  clearDestinationAccountId: nextDest == null,
                  splitAllocations: cleanedSplits,
                );
              });
            },
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          if (isTransferEdit) ...[
            DaywellDropdownField<String>(
              label: 'To account',
              hintText: 'Select destination...',
              value: hasValidDest ? working.destinationAccountId : null,
              items: [
                for (final acc in destAccounts)
                  DropdownMenuItem(
                    value: acc.id,
                    child: Text(acc.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (val) => setState(() {
                final latest = _workingEdit ?? working;
                _workingEdit = latest.copyWith(
                  destinationAccountId: val,
                  clearDestinationAccountId: val == null || val.trim().isEmpty,
                );
              }),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(
              'Money moves out of $fromName and into $toName.',
              style: textTheme.bodySmall?.copyWith(
                color: semantic.textSecondary,
              ),
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ] else if (isNewDebtEdit) ...[
            DaywellDropdownField<String>(
              label: isLendEdit
                  ? 'Person receiving money'
                  : 'Person or organization lending money',
              hintText: activeParties.isEmpty
                  ? 'No people yet — create one'
                  : (isLendEdit
                      ? 'Select person...'
                      : 'Select person or organization...'),
              value: hasValidSelectedParty ? working.partyId : null,
              items: [
                for (final party in activeParties)
                  DropdownMenuItem(
                    value: party.id,
                    child: Text(party.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (val) => setState(() {
                final latest = _workingEdit ?? working;
                _workingEdit = latest.copyWith(
                  partyId: val,
                  clearPartyId: val == null || val.trim().isEmpty,
                );
                _draftErrors.remove(draft.id);
              }),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Wrap(
              spacing: SharedDesignTokens.spacingSm,
              runSpacing: SharedDesignTokens.spacingXs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                DaywellButton(
                  label: '+ New person',
                  variant: DaywellButtonVariant.outlined,
                  size: DaywellButtonSize.compact,
                  onPressed: _isBusy
                      ? null
                      : () async {
                          final created =
                              await PeopleBalancesSheets.showPartyFormSheet(
                            context,
                            controller: widget.controller,
                          );
                          if (created != null && mounted) {
                            setState(() {
                              final latest = _workingEdit ?? working;
                              _workingEdit = latest.copyWith(
                                partyId: created.id,
                              );
                              _draftErrors.remove(draft.id);
                            });
                          }
                        },
                ),
                DaywellButton(
                  label: parsedDueDate != null
                      ? 'Due: ${SharedDateFormatter.formatDual(parsedDueDate, useAmharic: false)}'
                      : 'Set due date',
                  variant: DaywellButtonVariant.text,
                  size: DaywellButtonSize.compact,
                  onPressed: () async {
                    final latest = _workingEdit ?? working;
                    final currentDue = latest.dueDate != null
                        ? CalendarDate.tryParse(latest.dueDate!)
                        : null;
                    final picked = await FinanceUiFormatters.pickCalendarDate(
                      context,
                      initialDate: currentDue ?? latest.occurrenceDate,
                    );
                    if (picked != null && mounted) {
                      setState(() {
                        final cur = _workingEdit ?? latest;
                        _workingEdit = cur.copyWith(
                          dueDate: picked.toIsoString(),
                        );
                      });
                    }
                  },
                ),
                if (parsedDueDate != null)
                  DaywellButton(
                    label: 'Clear due date',
                    variant: DaywellButtonVariant.text,
                    size: DaywellButtonSize.compact,
                    onPressed: () => setState(() {
                      final cur = _workingEdit ?? working;
                      _workingEdit = cur.copyWith(clearDueDate: true);
                    }),
                  ),
              ],
            ),
            if (!hasValidSelectedParty) ...[
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Text(
                'Explicit selection required — SMS names are never auto-assigned.',
                style: textTheme.labelSmall?.copyWith(color: semantic.warning),
              ),
            ],
            const SizedBox(height: SharedDesignTokens.spacingXs),
            DaywellStatusBanner(
              tone: DaywellStatusTone.info,
              message: isLendEdit
                  ? 'Creates a receivable in People & Balances (fees excluded).'
                  : 'Creates a payable in People & Balances (fees excluded).',
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ] else if (isSettlementEdit) ...[
            if (settlementDebtPool.isEmpty)
              DaywellStatusBanner(
                tone: DaywellStatusTone.warning,
                message: isRepayEdit
                    ? 'No active ETB payable debts found in People & Balances. Repayments only settle an existing debt and never create a new debt.'
                    : 'No active ETB receivable debts found in People & Balances. Collections only settle an existing receivable and never create a new debt.',
              )
            else
              DaywellDropdownField<String>(
                label: isRepayEdit
                    ? 'Payable debt to repay'
                    : 'Receivable debt to collect',
                hintText: isRepayEdit
                    ? 'Select payable debt...'
                    : 'Select receivable debt...',
                value: hasValidSelectedDebt ? working.debtId : null,
                items: [
                  for (final debt in settlementDebtPool)
                    DropdownMenuItem(
                      value: debt.id,
                      child: Text(
                        _formatDebtOptionLabel(debt, liveState.parties),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (val) => setState(() {
                  final latest = _workingEdit ?? working;
                  _workingEdit = latest.copyWith(
                    debtId: val,
                    clearDebtId: val == null || val.trim().isEmpty,
                  );
                  _draftErrors.remove(draft.id);
                }),
              ),
            if (settlementDebtPool.isNotEmpty && !hasValidSelectedDebt) ...[
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Text(
                'Explicit debt selection required — repayments never create a new debt.',
                style: textTheme.labelSmall?.copyWith(color: semantic.warning),
              ),
            ],
            if (matchedSelectedDebt != null) ...[
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Container(
                padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
                decoration: BoxDecoration(
                  color: semantic.card,
                  borderRadius:
                      BorderRadius.circular(SharedDesignTokens.radiusSm),
                  border: Border.all(
                    color: isSettlementOverpayment
                        ? semantic.error
                        : semantic.border,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _detailRow(
                      context,
                      'Person',
                      _debtPartyLabel(matchedSelectedDebt, liveState.parties),
                    ),
                    _detailRow(
                      context,
                      'Remaining before',
                      FinanceUiFormatters.formatEtbCents(
                        matchedSelectedDebt.outstandingCents,
                      ),
                    ),
                    _detailRow(
                      context,
                      isRepayEdit ? 'SMS repayment' : 'SMS collection',
                      FinanceUiFormatters.formatEtbCents(effPrincipalCents),
                    ),
                    _detailRow(
                      context,
                      isSettlementOverpayment
                          ? 'Exceeds remaining by'
                          : 'Remaining after',
                      isSettlementOverpayment
                          ? FinanceUiFormatters.formatEtbCents(
                              effPrincipalCents -
                                  matchedSelectedDebt.outstandingCents,
                            )
                          : '${FinanceUiFormatters.formatEtbCents(matchedSelectedDebt.outstandingCents - effPrincipalCents)}${(matchedSelectedDebt.outstandingCents - effPrincipalCents) == 0 ? ' (Settled)' : ' (Partial)'}',
                    ),
                  ],
                ),
              ),
              if (isSettlementOverpayment) ...[
                const SizedBox(height: SharedDesignTokens.spacingXs),
                DaywellStatusBanner(
                  tone: DaywellStatusTone.error,
                  message:
                      'Settlement amount (${FinanceUiFormatters.formatEtbCents(effPrincipalCents)}) exceeds the remaining debt balance (${FinanceUiFormatters.formatEtbCents(matchedSelectedDebt.outstandingCents)}). Verify fees or select the matching debt before approving.',
                ),
              ] else ...[
                const SizedBox(height: SharedDesignTokens.spacingXs),
                DaywellStatusBanner(
                  tone: DaywellStatusTone.info,
                  message: isRepayEdit
                      ? 'Settles this payable in People & Balances (fees stay your personal expense).'
                      : 'Settles this receivable in People & Balances (never creates a new debt).',
                ),
              ],
            ],
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ] else if (!working.isSplitActive) ...[
            DaywellDropdownField<String>(
              label: 'Category',
              value: categoryItems.any((i) => i.value == working.categoryId)
                  ? working.categoryId
                  : null,
              items: categoryItems,
              onChanged: (val) => setState(() {
                final latest = _workingEdit ?? working;
                _workingEdit = latest.copyWith(categoryId: val);
              }),
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
          if (!isIncomeEdit) ...[
            DaywellTextField(
              key: ValueKey('${draft.id}-fee-$_editSessionNonce'),
              initialValue: working.feeInput,
              label: isCreditFeeOutsideEdit
                  ? 'Transaction fee (ETB · optional, never added to debt)'
                  : 'Transaction fee (ETB · your expense)',
              hintText: '0.00',
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (val) {
                setState(() {
                  final latest = _workingEdit ?? working;
                  final prevRaw = latest.feeInput.trim();
                  final prevFeeCents = prevRaw.isEmpty
                      ? 0
                      : (FinanceSmsParsers.parseSmsAmountToCents(prevRaw) ?? 0);
                  final nextRaw = val.trim();
                  final nextFeeCents = nextRaw.isEmpty
                      ? 0
                      : (FinanceSmsParsers.parseSmsAmountToCents(nextRaw) ??
                          -1);
                  final nextFeeModeExplicit = (isCreditFeeOutsideEdit ||
                          isIncomeEdit ||
                          draft.totalFeesCents > 0 ||
                          nextFeeCents == 0)
                      ? true
                      : (prevFeeCents == 0 && nextFeeCents > 0)
                          ? false
                          : latest.feeModeExplicitlyChosen;
                  final updatedFeeState = latest.copyWith(
                    feeInput: val,
                    feeModeExplicitlyChosen: nextFeeModeExplicit,
                  );
                  final feeSynced = _syncSplitWithDraftAmounts(
                    draft,
                    updatedFeeState,
                  );
                  if (!feeSynced.principalManuallyEdited &&
                      feeSynced.feeIncludedInSmsAmount &&
                      feeSynced.feeModeExplicitlyChosen) {
                    final recalculated =
                        _resolveEditFeeAndPrincipal(draft, feeSynced);
                    if (recalculated.valid) {
                      _principalSyncNonce++;
                      _workingEdit = feeSynced.copyWith(
                        principalInput: _formatCentsForInput(
                          recalculated.principalCents,
                        ),
                      );
                    } else {
                      _workingEdit = feeSynced;
                    }
                  } else {
                    _workingEdit = feeSynced;
                  }
                  _draftErrors.remove(draft.id);
                });
              },
            ),
            const SizedBox(height: SharedDesignTokens.spacingXxs),
            if (feesCents > 0) ...[
              Wrap(
                spacing: SharedDesignTokens.spacingXs,
                runSpacing: SharedDesignTokens.spacingXxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DaywellStatusBadge(
                    label: isSmsDetectedFee
                        ? 'Detected from SMS'
                        : 'Entered manually',
                    tone: isSmsDetectedFee
                        ? DaywellStatusTone.info
                        : DaywellStatusTone.warning,
                    showIcon: false,
                  ),
                  if (isSmsDetectedFee && hasSmsFeeBreakdown)
                    Text(
                      [
                        if (draft.serviceFeeCents > 0)
                          'Service '
                              '${FinanceUiFormatters.formatEtbCents(
                            draft.serviceFeeCents,
                          )}',
                        if (draft.vatCents > 0)
                          'VAT '
                              '${FinanceUiFormatters.formatEtbCents(
                            draft.vatCents,
                          )}',
                        if (draft.otherChargesCents > 0)
                          'Other '
                              '${FinanceUiFormatters.formatEtbCents(
                            draft.otherChargesCents,
                          )}',
                      ].join(' · '),
                      style: textTheme.labelSmall?.copyWith(
                        color: semantic.textMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
            ] else ...[
              Text(
                'No fee recorded. Leave blank or 0.00 if no fee was charged.',
                style: textTheme.labelSmall?.copyWith(
                  color: semantic.textMuted,
                ),
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
            ],
            if (!resolvedAmounts.valid &&
                !working.principalManuallyEdited &&
                resolvedAmounts.error != null) ...[
              Text(
                resolvedAmounts.error!,
                style: textTheme.bodySmall?.copyWith(color: semantic.error),
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
            ],
            if (feesCents > 0) ...[
              if (!isCreditFeeOutsideEdit) ...[
                if (!working.feeModeExplicitlyChosen) ...[
                  DaywellStatusBanner(
                    tone: DaywellStatusTone.warning,
                    message: 'Confirm whether the $feeText fee is included in '
                        '${FinanceUiFormatters.formatEtbCents(smsOriginalTotalCents)} '
                        'or charged on top before approving.',
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Wrap(
                    spacing: SharedDesignTokens.spacingXs,
                    runSpacing: SharedDesignTokens.spacingXs,
                    children: [
                      DaywellButton(
                        label: 'Included in SMS total',
                        variant: DaywellButtonVariant.outlined,
                        size: DaywellButtonSize.compact,
                        onPressed: () {
                          setState(() {
                            final latest = _workingEdit ?? working;
                            var nextState = latest.copyWith(
                              feeIncludedInSmsAmount: true,
                              feeModeExplicitlyChosen: true,
                              principalManuallyEdited: false,
                            );
                            final recalculated =
                                _resolveEditFeeAndPrincipal(draft, nextState);
                            if (recalculated.valid) {
                              nextState = nextState.copyWith(
                                principalInput: _formatCentsForInput(
                                  recalculated.principalCents,
                                ),
                              );
                              _principalSyncNonce++;
                            }
                            _workingEdit = _syncSplitWithDraftAmounts(
                              draft,
                              nextState,
                            );
                            _draftErrors.remove(draft.id);
                          });
                        },
                      ),
                      DaywellButton(
                        label: 'Charged on top',
                        variant: DaywellButtonVariant.outlined,
                        size: DaywellButtonSize.compact,
                        onPressed: () {
                          setState(() {
                            final latest = _workingEdit ?? working;
                            final nextState = latest.copyWith(
                              feeIncludedInSmsAmount: false,
                              feeModeExplicitlyChosen: true,
                            );
                            _workingEdit = _syncSplitWithDraftAmounts(
                              draft,
                              nextState,
                            );
                            _draftErrors.remove(draft.id);
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                ],
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: colorScheme.primary,
                  value: working.feeIncludedInSmsAmount,
                  title: Text(
                    'Fee is included in SMS total '
                    '(${FinanceUiFormatters.formatEtbCents(
                      smsOriginalTotalCents,
                    )})',
                    style: textTheme.bodySmall?.copyWith(
                      color: semantic.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Principal = SMS total minus fee (prevents '
                    'double-counting). Fee is always your expense.',
                    style: textTheme.labelSmall?.copyWith(
                      color: semantic.textMuted,
                    ),
                  ),
                  onChanged: (checked) {
                    setState(() {
                      final latest = _workingEdit ?? working;
                      final isChecked = checked ?? false;
                      var nextState = latest.copyWith(
                        feeIncludedInSmsAmount: isChecked,
                        feeModeExplicitlyChosen: true,
                        principalManuallyEdited:
                            isChecked ? false : latest.principalManuallyEdited,
                      );
                      if (isChecked) {
                        final recalculated =
                            _resolveEditFeeAndPrincipal(draft, nextState);
                        if (recalculated.valid) {
                          nextState = nextState.copyWith(
                            principalInput: _formatCentsForInput(
                              recalculated.principalCents,
                            ),
                          );
                          _principalSyncNonce++;
                        }
                      }
                      _workingEdit = _syncSplitWithDraftAmounts(
                        draft,
                        nextState,
                      );
                      _draftErrors.remove(draft.id);
                    });
                  },
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.only(
                    bottom: SharedDesignTokens.spacingXs,
                  ),
                  child: Text(
                    isCollectEdit
                        ? 'Recorded strictly as your personal fee '
                            '($feeCatName). Never reduces or inflates the '
                            'receivable collection.'
                        : 'Recorded strictly as your personal fee '
                            '($feeCatName). Never included in borrowed '
                            'principal.',
                    style: textTheme.labelSmall?.copyWith(
                      color: semantic.textSecondary,
                    ),
                  ),
                ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
              DaywellDropdownField<String>(
                label: 'Fee category',
                value: feeCategoryItems
                        .where((i) => i.value == working.feeCategoryId)
                        .isNotEmpty
                    ? working.feeCategoryId
                    : null,
                items: feeCategoryItems,
                onChanged: (val) {
                  if (val != null) {
                    setState(() {
                      final latest = _workingEdit ?? working;
                      _workingEdit = latest.copyWith(feeCategoryId: val);
                    });
                  }
                },
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
            ],
          ],
          Wrap(
            spacing: SharedDesignTokens.spacingSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Date: ${SharedDateFormatter.formatDual(working.occurrenceDate, useAmharic: false)}',
                style: textTheme.bodySmall?.copyWith(
                  color: semantic.textSecondary,
                ),
              ),
              DaywellButton(
                label: 'Change Date',
                variant: DaywellButtonVariant.text,
                size: DaywellButtonSize.compact,
                onPressed: () async {
                  final current = _workingEdit ?? working;
                  final picked = await FinanceUiFormatters.pickCalendarDate(
                    context,
                    initialDate: current.occurrenceDate,
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      final latest = _workingEdit ?? current;
                      _workingEdit = latest.copyWith(occurrenceDate: picked);
                    });
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          DaywellTextField(
            key: ValueKey('${draft.id}-desc-$_editSessionNonce'),
            initialValue: working.description,
            label: 'Description',
            onChanged: (val) {
              final latest = _workingEdit ?? working;
              _workingEdit = latest.copyWith(description: val);
            },
          ),
          if (!isTransferEdit && !isDebtEdit) ...[
            const SizedBox(height: SharedDesignTokens.spacingSm),
            DaywellTextField(
              key: ValueKey('${draft.id}-payee-$_editSessionNonce'),
              initialValue: working.payee,
              label: 'Payee / Counterparty (optional)',
              onChanged: (val) {
                final latest = _workingEdit ?? working;
                _workingEdit = latest.copyWith(payee: val);
              },
            ),
          ],
          if (!isIncomeEdit && feesCents > 0 && !working.isSplitActive) ...[
            const SizedBox(height: SharedDesignTokens.spacingSm),
            Container(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
              decoration: BoxDecoration(
                color: semantic.card,
                borderRadius:
                    BorderRadius.circular(SharedDesignTokens.radiusSm),
                border: Border.all(color: semantic.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Accounting preview',
                    style: textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  _detailRow(
                    context,
                    isTransferEdit
                        ? 'Transfer amount'
                        : isLendEdit
                            ? 'Debt principal lent (person owes)'
                            : isBorrowEdit
                                ? 'Debt principal borrowed (you owe)'
                                : isRepayEdit
                                    ? 'Debt principal repaid'
                                    : isCollectEdit
                                        ? 'Receivable principal collected'
                                        : 'Expense amount',
                    FinanceUiFormatters.formatEtbCents(effPrincipalCents),
                  ),
                  _detailRow(
                    context,
                    'Your bank fee ($feeCatName)',
                    FinanceUiFormatters.formatEtbCents(feesCents),
                  ),
                  if (!isCreditFeeOutsideEdit)
                    _detailRow(
                      context,
                      'Total bank deduction',
                      FinanceUiFormatters.formatEtbCents(totalReportedCents),
                    ),
                ],
              ),
            ),
          ],
          if (effectiveClass == SmsApprovalClassification.expense)
            ...() {
              final activeParties = widget.controller.state.parties
                  .where((p) => !p.isArchived)
                  .toList(growable: false);
              final currentSplitRaw = working.splitAllocations;
              final currentSplit = currentSplitRaw != null
                  ? FinanceSmsParsers.ensureDefaultSplitFeeAssignment(
                      currentSplitRaw,
                      feesCents,
                    )
                  : null;
              final splitValidation = currentSplit != null
                  ? FinanceSmsParsers.validateSmsSplitAllocations(
                      originalCents: totalReportedCents,
                      feeCents: feesCents,
                      allocations: currentSplit,
                      sourceAccountId: working.accountId,
                      accounts: allAccounts,
                      categories: widget.controller.state.categories,
                      parties: widget.controller.state.parties,
                    )
                  : null;
              List<SmsSplitAllocationModel> readLatestSplit() =>
                  List<SmsSplitAllocationModel>.from(
                    (_workingEdit ?? working).splitAllocations ??
                        currentSplit ??
                        const <SmsSplitAllocationModel>[],
                  );
              void updateSplitState(
                List<SmsSplitAllocationModel> nextRows, {
                bool? finalPortionManualOverride,
              }) {
                setState(() {
                  final latest = _workingEdit ?? working;
                  _workingEdit = latest.copyWith(
                    splitAllocations: nextRows,
                    finalPortionManualOverride: finalPortionManualOverride,
                  );
                  _draftErrors.remove(draft.id);
                });
              }

              return <Widget>[
                const SizedBox(height: SharedDesignTokens.spacingSm),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: SharedDesignTokens.spacingSm,
                  runSpacing: SharedDesignTokens.spacingXs,
                  children: [
                    Text(
                      currentSplit != null
                          ? 'Split transactions (${currentSplit.length})'
                          : 'Split into independent expenses, receivables, or '
                              'transfers',
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                        fontWeight:
                            currentSplit != null ? FontWeight.w600 : null,
                      ),
                    ),
                    DaywellButton(
                      label: currentSplit != null
                          ? 'Cancel split'
                          : 'Split transaction',
                      leadingIcon:
                          currentSplit != null ? Icons.close : Icons.call_split,
                      variant: DaywellButtonVariant.outlined,
                      size: DaywellButtonSize.compact,
                      onPressed: _isBusy
                          ? null
                          : () {
                              setState(() {
                                final latest = _workingEdit ?? working;
                                if (latest.splitAllocations != null) {
                                  _workingEdit = latest.copyWith(
                                    clearSplitAllocations: true,
                                  );
                                } else {
                                  const fallbackCat = SystemControlAccounts
                                      .canonicalDefaultExpenseCategoryId;
                                  final defaultCat = latest.categoryId ??
                                      (categoryItems.isNotEmpty
                                          ? categoryItems.first.value
                                          : fallbackCat);
                                  final initialized = FinanceSmsParsers
                                      .initializeSmsSplitAllocations(
                                    totalAmountCents: totalReportedCents,
                                    defaultCategoryId: defaultCat,
                                    defaultOccurrenceDate:
                                        latest.occurrenceDate.toIsoString(),
                                    feeCents: feesCents,
                                  );
                                  _workingEdit = latest.copyWith(
                                    splitAllocations: initialized,
                                    finalPortionManualOverride: false,
                                  );
                                }
                                _editSessionNonce++;
                                _selectedSplitIndex = 0;
                                _draftErrors.remove(draft.id);
                              });
                            },
                    ),
                  ],
                ),
                if (currentSplit != null && splitValidation != null) ...[
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  Wrap(
                    spacing: SharedDesignTokens.spacingSm,
                    runSpacing: SharedDesignTokens.spacingXs,
                    children: [
                      DaywellStatusBadge(
                        label: 'Total: '
                            '${FinanceUiFormatters.formatEtbCents(
                          splitValidation.originalCents,
                        )}',
                        tone: DaywellStatusTone.info,
                        showIcon: false,
                      ),
                      DaywellStatusBadge(
                        label: 'Allocated: '
                            '${FinanceUiFormatters.formatEtbCents(
                          splitValidation.allocatedCents,
                        )}',
                        tone: splitValidation.remainingCents == 0
                            ? DaywellStatusTone.success
                            : DaywellStatusTone.warning,
                        showIcon: false,
                      ),
                      DaywellStatusBadge(
                        label: splitValidation.remainingCents < 0
                            ? 'Excess: '
                                '${FinanceUiFormatters.formatEtbCents(
                                -splitValidation.remainingCents,
                              )}'
                            : 'Remaining: '
                                '${FinanceUiFormatters.formatEtbCents(
                                splitValidation.remainingCents,
                              )}',
                        tone: splitValidation.remainingCents == 0
                            ? DaywellStatusTone.success
                            : DaywellStatusTone.error,
                        showIcon: false,
                      ),
                      if (feesCents > 0)
                        DaywellStatusBadge(
                          label: 'Fee: '
                              '${FinanceUiFormatters.formatEtbCents(
                            feesCents,
                          )}',
                          tone: DaywellStatusTone.info,
                          showIcon: false,
                        ),
                    ],
                  ),
                  if (feesCents > 0) ...[
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                    Builder(
                      builder: (_) {
                        final assignedIndices = <int>[
                          for (var i = 0; i < currentSplit.length; i++)
                            if (currentSplit[i].feeAssigned) i,
                        ];
                        final tone = assignedIndices.length == 1
                            ? DaywellStatusTone.success
                            : assignedIndices.length > 1
                                ? DaywellStatusTone.error
                                : DaywellStatusTone.warning;
                        final message = assignedIndices.length == 1
                            ? 'Transaction fee: '
                                '${FinanceUiFormatters.formatEtbCents(
                                feesCents,
                              )} (your personal fee) reconciled on Split '
                                '${assignedIndices.first + 1}.'
                            : assignedIndices.length > 1
                                ? 'Transaction fee: '
                                    '${FinanceUiFormatters.formatEtbCents(
                                    feesCents,
                                  )} — Select exactly one split (currently '
                                    '${assignedIndices.length} selected).'
                                : 'Transaction fee: '
                                    '${FinanceUiFormatters.formatEtbCents(
                                    feesCents,
                                  )} (your personal fee) — Select which '
                                    'single split carries this fee before '
                                    'approving.';
                        return DaywellStatusBanner(
                          tone: tone,
                          message: message,
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  FinanceSmsSplitCarousel(
                    draftId: draft.id,
                    allocations: currentSplit,
                    feeCents: feesCents,
                    feeCategoryName: feeCatName,
                    finalPortionManualOverride:
                        working.finalPortionManualOverride,
                    sourceAccountName: allAccounts
                        .where((a) => a.id == working.accountId)
                        .firstOrNull
                        ?.name,
                    defaultOccurrenceDate: working.occurrenceDate,
                    categories: widget.controller.state.categories,
                    destAccounts: destAccounts,
                    parties: activeParties,
                    selectedIndex: _selectedSplitIndex.clamp(
                      0,
                      currentSplit.length - 1,
                    ),
                    onSelectedIndexChanged: (nextIdx) {
                      if (!mounted) return;
                      setState(() => _selectedSplitIndex = nextIdx);
                    },
                    onQuickAssignFee: (idx) {
                      final rows = readLatestSplit();
                      final updated = [
                        for (var i = 0; i < rows.length; i++)
                          rows[i].copyWith(feeAssigned: i == idx),
                      ];
                      updateSplitState(updated);
                    },
                    onInspectEdit: (idx) {
                      setState(() => _selectedSplitIndex = idx);
                      showFinanceSmsSplitPortionSheet(
                        context: context,
                        draftId: draft.id,
                        initialIndex: idx,
                        readAllocations: () =>
                            FinanceSmsParsers.ensureDefaultSplitFeeAssignment(
                          readLatestSplit(),
                          feesCents,
                        ),
                        readFinalPortionManualOverride: () =>
                            (_workingEdit ?? working)
                                .finalPortionManualOverride,
                        totalReportedCents: totalReportedCents,
                        feeCents: feesCents,
                        feeCategoryName: feeCatName,
                        defaultOccurrenceDate:
                            (_workingEdit ?? working).occurrenceDate,
                        categoryItems: categoryItems,
                        destAccounts: destAccounts,
                        activeParties: widget.controller.state.parties
                            .where((p) => !p.isArchived)
                            .toList(growable: false),
                        onUpdateAllocations: (
                          nextRows, {
                          bool? finalPortionManualOverride,
                        }) {
                          updateSplitState(
                            nextRows,
                            finalPortionManualOverride:
                                finalPortionManualOverride,
                          );
                        },
                        onCreateParty: () => showFinanceDialog<PartyModel?>(
                          context: context,
                          builder: (_) => _InlineNewPartyDialog(
                            onCreateParty: (name) =>
                                widget.controller.createParty(name: name),
                          ),
                        ),
                        onRemovedIndex: (removedIdx) {
                          if (!mounted) return;
                          setState(() {
                            final remainingLen =
                                (_workingEdit?.splitAllocations?.length ?? 1);
                            if (removedIdx >= remainingLen) {
                              _selectedSplitIndex = remainingLen - 1;
                            } else {
                              _selectedSplitIndex = removedIdx;
                            }
                            _editSessionNonce++;
                          });
                        },
                      );
                    },
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: DaywellButton(
                      label: '+ Add split',
                      variant: DaywellButtonVariant.secondary,
                      size: DaywellButtonSize.compact,
                      onPressed: () {
                        final latest = _workingEdit ?? working;
                        final defaultCat = latest.categoryId ??
                            (categoryItems.isNotEmpty
                                ? categoryItems.first.value
                                : SystemControlAccounts
                                    .canonicalDefaultExpenseCategoryId);
                        final res = FinanceSmsParsers.addSmsSplitPortion(
                          allocations: readLatestSplit(),
                          targetTotalCents: totalReportedCents,
                          defaultCategoryId: defaultCat,
                          defaultOccurrenceDate:
                              latest.occurrenceDate.toIsoString(),
                          feeCents: feesCents,
                        );
                        _editSessionNonce++;
                        _selectedSplitIndex = res.allocations.length - 1;
                        updateSplitState(
                          res.allocations,
                          finalPortionManualOverride:
                              res.finalPortionManualOverride,
                        );
                      },
                    ),
                  ),
                  if (!splitValidation.isValid &&
                      splitValidation.errors.isNotEmpty) ...[
                    for (final err in splitValidation.errors) ...[
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Text(
                        err,
                        style: textTheme.bodySmall?.copyWith(
                          color: semantic.error,
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  Container(
                    padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
                    decoration: BoxDecoration(
                      color: semantic.card,
                      borderRadius:
                          BorderRadius.circular(SharedDesignTokens.radiusSm),
                      border: Border.all(color: semantic.divider),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Accounting summary',
                          style: textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        _detailRow(
                          context,
                          'Original SMS total',
                          FinanceUiFormatters.formatEtbCents(
                            smsOriginalTotalCents,
                          ),
                        ),
                        _detailRow(
                          context,
                          'Principal allocated (personal)',
                          (feesCents > 0 &&
                                  !splitValidation.isFeeAssignmentValid)
                              ? 'Assign fee first'
                              : FinanceUiFormatters.formatEtbCents(
                                  splitValidation.personalPrincipalCents,
                                ),
                        ),
                        if (feesCents > 0)
                          _detailRow(
                            context,
                            'Transaction fee — your expense ($feeCatName)',
                            FinanceUiFormatters.formatEtbCents(feesCents),
                          ),
                        _detailRow(
                          context,
                          'Total personal expense',
                          (feesCents > 0 &&
                                  !splitValidation.isFeeAssignmentValid)
                              ? 'Assign fee first'
                              : FinanceUiFormatters.formatEtbCents(
                                  splitValidation.totalPersonalExpenseCents,
                                ),
                        ),
                        _detailRow(
                          context,
                          'Receivables (zero fee added)',
                          (feesCents > 0 &&
                                  !splitValidation.isFeeAssignmentValid)
                              ? 'Assign fee first'
                              : FinanceUiFormatters.formatEtbCents(
                                  splitValidation.receivablePrincipalCents,
                                ),
                        ),
                        if (splitValidation.isFeeAssignmentValid &&
                            splitValidation.transferPrincipalCents > 0)
                          _detailRow(
                            context,
                            'Account transfers',
                            FinanceUiFormatters.formatEtbCents(
                              splitValidation.transferPrincipalCents,
                            ),
                          ),
                        if (splitValidation.remainingCents != 0)
                          _detailRow(
                            context,
                            splitValidation.remainingCents < 0
                                ? 'Excess'
                                : 'Remaining',
                            FinanceUiFormatters.formatEtbCents(
                              splitValidation.remainingCents.abs(),
                            ),
                          ),
                        const Divider(height: SharedDesignTokens.spacingSm),
                        _detailRow(
                          context,
                          'Total deducted',
                          FinanceUiFormatters.formatEtbCents(
                            totalReportedCents,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ];
            }(),
          if (matchedApprovedInEdit != null) ...[
            const SizedBox(height: SharedDesignTokens.spacingSm),
            Text(
              'Linked to approved transfer (${matchedApprovedInEdit.approvedEntryId}). Save keeps local notes only; approval is disabled to prevent duplicate posting.',
              style: textTheme.bodySmall?.copyWith(
                color: semantic.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: SharedDesignTokens.spacingSm,
            runSpacing: SharedDesignTokens.spacingXs,
            children: [
              DaywellButton(
                label: 'Cancel',
                variant: DaywellButtonVariant.text,
                size: DaywellButtonSize.compact,
                onPressed: _isBusy ? null : _cancelEditor,
              ),
              DaywellButton(
                label: 'Save',
                variant: DaywellButtonVariant.outlined,
                size: DaywellButtonSize.compact,
                onPressed: (_isBusy || !resolvedAmounts.valid)
                    ? null
                    : () async {
                        setState(() => _isBusy = true);
                        final savedOk =
                            await _persistLocalDraftEdits(draft, _workingEdit!);
                        if (!mounted) return;
                        setState(() {
                          _isBusy = false;
                          if (savedOk) {
                            _editingDraftId = null;
                            _workingEdit = null;
                            _actionBanner = const _InSheetActionBanner(
                              tone: DaywellStatusTone.success,
                              message:
                                  'Changes saved to draft. Balances remain unchanged until approval.',
                            );
                          }
                        });
                      },
              ),
              DaywellButton(
                label: 'Save & Approve',
                variant: DaywellButtonVariant.primary,
                size: DaywellButtonSize.compact,
                leadingIcon: Icons.check,
                onPressed: (_isBusy ||
                        !resolvedAmounts.valid ||
                        matchedApprovedInEdit != null ||
                        effectiveClass == SmsApprovalClassification.unknown ||
                        !effectiveClass.isAllowedForDirection(
                          draft.direction,
                        ) ||
                        working.accountId == null ||
                        working.accountId!.trim().isEmpty ||
                        (isTransferEdit &&
                            (working.destinationAccountId == null ||
                                working.destinationAccountId!.trim().isEmpty ||
                                working.destinationAccountId ==
                                    working.accountId)) ||
                        (isNewDebtEdit && !hasValidSelectedParty) ||
                        (isSettlementEdit &&
                            (!hasValidSelectedDebt ||
                                isSettlementOverpayment)) ||
                        (working.isSplitActive &&
                            !FinanceSmsParsers.validateSmsSplitAllocations(
                              originalCents: totalReportedCents,
                              feeCents: feesCents,
                              allocations: FinanceSmsParsers
                                  .ensureDefaultSplitFeeAssignment(
                                working.splitAllocations!,
                                feesCents,
                              ),
                              sourceAccountId: working.accountId,
                              accounts: allAccounts,
                              categories: widget.controller.state.categories,
                              parties: widget.controller.state.parties,
                            ).isValid))
                    ? null
                    : () => _executeApprove(
                          draft,
                          _workingEdit!,
                          counterpart: counterpart,
                          saveEditsFirst: true,
                        ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMatchedPairCard(
    BuildContext context, {
    required MatchedPendingTransferPair pair,
    UnifiedSmsDraftViewModel? draftVm,
    required List<AccountModel> allAccounts,
    required List<AccountModel> spendableAccounts,
    required List<AccountModel> transferableAccounts,
    required List<TransactionCategoryModel> categories,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final primary = pair.primaryDraft;
    final counterpart = pair.counterpartDraft;
    final values = _effectiveValuesFor(
      primary,
      allAccounts: allAccounts,
      spendableAccounts: spendableAccounts,
      transferableAccounts: transferableAccounts,
      categories: categories,
    );
    final srcId = values.accountId ?? pair.sourceAccountId;
    final dstId = values.destinationAccountId ?? pair.destinationAccountId;
    final srcName = _accountNameById(allAccounts, srcId, 'Select source');
    final dstName = _accountNameById(allAccounts, dstId, 'Select destination');
    final canApprovePair = srcId != null &&
        srcId.trim().isNotEmpty &&
        dstId != null &&
        dstId.trim().isNotEmpty &&
        srcId != dstId;
    final resolvedVm = draftVm ??
        UnifiedTransactionPresenter.presentSmsDraft(
          draft: primary,
          accounts: allAccounts,
          entries: widget.controller.state.journalEntries,
          postings: widget.controller.state.postings,
          categories: categories,
          parties: widget.controller.state.parties,
          debts: widget.controller.state.debts,
          allocations: widget.controller.state.settlementAllocations,
          commitments: widget.controller.state.commitments,
          commitmentSettlements: widget.controller.state.commitmentSettlements,
          smsDrafts: widget.controller.state.smsDrafts,
        );
    final feesCents = primary.effectiveFeeCents;
    final totalDebitCents = primary.effectiveTotalOutflowCents;
    final isEditing = _editingDraftId == primary.id;
    final pairError = _draftErrors[primary.id] ?? _draftErrors[counterpart.id];
    final pairKey = 'pair-${primary.id}-${counterpart.id}';
    final isCompareExpanded = _expandedDetailsIds.contains(pairKey);

    return DaywellCard(
      borderColor: _draftBorderColor(semantic, primary.status),
      padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            label:
                'Inspect SMS draft $srcName to $dstName, ${UnifiedTransactionPresenter.formatDraftSignedAmount(resolvedVm)}',
            child: InkWell(
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
              onTap: () => unawaited(_openDraftDetail(context, primary.id)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: SharedDesignTokens.spacingXs,
                          runSpacing: SharedDesignTokens.spacingXs,
                          children: [
                            DaywellStatusBadge(
                              label:
                                  '${primary.provider.displayName} → ${counterpart.provider.displayName}',
                              tone: DaywellStatusTone.info,
                              showIcon: false,
                            ),
                            DaywellStatusBadge(
                              label: canApprovePair
                                  ? 'Matched Transfer'
                                  : 'Needs attention',
                              tone: canApprovePair
                                  ? DaywellStatusTone.success
                                  : DaywellStatusTone.warning,
                              showIcon: false,
                            ),
                            DaywellStatusBadge(
                              label: resolvedVm.lifecycleLabel,
                              tone: DaywellStatusTone.warning,
                              showIcon: false,
                            ),
                          ],
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        Text(
                          '$srcName → $dstName',
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${pair.matchExplanation} · ${SharedDateFormatter.formatDual(values.occurrenceDate, useAmharic: false)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FinanceAmountText(
                        text:
                            UnifiedTransactionPresenter.formatDraftSignedAmount(
                                resolvedVm),
                        color: _draftAmountColor(semantic, resolvedVm),
                        isProminent: true,
                      ),
                      if (feesCents > 0)
                        Text(
                          '+ ${FinanceUiFormatters.formatEtbCents(feesCents)} fee · Total ${FinanceUiFormatters.formatEtbCents(totalDebitCents)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textMuted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          Text(
            'Records 1 transfer; matching alert stays in Inbox until reviewed.',
            style: textTheme.bodySmall?.copyWith(color: semantic.textSecondary),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: DaywellButton(
              label: isCompareExpanded
                  ? 'Hide compared alerts'
                  : 'Compare both SMS alerts',
              variant: DaywellButtonVariant.text,
              size: DaywellButtonSize.compact,
              trailingIcon:
                  isCompareExpanded ? Icons.expand_less : Icons.expand_more,
              onPressed: () {
                setState(() {
                  if (isCompareExpanded) {
                    _expandedDetailsIds.remove(pairKey);
                  } else {
                    _expandedDetailsIds.add(pairKey);
                  }
                });
              },
            ),
          ),
          if (isCompareExpanded) ...[
            Container(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
              decoration: BoxDecoration(
                color: semantic.surfaceSubtle,
                borderRadius:
                    BorderRadius.circular(SharedDesignTokens.radiusSm),
                border: Border.all(color: semantic.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (feesCents > 0) ...[
                    Text(
                      FinanceSmsParsers.formatFeeBreakdownNote(
                        primary,
                        'Fee breakdown',
                      ),
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Divider(height: SharedDesignTokens.spacingCompact),
                  ],
                  Text(
                    'Outgoing · ${primary.provider.displayName}',
                    style: textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Event: ${primary.transactionTimestampUtc != null ? primary.transactionTimestampUtc!.toUtc().toIso8601String() : 'None in SMS'} · Ref: ${primary.transactionReference ?? 'None in SMS'}',
                    style: textTheme.bodySmall?.copyWith(
                      color: semantic.textMuted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    primary.rawSmsText,
                    style: textTheme.bodySmall?.copyWith(
                      color: semantic.textSecondary,
                    ),
                  ),
                  const Divider(height: SharedDesignTokens.spacingCompact),
                  Text(
                    'Incoming · ${counterpart.provider.displayName}',
                    style: textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Event: ${counterpart.transactionTimestampUtc != null ? counterpart.transactionTimestampUtc!.toUtc().toIso8601String() : 'None in SMS'} · Ref: ${counterpart.transactionReference ?? 'None in SMS'}',
                    style: textTheme.bodySmall?.copyWith(
                      color: semantic.textMuted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    counterpart.rawSmsText,
                    style: textTheme.bodySmall?.copyWith(
                      color: semantic.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (pairError != null) ...[
            const SizedBox(height: SharedDesignTokens.spacingSm),
            DaywellStatusBanner(
              tone: DaywellStatusTone.error,
              message: pairError,
              onDismiss: () => setState(() {
                _draftErrors.remove(primary.id);
                _draftErrors.remove(counterpart.id);
              }),
            ),
          ],
          if (isEditing) ...[
            const SizedBox(height: SharedDesignTokens.spacingSm),
            _buildInlineEditor(
              context,
              draft: primary,
              allAccounts: allAccounts,
              spendableAccounts: spendableAccounts,
              transferableAccounts: transferableAccounts,
              categories: categories,
              counterpart: counterpart,
            ),
          ] else ...[
            const Divider(height: SharedDesignTokens.spacingMd),
            Wrap(
              spacing: SharedDesignTokens.spacingSm,
              runSpacing: SharedDesignTokens.spacingXs,
              children: [
                DaywellButton(
                  label: 'Edit',
                  variant: DaywellButtonVariant.text,
                  size: DaywellButtonSize.compact,
                  leadingIcon: Icons.edit_outlined,
                  onPressed: _isBusy
                      ? null
                      : () => _openEditor(
                            primary,
                            allAccounts: allAccounts,
                            spendableAccounts: spendableAccounts,
                            transferableAccounts: transferableAccounts,
                            categories: categories,
                          ),
                ),
                DaywellButton(
                  label: 'Ignore ${counterpart.provider.displayName} alert',
                  variant: DaywellButtonVariant.text,
                  size: DaywellButtonSize.compact,
                  onPressed: _isBusy
                      ? null
                      : () => _ignoreDraft(
                            counterpart,
                            customMessage:
                                'Ignored matching ${counterpart.provider.displayName} alert.',
                          ),
                ),
                DaywellButton(
                  label: 'Ignore both',
                  variant: DaywellButtonVariant.outlined,
                  size: DaywellButtonSize.compact,
                  onPressed: _isBusy
                      ? null
                      : () => _ignoreDraftPair(primary, counterpart),
                ),
                DaywellButton(
                  label: 'Approve Transfer',
                  variant: DaywellButtonVariant.primary,
                  size: DaywellButtonSize.compact,
                  leadingIcon: Icons.check,
                  onPressed: (_isBusy || !canApprovePair)
                      ? null
                      : () => _executeApprove(
                            primary,
                            values.copyWith(
                              finalType: SmsSuggestedTransactionType.transfer,
                              accountId: srcId,
                              destinationAccountId: dstId,
                            ),
                            counterpart: counterpart,
                          ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSingleDraftCard(
    BuildContext context, {
    required FinanceSmsDraftModel draft,
    UnifiedSmsDraftViewModel? draftVm,
    required List<FinanceSmsDraftModel> allDrafts,
    required List<AccountModel> allAccounts,
    required List<AccountModel> spendableAccounts,
    required List<AccountModel> transferableAccounts,
    required List<TransactionCategoryModel> categories,
    UnifiedApprovedSmsResolution? approvedResolution,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final feesCents = draft.effectiveFeeCents;
    final totalReportedCents = draft.effectiveTotalOutflowCents;

    final values = _effectiveValuesFor(
      draft,
      allAccounts: allAccounts,
      spendableAccounts: spendableAccounts,
      transferableAccounts: transferableAccounts,
      categories: categories,
    );
    final liveState = widget.controller.state;
    final resolvedVm = draftVm ??
        UnifiedTransactionPresenter.presentSmsDraft(
          draft: draft,
          accounts: allAccounts,
          entries: liveState.journalEntries,
          postings: liveState.postings,
          categories: categories,
          parties: liveState.parties,
          debts: liveState.debts,
          allocations: liveState.settlementAllocations,
          commitments: liveState.commitments,
          commitmentSettlements: liveState.commitmentSettlements,
          smsDrafts: allDrafts,
        );
    final effectiveClass = values.effectiveClassification;
    final resolvedAmounts = _resolveEditFeeAndPrincipal(draft, values);
    final issues = FinanceReconciliationHelper.classifyDraftIssues(
      draft: draft,
      allDrafts: allDrafts,
      selectedType: values.finalType,
      selectedClassification: effectiveClass,
      selectedAccountId: values.accountId,
      selectedDestinationAccountId: values.destinationAccountId,
      selectedPartyId: values.partyId,
      selectedDebtId: values.debtId,
      selectedPrincipalCentsOverride: resolvedAmounts.valid
          ? resolvedAmounts.principalCents
          : draft.effectivePrincipalCents,
      accounts: allAccounts,
      parties: liveState.parties,
      debts: liveState.debts,
      entries: liveState.journalEntries,
      postings: liveState.postings,
      nowUtc: DateTime.now().toUtc(),
    );
    final hasBlockingIssue = !issues.canQuickApprove ||
        issues.isMatchedApprovedTransferCounterpart ||
        issues.missingPerson ||
        issues.missingDebt ||
        issues.debtOverpayment ||
        effectiveClass == SmsApprovalClassification.unknown ||
        !effectiveClass.isAllowedForDirection(draft.direction) ||
        values.accountId == null ||
        values.accountId!.trim().isEmpty ||
        (effectiveClass == SmsApprovalClassification.transfer &&
            (values.destinationAccountId == null ||
                values.destinationAccountId!.trim().isEmpty ||
                values.destinationAccountId == values.accountId));
    final isEditing = _editingDraftId == draft.id;
    final draftError = _draftErrors[draft.id];
    final (statusLabel, statusTone) = _statusBadgeMeta(draft.status);
    final (sevLabel, sevTone) = issues.isMatchedApprovedTransferCounterpart
        ? ('Already recorded', DaywellStatusTone.info)
        : _severityBadgeMeta(issues.severity);

    final typeText = effectiveClass != SmsApprovalClassification.unknown
        ? effectiveClass.label
        : resolvedVm.typeLabel;
    final accountName =
        _accountNameById(allAccounts, values.accountId, 'Select account');
    final destName = _accountNameById(
      allAccounts,
      values.destinationAccountId,
      'Select destination',
    );
    final accountPathLabel =
        effectiveClass == SmsApprovalClassification.transfer
            ? '$accountName → $destName'
            : accountName;
    final dateText = SharedDateFormatter.formatDual(
      values.occurrenceDate,
      useAmharic: false,
    );
    final estimatedSuffix =
        draft.dateSource == SmsDateSource.importFallback ? ' (Estimated)' : '';
    final headlineText = draft.status == SmsDraftStatus.approved
        ? (values.description.trim().isNotEmpty
            ? values.description.trim()
            : FinanceSmsParsers.buildConciseDraftHeadline(draft))
        : (values.description.trim().isNotEmpty
            ? values.description.trim()
            : resolvedVm.title);
    final signedAmountText =
        UnifiedTransactionPresenter.formatDraftSignedAmount(resolvedVm);
    final amountColor = _draftAmountColor(semantic, resolvedVm);
    final isNewDebtCard = effectiveClass.isNewDebtClassification;
    final isSettlementCard = effectiveClass.isSettlementClassification;
    final isDebtCard = effectiveClass.isDebtClassification;
    final selectedPartyName = isNewDebtCard && values.partyId != null
        ? liveState.parties
            .where((p) => p.id == values.partyId && !p.isArchived)
            .firstOrNull
            ?.name
        : null;
    final selectedSettlementDebt = isSettlementCard && values.debtId != null
        ? liveState.debts.where((d) => d.id == values.debtId).firstOrNull
        : null;
    final categoryLabel = draft.status != SmsDraftStatus.approved &&
            effectiveClass != SmsApprovalClassification.transfer &&
            !isDebtCard
        ? _resolveCategoryName(categories, values.categoryId)
        : null;
    final counterpartyLabel = draft.status != SmsDraftStatus.approved &&
            !isDebtCard &&
            values.payee.trim().isNotEmpty
        ? values.payee.trim()
        : null;
    final String? debtContextLabel;
    if (isNewDebtCard) {
      debtContextLabel = selectedPartyName != null
          ? '${effectiveClass == SmsApprovalClassification.lend ? 'To' : 'From'} $selectedPartyName'
          : (resolvedVm.reviewedPartyName != null
              ? '${effectiveClass == SmsApprovalClassification.lend ? 'To' : 'From'} ${resolvedVm.reviewedPartyName}'
              : 'Select person before approving');
    } else if (isSettlementCard) {
      if (selectedSettlementDebt != null) {
        final targetLabel =
            _debtPartyLabel(selectedSettlementDebt, liveState.parties);
        debtContextLabel =
            '${effectiveClass == SmsApprovalClassification.repayDebt ? 'Repaying' : 'Collecting from'} $targetLabel · Remaining ${FinanceUiFormatters.formatEtbCents(selectedSettlementDebt.outstandingCents)}';
      } else if (resolvedVm.reviewedDebtLabel != null) {
        debtContextLabel = resolvedVm.reviewedDebtLabel;
      } else {
        debtContextLabel = effectiveClass == SmsApprovalClassification.repayDebt
            ? 'Select payable debt before approving'
            : 'Select receivable debt before approving';
      }
    } else {
      debtContextLabel = null;
    }
    final contextParts = <String>[
      if (debtContextLabel != null) debtContextLabel,
      if (isNewDebtCard && values.dueDate != null) 'Due ${values.dueDate}',
      if (categoryLabel != null) categoryLabel,
      if (counterpartyLabel != null && counterpartyLabel != headlineText)
        counterpartyLabel,
    ];

    final zone1Content = LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final stackAmount = constraints.maxWidth < 300 || textScale >= 1.5;
        final amountColumn = Column(
          crossAxisAlignment:
              stackAmount ? CrossAxisAlignment.start : CrossAxisAlignment.end,
          children: [
            FinanceAmountText(
              text: signedAmountText,
              color: amountColor,
              isProminent: true,
            ),
            if (feesCents > 0)
              Text(
                (effectiveClass == SmsApprovalClassification.borrow ||
                        effectiveClass ==
                            SmsApprovalClassification.collectRepayment)
                    ? '+ ${FinanceUiFormatters.formatEtbCents(feesCents)} your bank fee'
                    : '+ ${FinanceUiFormatters.formatEtbCents(feesCents)} fee · Total ${FinanceUiFormatters.formatEtbCents(totalReportedCents)}',
                style: textTheme.bodySmall?.copyWith(
                  color: semantic.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        );
        final infoColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: SharedDesignTokens.spacingXs,
              runSpacing: SharedDesignTokens.spacingXs,
              children: [
                DaywellStatusBadge(
                  label: '${draft.provider.displayName} · $typeText',
                  tone: DaywellStatusTone.info,
                  showIcon: false,
                ),
                DaywellStatusBadge(
                  label: statusLabel,
                  tone: statusTone,
                  showIcon: draft.status == SmsDraftStatus.approved,
                ),
                if (resolvedVm.hasReviewedSplits)
                  DaywellStatusBadge(
                    label: 'Split (${resolvedVm.reviewedSplitCount})',
                    tone: DaywellStatusTone.info,
                    showIcon: false,
                  ),
                if (draft.status == SmsDraftStatus.needsReview)
                  DaywellStatusBadge(
                    label: sevLabel,
                    tone: sevTone,
                    showIcon: false,
                  ),
              ],
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(
              headlineText,
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (contextParts.isNotEmpty)
              Text(
                contextParts.join(' · '),
                style: textTheme.bodySmall?.copyWith(
                  color: semantic.textSecondary,
                ),
              ),
            Text(
              '$accountPathLabel · $dateText$estimatedSuffix',
              style: textTheme.bodySmall?.copyWith(
                color: semantic.textMuted,
              ),
            ),
            if (stackAmount) ...[
              const SizedBox(height: SharedDesignTokens.spacingXs),
              amountColumn,
            ],
          ],
        );
        if (stackAmount) {
          return infoColumn;
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: infoColumn),
            const SizedBox(width: SharedDesignTokens.spacingSm),
            amountColumn,
          ],
        );
      },
    );

    final interactiveZone1 = draft.status == SmsDraftStatus.approved
        ? Semantics(
            button: true,
            label: 'Inspect SMS draft $headlineText, $signedAmountText',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(_openDraftDetail(context, draft.id)),
              child: zone1Content,
            ),
          )
        : Semantics(
            button: true,
            label: 'Inspect SMS draft $headlineText, $signedAmountText',
            child: InkWell(
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
              onTap: () => unawaited(_openDraftDetail(context, draft.id)),
              child: zone1Content,
            ),
          );

    return DaywellCard(
      borderColor: _draftBorderColor(semantic, draft.status),
      padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Zone 1: Scannable Transaction-Style Row Opening Draft Detail
          interactiveZone1,
          // Zone 2: Clear Severity Guidance & Collapsed Details Drawer
          if (issues.warnings.isNotEmpty &&
              (draft.status == SmsDraftStatus.needsReview ||
                  draft.status == SmsDraftStatus.unrecognized)) ...[
            const SizedBox(height: SharedDesignTokens.spacingSm),
            DaywellStatusBanner(
              tone: issues.severity == SmsDraftReviewSeverity.info
                  ? DaywellStatusTone.info
                  : DaywellStatusTone.warning,
              title: _warningBannerTitleFor(issues),
              message: issues.warnings.join(' '),
              actionLabel: issues.isMatchedApprovedTransferCounterpart &&
                      issues.linkedApprovedEntryId != null
                  ? 'Open Approved Transfer'
                  : null,
              onActionPressed: issues.isMatchedApprovedTransferCounterpart &&
                      issues.linkedApprovedEntryId != null
                  ? () => _inspectApprovedEntry(
                        context,
                        issues.linkedApprovedEntryId!,
                      )
                  : null,
            ),
          ] else if (draft.parseNotes != null &&
              draft.status == SmsDraftStatus.unrecognized) ...[
            const SizedBox(height: SharedDesignTokens.spacingSm),
            DaywellStatusBanner(
              tone: DaywellStatusTone.info,
              message: draft.parseNotes!,
            ),
          ],
          _buildDetailsDrawer(context, draft),
          if (draftError != null) ...[
            const SizedBox(height: SharedDesignTokens.spacingSm),
            DaywellStatusBanner(
              tone: DaywellStatusTone.error,
              message: draftError,
              onDismiss: () => setState(() => _draftErrors.remove(draft.id)),
            ),
          ],
          if (_confirmDuplicateDraftId == draft.id) ...[
            const SizedBox(height: SharedDesignTokens.spacingSm),
            DaywellStatusBanner(
              tone: DaywellStatusTone.warning,
              title: 'Confirm possible duplicate',
              message: issues.possiblePairOrDuplicateTitle ??
                  'Another draft with the same amount exists nearby.',
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: SharedDesignTokens.spacingSm,
              children: [
                DaywellButton(
                  label: 'Cancel',
                  variant: DaywellButtonVariant.text,
                  size: DaywellButtonSize.compact,
                  onPressed: () =>
                      setState(() => _confirmDuplicateDraftId = null),
                ),
                DaywellButton(
                  label: 'Ignore Instead',
                  variant: DaywellButtonVariant.outlined,
                  size: DaywellButtonSize.compact,
                  onPressed: _isBusy ? null : () => _ignoreDraft(draft),
                ),
                DaywellButton(
                  label: 'Confirm Approve',
                  variant: DaywellButtonVariant.primary,
                  size: DaywellButtonSize.compact,
                  onPressed: _isBusy
                      ? null
                      : () => _executeApprove(
                            draft,
                            values,
                            duplicateConfirmed: true,
                          ),
                ),
              ],
            ),
          ],
          // Zone 3: Inline Buffered Editor OR Clean Action Row
          if (draft.status == SmsDraftStatus.needsReview &&
              !draft.isNonLedgerNotice) ...[
            if (isEditing) ...[
              const SizedBox(height: SharedDesignTokens.spacingSm),
              _buildInlineEditor(
                context,
                draft: draft,
                allAccounts: allAccounts,
                spendableAccounts: spendableAccounts,
                transferableAccounts: transferableAccounts,
                categories: categories,
              ),
            ] else ...[
              const Divider(height: SharedDesignTokens.spacingMd),
              Wrap(
                spacing: SharedDesignTokens.spacingSm,
                runSpacing: SharedDesignTokens.spacingXs,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DaywellButton(
                    label: 'Edit',
                    variant: DaywellButtonVariant.text,
                    size: DaywellButtonSize.compact,
                    leadingIcon: Icons.edit_outlined,
                    onPressed: _isBusy
                        ? null
                        : () => _openEditor(
                              draft,
                              allAccounts: allAccounts,
                              spendableAccounts: spendableAccounts,
                              transferableAccounts: transferableAccounts,
                              categories: categories,
                            ),
                  ),
                  Wrap(
                    spacing: SharedDesignTokens.spacingSm,
                    runSpacing: SharedDesignTokens.spacingXs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      DaywellButton(
                        label: 'Ignore',
                        variant: DaywellButtonVariant.outlined,
                        size: DaywellButtonSize.compact,
                        onPressed: _isBusy ? null : () => _ignoreDraft(draft),
                      ),
                      if (!issues.isMatchedApprovedTransferCounterpart)
                        DaywellButton(
                          label: 'Approve',
                          variant: DaywellButtonVariant.primary,
                          size: DaywellButtonSize.compact,
                          leadingIcon: Icons.check,
                          onPressed: (_isBusy || hasBlockingIssue)
                              ? null
                              : () {
                                  if (issues.severity ==
                                      SmsDraftReviewSeverity.duplicateOrPair) {
                                    setState(
                                      () => _confirmDuplicateDraftId = draft.id,
                                    );
                                    return;
                                  }
                                  _executeApprove(draft, values);
                                },
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ] else if (draft.status == SmsDraftStatus.unrecognized ||
              (draft.status == SmsDraftStatus.needsReview &&
                  draft.isNonLedgerNotice)) ...[
            const Divider(height: SharedDesignTokens.spacingMd),
            Align(
              alignment: Alignment.centerRight,
              child: DaywellButton(
                label: 'Ignore Notice',
                variant: DaywellButtonVariant.outlined,
                size: DaywellButtonSize.compact,
                onPressed: _isBusy ? null : () => _ignoreDraft(draft),
              ),
            ),
          ] else if (draft.status == SmsDraftStatus.dismissed) ...[
            const Divider(height: SharedDesignTokens.spacingMd),
            Align(
              alignment: Alignment.centerRight,
              child: DaywellButton(
                label: 'Restore to Inbox',
                variant: DaywellButtonVariant.outlined,
                size: DaywellButtonSize.compact,
                leadingIcon: Icons.undo,
                onPressed: _isBusy ? null : () => _restoreDraft(draft.id),
              ),
            ),
          ] else if (draft.status == SmsDraftStatus.approved) ...[
            const Divider(height: SharedDesignTokens.spacingMd),
            _buildApprovedTransactionsSection(
              context,
              draft: draft,
              resolution: approvedResolution,
            ),
          ],
        ],
      ),
    );
  }

  String? _resolveCategoryName(
    List<TransactionCategoryModel> categories,
    String? categoryId,
  ) {
    if (categoryId == null || categoryId.trim().isEmpty) return null;
    for (final c in categories) {
      if (c.id == categoryId) return c.name;
    }
    return null;
  }

  Future<void> _openDraftDetail(
    BuildContext context,
    String draftId,
  ) async {
    if (_isDraftDetailOpen || !mounted) return;
    _isDraftDetailOpen = true;
    var activeDraftId = draftId;
    var showRawSmsContext = false;
    var confirmDuplicateInDetail = false;
    try {
      await showFinanceModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (detailCtx) {
          return StatefulBuilder(
            builder: (detailCtx, setDetailState) {
              return ListenableBuilder(
                listenable: widget.controller,
                builder: (ctx, _) {
                  final liveState = widget.controller.state;
                  final semantic = ctx.daywellColors;
                  final textTheme = Theme.of(ctx).textTheme;
                  final draft = liveState.smsDrafts
                      .where((d) => d.id == activeDraftId)
                      .firstOrNull;

                  if (draft == null) {
                    return Padding(
                      padding: const EdgeInsets.all(
                        SharedDesignTokens.spacingMd,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'SMS Draft Detail',
                                  style: textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              DaywellIconButton(
                                icon: Icons.close,
                                tooltip: 'Back to SMS Drafts',
                                onPressed: () => Navigator.of(detailCtx).pop(),
                              ),
                            ],
                          ),
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          const DaywellStatusBanner(
                            tone: DaywellStatusTone.warning,
                            title: 'Draft unavailable',
                            message: 'This SMS draft is no longer available.',
                          ),
                          const SizedBox(height: SharedDesignTokens.spacingMd),
                          Align(
                            alignment: Alignment.centerRight,
                            child: DaywellButton(
                              label: 'Back to SMS Drafts',
                              variant: DaywellButtonVariant.primary,
                              onPressed: () => Navigator.of(detailCtx).pop(),
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  final activeEtbAccounts = liveState.accounts
                      .where((a) =>
                          DoubleEntryEngine.isActiveVerifiedEtbAccount(a))
                      .toList(growable: false);
                  final spendableAccounts = activeEtbAccounts
                      .where(
                        (a) =>
                            (a.type == AccountType.asset &&
                                !a.subType.isSavingsVault &&
                                a.subType != AccountSubType.receivable) ||
                            (a.type == AccountType.liability &&
                                a.subType == AccountSubType.creditCard),
                      )
                      .toList(growable: false);
                  final transferableAccounts = activeEtbAccounts
                      .where(
                        (a) =>
                            (a.type == AccountType.asset &&
                                a.subType != AccountSubType.receivable) ||
                            (a.type == AccountType.liability &&
                                a.subType == AccountSubType.creditCard),
                      )
                      .toList(growable: false);

                  final values = _effectiveValuesFor(
                    draft,
                    allAccounts: liveState.accounts,
                    spendableAccounts: spendableAccounts,
                    transferableAccounts: transferableAccounts,
                    categories: liveState.categories,
                  );
                  final vm = UnifiedTransactionPresenter.presentSmsDraft(
                    draft: draft,
                    accounts: liveState.accounts,
                    entries: liveState.journalEntries,
                    postings: liveState.postings,
                    categories: liveState.categories,
                    parties: liveState.parties,
                    debts: liveState.debts,
                    allocations: liveState.settlementAllocations,
                    commitments: liveState.commitments,
                    commitmentSettlements: liveState.commitmentSettlements,
                    smsDrafts: liveState.smsDrafts,
                  );
                  final effectiveClass = values.effectiveClassification;
                  final resolvedAmounts = _resolveEditFeeAndPrincipal(
                    draft,
                    values,
                  );
                  final issues =
                      FinanceReconciliationHelper.classifyDraftIssues(
                    draft: draft,
                    allDrafts: liveState.smsDrafts,
                    selectedType: values.finalType,
                    selectedClassification: effectiveClass,
                    selectedAccountId: values.accountId,
                    selectedDestinationAccountId: values.destinationAccountId,
                    selectedPartyId: values.partyId,
                    selectedDebtId: values.debtId,
                    selectedPrincipalCentsOverride: resolvedAmounts.valid
                        ? resolvedAmounts.principalCents
                        : draft.effectivePrincipalCents,
                    accounts: liveState.accounts,
                    parties: liveState.parties,
                    debts: liveState.debts,
                    entries: liveState.journalEntries,
                    postings: liveState.postings,
                  );
                  final hasBlockingIssue = !issues.canQuickApprove ||
                      issues.isMatchedApprovedTransferCounterpart ||
                      issues.missingPerson ||
                      issues.missingDebt ||
                      issues.debtOverpayment ||
                      effectiveClass == SmsApprovalClassification.unknown ||
                      !effectiveClass.isAllowedForDirection(draft.direction) ||
                      values.accountId == null ||
                      values.accountId!.trim().isEmpty ||
                      (effectiveClass == SmsApprovalClassification.transfer &&
                          (values.destinationAccountId == null ||
                              values.destinationAccountId!.trim().isEmpty ||
                              values.destinationAccountId == values.accountId));
                  final (statusLabel, statusTone) =
                      _statusBadgeMeta(draft.status);
                  final signedAmount =
                      UnifiedTransactionPresenter.formatDraftSignedAmount(vm);
                  final amountColor = _draftAmountColor(semantic, vm);
                  final dateObj =
                      SharedDateFormatter.tryParseFlexibleToCalendarDate(
                    vm.occurrenceDate,
                  );
                  final dateText = dateObj != null
                      ? SharedDateFormatter.formatDual(dateObj,
                          useAmharic: false)
                      : vm.occurrenceDate;
                  final accountLabel = vm.accountsDisplayLabel ??
                      'Unmatched · Select account before approving';
                  final isDebtVm =
                      vm.effectiveClassification.isDebtClassification;
                  final isSettlementVm =
                      vm.effectiveClassification.isSettlementClassification;
                  final categoryLabel = isDebtVm
                      ? switch (vm.effectiveClassification) {
                          SmsApprovalClassification.lend =>
                            'Lend money (Receivable)',
                          SmsApprovalClassification.borrow =>
                            'Borrow money (Payable)',
                          SmsApprovalClassification.repayDebt =>
                            'Pay back debt (Settling payable)',
                          SmsApprovalClassification.collectRepayment =>
                            'Collect repayment (Settling receivable)',
                          _ => 'Debt',
                        }
                      : (vm.categoryName ??
                          (vm.suggestedType ==
                                  SmsSuggestedTransactionType.transfer
                              ? 'Internal transfer'
                              : 'Not categorized'));
                  final counterpartyLabel = isDebtVm
                      ? (vm.reviewedPartyName ??
                          'Not selected (explicit selection required)')
                      : (vm.counterpartyName ?? 'Not specified');
                  final draftError = _draftErrors[draft.id];

                  return Padding(
                    padding: EdgeInsets.only(
                      left: SharedDesignTokens.spacingMd,
                      right: SharedDesignTokens.spacingMd,
                      top: SharedDesignTokens.spacingMd,
                      bottom: MediaQuery.viewInsetsOf(detailCtx).bottom +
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
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'SMS Draft Detail',
                                      style: textTheme.titleLarge?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text(
                                      '${vm.providerDisplayName} · ${vm.typeLabel}',
                                      style: textTheme.bodySmall?.copyWith(
                                        color: semantic.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              DaywellIconButton(
                                icon: Icons.close,
                                tooltip: 'Back to SMS Drafts',
                                onPressed: () => Navigator.of(detailCtx).pop(),
                              ),
                            ],
                          ),
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          if (draft.status != SmsDraftStatus.approved) ...[
                            DaywellStatusBanner(
                              tone: draft.status == SmsDraftStatus.dismissed
                                  ? DaywellStatusTone.info
                                  : DaywellStatusTone.warning,
                              title: vm.lifecycleLabel,
                              message: 'Balances update only after approval.',
                            ),
                            const SizedBox(
                              height: SharedDesignTokens.spacingSm,
                            ),
                          ],
                          DaywellCard(
                            borderColor:
                                _draftBorderColor(semantic, draft.status),
                            padding: const EdgeInsets.all(
                              SharedDesignTokens.spacingCompact,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Wrap(
                                  spacing: SharedDesignTokens.spacingXs,
                                  runSpacing: SharedDesignTokens.spacingXs,
                                  children: [
                                    DaywellStatusBadge(
                                      label: statusLabel,
                                      tone: statusTone,
                                      showIcon: draft.status ==
                                          SmsDraftStatus.approved,
                                    ),
                                    DaywellStatusBadge(
                                      label:
                                          '${vm.providerDisplayName} · ${vm.typeLabel}',
                                      tone: DaywellStatusTone.info,
                                      showIcon: false,
                                    ),
                                  ],
                                ),
                                const SizedBox(
                                  height: SharedDesignTokens.spacingSm,
                                ),
                                Text(
                                  vm.title,
                                  style: textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(
                                  height: SharedDesignTokens.spacingXs,
                                ),
                                FinanceAmountText(
                                  text: signedAmount,
                                  color: amountColor,
                                  isHero: true,
                                ),
                                if (vm.feeCents > 0) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    vm.effectiveClassification ==
                                                SmsApprovalClassification
                                                    .borrow ||
                                            vm.effectiveClassification ==
                                                SmsApprovalClassification
                                                    .collectRepayment
                                        ? '+ ${FinanceUiFormatters.formatEtbCents(vm.feeCents)} your bank fee'
                                        : '+ ${FinanceUiFormatters.formatEtbCents(vm.feeCents)} fee · Total ${FinanceUiFormatters.formatEtbCents(vm.totalOutflowCents)}',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: semantic.textMuted,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (issues.warnings.isNotEmpty &&
                              (draft.status == SmsDraftStatus.needsReview ||
                                  draft.status ==
                                      SmsDraftStatus.unrecognized)) ...[
                            const SizedBox(
                              height: SharedDesignTokens.spacingSm,
                            ),
                            DaywellStatusBanner(
                              tone:
                                  issues.severity == SmsDraftReviewSeverity.info
                                      ? DaywellStatusTone.info
                                      : DaywellStatusTone.warning,
                              title: _warningBannerTitleFor(issues),
                              message: issues.warnings.join(' '),
                              actionLabel:
                                  issues.isMatchedApprovedTransferCounterpart &&
                                          issues.linkedApprovedEntryId != null
                                      ? 'Open Approved Transfer'
                                      : null,
                              onActionPressed:
                                  issues.isMatchedApprovedTransferCounterpart &&
                                          issues.linkedApprovedEntryId != null
                                      ? () => _inspectApprovedEntry(
                                            detailCtx,
                                            issues.linkedApprovedEntryId!,
                                          )
                                      : null,
                            ),
                          ],
                          if (draftError != null) ...[
                            const SizedBox(
                              height: SharedDesignTokens.spacingSm,
                            ),
                            DaywellStatusBanner(
                              tone: DaywellStatusTone.error,
                              message: draftError,
                              onDismiss: () {
                                setState(() => _draftErrors.remove(draft.id));
                                setDetailState(() {});
                              },
                            ),
                          ],
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellCard(
                            borderColor: semantic.divider,
                            padding: const EdgeInsets.all(
                              SharedDesignTokens.spacingCompact,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Transaction information',
                                  style: textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: semantic.textSecondary,
                                  ),
                                ),
                                const SizedBox(
                                  height: SharedDesignTokens.spacingXs,
                                ),
                                FinanceMetricRow(
                                  label: 'Date',
                                  value: vm.isDateEstimated
                                      ? '$dateText (Estimated)'
                                      : dateText,
                                ),
                                FinanceMetricRow(
                                  label: 'Account',
                                  value: accountLabel,
                                ),
                                FinanceMetricRow(
                                  label: 'Category',
                                  value: categoryLabel,
                                ),
                                FinanceMetricRow(
                                  label: isDebtVm
                                      ? switch (vm.effectiveClassification) {
                                          SmsApprovalClassification.lend =>
                                            'Person receiving money',
                                          SmsApprovalClassification.borrow =>
                                            'Borrowed from',
                                          SmsApprovalClassification.repayDebt =>
                                            'Repaying to',
                                          SmsApprovalClassification
                                                .collectRepayment =>
                                            'Collecting from',
                                          _ => 'Person',
                                        }
                                      : 'Counterparty / Payee',
                                  value: counterpartyLabel,
                                ),
                                if (isSettlementVm)
                                  FinanceMetricRow(
                                    label: 'Selected debt',
                                    value: vm.reviewedDebtLabel ??
                                        'Not selected (explicit selection required)',
                                  ),
                                if (vm.reviewedDueDate != null)
                                  FinanceMetricRow(
                                    label: 'Due date',
                                    value: vm.reviewedDueDate!,
                                  ),
                                FinanceMetricRow(
                                  label: 'Description',
                                  value: vm.description,
                                ),
                                if (vm.feeCents > 0)
                                  FinanceMetricRow(
                                    label: isDebtVm ? 'Your bank fee' : 'Fee',
                                    value: vm.feeCategoryName != null
                                        ? '${FinanceUiFormatters.formatEtbCents(vm.feeCents)} (${vm.feeCategoryName})'
                                        : FinanceUiFormatters.formatEtbCents(
                                            vm.feeCents,
                                          ),
                                  ),
                                if (vm.reportedBalanceCents != null)
                                  FinanceMetricRow(
                                    label: 'Reported SMS balance',
                                    value: FinanceUiFormatters.formatEtbCents(
                                      vm.reportedBalanceCents!,
                                    ),
                                  ),
                                FinanceMetricRow(
                                  label: 'Status',
                                  value: vm.lifecycleLabel,
                                  emphasize: true,
                                ),
                              ],
                            ),
                          ),
                          if (draft.status != SmsDraftStatus.approved &&
                              draft.reviewedSplitAllocations != null &&
                              draft.reviewedSplitAllocations!.isNotEmpty) ...[
                            const SizedBox(
                              height: SharedDesignTokens.spacingSm,
                            ),
                            DaywellCard(
                              borderColor: semantic.divider,
                              padding: const EdgeInsets.all(
                                SharedDesignTokens.spacingCompact,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Split Portions (${draft.reviewedSplitAllocations!.length})',
                                    style: textTheme.labelMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: semantic.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(
                                    height: SharedDesignTokens.spacingXs,
                                  ),
                                  _buildConfiguredSplitPortionsContent(
                                    detailCtx,
                                    draft: draft,
                                    state: liveState,
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          FinanceCollapsibleCard(
                            title: 'Original SMS context',
                            isExpanded: showRawSmsContext,
                            onToggle: () => setDetailState(
                              () => showRawSmsContext = !showRawSmsContext,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (vm.transactionReference != null)
                                  Text(
                                    'Reference: ${vm.transactionReference}',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: semantic.textSecondary,
                                    ),
                                  ),
                                if (vm.receiptUrl != null)
                                  Text(
                                    'Receipt URL: ${vm.receiptUrl}',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: semantic.textSecondary,
                                    ),
                                  ),
                                if (vm.parseNotes != null)
                                  Text(
                                    'Notes: ${vm.parseNotes}',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: semantic.textSecondary,
                                    ),
                                  ),
                                const SizedBox(
                                  height: SharedDesignTokens.spacingXs,
                                ),
                                Container(
                                  padding: const EdgeInsets.all(
                                    SharedDesignTokens.spacingSm,
                                  ),
                                  decoration: BoxDecoration(
                                    color: semantic.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(
                                      SharedDesignTokens.radiusSm,
                                    ),
                                    border: Border.all(color: semantic.border),
                                  ),
                                  child: SelectableText(
                                    vm.rawSmsText,
                                    style: textTheme.bodySmall?.copyWith(
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (draft.status == SmsDraftStatus.approved) ...[
                            const SizedBox(
                              height: SharedDesignTokens.spacingSm,
                            ),
                            DaywellCard(
                              borderColor: semantic.divider,
                              padding: const EdgeInsets.all(
                                SharedDesignTokens.spacingCompact,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Posted Ledger Transaction',
                                    style: textTheme.labelMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: semantic.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(
                                    height: SharedDesignTokens.spacingXs,
                                  ),
                                  _buildApprovedTransactionsSection(
                                    detailCtx,
                                    draft: draft,
                                    resolution: vm.approvedResolution,
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (confirmDuplicateInDetail) ...[
                            const SizedBox(
                              height: SharedDesignTokens.spacingSm,
                            ),
                            DaywellStatusBanner(
                              tone: DaywellStatusTone.warning,
                              title: 'Confirm possible duplicate',
                              message: issues.possiblePairOrDuplicateTitle ??
                                  'Another draft with the same amount exists nearby.',
                            ),
                            const SizedBox(
                              height: SharedDesignTokens.spacingXs,
                            ),
                            Wrap(
                              alignment: WrapAlignment.end,
                              spacing: SharedDesignTokens.spacingSm,
                              children: [
                                DaywellButton(
                                  label: 'Cancel',
                                  variant: DaywellButtonVariant.text,
                                  size: DaywellButtonSize.compact,
                                  onPressed: () => setDetailState(
                                    () => confirmDuplicateInDetail = false,
                                  ),
                                ),
                                DaywellButton(
                                  label: 'Ignore Instead',
                                  variant: DaywellButtonVariant.outlined,
                                  size: DaywellButtonSize.compact,
                                  onPressed: _isBusy
                                      ? null
                                      : () async {
                                          setDetailState(
                                            () => confirmDuplicateInDetail =
                                                false,
                                          );
                                          await _ignoreDraft(draft);
                                          if (detailCtx.mounted) {
                                            Navigator.of(detailCtx).pop();
                                          }
                                        },
                                ),
                                DaywellButton(
                                  label: 'Confirm Approve',
                                  variant: DaywellButtonVariant.primary,
                                  size: DaywellButtonSize.compact,
                                  onPressed: _isBusy
                                      ? null
                                      : () async {
                                          setDetailState(
                                            () => confirmDuplicateInDetail =
                                                false,
                                          );
                                          await _executeApprove(
                                            draft,
                                            values,
                                            duplicateConfirmed: true,
                                          );
                                        },
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: SharedDesignTokens.spacingMd),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            runSpacing: SharedDesignTokens.spacingXs,
                            spacing: SharedDesignTokens.spacingSm,
                            children: [
                              DaywellButton(
                                label: 'Back to SMS Drafts',
                                variant: DaywellButtonVariant.text,
                                size: DaywellButtonSize.compact,
                                onPressed: () => Navigator.of(detailCtx).pop(),
                              ),
                              if (draft.status == SmsDraftStatus.needsReview &&
                                  !draft.isNonLedgerNotice) ...[
                                DaywellButton(
                                  label: 'Edit',
                                  variant: DaywellButtonVariant.outlined,
                                  size: DaywellButtonSize.compact,
                                  leadingIcon: Icons.edit_outlined,
                                  onPressed: _isBusy
                                      ? null
                                      : () {
                                          Navigator.of(detailCtx).pop();
                                          _openEditor(
                                            draft,
                                            allAccounts: liveState.accounts,
                                            spendableAccounts:
                                                spendableAccounts,
                                            transferableAccounts:
                                                transferableAccounts,
                                            categories: liveState.categories,
                                          );
                                        },
                                ),
                                DaywellButton(
                                  label: 'Ignore',
                                  variant: DaywellButtonVariant.outlined,
                                  size: DaywellButtonSize.compact,
                                  onPressed: _isBusy
                                      ? null
                                      : () async {
                                          await _ignoreDraft(draft);
                                          if (detailCtx.mounted) {
                                            Navigator.of(detailCtx).pop();
                                          }
                                        },
                                ),
                                if (!issues
                                    .isMatchedApprovedTransferCounterpart)
                                  DaywellButton(
                                    label: 'Approve',
                                    variant: DaywellButtonVariant.primary,
                                    size: DaywellButtonSize.compact,
                                    leadingIcon: Icons.check,
                                    onPressed: (_isBusy || hasBlockingIssue)
                                        ? null
                                        : () async {
                                            if (issues.severity ==
                                                SmsDraftReviewSeverity
                                                    .duplicateOrPair) {
                                              setDetailState(
                                                () => confirmDuplicateInDetail =
                                                    true,
                                              );
                                              return;
                                            }
                                            await _executeApprove(
                                              draft,
                                              values,
                                            );
                                          },
                                  ),
                              ] else if (draft.status ==
                                      SmsDraftStatus.unrecognized ||
                                  (draft.status == SmsDraftStatus.needsReview &&
                                      draft.isNonLedgerNotice)) ...[
                                DaywellButton(
                                  label: 'Ignore Notice',
                                  variant: DaywellButtonVariant.outlined,
                                  size: DaywellButtonSize.compact,
                                  onPressed: _isBusy
                                      ? null
                                      : () async {
                                          await _ignoreDraft(draft);
                                          if (detailCtx.mounted) {
                                            Navigator.of(detailCtx).pop();
                                          }
                                        },
                                ),
                              ] else if (draft.status ==
                                  SmsDraftStatus.dismissed) ...[
                                DaywellButton(
                                  label: 'Restore to Inbox',
                                  variant: DaywellButtonVariant.primary,
                                  size: DaywellButtonSize.compact,
                                  leadingIcon: Icons.undo,
                                  onPressed: _isBusy
                                      ? null
                                      : () async {
                                          await _restoreDraft(draft.id);
                                        },
                                ),
                              ] else if (draft.status ==
                                      SmsDraftStatus.approved &&
                                  vm.resolvedEntryId != null) ...[
                                DaywellButton(
                                  label: 'Open Transaction',
                                  variant: DaywellButtonVariant.primary,
                                  size: DaywellButtonSize.compact,
                                  onPressed: () => unawaited(
                                    _inspectApprovedEntry(
                                      detailCtx,
                                      vm.resolvedEntryId!,
                                      onInspectSmsDraft: (targetDraftId) {
                                        if (!detailCtx.mounted) return;
                                        setDetailState(() {
                                          activeDraftId = targetDraftId;
                                          showRawSmsContext = false;
                                          confirmDuplicateInDetail = false;
                                        });
                                      },
                                    ),
                                  ),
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
    } finally {
      _isDraftDetailOpen = false;
    }
  }

  Future<void> _inspectApprovedEntry(
    BuildContext context,
    String entryId, {
    void Function(String draftId)? onInspectSmsDraft,
  }) {
    return FinanceTransactionDetailSheet.show(
      context,
      controller: widget.controller,
      initialEntryId: entryId,
      onInspectSmsDraft: onInspectSmsDraft ??
          (targetDraftId) =>
              unawaited(_openDraftDetail(context, targetDraftId)),
      onOpenPeopleBalances: widget.onOpenPeopleBalances == null
          ? null
          : ({partyId, debtId}) {
              if (mounted &&
                  (widget.presentationMode ==
                          FinanceSmsDraftsPresentationMode.modalSheet ||
                      widget.presentationMode ==
                          FinanceSmsDraftsPresentationMode.fullScreen) &&
                  Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
              widget.onOpenPeopleBalances!(
                partyId: partyId,
                debtId: debtId,
              );
            },
    );
  }

  Widget _buildApprovedTransactionsSection(
    BuildContext context, {
    required FinanceSmsDraftModel draft,
    required UnifiedApprovedSmsResolution? resolution,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;

    if (resolution == null || !resolution.hasAnyEntryReference) {
      return Text(
        'Saved to ledger — linked transaction reference unavailable.',
        style: textTheme.bodySmall?.copyWith(
          color: semantic.textSecondary,
        ),
      );
    }

    if (!resolution.isSplit) {
      return _buildApprovedPortionTile(
        context,
        portion: resolution.portions.single,
        showSplitIndex: false,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Created ${resolution.portions.length} split transactions',
                style: textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: semantic.textSecondary,
                ),
              ),
            ),
            if (resolution.hasMissingEntries)
              Text(
                '${resolution.availableCount} of ${resolution.portions.length} available',
                style: textTheme.labelSmall?.copyWith(
                  color: semantic.textMuted,
                ),
              ),
          ],
        ),
        const SizedBox(height: SharedDesignTokens.spacingXs),
        for (var i = 0; i < resolution.portions.length; i++) ...[
          _buildApprovedPortionTile(
            context,
            portion: resolution.portions[i],
            showSplitIndex: true,
          ),
          if (i < resolution.portions.length - 1)
            const SizedBox(height: SharedDesignTokens.spacingXs),
        ],
      ],
    );
  }

  Widget _buildApprovedPortionTile(
    BuildContext context, {
    required UnifiedApprovedSmsPortionResolution portion,
    required bool showSplitIndex,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final vm = portion.vm;

    if (!portion.available || vm == null || portion.resolvedEntryId == null) {
      final fallbackTitle = showSplitIndex
          ? 'Portion ${portion.portionIndex + 1} unavailable'
          : 'Transaction unavailable';
      return Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(
          horizontal: SharedDesignTokens.spacingSm,
          vertical: SharedDesignTokens.spacingXs,
        ),
        decoration: BoxDecoration(
          color: semantic.surfaceSubtle,
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          border: Border.all(color: semantic.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fallbackTitle,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'This approved ledger entry is no longer available.',
                    style: textTheme.labelSmall?.copyWith(
                      color: semantic.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: SharedDesignTokens.spacingXs),
            const DaywellStatusBadge(
              label: 'Unavailable',
              tone: DaywellStatusTone.info,
              showIcon: false,
            ),
          ],
        ),
      );
    }

    final subtitleParts = <String>[
      if (showSplitIndex) 'Portion ${portion.portionIndex + 1}',
      vm.typeLabel,
      if (vm.categoryName != null) vm.categoryName!,
      if (vm.counterpartyName != null) vm.counterpartyName!,
      if (vm.isUnassignedReceivable) 'Unassigned',
      if (!showSplitIndex && vm.accountsDisplayLabel != null)
        vm.accountsDisplayLabel!,
      if (showSplitIndex && vm.feeCents > 0)
        'Fee ${FinanceTransactionDetailSheet.formatVmCents(vm, vm.feeCents)}',
    ];
    final statusBadgeLabel =
        vm.isVoided ? 'Voided' : (portion.wasCorrected ? 'Edited' : null);
    final statusBadgeTone =
        vm.isVoided ? DaywellStatusTone.error : DaywellStatusTone.info;

    return Semantics(
      button: true,
      label: 'Inspect ${vm.title}',
      child: Material(
        color: semantic.surfaceSubtle,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          side: BorderSide(color: semantic.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _inspectApprovedEntry(context, portion.resolvedEntryId!),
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
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                vm.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (statusBadgeLabel != null) ...[
                              const SizedBox(
                                width: SharedDesignTokens.spacingXs,
                              ),
                              DaywellStatusBadge(
                                label: statusBadgeLabel,
                                tone: statusBadgeTone,
                                showIcon: false,
                              ),
                            ],
                          ],
                        ),
                        if (subtitleParts.isNotEmpty)
                          Text(
                            subtitleParts.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelSmall?.copyWith(
                              color: semantic.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  FinanceAmountText(
                    text:
                        FinanceTransactionDetailSheet.formatVmSignedAmount(vm),
                    color: FinanceTransactionDetailSheet.amountColor(
                      semantic,
                      vm,
                    ),
                    strikethrough: vm.isVoided || vm.isSuperseded,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: semantic.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InlineNewPartyDialog extends StatefulWidget {
  final Future<PartyModel?> Function(String name) onCreateParty;

  const _InlineNewPartyDialog({required this.onCreateParty});

  @override
  State<_InlineNewPartyDialog> createState() => _InlineNewPartyDialogState();
}

class _InlineNewPartyDialogState extends State<_InlineNewPartyDialog> {
  final TextEditingController _nameCtrl = TextEditingController();
  bool _isSaving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    final clean = _nameCtrl.text.trim();
    if (clean.isEmpty) return;
    setState(() => _isSaving = true);
    final party = await widget.onCreateParty(clean);
    if (!mounted) return;
    Navigator.of(context).pop(party);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('New person'),
      content: DaywellTextField(
        controller: _nameCtrl,
        label: 'Name',
        hintText: 'e.g. Sara',
        enabled: !_isSaving,
        onFieldSubmitted: (_) => _submit(),
      ),
      actions: [
        DaywellButton(
          label: 'Cancel',
          variant: DaywellButtonVariant.text,
          size: DaywellButtonSize.compact,
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(null),
        ),
        DaywellButton(
          label: 'Add',
          variant: DaywellButtonVariant.primary,
          size: DaywellButtonSize.compact,
          onPressed: _isSaving ? null : _submit,
        ),
      ],
    );
  }
}
