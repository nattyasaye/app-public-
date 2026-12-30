import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../widgets/finance/finance_modal_theme.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_formatters.dart';

enum FinanceComposerMode {
  expense,
  income,
  transfer,
  split,
  lend,
  borrow,
  collectRepayment,
  payBackDebt,
}

enum ExpenseFundingMethod {
  myAccount,
  fromReceivable,
  paidByOther,
}

class _ComposerEligibleDebtRow {
  final DebtModel debt;
  final String originDate;
  final int outstandingCents;

  const _ComposerEligibleDebtRow({
    required this.debt,
    required this.originDate,
    required this.outstandingCents,
  });
}

class _ComposerEligibleDebtSnapshot {
  final List<_ComposerEligibleDebtRow> rows;
  final int totalEligibleCents;
  final String? planWarning;

  const _ComposerEligibleDebtSnapshot({
    required this.rows,
    required this.totalEligibleCents,
    this.planWarning,
  });
}

class _ComposerEligiblePartyOption {
  final PartyModel party;
  final _ComposerEligibleDebtSnapshot snapshot;

  const _ComposerEligiblePartyOption({
    required this.party,
    required this.snapshot,
  });
}

class _ComposerCashSettlementBreakdown {
  final int? principalCents;
  final int? interestCents;
  final int? feeCents;
  final bool isPrincipalEmpty;
  final bool hasPrincipalError;
  final String? principalErrorText;
  final bool hasInterestError;
  final String? interestErrorText;
  final bool hasFeeError;
  final String? feeErrorText;
  final String? feeExceedsIncomingError;
  final int? netCashMovedCents;

  const _ComposerCashSettlementBreakdown({
    required this.principalCents,
    required this.interestCents,
    required this.feeCents,
    required this.isPrincipalEmpty,
    required this.hasPrincipalError,
    required this.principalErrorText,
    required this.hasInterestError,
    required this.interestErrorText,
    required this.hasFeeError,
    required this.feeErrorText,
    required this.feeExceedsIncomingError,
    required this.netCashMovedCents,
  });
}

_ComposerEligibleDebtSnapshot _resolveComposerEligibleDebts({
  required FinanceModuleState state,
  required String partyId,
  required DebtType debtType,
}) {
  final entryById = <String, JournalEntryModel>{
    for (final e in state.journalEntries) e.id: e,
  };
  final candidates = state.debts
      .where(
        (d) =>
            d.partyId == partyId &&
            d.debtType == debtType &&
            d.status == DebtStatus.active &&
            d.outstandingCents > 0,
      )
      .toList()
    ..sort((a, b) {
      final dateA = entryById[a.originEntryId]?.occurrenceDate ?? '';
      final dateB = entryById[b.originEntryId]?.occurrenceDate ?? '';
      final dateCmp = dateA.compareTo(dateB);
      if (dateCmp != 0) return dateCmp;
      final createdCmp = a.createdAt.toUtc().compareTo(b.createdAt.toUtc());
      if (createdCmp != 0) return createdCmp;
      return a.id.compareTo(b.id);
    });

  final rawTotal = candidates.fold<int>(
    0,
    (sum, d) => sum + d.outstandingCents,
  );
  if (rawTotal <= 0) {
    return const _ComposerEligibleDebtSnapshot(
      rows: <_ComposerEligibleDebtRow>[],
      totalEligibleCents: 0,
    );
  }

  try {
    final baselinePlan = DoubleEntryEngine.planDebtSettlementAllocations(
      partyId: partyId,
      debtType: debtType,
      repaymentPrincipalCents: rawTotal,
      debts: state.debts,
      entries: state.journalEntries,
      postings: state.postings,
      accounts: state.accounts,
      existingAllocations: state.settlementAllocations,
      strategy: DebtAllocationStrategy.oldestFirst,
    );
    final rows = <_ComposerEligibleDebtRow>[
      for (final alloc in baselinePlan.allocations)
        _ComposerEligibleDebtRow(
          debt: alloc.debt,
          originDate: alloc.originOccurrenceDate,
          outstandingCents: alloc.reconciledOutstandingBeforeCents,
        ),
    ];
    final total = rows.fold<int>(0, (sum, row) => sum + row.outstandingCents);
    return _ComposerEligibleDebtSnapshot(
      rows: rows,
      totalEligibleCents: total,
    );
  } on DoubleEntryValidationError catch (e) {
    return _ComposerEligibleDebtSnapshot(
      rows: const <_ComposerEligibleDebtRow>[],
      totalEligibleCents: 0,
      planWarning: e.message,
    );
  }
}

_ComposerCashSettlementBreakdown _evaluateComposerCashSettlementBreakdown({
  required String principalRaw,
  required String interestRaw,
  required String feeRaw,
  required bool isReceivable,
  int? maxPrincipalCents,
}) {
  final trimmedPrincipal = principalRaw.trim();
  final isPrincipalEmpty = trimmedPrincipal.isEmpty;
  final parsedPrincipal = isPrincipalEmpty
      ? null
      : FinanceUiFormatters.parseEtbToCents(trimmedPrincipal);
  bool hasPrincipalError = false;
  String? principalErrorText;
  if (!isPrincipalEmpty) {
    if (parsedPrincipal == null || parsedPrincipal <= 0) {
      hasPrincipalError = true;
      principalErrorText = 'Enter a repayment principal greater than 0.';
    } else if (maxPrincipalCents != null &&
        parsedPrincipal > maxPrincipalCents) {
      hasPrincipalError = true;
      principalErrorText =
          'Enter principal between 0.01 and outstanding balance.';
    }
  }

  final trimmedInterest = interestRaw.trim();
  final parsedInterest = trimmedInterest.isEmpty
      ? 0
      : FinanceUiFormatters.parseEtbToCents(trimmedInterest);
  final hasInterestError = trimmedInterest.isNotEmpty &&
      (parsedInterest == null || parsedInterest < 0);
  final interestErrorText =
      hasInterestError ? 'Enter valid non-negative interest.' : null;

  final trimmedFee = feeRaw.trim();
  final parsedFee =
      trimmedFee.isEmpty ? 0 : FinanceUiFormatters.parseEtbToCents(trimmedFee);
  final hasFeeError =
      trimmedFee.isNotEmpty && (parsedFee == null || parsedFee < 0);
  final feeErrorText = hasFeeError ? 'Enter valid non-negative fee.' : null;

  final hasBasicError =
      isPrincipalEmpty || hasPrincipalError || hasInterestError || hasFeeError;

  String? feeExceedsIncomingError;
  int? netCashMovedCents;
  if (!hasBasicError) {
    final p = parsedPrincipal!;
    final i = parsedInterest!;
    final f = parsedFee!;
    if (isReceivable) {
      final grossIncoming = p + i;
      if (grossIncoming > FinanceUiFormatters.maxSafeEtbCents) {
        feeExceedsIncomingError =
            'Incoming amount exceeds the supported maximum.';
      } else if (f >= grossIncoming) {
        feeExceedsIncomingError =
            'Transaction fee cannot consume or exceed the incoming amount '
            '(net cash received must be greater than 0 ETB).';
      } else {
        netCashMovedCents = grossIncoming - f;
      }
    } else {
      final grossOut = p + i + f;
      if (grossOut > FinanceUiFormatters.maxSafeEtbCents) {
        feeExceedsIncomingError =
            'Total cash paid exceeds the supported maximum amount.';
      } else {
        netCashMovedCents = grossOut;
      }
    }
  }

  return _ComposerCashSettlementBreakdown(
    principalCents:
        (!isPrincipalEmpty && !hasPrincipalError) ? parsedPrincipal : null,
    interestCents: hasInterestError ? null : parsedInterest,
    feeCents: hasFeeError ? null : parsedFee,
    isPrincipalEmpty: isPrincipalEmpty,
    hasPrincipalError: hasPrincipalError,
    principalErrorText: principalErrorText,
    hasInterestError: hasInterestError,
    interestErrorText: interestErrorText,
    hasFeeError: hasFeeError,
    feeErrorText: feeErrorText,
    feeExceedsIncomingError: feeExceedsIncomingError,
    netCashMovedCents: netCashMovedCents,
  );
}

/// Unified double-entry composer modal supporting Expense (including
/// receivable-funded and third-party-paid funding methods), Income, Transfer
/// (with optional bank fee + fee category), Split Expense, Lend, Borrow,
/// Collect Repayment, Pay Back Debt, optional separate Cash Movement Date,
/// and Correct/Replace Journal Entry mode.
class FinanceComposerSheet extends StatefulWidget {
  static const Key cancelButtonKey = Key('finance_composer_cancel');
  static const Key moreTypesButtonKey = Key('finance_composer_more_types');
  static const Key amountBalanceSubtitleKey =
      Key('finance_composer_amount_balance');

  final FinanceController controller;
  final FinanceComposerMode initialMode;
  final JournalEntryModel? editingEntry;
  final String? initialDescription;
  final String? initialAmountText;
  final String? initialFeeText;
  final String? initialPayee;
  final String? initialAccountId;
  final String? initialDestinationAccountId;
  final String? initialCategoryId;
  final String? initialFeeCategoryId;
  final ScrollController? scrollController;
  final bool hostedInDaywellSheet;

  const FinanceComposerSheet({
    super.key,
    required this.controller,
    this.initialMode = FinanceComposerMode.expense,
    this.editingEntry,
    this.initialDescription,
    this.initialAmountText,
    this.initialFeeText,
    this.initialPayee,
    this.initialAccountId,
    this.initialDestinationAccountId,
    this.initialCategoryId,
    this.initialFeeCategoryId,
    this.scrollController,
    this.hostedInDaywellSheet = false,
  });

  static Future<bool?> show(
    BuildContext context, {
    required FinanceController controller,
    FinanceComposerMode initialMode = FinanceComposerMode.expense,
    JournalEntryModel? editingEntry,
    String? initialDescription,
    String? initialAmountText,
    String? initialFeeText,
    String? initialPayee,
    String? initialAccountId,
    String? initialDestinationAccountId,
    String? initialCategoryId,
    String? initialFeeCategoryId,
  }) {
    final isEditing = editingEntry != null;
    final sheetKey = GlobalKey<FinanceComposerSheetState>();
    return showDaywellSheet<bool>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.large,
      initialChildSize: 0.92,
      minChildSize: 0.56,
      maxChildSize: 0.96,
      handleKeyboardInsets: true,
      hasUnsavedChanges: () =>
          sheetKey.currentState?.hasUnsavedChanges ?? false,
      onSaveUnsavedChanges: (_) async {
        await sheetKey.currentState?.submitFromUnsavedDialog();
      },
      discardResult: false,
      unsavedChangesTitle: isEditing ? 'Discard Correction?' : 'Discard Entry?',
      unsavedChangesMessage: isEditing
          ? 'Save this ledger correction or discard your changes?'
          : 'Save this ledger entry or discard your changes?',
      unsavedChangesSaveLabel: isEditing ? 'Save Correction' : 'Save',
      unsavedChangesDiscardLabel: 'Discard',
      scrollableBuilder: (BuildContext _, ScrollController scrollCtrl) {
        return FinanceComposerSheet(
          key: sheetKey,
          controller: controller,
          initialMode: initialMode,
          editingEntry: editingEntry,
          initialDescription: initialDescription,
          initialAmountText: initialAmountText,
          initialFeeText: initialFeeText,
          initialPayee: initialPayee,
          initialAccountId: initialAccountId,
          initialDestinationAccountId: initialDestinationAccountId,
          initialCategoryId: initialCategoryId,
          initialFeeCategoryId: initialFeeCategoryId,
          scrollController: scrollCtrl,
          hostedInDaywellSheet: true,
        );
      },
    );
  }

  @override
  State<FinanceComposerSheet> createState() => FinanceComposerSheetState();
}

class FinanceComposerSheetState extends State<FinanceComposerSheet> {
  static const Uuid _uuid = Uuid();

  late FinanceComposerMode _mode;
  ExpenseFundingMethod _expenseFundingMethod = ExpenseFundingMethod.myAccount;
  DebtAllocationStrategy _allocationStrategy =
      DebtAllocationStrategy.oldestFirst;
  late CalendarDate _selectedDate;
  late CalendarDate _movementDate;
  bool _isMovementDateSynced = true;
  CalendarDate? _dueDate;

  String? _accountId;
  String? _destinationAccountId;
  String? _categoryId;
  String? _feeCategoryId;
  String? _partyId;
  bool _accountWasInvalidated = false;
  bool _partyWasInvalidated = false;

  String? _allocationBaselineKey;
  Set<String> _initialEligibleDebtIds = <String>{};
  Map<String, int> _initialEligibleOutstandingById = <String, int>{};

  late final TextEditingController _amountCtrl;
  late final TextEditingController _feeCtrl;
  late final TextEditingController _interestCtrl;
  late final TextEditingController _theirShareCtrl;
  late final TextEditingController _descriptionCtrl;
  late final TextEditingController _payeeCtrl;
  late final TextEditingController _correctionReasonCtrl;
  late final TextEditingController _newPartyCtrl;
  final Map<String, TextEditingController> _manualAllocCtrls =
      <String, TextEditingController>{};

  bool _showNewPartyField = false;
  bool _isMoreTypesSheetOpen = false;
  bool _isSaving = false;
  bool _didSubmit = false;
  bool _isPromptingDiscard = false;
  bool _isApplyingWidgetConfig = false;
  String? _validationError;

  late FinanceComposerMode _initialMode;
  late String _initialAmount;
  late String _initialFee;
  late String _initialInterest;
  late String _initialTheirShare;
  late String _initialDescription;
  late String _initialPayee;
  late String _initialCorrectionReason;
  late String _initialNewParty;
  late CalendarDate _initialSelectedDate;
  late CalendarDate _initialMovementDate;
  late bool _initialIsMovementDateSynced;
  CalendarDate? _initialDueDate;
  String? _initialAccountId;
  String? _initialDestinationAccountId;
  String? _initialCategoryId;
  String? _initialFeeCategoryId;
  String? _initialPartyId;
  bool _lastHasUnsavedChanges = false;

  bool get _isEditing => widget.editingEntry != null;

  bool get hasUnsavedChanges => _hasUnsavedChanges;

  Future<void> submitFromUnsavedDialog() => _submit();

  bool get _hasUnsavedChanges {
    if (_didSubmit) return false;
    final hasManualAllocText =
        _manualAllocCtrls.values.any((c) => c.text.trim().isNotEmpty);
    final hasTextChanges = _amountCtrl.text.trim() != _initialAmount ||
        _feeCtrl.text.trim() != _initialFee ||
        _interestCtrl.text.trim() != _initialInterest ||
        _theirShareCtrl.text.trim() != _initialTheirShare ||
        _descriptionCtrl.text.trim() != _initialDescription ||
        _payeeCtrl.text.trim() != _initialPayee ||
        _correctionReasonCtrl.text.trim() != _initialCorrectionReason ||
        _newPartyCtrl.text.trim() != _initialNewParty ||
        hasManualAllocText;
    final hasDateChanges = _selectedDate != _initialSelectedDate ||
        _movementDate != _initialMovementDate ||
        _isMovementDateSynced != _initialIsMovementDateSynced ||
        _dueDate != _initialDueDate;
    if (_isEditing) {
      final hasSelectionChanges = _mode != _initialMode ||
          _accountId != _initialAccountId ||
          _destinationAccountId != _initialDestinationAccountId ||
          _categoryId != _initialCategoryId ||
          _feeCategoryId != _initialFeeCategoryId ||
          _partyId != _initialPartyId;
      return hasTextChanges || hasDateChanges || hasSelectionChanges;
    }
    return hasTextChanges || hasDateChanges;
  }

