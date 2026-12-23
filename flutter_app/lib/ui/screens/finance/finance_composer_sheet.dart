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

enum FinanceComposerMode { expense, income, transfer, split, lend, borrow }

/// Unified double-entry composer modal supporting Expense, Income, Transfer
/// (with optional bank fee + fee category), Split Expense, Lend, Borrow,
/// optional separate Cash Movement Date, and Correct/Replace Journal Entry mode.
class FinanceComposerSheet extends StatefulWidget {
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
  late CalendarDate _selectedDate;
  late CalendarDate _movementDate;
  bool _isMovementDateSynced = true;
  CalendarDate? _dueDate;

  String? _accountId;
  String? _destinationAccountId;
  String? _categoryId;
  String? _feeCategoryId;
  String? _partyId;

  late final TextEditingController _amountCtrl;
  late final TextEditingController _feeCtrl;
  late final TextEditingController _theirShareCtrl;
  late final TextEditingController _descriptionCtrl;
  late final TextEditingController _payeeCtrl;
  late final TextEditingController _correctionReasonCtrl;
  late final TextEditingController _newPartyCtrl;

  bool _showNewPartyField = false;
  bool _isSaving = false;
  bool _didSubmit = false;
  bool _isPromptingDiscard = false;
  bool _isApplyingWidgetConfig = false;
  String? _validationError;

  late FinanceComposerMode _initialMode;
  late String _initialAmount;
  late String _initialFee;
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
    final hasTextChanges = _amountCtrl.text.trim() != _initialAmount ||
        _feeCtrl.text.trim() != _initialFee ||
        _theirShareCtrl.text.trim() != _initialTheirShare ||
        _descriptionCtrl.text.trim() != _initialDescription ||
        _payeeCtrl.text.trim() != _initialPayee ||
        _correctionReasonCtrl.text.trim() != _initialCorrectionReason ||
        _newPartyCtrl.text.trim() != _initialNewParty;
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

  bool get _modeUsesCategory =>
      _mode == FinanceComposerMode.expense ||
      _mode == FinanceComposerMode.income ||
      _mode == FinanceComposerMode.split;

  bool get _modeUsesFee =>
      _mode == FinanceComposerMode.expense ||
      _mode == FinanceComposerMode.transfer;

  bool get _modeUsesParty =>
      _mode == FinanceComposerMode.split ||
      _mode == FinanceComposerMode.lend ||
      _mode == FinanceComposerMode.borrow;

  bool get _modeUsesDueDate => _modeUsesParty;

  bool get _modeUsesPayee =>
      _mode == FinanceComposerMode.expense ||
      _mode == FinanceComposerMode.income;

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

  void _onControllerTextChanged() {
    if (!mounted || _isApplyingWidgetConfig) return;
    final nextHasUnsaved = _hasUnsavedChanges;
    if (_mode == FinanceComposerMode.expense ||
        _mode == FinanceComposerMode.transfer ||
        _mode == FinanceComposerMode.split ||
        nextHasUnsaved != _lastHasUnsavedChanges) {
      _lastHasUnsavedChanges = nextHasUnsaved;
      setState(() {});
    }
  }