  bool get _isRepaymentMode =>
      _mode == FinanceComposerMode.collectRepayment ||
      _mode == FinanceComposerMode.payBackDebt;

  bool get _isReceivableExpenseMode =>
      !_isEditing &&
      _mode == FinanceComposerMode.expense &&
      _expenseFundingMethod == ExpenseFundingMethod.fromReceivable;

  bool get _isThirdPartyExpenseMode =>
      !_isEditing &&
      _mode == FinanceComposerMode.expense &&
      _expenseFundingMethod == ExpenseFundingMethod.paidByOther;

  bool get _usesDebtAllocation => _isRepaymentMode || _isReceivableExpenseMode;

  DebtType get _activeDebtType => _mode == FinanceComposerMode.payBackDebt
      ? DebtType.payable
      : DebtType.receivable;

  bool get _modeUsesCashAccount =>
      !_isReceivableExpenseMode && !_isThirdPartyExpenseMode;

  bool get _modeUsesCategory =>
      _mode == FinanceComposerMode.expense ||
      _mode == FinanceComposerMode.income ||
      _mode == FinanceComposerMode.split;

  bool get _modeUsesFee =>
      (_mode == FinanceComposerMode.expense &&
          _expenseFundingMethod == ExpenseFundingMethod.myAccount) ||
      _mode == FinanceComposerMode.transfer ||
      _isRepaymentMode;

  bool get _modeUsesParty =>
      _mode == FinanceComposerMode.split ||
      _mode == FinanceComposerMode.lend ||
      _mode == FinanceComposerMode.borrow ||
      _isThirdPartyExpenseMode;

  bool get _modeUsesDueDate => _modeUsesParty;

  bool get _modeUsesPayee =>
      (_mode == FinanceComposerMode.expense &&
          _expenseFundingMethod == ExpenseFundingMethod.myAccount) ||
      _mode == FinanceComposerMode.income;

  bool get _modeUsesMovementDate =>
      !_isRepaymentMode &&
      !_isReceivableExpenseMode &&
      !_isThirdPartyExpenseMode;

  bool get _isEverydayMode =>
      _mode == FinanceComposerMode.expense ||
      _mode == FinanceComposerMode.income ||
      _mode == FinanceComposerMode.transfer;

  int get _parsedFeeCents {
    final text = _feeCtrl.text.trim();
    if (text.isEmpty) return 0;
    return FinanceUiFormatters.parseEtbToCents(text) ?? 0;
  }

  bool get _showFeeCategory => _modeUsesFee && _parsedFeeCents > 0;

  List<AccountModel> _eligibleAccountsForMode(
    FinanceModuleState state,
    FinanceComposerMode mode,
  ) {
    if (mode == FinanceComposerMode.transfer) {
      return [
        ...state.activeEtbSpendableAccounts,
        ...state.activeEtbVaultAccounts,
      ];
    }
    return state.activeEtbSpendableAccounts;
  }

  List<_ComposerEligiblePartyOption> _eligiblePartiesForDebtType(
    FinanceModuleState state,
    DebtType debtType,
  ) {
    final activeParties = state.parties.where((p) => !p.isArchived).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final options = <_ComposerEligiblePartyOption>[];
    for (final party in activeParties) {
      final snapshot = _resolveComposerEligibleDebts(
        state: state,
        partyId: party.id,
        debtType: debtType,
      );
      if (snapshot.totalEligibleCents > 0) {
        options.add(
          _ComposerEligiblePartyOption(party: party, snapshot: snapshot),
        );
      }
    }
    return options;
  }

  TextEditingController _controllerForDebt(String debtId) {
    final existing = _manualAllocCtrls[debtId];
    if (existing != null) return existing;
    final created = TextEditingController();
    created.addListener(_onAllocationTextChanged);
    _manualAllocCtrls[debtId] = created;
    return created;
  }

  void _clearManualAllocations() {
    for (final ctrl in _manualAllocCtrls.values) {
      ctrl.clear();
    }
  }

  void _syncDebtPartySelectionForCurrentMode(FinanceModuleState state) {
    if (!_usesDebtAllocation) return;
    final options = _eligiblePartiesForDebtType(state, _activeDebtType);
    if (_partyId != null && options.any((o) => o.party.id == _partyId)) {
      _syncAllocationBaseline(state, forceReset: true);
      return;
    }
    _partyId = options.isNotEmpty ? options.first.party.id : null;
    _syncAllocationBaseline(state, forceReset: true);
  }

  void _syncAllocationBaseline(
    FinanceModuleState state, {
    bool forceReset = false,
  }) {
    if (!_usesDebtAllocation || _partyId == null) {
      _allocationBaselineKey = null;
      _initialEligibleDebtIds = <String>{};
      _initialEligibleOutstandingById = <String, int>{};
      return;
    }
    final key = '${_partyId!}|${_activeDebtType.name}';
    if (!forceReset && _allocationBaselineKey == key) return;
    final snapshot = _resolveComposerEligibleDebts(
      state: state,
      partyId: _partyId!,
      debtType: _activeDebtType,
    );
    _allocationBaselineKey = key;
    _initialEligibleDebtIds = {
      for (final row in snapshot.rows) row.debt.id,
    };
    _initialEligibleOutstandingById = <String, int>{
      for (final row in snapshot.rows) row.debt.id: row.outstandingCents,
    };
  }

  void _onControllerTextChanged() {
    if (!mounted || _isApplyingWidgetConfig) return;
    final nextHasUnsaved = _hasUnsavedChanges;
    if (_mode == FinanceComposerMode.expense ||
        _mode == FinanceComposerMode.transfer ||
        _mode == FinanceComposerMode.split ||
        _usesDebtAllocation ||
        nextHasUnsaved != _lastHasUnsavedChanges) {
      _lastHasUnsavedChanges = nextHasUnsaved;
      setState(() {});
    }
  }

  void _onAllocationTextChanged() {
    if (!mounted || _isApplyingWidgetConfig) return;
    _lastHasUnsavedChanges = _hasUnsavedChanges;
    setState(() {});
  }

  void _onSecondaryTextChanged() {
    if (!mounted || _isApplyingWidgetConfig) return;
    final nextHasUnsaved = _hasUnsavedChanges;
    if (nextHasUnsaved != _lastHasUnsavedChanges) {
      _lastHasUnsavedChanges = nextHasUnsaved;
      setState(() {});
    }
  }