  void _onSecondaryTextChanged() {
    if (!mounted || _isApplyingWidgetConfig) return;
    final nextHasUnsaved = _hasUnsavedChanges;
    if (nextHasUnsaved != _lastHasUnsavedChanges) {
      _lastHasUnsavedChanges = nextHasUnsaved;
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController();
    _feeCtrl = TextEditingController();
    _theirShareCtrl = TextEditingController();
    _descriptionCtrl = TextEditingController();
    _payeeCtrl = TextEditingController();
    _correctionReasonCtrl = TextEditingController();
    _newPartyCtrl = TextEditingController();

    _amountCtrl.addListener(_onControllerTextChanged);
    _feeCtrl.addListener(_onControllerTextChanged);
    _theirShareCtrl.addListener(_onControllerTextChanged);
    _descriptionCtrl.addListener(_onSecondaryTextChanged);
    _payeeCtrl.addListener(_onSecondaryTextChanged);
    _correctionReasonCtrl.addListener(_onSecondaryTextChanged);
    _newPartyCtrl.addListener(_onSecondaryTextChanged);

    _applyWidgetConfiguration();
  }

  @override
  void didUpdateWidget(covariant FinanceComposerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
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
      _selectedDate = CalendarDate.today();
      _movementDate = _selectedDate;
      _isMovementDateSynced = true;
      _dueDate = null;
      _accountId = null;
      _destinationAccountId = null;
      _categoryId = null;
      _feeCategoryId = SystemControlAccounts.feeCategoryId;
      _partyId = null;
      _showNewPartyField = false;
      _didSubmit = false;
      _validationError = null;
      _lastHasUnsavedChanges = false;

      _amountCtrl.text = widget.initialAmountText ?? '';
      _feeCtrl.text = (widget.initialFeeText?.trim().isNotEmpty ?? false)
          ? widget.initialFeeText!.trim()
          : '0';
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
      }

      _initialMode = _mode;
      _initialAmount = _amountCtrl.text.trim();
      _initialFee = _feeCtrl.text.trim();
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
    _theirShareCtrl.removeListener(_onControllerTextChanged);
    _descriptionCtrl.removeListener(_onSecondaryTextChanged);
    _payeeCtrl.removeListener(_onSecondaryTextChanged);
    _correctionReasonCtrl.removeListener(_onSecondaryTextChanged);
    _newPartyCtrl.removeListener(_onSecondaryTextChanged);
    _amountCtrl.dispose();
    _feeCtrl.dispose();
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
          () => _validationError = 'Select an active ETB destination account.',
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
      _syncAccountsForMode();
      _syncDefaultCategory();
    });
  }

  String _primaryAccountLabel() {
    switch (_mode) {
      case FinanceComposerMode.income:
      case FinanceComposerMode.borrow:
        return 'Deposit Account';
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
    }
  }

  FinanceAmountTone _amountToneForMode() {
    return switch (_mode) {
      FinanceComposerMode.income ||
      FinanceComposerMode.borrow =>
        FinanceAmountTone.income,
      FinanceComposerMode.transfer => FinanceAmountTone.transfer,
      FinanceComposerMode.expense ||
      FinanceComposerMode.split ||
      FinanceComposerMode.lend =>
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
    };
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
    final Widget body = Builder(builder: _buildThemedBody);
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

    final mySharePreviewCents =
        FinanceUiFormatters.parseEtbToCents(_amountCtrl.text) ?? 0;
    final theirSharePreviewCents =
        FinanceUiFormatters.parseEtbToCents(_theirShareCtrl.text) ?? 0;

    final Widget header = Padding(
      padding: EdgeInsets.fromLTRB(
        metrics.screenMarginHorizontal,
        metrics.spacingXs,
        metrics.spacingXs,
        metrics.spacingSm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isEditing ? 'Edit Transaction' : 'Record Transaction',
                  style: DaywellTypography.title3(
                    color: semantic.labelPrimary,
                  ).copyWith(fontWeight: FontWeight.w700),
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
            ),
          ),
          DaywellIconButton(
            icon: DaywellIcons.close,
            tooltip: 'Close',
            semanticLabel: 'Close transaction composer',
            foregroundColor: semantic.labelSecondary,
            onPressed:
                _isSaving ? null : () => Navigator.of(context).maybePop(false),
          ),
        ],
      ),
    );

    final Widget formSections = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_isEditing) ...[
          _buildModeGroup(
            context,
            title: 'Everyday',
            semanticLabel: 'Everyday transaction types',
            selectedValue: _isEverydayMode ? _mode : null,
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
          ),
          SizedBox(height: metrics.spacingSm),
          _buildModeGroup(
            context,
            title: 'Shared & Loans',
            semanticLabel: 'Shared and loan transaction types',
            selectedValue: _isEverydayMode ? null : _mode,
            options: const [
              DaywellSegmentOption(
                value: FinanceComposerMode.split,
                label: 'Split Expense',
              ),
              DaywellSegmentOption(
                value: FinanceComposerMode.lend,
                label: 'Lend',
              ),
              DaywellSegmentOption(
                value: FinanceComposerMode.borrow,
                label: 'Borrow',
              ),
            ],
          ),
        ],
        if (_validationError != null) ...[
          SizedBox(height: metrics.spacingCompact),
          DaywellStatusBanner.finance(
            message: _validationError!,
            tone: DaywellStatusTone.error,
            liveRegion: true,
            onDismiss: () => setState(() => _validationError = null),
          ),
        ],
        SizedBox(height: metrics.spacingCompact),
        if (accounts.isEmpty)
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
          ),
          SizedBox(height: metrics.spacingCompact),
          _buildAccountsAndCategorySection(
            context,
            state: state,
            accounts: accounts,
            categoryItems: categoryItems,
          ),
          if (_modeUsesFee) ...[
            SizedBox(height: metrics.spacingCompact),
            _buildFeeSection(
              context,
              mySharePreviewCents: mySharePreviewCents,
              feeCategoryItems: feeCategoryItems,
            ),
          ],
          if (_modeUsesParty) ...[
            SizedBox(height: metrics.spacingCompact),
            _buildPartySection(context, activeParties: activeParties),
          ],
          SizedBox(height: metrics.spacingCompact),
          _buildDetailsAndDatesSection(context),
        ],
      ],
    );

    final Widget? stickyFooter = accounts.isEmpty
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
              metrics.spacingCompact,
              metrics.screenMarginHorizontal,
              metrics.spacingCompact,
            ),
            child: DaywellButton.finance(
              label: _submitButtonLabel(),
              leadingIcon: DaywellIcons.check,
              variant: DaywellFinanceButtonVariant.filled,
              size: DaywellFinanceButtonSize.large,
              isLoading: _isSaving,
              fullWidth: true,
              onPressed: (_isSaving || _didSubmit) ? null : _submit,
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
                  padding: EdgeInsets.all(metrics.screenMarginHorizontal),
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
                padding: EdgeInsets.all(metrics.screenMarginHorizontal),
                child: formSections,
              ),
            ),
            if (stickyFooter != null) stickyFooter,
          ],
        );
      },
    );
  }

  Widget _buildModeGroup(
    BuildContext context, {
    required String title,
    required String semanticLabel,
    required FinanceComposerMode? selectedValue,
    required List<DaywellSegmentOption<FinanceComposerMode>> options,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(
            left: metrics.spacingXs,
            bottom: metrics.spacingXs,
          ),
          child: Text(
            title,
            style: DaywellTypography.footnote(
              color: semantic.labelSecondary,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        DaywellSegmentedControl<FinanceComposerMode>.finance(
          semanticLabel: semanticLabel,
          options: options,
          selectedValue: selectedValue,
          onChanged: _switchMode,
        ),
      ],
    );
  }

  Widget _buildAmountSection(
    BuildContext context, {
    required int mySharePreviewCents,
    required int theirSharePreviewCents,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hasSplitTotals = _mode == FinanceComposerMode.split &&
        (mySharePreviewCents > 0 || theirSharePreviewCents > 0);
    final totalPaidCents = mySharePreviewCents + theirSharePreviewCents;

    return DaywellGroupedSection(
      title: 'Amount',
      headerTrailing: FinanceAmountText(
        text: FinanceUiFormatters.formatEtbCents(mySharePreviewCents),
        tone: _amountToneForMode(),
        isProminent: true,
      ),
      footer: hasSplitTotals
          ? Text(
              'Total Paid: ${FinanceUiFormatters.formatEtbCents(totalPaidCents)}',
              style: DaywellTypography.withTabularFigures(
                DaywellTypography.footnote(color: semantic.labelSecondary),
              ).copyWith(fontWeight: FontWeight.w600),
            )
          : null,
      children: [
        DaywellTextField.finance(
          style: DaywellFinanceTextFieldStyle.borderless,
          controller: _amountCtrl,
          label: _mode == FinanceComposerMode.split
              ? 'My Share Amount (ETB)'
              : 'Amount (ETB)',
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
          textInputAction: TextInputAction.next,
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

  Widget _buildAccountsAndCategorySection(
    BuildContext context, {
    required FinanceModuleState state,
    required List<AccountModel> accounts,
    required List<DropdownMenuItem<String>> categoryItems,
  }) {
    final metrics = context.daywellMetrics;
    final resolvedPrimaryId = accounts.any((a) => a.id == _accountId)
        ? _accountId
        : accounts.first.id;
    final resolvedDestId = accounts.any((a) => a.id == _destinationAccountId)
        ? _destinationAccountId
        : accounts
            .firstWhere(
              (a) => a.id != _accountId,
              orElse: () => accounts.first,
            )
            .id;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellGroupedSection(
          title: _mode == FinanceComposerMode.transfer
              ? 'Accounts'
              : (_modeUsesCategory ? 'Account & Category' : 'Account'),
          children: [
            DaywellDropdownField<String>.finance(
              style: DaywellFinanceDropdownStyle.borderless,
              label: _primaryAccountLabel(),
              leadingIcon: DaywellIcons.wallet,
              value: resolvedPrimaryId,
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

    return DaywellGroupedSection(
      title: _mode == FinanceComposerMode.split ? 'Split With' : 'Counterparty',
      children: [
        if (useExisting) ...[
          DaywellDropdownField<String>.finance(
            style: DaywellFinanceDropdownStyle.borderless,
            label: _mode == FinanceComposerMode.split
                ? 'Split With (Person / Party)'
                : 'Person / Counterparty',
            leadingIcon: DaywellIcons.people,
            value: activeParties.any((p) => p.id == _partyId)
                ? _partyId
                : activeParties.first.id,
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
            onChanged: (val) => setState(() => _partyId = val),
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
                onPressed: () => setState(() => _showNewPartyField = true),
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
  }

  Widget _buildDetailsAndDatesSection(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final descHint = _mode == FinanceComposerMode.lend
        ? 'e.g. Short-term loan to Abebe'
        : _mode == FinanceComposerMode.borrow
            ? 'e.g. Emergency advance from Dawit'
            : 'e.g. Weekly groceries at Shoa';
    final movementText = _isMovementDateSynced
        ? 'Cash Movement Date: Same as occurrence date'
        : 'Cash Movement Date: '
            '${SharedDateFormatter.formatDual(_movementDate, useAmharic: false)}';

    return DaywellGroupedSection(
      title: 'Details & Dates',
      children: [
        DaywellTextField.finance(
          style: DaywellFinanceTextFieldStyle.borderless,
          controller: _descriptionCtrl,
          label: 'Description',
          hintText: descHint,
        ),
        if (_modeUsesPayee)
          DaywellTextField.finance(
            style: DaywellFinanceTextFieldStyle.borderless,
            controller: _payeeCtrl,
            label: _mode == FinanceComposerMode.income
                ? 'Source / Payer (optional)'
                : 'Merchant / Payee (optional)',
            hintText: 'Optional',
          ),
        if (_isEditing)
          DaywellTextField.finance(
            style: DaywellFinanceTextFieldStyle.borderless,
            controller: _correctionReasonCtrl,
            label: 'Correction Reason',
            hintText: 'e.g. Receipt showed 540 ETB instead of 450 ETB',
            isRequired: true,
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