  void _onFinanceStateChanged() {
    if (!mounted || _isApplyingWidgetConfig) return;
    if (!_isThirdPartyExpenseMode || _showNewPartyField) return;
    if (_partyId == null) return;
    final activeParties =
        widget.controller.state.parties.where((p) => !p.isArchived);
    if (!activeParties.any((p) => p.id == _partyId)) {
      setState(() {
        _partyId = null;
        _partyWasInvalidated = true;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController();
    _feeCtrl = TextEditingController();
    _interestCtrl = TextEditingController();
    _theirShareCtrl = TextEditingController();
    _descriptionCtrl = TextEditingController();
    _payeeCtrl = TextEditingController();
    _correctionReasonCtrl = TextEditingController();
    _newPartyCtrl = TextEditingController();

    _amountCtrl.addListener(_onControllerTextChanged);
    _feeCtrl.addListener(_onControllerTextChanged);
    _interestCtrl.addListener(_onControllerTextChanged);
    _theirShareCtrl.addListener(_onControllerTextChanged);
    _descriptionCtrl.addListener(_onSecondaryTextChanged);
    _payeeCtrl.addListener(_onSecondaryTextChanged);
    _correctionReasonCtrl.addListener(_onSecondaryTextChanged);
    _newPartyCtrl.addListener(_onSecondaryTextChanged);
    widget.controller.addListener(_onFinanceStateChanged);

    _applyWidgetConfiguration();
  }

  @override
  void didUpdateWidget(covariant FinanceComposerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_onFinanceStateChanged);
      widget.controller.addListener(_onFinanceStateChanged);
    }
    if (widget.editingEntry?.id != oldWidget.editingEntry?.id ||
        widget.initialMode != oldWidget.initialMode ||
        widget.initialDescription != oldWidget.initialDescription ||
        widget.initialAmountText != oldWidget.initialAmountText ||
        widget.initialFeeText != oldWidget.initialFeeText ||
        widget.initialPayee != oldWidget.initialPayee ||
        widget.initialAccountId != oldWidget.initialAccountId ||
        widget.initialDestinationAccountId !=
            oldWidget.initialDestinationAccountId ||
        widget.initialCategoryId != oldWidget.initialCategoryId ||
        widget.initialFeeCategoryId != oldWidget.initialFeeCategoryId) {
      _applyWidgetConfiguration();
    }
  }

  void _applyWidgetConfiguration() {
    _isApplyingWidgetConfig = true;
    try {
      final state = widget.controller.state;
      _mode = widget.initialMode;
      _expenseFundingMethod = ExpenseFundingMethod.myAccount;
      _allocationStrategy = DebtAllocationStrategy.oldestFirst;
      _selectedDate = CalendarDate.today();
      _movementDate = _selectedDate;
      _isMovementDateSynced = true;
      _dueDate = null;
      _accountId = null;
      _destinationAccountId = null;
      _categoryId = null;
      _feeCategoryId = SystemControlAccounts.feeCategoryId;
      _partyId = null;
      _accountWasInvalidated = false;
      _partyWasInvalidated = false;
      _showNewPartyField = false;
      _didSubmit = false;
      _validationError = null;
      _lastHasUnsavedChanges = false;
      _clearManualAllocations();

      _amountCtrl.text = widget.initialAmountText ?? '';
      _feeCtrl.text = (widget.initialFeeText?.trim().isNotEmpty ?? false)
          ? widget.initialFeeText!.trim()
          : '0';
      _interestCtrl.text = '';
      _theirShareCtrl.text = '';
      _descriptionCtrl.text = widget.initialDescription ?? '';
      _payeeCtrl.text = widget.initialPayee ?? '';
      _correctionReasonCtrl.text = '';
      _newPartyCtrl.text = '';

      final activeParties =
          state.parties.where((p) => !p.isArchived).toList(growable: false);
      if (activeParties.isNotEmpty) {
        _partyId = activeParties.first.id;
      } else {
        _showNewPartyField = true;
      }

      if (_isEditing) {
        _prefillFromEditingEntry(widget.editingEntry!);
      } else {
        if (widget.initialAccountId != null) {
          _accountId = widget.initialAccountId;
        }
        if (widget.initialDestinationAccountId != null) {
          _destinationAccountId = widget.initialDestinationAccountId;
        }
        if (widget.initialCategoryId != null && _modeUsesCategory) {
          final catType =
              _mode == FinanceComposerMode.income ? 'income' : 'expense';
          _categoryId = FinanceUiFormatters.resolveCategorySelectionValue(
            widget.initialCategoryId,
            state.categories,
            type: catType,
            preserveUnmatchedHistorical: false,
          );
        }
        if (widget.initialFeeCategoryId != null) {
          _feeCategoryId = FinanceUiFormatters.resolveCategorySelectionValue(
                widget.initialFeeCategoryId,
                state.categories,
                type: 'expense',
                preserveUnmatchedHistorical: false,
              ) ??
              SystemControlAccounts.feeCategoryId;
        }
        _syncAccountsForMode();
        _syncDefaultCategory(onlyIfMissing: _categoryId != null);
        if (_usesDebtAllocation) {
          _partyId = null;
          _syncDebtPartySelectionForCurrentMode(state);
        } else {
          _syncAllocationBaseline(state, forceReset: true);
        }
      }

      _initialMode = _mode;
      _initialAmount = _amountCtrl.text.trim();
      _initialFee = _feeCtrl.text.trim();
      _initialInterest = _interestCtrl.text.trim();
      _initialTheirShare = _theirShareCtrl.text.trim();
      _initialDescription = _descriptionCtrl.text.trim();
      _initialPayee = _payeeCtrl.text.trim();
      _initialCorrectionReason = _correctionReasonCtrl.text.trim();
      _initialNewParty = _newPartyCtrl.text.trim();
      _initialSelectedDate = _selectedDate;
      _initialMovementDate = _movementDate;
      _initialIsMovementDateSynced = _isMovementDateSynced;
      _initialDueDate = _dueDate;
      _initialAccountId = _accountId;
      _initialDestinationAccountId = _destinationAccountId;
      _initialCategoryId = _categoryId;
      _initialFeeCategoryId = _feeCategoryId;
      _initialPartyId = _partyId;
    } finally {
      _isApplyingWidgetConfig = false;
    }
  }

  void _syncAccountsForMode() {
    final eligible = _eligibleAccountsForMode(widget.controller.state, _mode);
    if (eligible.isEmpty) {
      _accountId = null;
      _destinationAccountId = null;
      return;
    }
    if (_accountId == null || !eligible.any((a) => a.id == _accountId)) {
      final liquid = eligible.where((a) => a.subType.isLiquid).toList();
      _accountId = (liquid.isNotEmpty ? liquid.first : eligible.first).id;
    }
    if (_mode == FinanceComposerMode.transfer) {
      if (eligible.length < 2) {
        _destinationAccountId = null;
      } else if (_destinationAccountId == null ||
          _destinationAccountId == _accountId ||
          !eligible.any((a) => a.id == _destinationAccountId)) {
        _destinationAccountId =
            eligible.firstWhere((a) => a.id != _accountId).id;
      }
    }
  }

  void _prefillFromEditingEntry(JournalEntryModel entry) {
    final state = widget.controller.state;
    _selectedDate = SharedDateFormatter.parseFlexibleToCalendarDate(
      entry.occurrenceDate,
    );
    final entryPostings =
        state.postings.where((p) => p.entryId == entry.id).toList();

    final resolvedEntryDescription =
        DoubleEntryEngine.resolveDescriptionPreservingLegacyNote(
      description: entry.description,
      legacyNote: DoubleEntryEngine.resolveUnambiguousHistoricalPostingNote(
        entryPostings,
      ),
    );

    if (entry.entryType == EntryType.transfer) {
      _mode = FinanceComposerMode.transfer;
      _descriptionCtrl.text = resolvedEntryDescription.replaceFirst(
        RegExp(r'\s*\(Fee:\s*[0-9.,]+\s*ETB\)\s*$'),
        '',
      );
      PostingModel? src;
      PostingModel? dst;
      PostingModel? fee;
      for (final p in entryPostings) {
        if (p.accountId == SystemControlAccounts.expense) {
          fee = p;
        } else if (p.direction == PostingDirection.credit) {
          src = p;
        } else if (p.direction == PostingDirection.debit) {
          dst = p;
        }
      }
      _accountId = src?.accountId ?? _accountId;
      _destinationAccountId = dst?.accountId ?? _destinationAccountId;
      final feeCatRaw = fee?.categoryId;
      _feeCategoryId = feeCatRaw != null
          ? (FinanceUiFormatters.resolveCategorySelectionValue(
                feeCatRaw,
                state.categories,
                type: 'expense',
                preserveUnmatchedHistorical: true,
              ) ??
              SystemControlAccounts.feeCategoryId)
          : SystemControlAccounts.feeCategoryId;

      final movementIso = dst?.accountMovementDate ?? src?.accountMovementDate;
      _movementDate = (movementIso != null && movementIso.trim().isNotEmpty)
          ? SharedDateFormatter.parseFlexibleToCalendarDate(movementIso)
          : _selectedDate;
      _isMovementDateSynced =
          _movementDate.toIsoString() == _selectedDate.toIsoString();

      if (dst != null) {
        _amountCtrl.text =
            FinanceUiFormatters.formatCentsAsInput(dst.amountCents);
      }
      _feeCtrl.text = (fee != null && fee.amountCents > 0)
          ? FinanceUiFormatters.formatCentsAsInput(fee.amountCents)
          : '0';
      _syncAccountsForMode();
      return;
    }

    const payeeSep = ' — ';
    final sepIdx = resolvedEntryDescription.indexOf(payeeSep);
    if (sepIdx > 0) {
      _payeeCtrl.text = resolvedEntryDescription.substring(0, sepIdx).trim();
      _descriptionCtrl.text =
          resolvedEntryDescription.substring(sepIdx + payeeSep.length).trim();
    } else {
      _descriptionCtrl.text = resolvedEntryDescription;
    }

    final isIncome = entryPostings.any(
      (p) =>
          p.accountId == SystemControlAccounts.income &&
          p.direction == PostingDirection.credit,
    );
    if (isIncome) {
      _mode = FinanceComposerMode.income;
      final drAcc = entryPostings.firstWhere(
        (p) =>
            p.direction == PostingDirection.debit &&
            !SystemControlAccounts.isSystemControlId(p.accountId),
        orElse: () => entryPostings.first,
      );
      final crInc = entryPostings.firstWhere(
        (p) => p.accountId == SystemControlAccounts.income,
        orElse: () => entryPostings.first,
      );
      _accountId = drAcc.accountId;
      _categoryId = crInc.categoryId;
      final movementIso = drAcc.accountMovementDate;
      _movementDate = movementIso.trim().isNotEmpty
          ? SharedDateFormatter.parseFlexibleToCalendarDate(movementIso)
          : _selectedDate;
      _isMovementDateSynced =
          _movementDate.toIsoString() == _selectedDate.toIsoString();
      _amountCtrl.text =
          FinanceUiFormatters.formatCentsAsInput(drAcc.amountCents);
    } else {
      _mode = FinanceComposerMode.expense;
      final expenseSummary = DoubleEntryEngine.summarizeDirectExpense(
        entry: entry,
        postings: entryPostings,
        accounts: state.accounts,
      );
      final drExp = entryPostings.firstWhere(
        (p) =>
            p.accountId == SystemControlAccounts.expense &&
            !DoubleEntryEngine.isExpenseFeePosting(p),
        orElse: () => entryPostings.first,
      );
      final crAcc = entryPostings.firstWhere(
        (p) =>
            p.direction == PostingDirection.credit &&
            !SystemControlAccounts.isSystemControlId(p.accountId),
        orElse: () => entryPostings.first,
      );
      _accountId =
          expenseSummary.isDirectExpense && expenseSummary.paidAccountId != null
              ? expenseSummary.paidAccountId
              : crAcc.accountId;
      _categoryId = expenseSummary.isDirectExpense
          ? expenseSummary.primaryCategoryId
          : drExp.categoryId;
      final feeCents =
          expenseSummary.isDirectExpense ? expenseSummary.feeCents : 0;
      _feeCtrl.text =
          feeCents > 0 ? FinanceUiFormatters.formatCentsAsInput(feeCents) : '0';
      final rawFeeCat =
          expenseSummary.isDirectExpense ? expenseSummary.feeCategoryId : null;
      _feeCategoryId = rawFeeCat != null
          ? (FinanceUiFormatters.resolveCategorySelectionValue(
                rawFeeCat,
                state.categories,
                type: 'expense',
                preserveUnmatchedHistorical: true,
              ) ??
              SystemControlAccounts.feeCategoryId)
          : SystemControlAccounts.feeCategoryId;
      final movementIso = crAcc.accountMovementDate;
      _movementDate = movementIso.trim().isNotEmpty
          ? SharedDateFormatter.parseFlexibleToCalendarDate(movementIso)
          : _selectedDate;
      _isMovementDateSynced =
          _movementDate.toIsoString() == _selectedDate.toIsoString();
      _amountCtrl.text = FinanceUiFormatters.formatCentsAsInput(
        expenseSummary.isDirectExpense
            ? expenseSummary.principalCents
            : drExp.amountCents,
      );
    }
    _syncAccountsForMode();
    _syncDefaultCategory(onlyIfMissing: true);
  }

  void _syncDefaultCategory({bool onlyIfMissing = false}) {
    if (!_modeUsesCategory) return;
    final state = widget.controller.state;
    final catType = _mode == FinanceComposerMode.income ? 'income' : 'expense';
    final resolved = FinanceUiFormatters.resolveCategorySelectionValue(
      _categoryId,
      state.categories,
      type: catType,
      preserveUnmatchedHistorical: _isEditing,
    );
    if (onlyIfMissing && resolved != null) {
      _categoryId = resolved;
      return;
    }
    if (!onlyIfMissing && resolved != null) {
      _categoryId = resolved;
      return;
    }
    final activeCandidates = state.activeCategories
        .where((c) => c.type == catType)
        .toList(growable: false);
    if (activeCandidates.isNotEmpty) {
      _categoryId = activeCandidates.first.id;
    } else {
      _categoryId = null;
    }
  }

  @override
  void dispose() {
    _amountCtrl.removeListener(_onControllerTextChanged);
    _feeCtrl.removeListener(_onControllerTextChanged);
    _interestCtrl.removeListener(_onControllerTextChanged);
    _theirShareCtrl.removeListener(_onControllerTextChanged);
    _descriptionCtrl.removeListener(_onSecondaryTextChanged);
    _payeeCtrl.removeListener(_onSecondaryTextChanged);
    _correctionReasonCtrl.removeListener(_onSecondaryTextChanged);
    _newPartyCtrl.removeListener(_onSecondaryTextChanged);
    widget.controller.removeListener(_onFinanceStateChanged);
    for (final ctrl in _manualAllocCtrls.values) {
      ctrl.removeListener(_onAllocationTextChanged);
      ctrl.dispose();
    }
    _manualAllocCtrls.clear();
    _amountCtrl.dispose();
    _feeCtrl.dispose();
    _interestCtrl.dispose();
    _theirShareCtrl.dispose();
    _descriptionCtrl.dispose();
    _payeeCtrl.dispose();
    _correctionReasonCtrl.dispose();
    _newPartyCtrl.dispose();
    super.dispose();
  }

  Future<void> _handlePopBlocked() async {
    if (_isSaving || _isPromptingDiscard || !mounted) return;
    _isPromptingDiscard = true;
    try {
      final action = await showFinanceUnsavedChangesDialog(
        context,
        title: _isEditing ? 'Discard Correction?' : 'Discard Entry?',
        message: _isEditing
            ? 'Save this ledger correction or discard your changes?'
            : 'Save this ledger entry or discard your changes?',
        saveLabel: _isEditing ? 'Save Correction' : 'Save',
        discardLabel: 'Discard',
      );
      if (!mounted) return;
      if (action == DaywellUnsavedChangesAction.save) {
        await _submit();
      } else if (action == DaywellUnsavedChangesAction.discard) {
        setState(() => _didSubmit = true);
        Navigator.of(context).pop(false);
      }
    } finally {
      _isPromptingDiscard = false;
    }
  }

  Future<void> _submit() async {
    if (_isSaving || _didSubmit) return;

    final state = widget.controller.state;

    // Live-validated repayment and non-cash expense submission paths.
    if (!_isEditing && _isRepaymentMode) {
      await _submitRepayment(state);
      return;
    }
    if (!_isEditing && _isReceivableExpenseMode) {
      await _submitReceivableFundedExpense(state);
      return;
    }

    if (_modeUsesCashAccount) {
      final eligibleAccounts = _eligibleAccountsForMode(state, _mode);
      if (eligibleAccounts.isEmpty) {
        setState(() {
          _validationError = _mode == FinanceComposerMode.transfer
              ? 'Create or restore an active ETB account before recording a transfer.'
              : 'Create or restore an active spendable ETB account (savings vaults can only participate in transfers).';
        });
        return;
      }

      if (_accountId == null ||
          !eligibleAccounts.any((a) => a.id == _accountId)) {
        setState(
          () => _validationError = 'Select an active verified ETB account.',
        );
        return;
      }

      if (_mode == FinanceComposerMode.transfer) {
        if (eligibleAccounts.length < 2) {
          setState(() {
            _validationError =
                'Add at least 2 active ETB accounts (including savings vaults) to record a transfer.';
          });
          return;
        }
        if (_destinationAccountId == null ||
            !eligibleAccounts.any((a) => a.id == _destinationAccountId)) {
          setState(
            () =>
                _validationError = 'Select an active ETB destination account.',
          );
          return;
        }
        if (_destinationAccountId == _accountId) {
          setState(
            () => _validationError =
                'Source and destination accounts must be different.',
          );
          return;
        }
      }
    }

    if (_modeUsesFee) {
      final feeText = _feeCtrl.text.trim();
      if (feeText.isNotEmpty) {
        final feeCents = FinanceUiFormatters.parseEtbToCents(feeText);
        if (feeCents == null || feeCents < 0) {
          setState(() {
            _validationError = _mode == FinanceComposerMode.transfer
                ? 'Enter a valid non-negative transfer fee (up to 2 decimal places).'
                : 'Enter a valid non-negative bank/service fee (up to 2 decimal places).';
          });
          return;
        }
      }
    }

    final amountCents = FinanceUiFormatters.parseEtbToCents(_amountCtrl.text);
    if (amountCents == null || amountCents <= 0) {
      setState(() {
        _validationError =
            'Enter a valid ETB amount greater than 0 (up to 2 decimal places).';
      });
      return;
    }

    if (_modeUsesCategory &&
        (_categoryId == null || _categoryId!.trim().isEmpty)) {
      setState(() {
        _validationError = _mode == FinanceComposerMode.income
            ? 'Select an income category.'
            : 'Select an expense category.';
      });
      return;
    }

    if (_mode == FinanceComposerMode.split) {
      final theirCents =
          FinanceUiFormatters.parseEtbToCents(_theirShareCtrl.text);
      if (theirCents == null || theirCents <= 0) {
        setState(() {
          _validationError =
              'Enter the counterparty share amount greater than 0 (up to 2 decimal places).';
        });
        return;
      }
    }

    if (_modeUsesParty) {
      final activeParties = state.parties.where((p) => !p.isArchived).toList();
      final hasExistingParty = !_showNewPartyField &&
          _partyId != null &&
          activeParties.any((p) => p.id == _partyId);
      final usingNewPartyField = _showNewPartyField || activeParties.isEmpty;
      if (_isThirdPartyExpenseMode &&
          !usingNewPartyField &&
          !hasExistingParty) {
        setState(() {
          final hadInvalidated = _partyWasInvalidated || _partyId != null;
          if (_partyId != null) {
            _partyId = null;
            _partyWasInvalidated = true;
          }
          _validationError = hadInvalidated
              ? 'The previously selected person is no longer available. Select an active person or add a new one.'
              : 'Select an active person or add a new one.';
        });
        return;
      }
      if (!hasExistingParty && _newPartyCtrl.text.trim().isEmpty) {
        setState(
          () => _validationError = 'Select or enter a person / counterparty.',
        );
        return;
      }
    }

    if (_isEditing && _correctionReasonCtrl.text.trim().isEmpty) {
      setState(
        () => _validationError =
            'Provide a reason for correcting this ledger entry.',
      );
      return;
    }

    final description = _descriptionCtrl.text.trim().isEmpty
        ? _defaultDescription()
        : _descriptionCtrl.text.trim();

    setState(() {
      _isSaving = true;
      _validationError = null;
    });

    try {
      if (_isEditing) {
        await _submitCorrection(
          original: widget.editingEntry!,
          amountCents: amountCents,
          description: description,
        );
      } else {
        await _submitNew(amountCents: amountCents, description: description);
      }
      if (mounted) {
        setState(() {
          _isSaving = false;
          _didSubmit = true;
        });
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _validationError = e.toString();
        });
      }
    }
  }

  String _defaultDescription() {
    switch (_mode) {
      case FinanceComposerMode.expense:
        if (_isThirdPartyExpenseMode) return 'Paid by another person';
        if (_isReceivableExpenseMode) return 'Receivable-funded expense';
        return 'Expense';
      case FinanceComposerMode.income:
        return 'Income';
      case FinanceComposerMode.transfer:
        return 'Account Transfer';
      case FinanceComposerMode.split:
        return 'Split Expense';
      case FinanceComposerMode.lend:
        return 'Money Lent';
      case FinanceComposerMode.borrow:
        return 'Money Borrowed';
      case FinanceComposerMode.collectRepayment:
        return 'Repayment Collected';
      case FinanceComposerMode.payBackDebt:
        return 'Debt Repayment';
    }
  }

  List<ManualDebtAllocationInput>? _validateAndBuildManualAllocations({
    required _ComposerEligibleDebtSnapshot liveEligible,
    required int principalCents,
    required String amountNoun,
  }) {
    final liveManualInputs = <ManualDebtAllocationInput>[];
    var liveManualTotal = 0;
    for (final row in liveEligible.rows) {
      final raw = _manualAllocCtrls[row.debt.id]?.text.trim() ?? '';
      if (raw.isEmpty) continue;
      final parsed = FinanceUiFormatters.parseEtbToCents(raw);
      if (parsed == null || parsed < 0) {
        setState(
          () => _validationError =
              'Fix invalid per-loan allocation amounts before confirming.',
        );
        return null;
      }
      if (parsed == 0) continue;
      if (parsed > row.outstandingCents) {
        setState(
          () => _validationError =
              'Allocation for "${row.debt.description ?? 'Loan'}" exceeds '
                  '${FinanceUiFormatters.formatEtbCents(row.outstandingCents)} remaining.',
        );
        return null;
      }
      liveManualTotal += parsed;
      liveManualInputs.add(
        ManualDebtAllocationInput(
          debtId: row.debt.id,
          allocatedCents: parsed,
        ),
      );
    }
    if (liveManualInputs.isEmpty || liveManualTotal != principalCents) {
      setState(
        () => _validationError =
            'Manual allocations must add up exactly to the $amountNoun.',
      );
      return null;
    }
    return liveManualInputs;
  }

  Future<void> _submitRepayment(FinanceModuleState liveState) async {
    final isReceivable = _mode == FinanceComposerMode.collectRepayment;
    final debtType = _activeDebtType;
    final accounts = liveState.activeEtbSpendableAccounts;
    if (accounts.isEmpty) {
      setState(
        () => _validationError =
            'Create or restore an active spendable ETB account before recording a repayment.',
      );
      return;
    }
    if (_accountId == null || !accounts.any((a) => a.id == _accountId)) {
      setState(() {
        if (_accountId != null) {
          _accountId = null;
          _accountWasInvalidated = true;
        }
        _validationError =
            'The selected account is no longer available. Choose an active ETB account.';
      });
      return;
    }
    final chosenAccountId = _accountId!;

    final chosenPartyId = _partyId;
    final party = chosenPartyId == null
        ? null
        : liveState.parties
            .where((p) => p.id == chosenPartyId && !p.isArchived)
            .firstOrNull;
    if (party == null) {
      setState(
        () => _validationError = isReceivable
            ? 'Select a person with outstanding receivables.'
            : 'Select a person with outstanding payables.',
      );
      return;
    }

    final liveEligible = _resolveComposerEligibleDebts(
      state: liveState,
      partyId: party.id,
      debtType: debtType,
    );
    if (liveEligible.planWarning != null) {
      setState(() => _validationError = liveEligible.planWarning);
      return;
    }
    if (liveEligible.rows.isEmpty) {
      setState(
        () => _validationError = isReceivable
            ? 'No eligible outstanding receivables remain for ${party.name}.'
            : 'No eligible outstanding payables remain for ${party.name}.',
      );
      return;
    }

    final breakdown = _evaluateComposerCashSettlementBreakdown(
      principalRaw: _amountCtrl.text,
      interestRaw: _interestCtrl.text,
      feeRaw: _feeCtrl.text,
      isReceivable: isReceivable,
    );
    if (breakdown.isPrincipalEmpty || breakdown.hasPrincipalError) {
      setState(
        () => _validationError = breakdown.principalErrorText ??
            'Enter a repayment principal greater than 0.',
      );
      return;
    }
    if (breakdown.hasInterestError) {
      setState(
        () => _validationError =
            breakdown.interestErrorText ?? 'Enter valid non-negative interest.',
      );
      return;
    }
    if (breakdown.hasFeeError) {
      setState(
        () => _validationError =
            breakdown.feeErrorText ?? 'Enter valid non-negative fee.',
      );
      return;
    }
    if (breakdown.feeExceedsIncomingError != null) {
      setState(() => _validationError = breakdown.feeExceedsIncomingError);
      return;
    }

    final principalCents = breakdown.principalCents!;
    final interestCents = breakdown.interestCents!;
    final feeCents = breakdown.feeCents!;

    if (principalCents > liveEligible.totalEligibleCents) {
      setState(
        () => _validationError =
            'Repayment principal exceeds eligible outstanding balance '
                '(${FinanceUiFormatters.formatEtbCents(liveEligible.totalEligibleCents)}).',
      );
      return;
    }

    List<ManualDebtAllocationInput>? manualPayload;
    if (_allocationStrategy == DebtAllocationStrategy.manual) {
      final liveDebtIds = {for (final row in liveEligible.rows) row.debt.id};
      final editedRemovedLoan = _manualAllocCtrls.entries.any(
        (entry) =>
            !liveDebtIds.contains(entry.key) &&
            entry.value.text.trim().isNotEmpty,
      );
      if (editedRemovedLoan) {
        setState(
          () => _validationError =
              'One or more allocated loans are no longer eligible. Review remaining loans before confirming.',
        );
        return;
      }
      manualPayload = _validateAndBuildManualAllocations(
        liveEligible: liveEligible,
        principalCents: principalCents,
        amountNoun: 'repayment principal',
      );
      if (manualPayload == null) return;
    }

    try {
      DoubleEntryEngine.planDebtSettlementAllocations(
        partyId: party.id,
        debtType: debtType,
        repaymentPrincipalCents: principalCents,
        debts: liveState.debts,
        entries: liveState.journalEntries,
        postings: liveState.postings,
        accounts: liveState.accounts,
        existingAllocations: liveState.settlementAllocations,
        strategy: _allocationStrategy,
        manualAllocations: manualPayload,
      );
    } on DoubleEntryValidationError catch (e) {
      setState(() => _validationError = e.message);
      return;
    }

    final feeCatItems = FinanceUiFormatters.buildFeeCategoryDropdownItems(
      liveState.categories,
      preserveCategoryId: _feeCategoryId,
    );
    final resolvedFeeCatId = feeCatItems.any((i) => i.value == _feeCategoryId)
        ? _feeCategoryId
        : (feeCatItems.isNotEmpty
            ? feeCatItems.first.value
            : SystemControlAccounts.feeCategoryId);

    final cleanDesc = _descriptionCtrl.text.trim();
    final desc = cleanDesc.isEmpty
        ? 'Settlement: ${party.name}'
        : 'Settlement: ${party.name} — $cleanDesc';

    setState(() {
      _isSaving = true;
      _validationError = null;
    });

    try {
      final saved = await widget.controller.recordMultiDebtSettlement(
        partyId: party.id,
        debtType: debtType,
        settlementAssetAccountId: chosenAccountId,
        repaymentPrincipalCents: principalCents,
        strategy: _allocationStrategy,
        manualAllocations: manualPayload,
        interestCents: interestCents,
        feeCents: feeCents,
        feeCategoryId: feeCents > 0 ? resolvedFeeCatId : null,
        settlementDate: _selectedDate.toIsoString(),
        description: desc,
      );
      final err = widget.controller.state.errorMessage;
      if (saved == null || err != null) {
        if (mounted) {
          setState(() {
            _isSaving = false;
            _validationError = err ?? 'Unable to record repayment.';
          });
        }
        return;
      }
      if (mounted) {
        setState(() {
          _isSaving = false;
          _didSubmit = true;
        });
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _validationError = e.toString();
        });
      }
    }
  }

  Future<void> _submitReceivableFundedExpense(
    FinanceModuleState liveState,
  ) async {
    final amountCents = FinanceUiFormatters.parseEtbToCents(_amountCtrl.text);
    if (amountCents == null || amountCents <= 0) {
      setState(() {
        _validationError =
            'Enter a valid ETB amount greater than 0 (up to 2 decimal places).';
      });
      return;
    }
    if (_categoryId == null || _categoryId!.trim().isEmpty) {
      setState(() => _validationError = 'Select an expense category.');
      return;
    }
    final chosenPartyId = _partyId;
    final party = chosenPartyId == null
        ? null
        : liveState.parties
            .where((p) => p.id == chosenPartyId && !p.isArchived)
            .firstOrNull;
    if (party == null) {
      setState(
        () => _validationError =
            'Select a person with an outstanding receivable to fund this expense.',
      );
      return;
    }

    final liveEligible = _resolveComposerEligibleDebts(
      state: liveState,
      partyId: party.id,
      debtType: DebtType.receivable,
    );
    if (liveEligible.planWarning != null) {
      setState(() => _validationError = liveEligible.planWarning);
      return;
    }
    if (liveEligible.rows.isEmpty) {
      setState(
        () => _validationError =
            'No eligible outstanding receivables remain for ${party.name}.',
      );
      return;
    }
    if (amountCents > liveEligible.totalEligibleCents) {
      setState(
        () => _validationError =
            'Expense amount exceeds eligible receivable balance '
                '(${FinanceUiFormatters.formatEtbCents(liveEligible.totalEligibleCents)}).',
      );
      return;
    }

    List<ManualDebtAllocationInput>? manualPayload;
    if (_allocationStrategy == DebtAllocationStrategy.manual) {
      final liveDebtIds = {for (final row in liveEligible.rows) row.debt.id};
      final editedRemovedLoan = _manualAllocCtrls.entries.any(
        (entry) =>
            !liveDebtIds.contains(entry.key) &&
            entry.value.text.trim().isNotEmpty,
      );
      if (editedRemovedLoan) {
        setState(
          () => _validationError =
              'One or more allocated receivables are no longer eligible. Review remaining loans before confirming.',
        );
        return;
      }
      manualPayload = _validateAndBuildManualAllocations(
        liveEligible: liveEligible,
        principalCents: amountCents,
        amountNoun: 'expense amount',
      );
      if (manualPayload == null) return;
    }

    try {
      DoubleEntryEngine.planDebtSettlementAllocations(
        partyId: party.id,
        debtType: DebtType.receivable,
        repaymentPrincipalCents: amountCents,
        debts: liveState.debts,
        entries: liveState.journalEntries,
        postings: liveState.postings,
        accounts: liveState.accounts,
        existingAllocations: liveState.settlementAllocations,
        strategy: _allocationStrategy,
        manualAllocations: manualPayload,
      );
    } on DoubleEntryValidationError catch (e) {
      setState(() => _validationError = e.message);
      return;
    }

    final cleanDesc = _descriptionCtrl.text.trim();
    final desc = cleanDesc.isEmpty
        ? 'Receivable-funded expense (${party.name})'
        : cleanDesc;

    setState(() {
      _isSaving = true;
      _validationError = null;
    });

    try {
      final saved = await widget.controller.recordReceivableFundedExpense(
        partyId: party.id,
        expenseAmountCents: amountCents,
        expenseDate: _selectedDate.toIsoString(),
        description: desc,
        categoryId: _categoryId!,
        strategy: _allocationStrategy,
        manualAllocations: manualPayload,
      );
      final err = widget.controller.state.errorMessage;
      if (saved == null || err != null) {
        if (mounted) {
          setState(() {
            _isSaving = false;
            _validationError =
                err ?? 'Unable to record receivable-funded expense.';
          });
        }
        return;
      }
      if (mounted) {
        setState(() {
          _isSaving = false;
          _didSubmit = true;
        });
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _validationError = e.toString();
        });
      }
    }
  }

  Future<String> _resolvePartyIdForSubmission() async {
    final activeParties =
        widget.controller.state.parties.where((p) => !p.isArchived).toList();
    if (!_showNewPartyField &&
        _partyId != null &&
        activeParties.any((p) => p.id == _partyId)) {
      return _partyId!;
    }
    final partyName = _newPartyCtrl.text.trim();
    if (partyName.isEmpty) {
      throw ArgumentError('Select or enter a person / counterparty.');
    }
    return widget.controller.ensurePartyId(partyName);
  }

  CalendarDate get _effectiveMovementDate =>
      _isMovementDateSynced ? _selectedDate : _movementDate;

  Future<void> _submitNew({
    required int amountCents,
    required String description,
  }) async {
    final payee =
        _payeeCtrl.text.trim().isEmpty ? null : _payeeCtrl.text.trim();
    final effectiveMovementDate = _effectiveMovementDate;

    switch (_mode) {
      case FinanceComposerMode.expense:
        if (_isThirdPartyExpenseMode) {
          final resolvedPartyId = await _resolvePartyIdForSubmission();
          final created = await widget.controller.recordThirdPartyPaidExpense(
            partyId: resolvedPartyId,
            amountCents: amountCents,
            occurrenceDate: _selectedDate.toIsoString(),
            description: description,
            categoryId: _categoryId!,
            dueDate: _dueDate?.toIsoString(),
          );
          if (created == null) {
            throw StateError(
              widget.controller.state.errorMessage ??
                  'Unable to record third-party paid expense.',
            );
          }
          break;
        }
        final feeText = _feeCtrl.text.trim();
        final feeCents =
            feeText.isEmpty ? 0 : FinanceUiFormatters.parseEtbToCents(feeText)!;
        final feeCategoryId = feeCents > 0
            ? (_feeCategoryId ?? SystemControlAccounts.feeCategoryId)
            : null;
        final created = await widget.controller.recordDirectExpense(
          accountId: _accountId!,
          categoryId: _categoryId!,
          amountCents: amountCents,
          feeCents: feeCents,
          feeCategoryId: feeCategoryId,
          date: _selectedDate,
          movementDate: effectiveMovementDate,
          description: description,
          payee: payee,
        );
        if (created == null) {
          throw StateError(
            widget.controller.state.errorMessage ??
                'Unable to record expense entry.',
          );
        }
      case FinanceComposerMode.income:
        final created = await widget.controller.recordDirectIncome(
          accountId: _accountId!,
          categoryId: _categoryId!,
          amountCents: amountCents,
          date: _selectedDate,
          movementDate: effectiveMovementDate,
          description: description,
          payee: payee,
        );
        if (created == null) {
          throw StateError(
            widget.controller.state.errorMessage ??
                'Unable to record income entry.',
          );
        }
      case FinanceComposerMode.transfer:
        final feeText = _feeCtrl.text.trim();
        final feeCents =
            feeText.isEmpty ? 0 : FinanceUiFormatters.parseEtbToCents(feeText)!;
        final feeCategoryId = feeCents > 0
            ? (_feeCategoryId ?? SystemControlAccounts.feeCategoryId)
            : null;
        await widget.controller.recordTransfer(
          fromAssetAccountId: _accountId!,
          toAssetAccountId: _destinationAccountId!,
          amountCents: amountCents,
          transferFeeCents: feeCents,
          feeCategoryId: feeCategoryId,
          date: _selectedDate.toIsoString(),
          movementDate: effectiveMovementDate.toIsoString(),
          description: description,
        );
      case FinanceComposerMode.split:
        final theirCents =
            FinanceUiFormatters.parseEtbToCents(_theirShareCtrl.text)!;
        final resolvedPartyId = await _resolvePartyIdForSubmission();
        final created = await widget.controller.recordSplitExpense(
          paidAccountId: _accountId!,
          myCategoryId: _categoryId!,
          myShareCents: amountCents,
          theirShareCents: theirCents,
          partyId: resolvedPartyId,
          date: _selectedDate,
          movementDate: effectiveMovementDate,
          dueDate: _dueDate,
          description: description,
        );
        if (created == null) {
          throw StateError(
            widget.controller.state.errorMessage ??
                'Unable to record split expense.',
          );
        }
      case FinanceComposerMode.lend:
        final resolvedPartyId = await _resolvePartyIdForSubmission();
        final created = await widget.controller.lendMoney(
          partyId: resolvedPartyId,
          sourceAccountId: _accountId!,
          amountCents: amountCents,
          date: _selectedDate,
          movementDate: effectiveMovementDate,
          dueDate: _dueDate,
          description: description,
        );
        if (created == null) {
          throw StateError(
            widget.controller.state.errorMessage ??
                'Unable to record loan receivable.',
          );
        }
      case FinanceComposerMode.borrow:
        final resolvedPartyId = await _resolvePartyIdForSubmission();
        final created = await widget.controller.borrowMoney(
          partyId: resolvedPartyId,
          destinationAccountId: _accountId!,
          amountCents: amountCents,
          date: _selectedDate,
          movementDate: effectiveMovementDate,
          dueDate: _dueDate,
          description: description,
        );
        if (created == null) {
          throw StateError(
            widget.controller.state.errorMessage ??
                'Unable to record loan payable.',
          );
        }
      case FinanceComposerMode.collectRepayment:
      case FinanceComposerMode.payBackDebt:
        throw StateError('Repayment modes must submit via _submitRepayment.');
    }

    final controllerError = widget.controller.state.errorMessage;
    if (controllerError != null) {
      throw StateError(controllerError);
    }
  }

  Future<void> _submitCorrection({
    required JournalEntryModel original,
    required int amountCents,
    required String description,
  }) async {
    final replacementId = 'entry-corr-${_uuid.v4()}';
    final dateIso = _selectedDate.toIsoString();
    final movementDateIso = _effectiveMovementDate.toIsoString();
    final cleanPayee = _payeeCtrl.text.trim();
    final effectiveDescription = (cleanPayee.isNotEmpty &&
            _mode != FinanceComposerMode.transfer &&
            !description.toLowerCase().contains(cleanPayee.toLowerCase()))
        ? '$cleanPayee — $description'
        : description;

    Map<String, dynamic> built;
    if (_mode == FinanceComposerMode.transfer) {
      final feeText = _feeCtrl.text.trim();
      final feeCents =
          feeText.isEmpty ? 0 : FinanceUiFormatters.parseEtbToCents(feeText)!;
      final effectiveFeeCategoryId = feeCents > 0
          ? (_feeCategoryId ?? SystemControlAccounts.feeCategoryId)
          : null;
      built = DoubleEntryEngine.buildTransfer(
        entryId: replacementId,
        fromAssetAccountId: _accountId!,
        toAssetAccountId: _destinationAccountId!,
        amountCents: amountCents,
        transferFeeCents: feeCents,
        feeExpenseAccountId:
            feeCents > 0 ? SystemControlAccounts.expense : null,
        feeCategoryId: effectiveFeeCategoryId,
        date: dateIso,
        movementDate: movementDateIso,
        description: description,
      );
      final rawEntry = built['entry'] as JournalEntryModel;
      built['entry'] = rawEntry.copyWith(correctedFromEntryId: original.id);
    } else if (_mode == FinanceComposerMode.income) {
      built = DoubleEntryEngine.buildDirectIncome(
        entryId: replacementId,
        destAccountId: _accountId!,
        categoryId: _categoryId!,
        amountCents: amountCents,
        date: dateIso,
        movementDate: movementDateIso,
        description: effectiveDescription,
        correctedFromEntryId: original.id,
      );
    } else {
      final feeText = _feeCtrl.text.trim();
      final feeCents =
          feeText.isEmpty ? 0 : FinanceUiFormatters.parseEtbToCents(feeText)!;
      final effectiveFeeCategoryId = feeCents > 0
          ? (_feeCategoryId ?? SystemControlAccounts.feeCategoryId)
          : null;
      built = DoubleEntryEngine.buildDirectExpense(
        entryId: replacementId,
        paidAccountId: _accountId!,
        categoryId: _categoryId!,
        amountCents: amountCents,
        feeCents: feeCents,
        feeCategoryId: effectiveFeeCategoryId,
        date: dateIso,
        movementDate: movementDateIso,
        description: effectiveDescription,
        correctedFromEntryId: original.id,
      );
    }

    final corrected = await widget.controller.correctJournalEntry(
      originalEntryId: original.id,
      replacementEntry: built['entry'] as JournalEntryModel,
      replacementPostings: built['postings'] as List<PostingModel>,
      correctionReason: _correctionReasonCtrl.text.trim(),
    );

    final controllerError = widget.controller.state.errorMessage;
    if (corrected == null || controllerError != null) {
      throw StateError(
        controllerError ?? 'Unable to save journal entry correction.',
      );
    }
  }

  void _switchMode(FinanceComposerMode nextMode) {
    if (_mode == nextMode) return;
    setState(() {
      _mode = nextMode;
      _validationError = null;
      _accountWasInvalidated = false;
      _partyWasInvalidated = false;
      _allocationStrategy = DebtAllocationStrategy.oldestFirst;
      _clearManualAllocations();
      if (_mode != FinanceComposerMode.expense) {
        _expenseFundingMethod = ExpenseFundingMethod.myAccount;
      }
      final state = widget.controller.state;
      _syncAccountsForMode();
      _syncDefaultCategory();
      if (_usesDebtAllocation) {
        _syncDebtPartySelectionForCurrentMode(state);
      } else {
        _syncAllocationBaseline(state, forceReset: true);
        if (_modeUsesParty &&
            (_partyId == null ||
                !state.parties.any((p) => !p.isArchived && p.id == _partyId))) {
          final firstActive =
              state.parties.where((p) => !p.isArchived).firstOrNull;
          _partyId = firstActive?.id;
          _showNewPartyField = firstActive == null;
        }
      }
    });
  }

  void _switchExpenseFundingMethod(ExpenseFundingMethod nextMethod) {
    if (_expenseFundingMethod == nextMethod) return;
    setState(() {
      _expenseFundingMethod = nextMethod;
      _validationError = null;
      _partyWasInvalidated = false;
      _allocationStrategy = DebtAllocationStrategy.oldestFirst;
      _clearManualAllocations();
      final state = widget.controller.state;
      if (nextMethod == ExpenseFundingMethod.fromReceivable) {
        _syncDebtPartySelectionForCurrentMode(state);
      } else {
        _syncAllocationBaseline(state, forceReset: true);
        if (nextMethod == ExpenseFundingMethod.paidByOther) {
          final activeParties =
              state.parties.where((p) => !p.isArchived).toList();
          if (_partyId == null || !activeParties.any((p) => p.id == _partyId)) {
            _partyId = activeParties.isNotEmpty ? activeParties.first.id : null;
          }
          _showNewPartyField = activeParties.isEmpty;
        } else {
          _syncAccountsForMode();
        }
      }
    });
  }

  String _primaryAccountLabel() {
    switch (_mode) {
      case FinanceComposerMode.income:
      case FinanceComposerMode.borrow:
        return 'Deposit Account';
      case FinanceComposerMode.collectRepayment:
        return 'Receiving Account';
      case FinanceComposerMode.payBackDebt:
        return 'Payment Account';
      case FinanceComposerMode.transfer:
        return 'From Account';
      case FinanceComposerMode.lend:
        return 'Source Account';
      case FinanceComposerMode.expense:
      case FinanceComposerMode.split:
        return 'Paid From Account';
    }
  }

  String _submitButtonLabel() {
    if (_isEditing) return 'Save Correction';
    switch (_mode) {
      case FinanceComposerMode.expense:
        if (_isReceivableExpenseMode) return 'Record Receivable Expense';
        if (_isThirdPartyExpenseMode) return 'Record Paid by Other';
        return 'Post Expense';
      case FinanceComposerMode.income:
        return 'Post Income';
      case FinanceComposerMode.transfer:
        return 'Post Transfer';
      case FinanceComposerMode.split:
        return 'Post Split Expense';
      case FinanceComposerMode.lend:
        return 'Post Loan Out';
      case FinanceComposerMode.borrow:
        return 'Post Loan In';
      case FinanceComposerMode.collectRepayment:
        return 'Confirm Collection';
      case FinanceComposerMode.payBackDebt:
        return 'Confirm Repayment';
    }
  }

  FinanceAmountTone _amountToneForMode() {
    return switch (_mode) {
      FinanceComposerMode.income ||
      FinanceComposerMode.borrow ||
      FinanceComposerMode.collectRepayment =>
        FinanceAmountTone.income,
      FinanceComposerMode.transfer => FinanceAmountTone.transfer,
      FinanceComposerMode.expense =>
        (_isReceivableExpenseMode || _isThirdPartyExpenseMode)
            ? FinanceAmountTone.neutral
            : FinanceAmountTone.expense,
      FinanceComposerMode.split ||
      FinanceComposerMode.lend ||
      FinanceComposerMode.payBackDebt =>
        FinanceAmountTone.expense,
    };
  }

  String _modeLabel(FinanceComposerMode mode) {
    return switch (mode) {
      FinanceComposerMode.expense => 'Expense',
      FinanceComposerMode.income => 'Income',
      FinanceComposerMode.transfer => 'Transfer',
      FinanceComposerMode.split => 'Split Expense',
      FinanceComposerMode.lend => 'Lend',
      FinanceComposerMode.borrow => 'Borrow',
      FinanceComposerMode.collectRepayment => 'Collect Repayment',
      FinanceComposerMode.payBackDebt => 'Pay Back Debt',
    };
  }

  IconData _modeIcon(FinanceComposerMode mode) {
    return switch (mode) {
      FinanceComposerMode.expense => DaywellIcons.removeCircle,
      FinanceComposerMode.income => DaywellIcons.addCircle,
      FinanceComposerMode.transfer => DaywellIcons.transfer,
      FinanceComposerMode.split => DaywellIcons.split,
      FinanceComposerMode.lend => DaywellIcons.arrowUp,
      FinanceComposerMode.borrow => DaywellIcons.arrowDown,
      FinanceComposerMode.collectRepayment => DaywellIcons.handshake,
      FinanceComposerMode.payBackDebt => DaywellIcons.arrowUp,
    };
  }

  Future<void> _openMoreTypesSheet(BuildContext context) async {
    if (_isMoreTypesSheetOpen || _isSaving || !mounted) return;
    _isMoreTypesSheetOpen = true;
    final FinanceComposerMode? selectedMode;
    try {
      selectedMode = await showDaywellActionSheet<FinanceComposerMode>(
        context: context,
        title: 'More Transaction Types',
        cancelLabel: 'Cancel',
        isDismissible: true,
        useFinanceTheme: true,
        actions: <DaywellMenuAction<FinanceComposerMode>>[
          for (final mode in const <FinanceComposerMode>[
            FinanceComposerMode.split,
            FinanceComposerMode.lend,
            FinanceComposerMode.borrow,
            FinanceComposerMode.collectRepayment,
            FinanceComposerMode.payBackDebt,
          ])
            DaywellMenuAction<FinanceComposerMode>(
              value: mode,
              label: _modeLabel(mode),
              icon: _modeIcon(mode),
              selected: _mode == mode,
            ),
        ],
      );
    } finally {
      _isMoreTypesSheetOpen = false;
    }

    if (!mounted || selectedMode == null) return;
    _switchMode(selectedMode);
  }

  String _accountItemLabel(FinanceModuleState state, AccountModel account) {
    final vaultTag = account.subType.isSavingsVault ? ' [Vault]' : '';
    final bal = FinanceUiFormatters.formatEtbCents(
      state.getAccountBalanceCents(account),
    );
    return '${account.name}$vaultTag ($bal)';
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) => _buildThemedBody(context),
    );
    final Widget scoped = DaywellFinanceTheme.isActive(context)
        ? body
        : FinanceThemeScope(child: body);
    if (widget.hostedInDaywellSheet) {
      return scoped;
    }
    return PopScope<Object?>(
      canPop: !_hasUnsavedChanges && !_isSaving,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) {
          unawaited(_handlePopBlocked());
        }
      },
      child: ColoredBox(
        color: Theme.of(context).brightness == Brightness.dark
            ? SharedDesignTokens.groupedBackgroundDark
            : SharedDesignTokens.groupedBackgroundLight,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: scoped,
          ),
        ),
      ),
    );
  }

  Widget _buildThemedBody(BuildContext context) {
    final state = widget.controller.state;
    final accounts = _eligibleAccountsForMode(state, _mode);
    final activeParties = state.parties.where((p) => !p.isArchived).toList();
    final catType = _mode == FinanceComposerMode.income ? 'income' : 'expense';
    final categoryItems =
        FinanceUiFormatters.buildCategoryDropdownItemsWithPreserved(
      state.categories,
      type: catType,
      preserveCategoryId: _isEditing ? _categoryId : null,
    );
    final feeCategoryItems = FinanceUiFormatters.buildFeeCategoryDropdownItems(
      state.categories,
      preserveCategoryId: _isEditing ? _feeCategoryId : null,
    );
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    // Detect mid-session account disappearance for repayment modes without
    // silently re-selecting another account if it disappears later.
    if (_isRepaymentMode &&
        _accountId != null &&
        !accounts.any((a) => a.id == _accountId)) {
      _accountId = null;
      _accountWasInvalidated = true;
    }

    final List<_ComposerEligiblePartyOption> eligiblePartyOptions =
        _usesDebtAllocation
            ? _eligiblePartiesForDebtType(state, _activeDebtType)
            : const <_ComposerEligiblePartyOption>[];
    final _ComposerEligibleDebtSnapshot? liveDebtSnapshot =
        (_usesDebtAllocation && _partyId != null)
            ? _resolveComposerEligibleDebts(
                state: state,
                partyId: _partyId!,
                debtType: _activeDebtType,
              )
            : null;
    final String? liveDebtWarning =
        _buildLiveDebtStateWarning(liveDebtSnapshot);

    final mySharePreviewCents =
        FinanceUiFormatters.parseEtbToCents(_amountCtrl.text) ?? 0;
    final theirSharePreviewCents =
        FinanceUiFormatters.parseEtbToCents(_theirShareCtrl.text) ?? 0;

    final Widget header = Padding(
      padding: EdgeInsets.fromLTRB(
        metrics.spacingXs,
        metrics.spacingXxs,
        metrics.spacingXs,
        metrics.spacingXs,
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints headerConstraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1.0);
          final canBalanceRight =
              headerConstraints.maxWidth >= 340 && textScale < 1.3;
          final cancelAction = ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: metrics.minTouchTarget,
              minWidth: metrics.minTouchTarget,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 1.0,
              child: DaywellButton.finance(
                key: FinanceComposerSheet.cancelButtonKey,
                label: 'Cancel',
                semanticLabel: 'Cancel transaction composer',
                variant: DaywellFinanceButtonVariant.plain,
                size: DaywellFinanceButtonSize.small,
                onPressed: _isSaving
                    ? null
                    : () => Navigator.of(context).maybePop(false),
              ),
            ),
          );
          final titleBlock = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                _isEditing ? 'Edit Transaction' : 'Record Transaction',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: DaywellTypography.headline(
                  color: semantic.labelPrimary,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
              if (_isEditing) ...[
                SizedBox(height: metrics.spacingXxs),
                DaywellStatusBadge.finance(
                  label: '${_modeLabel(_mode)} Correction',
                  tone: DaywellStatusTone.warning,
                  icon: DaywellIcons.editNote,
                  compact: true,
                ),
              ],
            ],
          );

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (canBalanceRight)
                SizedBox(width: 76, child: cancelAction)
              else
                cancelAction,
              Expanded(child: titleBlock),
              if (canBalanceRight)
                const SizedBox(width: 76)
              else
                SizedBox(width: metrics.spacingXs),
            ],
          );
        },
      ),
    );

    final needsCashAccounts = _modeUsesCashAccount;
    final showNoAccountsBanner = needsCashAccounts && accounts.isEmpty;
    final bool hasNoEligibleLoansForSubmit = _usesDebtAllocation &&
        (liveDebtSnapshot == null || liveDebtSnapshot.rows.isEmpty);
    final AccountModel? selectedCashAccount =
        !needsCashAccounts || accounts.isEmpty
            ? null
            : (_isRepaymentMode
                ? accounts.where((a) => a.id == _accountId).firstOrNull
                : (accounts.where((a) => a.id == _accountId).firstOrNull ??
                    accounts.first));
    final String? amountBalanceSubtitle = _resolveAmountBalanceSubtitle(
      state: state,
      selectedAccount: selectedCashAccount,
      liveDebtSnapshot: liveDebtSnapshot,
    );

    final Widget formSections = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_isEditing) _buildTypeSwitcher(context),
        if (_validationError != null) ...[
          SizedBox(height: metrics.spacingSm),
          DaywellStatusBanner.finance(
            message: _validationError!,
            tone: DaywellStatusTone.error,
            liveRegion: true,
            onDismiss: () => setState(() => _validationError = null),
          ),
        ],
        SizedBox(height: metrics.spacingCompact),
        if (showNoAccountsBanner)
          DaywellStatusBanner.finance(
            title: 'No Eligible Active ETB Accounts Available',
            message: _mode == FinanceComposerMode.transfer
                ? 'Create or restore an active ETB account before recording transfers.'
                : 'Create or restore an active spendable ETB account (savings vaults can only participate in transfers).',
            tone: DaywellStatusTone.warning,
          )
        else ...[
          _buildAmountSection(
            context,
            mySharePreviewCents: mySharePreviewCents,
            theirSharePreviewCents: theirSharePreviewCents,
            eligibleTotalCents: _usesDebtAllocation
                ? liveDebtSnapshot?.totalEligibleCents
                : null,
            balanceSubtitle: amountBalanceSubtitle,
          ),
          SizedBox(height: metrics.spacingCompact),
          _buildCommonFieldsSection(
            context,
            state: state,
            accounts: accounts,
            categoryItems: categoryItems,
          ),
          if (_isRepaymentMode) ...[
            SizedBox(height: metrics.spacingCompact),
            _buildDebtPartyAndAllocationSection(
              context,
              state: state,
              eligiblePartyOptions: eligiblePartyOptions,
              liveSnapshot: liveDebtSnapshot,
              liveWarning: liveDebtWarning,
              amountCents: mySharePreviewCents,
              amountNoun: 'repayment',
            ),
            SizedBox(height: metrics.spacingCompact),
            _buildRepaymentInterestAndFeeSection(
              context,
              feeCategoryItems: feeCategoryItems,
            ),
            SizedBox(height: metrics.spacingCompact),
            _buildRepaymentSummarySection(
              context,
              liveSnapshot: liveDebtSnapshot,
            ),
          ] else if (_isReceivableExpenseMode) ...[
            SizedBox(height: metrics.spacingCompact),
            _buildDebtPartyAndAllocationSection(
              context,
              state: state,
              eligiblePartyOptions: eligiblePartyOptions,
              liveSnapshot: liveDebtSnapshot,
              liveWarning: liveDebtWarning,
              amountCents: mySharePreviewCents,
              amountNoun: 'expense',
            ),
            SizedBox(height: metrics.spacingCompact),
            _buildNonCashExpenseSummarySection(
              context,
              state: state,
              amountCents: mySharePreviewCents,
              liveSnapshot: liveDebtSnapshot,
            ),
          ] else if (_isThirdPartyExpenseMode) ...[
            SizedBox(height: metrics.spacingCompact),
            _buildPartySection(context, activeParties: activeParties),
            SizedBox(height: metrics.spacingCompact),
            _buildNonCashExpenseSummarySection(
              context,
              state: state,
              amountCents: mySharePreviewCents,
              liveSnapshot: null,
            ),
          ] else ...[
            if (_modeUsesParty) ...[
              SizedBox(height: metrics.spacingCompact),
              _buildPartySection(context, activeParties: activeParties),
            ],
            if (_modeUsesFee) ...[
              SizedBox(height: metrics.spacingCompact),
              _buildFeeSection(
                context,
                mySharePreviewCents: mySharePreviewCents,
                feeCategoryItems: feeCategoryItems,
              ),
            ],
          ],
          if (_modeUsesPayee || _modeUsesMovementDate) ...[
            SizedBox(height: metrics.spacingCompact),
            _buildAdditionalDetailsSection(context),
          ],
        ],
      ],
    );

    final Widget? stickyFooter = showNoAccountsBanner
        ? null
        : Container(
            decoration: BoxDecoration(
              color: widget.hostedInDaywellSheet
                  ? semantic.groupedElevatedBackground
                  : semantic.groupedSecondaryBackground,
              border: Border(
                top: BorderSide(color: semantic.separator, width: hairline),
              ),
            ),
            padding: EdgeInsets.fromLTRB(
              metrics.screenMarginHorizontal,
              metrics.spacingSm,
              metrics.screenMarginHorizontal,
              metrics.spacingSm,
            ),
            child: DaywellButton.finance(
              label: _submitButtonLabel(),
              leadingIcon: DaywellIcons.check,
              variant: DaywellFinanceButtonVariant.filled,
              size: DaywellFinanceButtonSize.large,
              isLoading: _isSaving,
              fullWidth: true,
              onPressed:
                  (_isSaving || _didSubmit || hasNoEligibleLoansForSubmit)
                      ? null
                      : _submit,
            ),
          );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        if (!constraints.hasBoundedHeight) {
          return SingleChildScrollView(
            controller: widget.scrollController,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                Divider(
                  height: hairline,
                  thickness: hairline,
                  color: semantic.separator,
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    metrics.screenMarginHorizontal,
                    metrics.spacingCompact,
                    metrics.screenMarginHorizontal,
                    metrics.spacingMd,
                  ),
                  child: formSections,
                ),
                if (stickyFooter != null) stickyFooter,
              ],
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            Divider(
              height: hairline,
              thickness: hairline,
              color: semantic.separator,
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: widget.scrollController,
                padding: EdgeInsets.fromLTRB(
                  metrics.screenMarginHorizontal,
                  metrics.spacingCompact,
                  metrics.screenMarginHorizontal,
                  metrics.spacingMd,
                ),
                child: formSections,
              ),
            ),
            if (stickyFooter != null) stickyFooter,
          ],
        );
      },
    );
  }

  Widget _buildTypeSwitcher(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final bool isSecondaryActive = !_isEverydayMode;
    final String disclosureLabel =
        isSecondaryActive ? _modeLabel(_mode) : 'More';
    final Color chipFill = isSecondaryActive
        ? semantic.tint.withValues(alpha: 0.12)
        : semantic.fillSecondary.withValues(alpha: 0.65);
    final Color chipBorder = isSecondaryActive
        ? semantic.tint.withValues(alpha: 0.35)
        : semantic.separator.withValues(alpha: 0.72);
    final Color chipForeground =
        isSecondaryActive ? semantic.tint : semantic.labelSecondary;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellSegmentedControl<FinanceComposerMode>.finance(
          semanticLabel: 'Primary transaction types',
          options: const [
            DaywellSegmentOption(
              value: FinanceComposerMode.expense,
              label: 'Expense',
            ),
            DaywellSegmentOption(
              value: FinanceComposerMode.income,
              label: 'Income',
            ),
            DaywellSegmentOption(
              value: FinanceComposerMode.transfer,
              label: 'Transfer',
            ),
          ],
          selectedValue: _isEverydayMode ? _mode : null,
          onChanged: _switchMode,
        ),
        SizedBox(height: metrics.spacingXxs),
        Align(
          alignment: AlignmentDirectional.center,
          child: Semantics(
            button: true,
            selected: isSecondaryActive,
            label: isSecondaryActive
                ? 'Transaction type: $disclosureLabel. Tap to change.'
                : 'More transaction types',
            child: ExcludeSemantics(
              child: Material(
                color: semantic.groupedElevatedBackground.withValues(alpha: 0),
                child: InkWell(
                  key: FinanceComposerSheet.moreTypesButtonKey,
                  borderRadius: BorderRadius.circular(metrics.cardRadius),
                  onTap: _isSaving
                      ? null
                      : () => unawaited(_openMoreTypesSheet(context)),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: metrics.minTouchTarget,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: metrics.spacingXs,
                      ),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 32.0),
                        padding: EdgeInsets.symmetric(
                          horizontal: metrics.spacingCompact,
                          vertical: metrics.spacingXxs,
                        ),
                        decoration: BoxDecoration(
                          color: chipFill,
                          borderRadius:
                              BorderRadius.circular(metrics.smallRadius + 6),
                          border: Border.all(
                            color: chipBorder,
                            width: hairline,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isSecondaryActive) ...[
                              Icon(
                                _modeIcon(_mode),
                                size: DaywellIconSize.sm,
                                color: chipForeground,
                              ),
                              SizedBox(width: metrics.spacingXs),
                            ],
                            Flexible(
                              child: Text(
                                disclosureLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DaywellTypography.footnote(
                                  color: chipForeground,
                                ).copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                            SizedBox(width: metrics.spacingXxs),
                            Icon(
                              DaywellIcons.expandMore,
                              size: DaywellIconSize.sm,
                              color: chipForeground,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String? _resolveAmountBalanceSubtitle({
    required FinanceModuleState state,
    required AccountModel? selectedAccount,
    required _ComposerEligibleDebtSnapshot? liveDebtSnapshot,
  }) {
    if (_isReceivableExpenseMode) {
      if (liveDebtSnapshot != null && liveDebtSnapshot.totalEligibleCents > 0) {
        final total = FinanceUiFormatters.formatEtbCents(
          liveDebtSnapshot.totalEligibleCents,
        );
        return 'Receivable available: $total · No cash debited';
      }
      return 'No cash account debited · Select an eligible receivable';
    }
    if (_isThirdPartyExpenseMode) {
      return 'No cash account deducted · Creates a payable to payer';
    }
    if (_isRepaymentMode) {
      return null;
    }
    if (selectedAccount == null) {
      return null;
    }
    final formatted = FinanceUiFormatters.formatEtbCents(
      state.getAccountBalanceCents(selectedAccount),
    );
    if (_mode == FinanceComposerMode.transfer) {
      return 'From ${selectedAccount.name}: $formatted';
    }
    final prefix = (_mode == FinanceComposerMode.income ||
            _mode == FinanceComposerMode.borrow)
        ? 'Balance'
        : 'Available';
    return '$prefix: $formatted · ${selectedAccount.name}';
  }

  String? _buildLiveDebtStateWarning(_ComposerEligibleDebtSnapshot? liveDebt) {
    if (!_usesDebtAllocation || _partyId == null || liveDebt == null) {
      return null;
    }
    final liveDebtIds = {for (final row in liveDebt.rows) row.debt.id};
    final hadEditedRemovedLoan = _manualAllocCtrls.entries.any(
      (entry) =>
          !liveDebtIds.contains(entry.key) &&
          entry.value.text.trim().isNotEmpty,
    );
    if (hadEditedRemovedLoan) {
      return 'One or more loans you allocated to were settled, voided, or became ineligible. Review the remaining loans before confirming.';
    }
    final lostInitialLoan =
        _initialEligibleDebtIds.any((id) => !liveDebtIds.contains(id));
    final balanceChanged = liveDebt.rows.any(
      (row) =>
          _initialEligibleOutstandingById.containsKey(row.debt.id) &&
          _initialEligibleOutstandingById[row.debt.id] != row.outstandingCents,
    );
    final addedNewLoan = liveDebt.rows.any(
      (row) => !_initialEligibleDebtIds.contains(row.debt.id),
    );
    if (lostInitialLoan || balanceChanged) {
      return 'Eligible loan balances changed while this sheet was open. Review the updated amounts before confirming.';
    }
    if (addedNewLoan) {
      return 'A new eligible loan was added while this sheet was open. Review the updated list before confirming.';
    }
    return null;
  }

  Widget _buildAmountSection(
    BuildContext context, {
    required int mySharePreviewCents,
    required int theirSharePreviewCents,
    int? eligibleTotalCents,
    String? balanceSubtitle,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hasSplitTotals = _mode == FinanceComposerMode.split &&
        (mySharePreviewCents > 0 || theirSharePreviewCents > 0);
    final totalPaidCents = mySharePreviewCents + theirSharePreviewCents;
    final amountLabel = switch (_mode) {
      FinanceComposerMode.split => 'My Share Amount (ETB)',
      FinanceComposerMode.collectRepayment => 'Principal Collected (ETB)',
      FinanceComposerMode.payBackDebt => 'Principal Repaid (ETB)',
      _ => 'Amount (ETB)',
    };
    final Color heroAccentColor = switch (_amountToneForMode()) {
      FinanceAmountTone.income => semantic.income,
      FinanceAmountTone.expense => semantic.labelPrimary,
      FinanceAmountTone.transfer => semantic.tint,
      FinanceAmountTone.neutral => semantic.labelPrimary,
      FinanceAmountTone.muted => semantic.labelSecondary,
    };
    final TextStyle heroAmountStyle = DaywellTypography.withTabularFigures(
      DaywellTypography.title1(color: heroAccentColor),
    ).copyWith(fontWeight: FontWeight.w700);
    final TextStyle heroHintStyle = DaywellTypography.withTabularFigures(
      DaywellTypography.title1(color: semantic.labelTertiary),
    ).copyWith(fontWeight: FontWeight.w600);

    Widget? footer;
    if (hasSplitTotals) {
      footer = Text(
        'Total Paid: ${FinanceUiFormatters.formatEtbCents(totalPaidCents)}',
        textAlign: TextAlign.center,
        style: DaywellTypography.withTabularFigures(
          DaywellTypography.footnote(color: semantic.labelSecondary),
        ).copyWith(fontWeight: FontWeight.w600),
      );
    } else if (_usesDebtAllocation &&
        eligibleTotalCents != null &&
        eligibleTotalCents > 0) {
      footer = Wrap(
        alignment: WrapAlignment.center,
        spacing: metrics.spacingSm,
        runSpacing: metrics.spacingXxs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Eligible balance: '
            '${FinanceUiFormatters.formatEtbCents(eligibleTotalCents)}',
            style: DaywellTypography.withTabularFigures(
              DaywellTypography.footnote(color: semantic.labelSecondary),
            ).copyWith(fontWeight: FontWeight.w600),
          ),
          DaywellButton.finance(
            label: 'Use Full Balance',
            variant: DaywellFinanceButtonVariant.plain,
            size: DaywellFinanceButtonSize.small,
            onPressed: () {
              _amountCtrl.text =
                  FinanceUiFormatters.formatCentsAsInput(eligibleTotalCents);
            },
          ),
        ],
      );
    }

    return DaywellGroupedSection.finance(
      footer: footer,
      footerPadding: EdgeInsets.only(top: metrics.spacingXs),
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DaywellTextField.finance(
              style: DaywellFinanceTextFieldStyle.borderless,
              controller: _amountCtrl,
              label: amountLabel,
              hintText: '0.00',
              isRequired: true,
              centerLabel: true,
              textAlign: TextAlign.center,
              textStyle: heroAmountStyle,
              hintStyle: heroHintStyle,
              contentPadding: EdgeInsets.fromLTRB(
                metrics.spacingMd,
                metrics.spacingCompact,
                metrics.spacingMd,
                balanceSubtitle != null
                    ? metrics.spacingXxs
                    : metrics.spacingCompact,
              ),
              prefixIcon: Align(
                alignment: Alignment.center,
                widthFactor: 1.0,
                child: Padding(
                  padding: EdgeInsets.only(left: metrics.spacingXs),
                  child: Text(
                    'ETB',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              suffixIcon: const SizedBox(width: 32, height: 24),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.next,
            ),
            if (balanceSubtitle != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  metrics.spacingMd,
                  0,
                  metrics.spacingMd,
                  metrics.spacingCompact,
                ),
                child: Text(
                  balanceSubtitle,
                  key: FinanceComposerSheet.amountBalanceSubtitleKey,
                  textAlign: TextAlign.center,
                  style: DaywellTypography.withTabularFigures(
                    DaywellTypography.footnote(color: semantic.labelSecondary),
                  ),
                ),
              ),
          ],
        ),
        if (_mode == FinanceComposerMode.split)
          DaywellTextField.finance(
            style: DaywellFinanceTextFieldStyle.borderless,
            controller: _theirShareCtrl,
            label: 'Their Share / Receivable (ETB)',
            hintText: '0.00',
            isRequired: true,
            prefix: Padding(
              padding: EdgeInsets.only(right: metrics.spacingXs),
              child: Text(
                'ETB',
                style: DaywellTypography.subhead(
                  color: semantic.labelSecondary,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
      ],
    );
  }

  Widget _buildDebtPartyAndAllocationSection(
    BuildContext context, {
    required FinanceModuleState state,
    required List<_ComposerEligiblePartyOption> eligiblePartyOptions,
    required _ComposerEligibleDebtSnapshot? liveSnapshot,
    required String? liveWarning,
    required int amountCents,
    required String amountNoun,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isReceivable = _activeDebtType == DebtType.receivable;
    final selectedPartyName = _partyId == null
        ? null
        : state.parties.where((p) => p.id == _partyId).firstOrNull?.name;
    final rows = liveSnapshot?.rows ?? const <_ComposerEligibleDebtRow>[];
    final totalEligibleCents = liveSnapshot?.totalEligibleCents ?? 0;

    final partyDropdownItems = <DropdownMenuItem<String>>[
      for (final opt in eligiblePartyOptions)
        DropdownMenuItem(
          value: opt.party.id,
          child: Text(
            '${opt.party.name} '
            '(${FinanceUiFormatters.formatEtbCents(opt.snapshot.totalEligibleCents)})',
            overflow: TextOverflow.ellipsis,
          ),
        ),
      if (_partyId != null &&
          !eligiblePartyOptions.any((o) => o.party.id == _partyId))
        DropdownMenuItem(
          value: _partyId,
          child: Text(
            '${selectedPartyName ?? 'Selected person'} (0.00 ETB)',
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ];

    MultiDebtSettlementPlan? oldestFirstPlan;
    String? oldestFirstError;
    if (_allocationStrategy == DebtAllocationStrategy.oldestFirst &&
        _partyId != null &&
        rows.isNotEmpty &&
        amountCents > 0) {
      try {
        oldestFirstPlan = DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: _partyId!,
          debtType: _activeDebtType,
          repaymentPrincipalCents: amountCents,
          debts: state.debts,
          entries: state.journalEntries,
          postings: state.postings,
          accounts: state.accounts,
          existingAllocations: state.settlementAllocations,
          strategy: DebtAllocationStrategy.oldestFirst,
        );
      } on DoubleEntryValidationError catch (e) {
        oldestFirstError = e.message;
      }
    }

    var manualAllocatedTotal = 0;
    var hasManualInvalid = false;
    final manualErrors = <String, String>{};
    for (final row in rows) {
      final raw = _controllerForDebt(row.debt.id).text.trim();
      if (raw.isEmpty) continue;
      final parsed = FinanceUiFormatters.parseEtbToCents(raw);
      if (parsed == null || parsed < 0) {
        manualErrors[row.debt.id] = 'Enter a valid amount.';
        hasManualInvalid = true;
        continue;
      }
      if (parsed == 0) continue;
      if (parsed > row.outstandingCents) {
        manualErrors[row.debt.id] =
            'Exceeds ${FinanceUiFormatters.formatEtbCents(row.outstandingCents)} remaining.';
        hasManualInvalid = true;
      }
      manualAllocatedTotal += parsed;
    }
    final manualRemainderCents = amountCents - manualAllocatedTotal;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (liveWarning != null) ...[
          DaywellStatusBanner.finance(
            message: liveWarning,
            tone: DaywellStatusTone.warning,
            liveRegion: true,
          ),
          SizedBox(height: metrics.spacingSm),
        ],
        if (liveSnapshot?.planWarning != null) ...[
          DaywellStatusBanner.finance(
            message: liveSnapshot!.planWarning!,
            tone: DaywellStatusTone.error,
          ),
          SizedBox(height: metrics.spacingSm),
        ],
        if (partyDropdownItems.isEmpty)
          DaywellStatusBanner.finance(
            title: isReceivable
                ? 'No Outstanding Receivables'
                : 'No Outstanding Payables',
            message: isReceivable
                ? 'Record a loan out or split expense first before collecting or offsetting a receivable.'
                : 'Record a loan in or third-party paid expense first before paying back a debt.',
            tone: DaywellStatusTone.warning,
          )
        else ...[
          DaywellGroupedSection(
            title: isReceivable ? 'Person & Receivables' : 'Person & Payables',
            children: [
              DaywellDropdownField<String>.finance(
                style: DaywellFinanceDropdownStyle.borderless,
                label: isReceivable ? 'Who owes you?' : 'Who do you owe?',
                leadingIcon: DaywellIcons.people,
                value: _partyId,
                items: partyDropdownItems,
                onChanged: (val) {
                  if (val == null || val == _partyId) return;
                  setState(() {
                    _partyId = val;
                    _validationError = null;
                    _clearManualAllocations();
                    _syncAllocationBaseline(state, forceReset: true);
                  });
                },
              ),
              if (rows.isNotEmpty)
                Padding(
                  padding: EdgeInsets.all(metrics.spacingCompact),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DaywellSegmentedControl<DebtAllocationStrategy>.finance(
                        semanticLabel: 'Loan allocation strategy',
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
                        selectedValue: _allocationStrategy,
                        onChanged: (next) {
                          if (next == _allocationStrategy) return;
                          setState(() {
                            _allocationStrategy = next;
                            _validationError = null;
                          });
                        },
                      ),
                      SizedBox(height: metrics.spacingSm),
                      if (_allocationStrategy ==
                          DebtAllocationStrategy.oldestFirst) ...[
                        if (oldestFirstError != null)
                          Text(
                            oldestFirstError,
                            style: DaywellTypography.footnote(
                              color: semantic.error,
                            ),
                          )
                        else if (oldestFirstPlan != null) ...[
                          for (final alloc in oldestFirstPlan.allocations)
                            Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: metrics.spacingXxs,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${alloc.originOccurrenceDate} · '
                                      '${alloc.debt.description ?? 'Loan'}',
                                      style: DaywellTypography.footnote(
                                        color: semantic.labelPrimary,
                                      ),
                                    ),
                                  ),
                                  SizedBox(width: metrics.spacingXs),
                                  Text(
                                    '${FinanceUiFormatters.formatEtbCents(alloc.allocatedCents)} '
                                    '(rem ${FinanceUiFormatters.formatEtbCents(alloc.remainingOutstandingAfterCents)})',
                                    style: DaywellTypography.withTabularFigures(
                                      DaywellTypography.footnote(
                                        color: semantic.labelSecondary,
                                      ),
                                    ).copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                        ] else ...[
                          for (final row in rows)
                            Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: metrics.spacingXxs,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${row.originDate} · '
                                      '${row.debt.description ?? 'Loan'}',
                                      style: DaywellTypography.footnote(
                                        color: semantic.labelPrimary,
                                      ),
                                    ),
                                  ),
                                  SizedBox(width: metrics.spacingXs),
                                  Text(
                                    FinanceUiFormatters.formatEtbCents(
                                      row.outstandingCents,
                                    ),
                                    style: DaywellTypography.withTabularFigures(
                                      DaywellTypography.footnote(
                                        color: semantic.labelSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          SizedBox(height: metrics.spacingXxs),
                          Text(
                            'Enter the $amountNoun amount to preview oldest-first allocation '
                            '(total eligible ${FinanceUiFormatters.formatEtbCents(totalEligibleCents)}).',
                            style: DaywellTypography.footnote(
                              color: semantic.labelSecondary,
                            ),
                          ),
                        ],
                      ] else ...[
                        for (final row in rows)
                          Padding(
                            padding: EdgeInsets.only(bottom: metrics.spacingXs),
                            child: DaywellTextField.finance(
                              style: DaywellFinanceTextFieldStyle.borderless,
                              controller: _controllerForDebt(row.debt.id),
                              label:
                                  '${row.originDate} · ${row.debt.description ?? 'Loan'}',
                              helperText:
                                  'Remaining: ${FinanceUiFormatters.formatEtbCents(row.outstandingCents)}',
                              errorText: manualErrors[row.debt.id],
                              hintText: '0.00',
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                            ),
                          ),
                        Text(
                          hasManualInvalid
                              ? 'Fix invalid per-loan allocations above.'
                              : manualRemainderCents == 0 && amountCents > 0
                                  ? 'Allocated: ${FinanceUiFormatters.formatEtbCents(manualAllocatedTotal)} (exact match)'
                                  : manualRemainderCents > 0
                                      ? 'Allocated: ${FinanceUiFormatters.formatEtbCents(manualAllocatedTotal)} · Remaining to assign: ${FinanceUiFormatters.formatEtbCents(manualRemainderCents)}'
                                      : 'Over-allocated by ${FinanceUiFormatters.formatEtbCents(-manualRemainderCents)}',
                          style: DaywellTypography.withTabularFigures(
                            DaywellTypography.footnote(
                              color:
                                  (hasManualInvalid || manualRemainderCents < 0)
                                      ? semantic.error
                                      : (manualRemainderCents == 0 &&
                                              amountCents > 0)
                                          ? semantic.income
                                          : semantic.labelSecondary,
                            ),
                          ).copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
          if (rows.isEmpty) ...[
            SizedBox(height: metrics.spacingSm),
            DaywellStatusBanner.finance(
              message: isReceivable
                  ? 'No eligible outstanding receivables remain for this person.'
                  : 'No eligible outstanding payables remain for this person.',
              tone: DaywellStatusTone.warning,
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildCommonFieldsSection(
    BuildContext context, {
    required FinanceModuleState state,
    required List<AccountModel> accounts,
    required List<DropdownMenuItem<String>> categoryItems,
  }) {
    final metrics = context.daywellMetrics;
    final showFundingMethod =
        !_isEditing && _mode == FinanceComposerMode.expense;
    final showAccount = _modeUsesCashAccount;
    final hasSelectedRepaymentAccount =
        _accountId != null && accounts.any((a) => a.id == _accountId);
    final String? effectiveAccountId = _isRepaymentMode
        ? (hasSelectedRepaymentAccount ? _accountId : null)
        : (accounts.any((a) => a.id == _accountId)
            ? _accountId
            : (accounts.isNotEmpty ? accounts.first.id : null));
    final String? resolvedDestId = accounts.isEmpty
        ? null
        : (accounts.any((a) => a.id == _destinationAccountId)
            ? _destinationAccountId
            : accounts
                .firstWhere(
                  (a) => a.id != _accountId,
                  orElse: () => accounts.first,
                )
                .id);
    final descHint = _mode == FinanceComposerMode.lend
        ? 'e.g. Short-term loan to Abebe'
        : _mode == FinanceComposerMode.borrow
            ? 'e.g. Emergency advance from Dawit'
            : 'e.g. Weekly groceries at Shoa';

    final showAccountInvalidatedBanner = _isRepaymentMode &&
        _accountWasInvalidated &&
        effectiveAccountId == null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showAccountInvalidatedBanner) ...[
          const DaywellStatusBanner.finance(
            message:
                'The previously selected account is no longer available. Choose an active ETB account to continue.',
            tone: DaywellStatusTone.warning,
          ),
          SizedBox(height: metrics.spacingSm),
        ],
        DaywellGroupedSection.finance(
          children: [
            if (showFundingMethod)
              DaywellDropdownField<ExpenseFundingMethod>.finance(
                style: DaywellFinanceDropdownStyle.borderless,
                label: 'How was this expense funded?',
                leadingIcon: DaywellIcons.wallet,
                value: _expenseFundingMethod,
                items: const [
                  DropdownMenuItem(
                    value: ExpenseFundingMethod.myAccount,
                    child: Text(
                      'Paid from my account',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: ExpenseFundingMethod.fromReceivable,
                    child: Text(
                      "Funded from someone's receivable",
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: ExpenseFundingMethod.paidByOther,
                    child: Text(
                      'Paid by another person',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) _switchExpenseFundingMethod(val);
                },
              ),
            if (showAccount)
              DaywellDropdownField<String>.finance(
                style: DaywellFinanceDropdownStyle.borderless,
                label: _primaryAccountLabel(),
                hintText: _isRepaymentMode ? 'Select account' : null,
                leadingIcon: DaywellIcons.wallet,
                value: effectiveAccountId,
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(
                      value: a.id,
                      child: Text(
                        _accountItemLabel(state, a),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (val) => setState(() {
                  _accountId = val;
                  if (_isRepaymentMode) {
                    _accountWasInvalidated = false;
                    _validationError = null;
                  }
                  if (_mode == FinanceComposerMode.transfer &&
                      _destinationAccountId == val &&
                      accounts.length > 1) {
                    _destinationAccountId =
                        accounts.firstWhere((a) => a.id != val).id;
                  }
                }),
              ),
            if (_mode == FinanceComposerMode.transfer && accounts.length >= 2)
              DaywellDropdownField<String>.finance(
                style: DaywellFinanceDropdownStyle.borderless,
                label: 'Destination Account',
                leadingIcon: DaywellIcons.transfer,
                value: resolvedDestId,
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(
                      value: a.id,
                      child: Text(
                        _accountItemLabel(state, a),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (val) => setState(() => _destinationAccountId = val),
              ),
            if (_modeUsesCategory)
              DaywellDropdownField<String>.finance(
                style: DaywellFinanceDropdownStyle.borderless,
                label: _mode == FinanceComposerMode.split
                    ? 'My Share Category'
                    : 'Category',
                leadingIcon: DaywellIcons.category,
                value: categoryItems.any((i) => i.value == _categoryId)
                    ? _categoryId
                    : (categoryItems.isNotEmpty
                        ? categoryItems.first.value
                        : null),
                items: categoryItems,
                onChanged: (val) => setState(() => _categoryId = val),
              ),
            DaywellDatePickerField.finance(
              style: DaywellFinancePickerStyle.borderless,
              label: 'Occurrence Date',
              value: _selectedDate,
              currentDate: CalendarDate.today(),
              showDualCalendar: true,
              useAmharic: false,
              onChanged: (CalendarDate? picked) {
                if (picked != null && mounted) {
                  setState(() {
                    _selectedDate = picked;
                    if (_isMovementDateSynced) {
                      _movementDate = picked;
                    }
                  });
                }
              },
            ),
            DaywellTextField.finance(
              style: DaywellFinanceTextFieldStyle.borderless,
              controller: _descriptionCtrl,
              label: 'Description',
              hintText: descHint,
            ),
            if (_isEditing)
              DaywellTextField.finance(
                style: DaywellFinanceTextFieldStyle.borderless,
                controller: _correctionReasonCtrl,
                label: 'Correction Reason',
                hintText: 'e.g. Receipt showed 540 ETB instead of 450 ETB',
                isRequired: true,
              ),
          ],
        ),
        if (_mode == FinanceComposerMode.transfer && accounts.length < 2) ...[
          SizedBox(height: metrics.spacingSm),
          const DaywellStatusBanner.finance(
            message:
                'Add at least 2 active ETB accounts (including liquid or savings vault accounts) to transfer between accounts.',
            tone: DaywellStatusTone.warning,
          ),
        ],
      ],
    );
  }

  Widget _buildRepaymentInterestAndFeeSection(
    BuildContext context, {
    required List<DropdownMenuItem<String>> feeCategoryItems,
  }) {
    final semantic = context.daywellColors;
    final isReceivable = _mode == FinanceComposerMode.collectRepayment;
    final helperNote = isReceivable
        ? 'Fee remains your personal expense and reduces net cash received.'
        : 'Fee remains your personal expense and does not reduce debt principal.';

    return DaywellGroupedSection(
      title: 'Interest & Bank Fee',
      footer: Text(
        helperNote,
        style: DaywellTypography.footnote(color: semantic.labelSecondary),
      ),
      children: [
        DaywellTextField.finance(
          style: DaywellFinanceTextFieldStyle.borderless,
          controller: _interestCtrl,
          label: isReceivable
              ? 'Interest Received (ETB, optional)'
              : 'Interest Paid (ETB, optional)',
          hintText: '0.00',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
        ),
        DaywellTextField.finance(
          style: DaywellFinanceTextFieldStyle.borderless,
          controller: _feeCtrl,
          label: 'Bank / Service Fee (ETB, optional)',
          hintText: '0.00',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        if (_showFeeCategory)
          DaywellDropdownField<String>.finance(
            style: DaywellFinanceDropdownStyle.borderless,
            label: 'Fee Category',
            leadingIcon: DaywellIcons.receipt,
            value: feeCategoryItems.any((i) => i.value == _feeCategoryId)
                ? _feeCategoryId
                : (feeCategoryItems.isNotEmpty
                    ? feeCategoryItems.first.value
                    : null),
            items: feeCategoryItems,
            onChanged: (val) => setState(() => _feeCategoryId = val),
          ),
      ],
    );
  }

  Widget _buildRepaymentSummarySection(
    BuildContext context, {
    required _ComposerEligibleDebtSnapshot? liveSnapshot,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isReceivable = _mode == FinanceComposerMode.collectRepayment;
    final breakdown = _evaluateComposerCashSettlementBreakdown(
      principalRaw: _amountCtrl.text,
      interestRaw: _interestCtrl.text,
      feeRaw: _feeCtrl.text,
      isReceivable: isReceivable,
    );
    final p = breakdown.principalCents ?? 0;
    final i = breakdown.interestCents ?? 0;
    final f = breakdown.feeCents ?? 0;
    final net = breakdown.netCashMovedCents;
    final afterEligible =
        liveSnapshot != null ? (liveSnapshot.totalEligibleCents - p) : null;

    return DaywellGroupedSection(
      title: 'Summary',
      children: [
        Padding(
          padding: EdgeInsets.all(metrics.spacingCompact),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildSummaryRow(
                context,
                label: isReceivable
                    ? 'Receivable principal reduced'
                    : 'Payable principal reduced',
                value: FinanceUiFormatters.formatEtbCents(p),
              ),
              if (i > 0) ...[
                SizedBox(height: metrics.spacingXxs),
                _buildSummaryRow(
                  context,
                  label: isReceivable ? 'Interest income' : 'Interest expense',
                  value: FinanceUiFormatters.formatEtbCents(i),
                ),
              ],
              if (f > 0) ...[
                SizedBox(height: metrics.spacingXxs),
                _buildSummaryRow(
                  context,
                  label: 'Fee (your personal expense)',
                  value: FinanceUiFormatters.formatEtbCents(f),
                ),
              ],
              if (afterEligible != null && afterEligible >= 0 && p > 0) ...[
                SizedBox(height: metrics.spacingXxs),
                _buildSummaryRow(
                  context,
                  label: 'Remaining balance after',
                  value: FinanceUiFormatters.formatEtbCents(afterEligible),
                ),
              ],
              if (breakdown.feeExceedsIncomingError != null) ...[
                SizedBox(height: metrics.spacingXs),
                Text(
                  breakdown.feeExceedsIncomingError!,
                  style: DaywellTypography.footnote(color: semantic.error),
                ),
              ] else if (net != null) ...[
                SizedBox(height: metrics.spacingXs),
                _buildSummaryRow(
                  context,
                  label: isReceivable ? 'Net cash received' : 'Total cash paid',
                  value: FinanceUiFormatters.formatEtbCents(net),
                  emphasize: true,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNonCashExpenseSummarySection(
    BuildContext context, {
    required FinanceModuleState state,
    required int amountCents,
    required _ComposerEligibleDebtSnapshot? liveSnapshot,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isReceivableFunded = _isReceivableExpenseMode;
    final afterRemaining = (isReceivableFunded && liveSnapshot != null)
        ? liveSnapshot.totalEligibleCents - amountCents
        : null;
    final catName = DoubleEntryEngine.resolveCategoryDisplayName(
      state.categories,
      _categoryId,
    );

    return DaywellGroupedSection(
      title: 'Accounting Summary',
      children: [
        Padding(
          padding: EdgeInsets.all(metrics.spacingCompact),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    DaywellIcons.info,
                    size: DaywellIconSize.sm,
                    color: semantic.tint,
                  ),
                  SizedBox(width: metrics.spacingXs),
                  Expanded(
                    child: Text(
                      isReceivableFunded
                          ? 'No cash moves from any account. Records an expense in $catName and reduces the selected receivable.'
                          : 'No cash moves from any account. Records an expense in $catName and creates a payable owed to the person who paid.',
                      style: DaywellTypography.footnote(
                        color: semantic.labelPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              if (amountCents > 0) ...[
                SizedBox(height: metrics.spacingXs),
                _buildSummaryRow(
                  context,
                  label: 'Expense recognized ($catName)',
                  value: FinanceUiFormatters.formatEtbCents(amountCents),
                  emphasize: true,
                ),
                SizedBox(height: metrics.spacingXxs),
                _buildSummaryRow(
                  context,
                  label: isReceivableFunded
                      ? 'Receivable reduced'
                      : 'New payable created',
                  value: FinanceUiFormatters.formatEtbCents(amountCents),
                ),
                if (afterRemaining != null && afterRemaining >= 0) ...[
                  SizedBox(height: metrics.spacingXxs),
                  _buildSummaryRow(
                    context,
                    label: 'Remaining receivable after',
                    value: FinanceUiFormatters.formatEtbCents(afterRemaining),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryRow(
    BuildContext context, {
    required String label,
    required String value,
    bool emphasize = false,
  }) {
    final semantic = context.daywellColors;
    final style = DaywellTypography.withTabularFigures(
      emphasize
          ? DaywellTypography.subhead(color: semantic.labelPrimary)
              .copyWith(fontWeight: FontWeight.w700)
          : DaywellTypography.footnote(color: semantic.labelSecondary),
    );
    return Row(
      children: [
        Expanded(child: Text(label, style: style)),
        SizedBox(width: context.daywellMetrics.spacingXs),
        Text(value, style: style),
      ],
    );
  }

  Widget _buildFeeSection(
    BuildContext context, {
    required int mySharePreviewCents,
    required List<DropdownMenuItem<String>> feeCategoryItems,
  }) {
    final semantic = context.daywellColors;
    final showSummary = _parsedFeeCents > 0 && mySharePreviewCents > 0;
    final totalDeduction = mySharePreviewCents + _parsedFeeCents;
    final principalKind =
        _mode == FinanceComposerMode.transfer ? 'Transfer' : 'Principal';

    return DaywellGroupedSection(
      title: 'Bank / Service Fee',
      footer: showSummary
          ? Text(
              'Total deduction: '
              '${FinanceUiFormatters.formatEtbCents(totalDeduction)} '
              '($principalKind '
              '${FinanceUiFormatters.formatEtbCents(mySharePreviewCents)} + '
              'Fee ${FinanceUiFormatters.formatEtbCents(_parsedFeeCents)})',
              style: DaywellTypography.withTabularFigures(
                DaywellTypography.footnote(color: semantic.labelSecondary),
              ).copyWith(fontWeight: FontWeight.w600),
            )
          : null,
      children: [
        DaywellTextField.finance(
          style: DaywellFinanceTextFieldStyle.borderless,
          controller: _feeCtrl,
          label: 'Bank / Service Fee (ETB, optional)',
          hintText: '0.00',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        if (_showFeeCategory)
          DaywellDropdownField<String>.finance(
            style: DaywellFinanceDropdownStyle.borderless,
            label: 'Fee Category',
            leadingIcon: DaywellIcons.receipt,
            value: feeCategoryItems.any((i) => i.value == _feeCategoryId)
                ? _feeCategoryId
                : (feeCategoryItems.isNotEmpty
                    ? feeCategoryItems.first.value
                    : null),
            items: feeCategoryItems,
            onChanged: (val) => setState(() => _feeCategoryId = val),
          ),
      ],
    );
  }

  Widget _buildPartySection(
    BuildContext context, {
    required List<PartyModel> activeParties,
  }) {
    final metrics = context.daywellMetrics;
    final useExisting = activeParties.isNotEmpty && !_showNewPartyField;
    final hasValidSelectedParty =
        _partyId != null && activeParties.any((p) => p.id == _partyId);
    final String? dropdownPartyValue = hasValidSelectedParty
        ? _partyId
        : (_isThirdPartyExpenseMode ? null : activeParties.firstOrNull?.id);
    final showPartyInvalidatedBanner = _isThirdPartyExpenseMode &&
        _partyWasInvalidated &&
        !hasValidSelectedParty;

    final section = DaywellGroupedSection(
      title: _mode == FinanceComposerMode.split
          ? 'Split With'
          : _isThirdPartyExpenseMode
              ? 'Who Paid?'
              : 'Counterparty',
      children: [
        if (useExisting) ...[
          DaywellDropdownField<String>.finance(
            style: DaywellFinanceDropdownStyle.borderless,
            label: _mode == FinanceComposerMode.split
                ? 'Split With (Person / Party)'
                : _isThirdPartyExpenseMode
                    ? 'Paid By (Person / Party)'
                    : 'Person / Counterparty',
            hintText: _isThirdPartyExpenseMode ? 'Select person' : null,
            leadingIcon: DaywellIcons.people,
            value: dropdownPartyValue,
            items: [
              for (final p in activeParties)
                DropdownMenuItem(
                  value: p.id,
                  child: Text(
                    p.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (val) => setState(() {
              _partyId = val;
              _partyWasInvalidated = false;
              _validationError = null;
            }),
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: metrics.spacingSm,
              vertical: metrics.spacingXxs,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: DaywellButton.finance(
                label: '+ New Person',
                leadingIcon: DaywellIcons.personAdd,
                variant: DaywellFinanceButtonVariant.plain,
                size: DaywellFinanceButtonSize.small,
                onPressed: () => setState(() {
                  _showNewPartyField = true;
                  _partyWasInvalidated = false;
                  _validationError = null;
                }),
              ),
            ),
          ),
        ] else ...[
          DaywellTextField.finance(
            style: DaywellFinanceTextFieldStyle.borderless,
            controller: _newPartyCtrl,
            label: 'New Person / Party Name',
            hintText: 'e.g. Abebe',
            isRequired: true,
          ),
          if (activeParties.isNotEmpty)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingSm,
                vertical: metrics.spacingXxs,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: DaywellButton.finance(
                  label: 'Choose Existing Party',
                  leadingIcon: DaywellIcons.people,
                  variant: DaywellFinanceButtonVariant.plain,
                  size: DaywellFinanceButtonSize.small,
                  onPressed: () => setState(() => _showNewPartyField = false),
                ),
              ),
            ),
        ],
        if (_modeUsesDueDate)
          DaywellDatePickerField.finance(
            style: DaywellFinancePickerStyle.borderless,
            label: 'Repayment Due Date',
            hintText: 'Optional',
            value: _dueDate,
            currentDate: CalendarDate.today(),
            showDualCalendar: true,
            useAmharic: false,
            allowClear: true,
            onChanged: (CalendarDate? picked) {
              if (picked != null && mounted) {
                setState(() => _dueDate = picked);
              }
            },
            onCleared: () => setState(() => _dueDate = null),
          ),
      ],
    );

    if (!showPartyInvalidatedBanner) {
      return section;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DaywellStatusBanner.finance(
          message:
              'The previously selected person is no longer available. Select an active person or add a new one to continue.',
          tone: DaywellStatusTone.warning,
        ),
        SizedBox(height: metrics.spacingSm),
        section,
      ],
    );
  }

  Widget _buildAdditionalDetailsSection(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final movementText = _isMovementDateSynced
        ? 'Cash Movement Date: Same as occurrence date'
        : 'Cash Movement Date: '
            '${SharedDateFormatter.formatDual(_movementDate, useAmharic: false)}';

    return DaywellGroupedSection.finance(
      title: 'Additional Details',
      children: [
        if (_modeUsesPayee)
          DaywellTextField.finance(
            style: DaywellFinanceTextFieldStyle.borderless,
            controller: _payeeCtrl,
            label: _mode == FinanceComposerMode.income
                ? 'Source / Payer (optional)'
                : 'Merchant / Payee (optional)',
            hintText: 'Optional',
          ),
        if (_modeUsesMovementDate)
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: metrics.spacingMd,
              vertical: metrics.spacingCompact,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(
                      DaywellIcons.time,
                      size: DaywellIconSize.md,
                      color: semantic.tint,
                    ),
                    SizedBox(width: metrics.spacingCompact),
                    Expanded(
                      child: Text(
                        movementText,
                        style: DaywellTypography.subhead(
                          color: semantic.labelSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingXs),
                Wrap(
                  spacing: metrics.spacingSm,
                  runSpacing: metrics.spacingXs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_isMovementDateSynced)
                      DaywellButton.finance(
                        label: 'Separate Movement Date',
                        variant: DaywellFinanceButtonVariant.plain,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () {
                          setState(() {
                            _isMovementDateSynced = false;
                            _movementDate = _selectedDate;
                          });
                        },
                      )
                    else ...[
                      DaywellButton.finance(
                        label: 'Pick Movement Date',
                        variant: DaywellFinanceButtonVariant.plain,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () async {
                          final picked =
                              await FinanceUiFormatters.pickCalendarDate(
                            context,
                            initialDate: _movementDate,
                            scopeToFinance: true,
                          );
                          if (picked != null && mounted) {
                            setState(() => _movementDate = picked);
                          }
                        },
                      ),
                      DaywellButton.finance(
                        label: 'Sync to Occurrence',
                        variant: DaywellFinanceButtonVariant.plain,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () {
                          setState(() {
                            _isMovementDateSynced = true;
                            _movementDate = _selectedDate;
                          });
                        },
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
