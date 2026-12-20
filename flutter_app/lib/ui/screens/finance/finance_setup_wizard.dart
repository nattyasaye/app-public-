import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_sms_balance_suggester.dart';
import '../../../domain/finance/finance_sms_models.dart';
import '../../widgets/finance/finance_account_sheets.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_formatters.dart';

enum _SetupWizardStep {
  addAccountPrompt,
  enterDetails,
  addAnotherOrContinue,
  review,
}

class _SetupAccountPreset {
  final String preferredId;
  final String name;
  final AccountSubType subType;

  const _SetupAccountPreset({
    required this.preferredId,
    required this.name,
    required this.subType,
  });
}

class _SetupAccountDraft {
  final String id;
  String name;
  AccountSubType subType;
  String balanceText;
  int openingBalanceCents;
  CalendarDate openingDate;

  _SetupAccountDraft({
    required this.id,
    required this.name,
    required this.subType,
    required this.balanceText,
    required this.openingBalanceCents,
    required this.openingDate,
  });

  AccountType get accountType => subType == AccountSubType.creditCard
      ? AccountType.liability
      : AccountType.asset;
}

/// Guided Finance-scoped account setup wizard supporting per-account entry,
/// multi-account staging, review before confirmation, safe retry/idempotency,
/// and non-premature opening-balance posting via [FinanceController.completeSetup].
class FinanceSetupWizard extends StatefulWidget {
  final FinanceController controller;

  const FinanceSetupWizard({
    super.key,
    required this.controller,
  });

  @override
  State<FinanceSetupWizard> createState() => FinanceSetupWizardState();
}

class FinanceSetupWizardState extends State<FinanceSetupWizard> {
  static const Uuid _uuid = Uuid();

  static const List<_SetupAccountPreset> _presets = [
    _SetupAccountPreset(
      preferredId: 'acc-cbe',
      name: 'CBE',
      subType: AccountSubType.bank,
    ),
    _SetupAccountPreset(
      preferredId: 'acc-boa',
      name: 'Bank of Abyssinia',
      subType: AccountSubType.bank,
    ),
    _SetupAccountPreset(
      preferredId: 'acc-telebirr',
      name: 'Telebirr',
      subType: AccountSubType.mobileMoney,
    ),
    _SetupAccountPreset(
      preferredId: 'acc-cash',
      name: 'Cash Wallet',
      subType: AccountSubType.cash,
    ),
    _SetupAccountPreset(
      preferredId: 'acc-vault',
      name: 'Emergency Vault',
      subType: AccountSubType.savingsVault,
    ),
  ];

  final List<_SetupAccountDraft> _drafts = [];
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _balanceCtrl = TextEditingController();

  _SetupWizardStep _step = _SetupWizardStep.addAccountPrompt;
  _SetupWizardStep _detailsBackStep = _SetupWizardStep.addAccountPrompt;
  _SetupWizardStep _afterSaveStep = _SetupWizardStep.addAnotherOrContinue;
  int? _editingIndex;
  String? _pendingDraftId;
  AccountSubType _subType = AccountSubType.bank;
  CalendarDate _openingDate = CalendarDate.today();

  bool _isSaving = false;
  String? _errorText;
  List<SmsInboxMessage> _rawInboxMessages = const <SmsInboxMessage>[];
  bool _suggestionDismissed = false;
  String _suggestionAppliedKey = '';

  @override
  void initState() {
    super.initState();
    _nameCtrl.addListener(_onNameChangedForSuggestion);
    widget.controller.readRawInboxMessagesForBalanceSuggestion().then((loaded) {
      if (!mounted || loaded.isEmpty) return;
      setState(() => _rawInboxMessages = loaded);
    });
  }

  void _onNameChangedForSuggestion() {
    if (!mounted || _editingIndex != null) return;
    setState(() {
      _suggestionDismissed = false;
    });
  }

  bool get canStepBack =>
      _step != _SetupWizardStep.addAccountPrompt && !_isSaving;

  bool handleBackStep() {
    if (!canStepBack) return false;
    setState(() {
      _errorText = null;
      switch (_step) {
        case _SetupWizardStep.addAccountPrompt:
          break;
        case _SetupWizardStep.enterDetails:
          _editingIndex = null;
          _pendingDraftId = null;
          _step = _detailsBackStep;
        case _SetupWizardStep.addAnotherOrContinue:
          _step = _SetupWizardStep.addAccountPrompt;
        case _SetupWizardStep.review:
          _step = _SetupWizardStep.addAnotherOrContinue;
      }
    });
    return true;
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_onNameChangedForSuggestion);
    _nameCtrl.dispose();
    _balanceCtrl.dispose();
    super.dispose();
  }

  int get _stepNumber => switch (_step) {
        _SetupWizardStep.addAccountPrompt => 1,
        _SetupWizardStep.enterDetails => 2,
        _SetupWizardStep.addAnotherOrContinue => 3,
        _SetupWizardStep.review => 4,
      };

  String _stepSubtitle() {
    return switch (_step) {
      _SetupWizardStep.addAccountPrompt =>
        'Start by adding an ETB account you want to track.',
      _SetupWizardStep.enterDetails => _editingIndex == null
          ? 'Enter the account details and starting balance.'
          : 'Update details without losing your other accounts.',
      _SetupWizardStep.addAnotherOrContinue =>
        'Add another account or continue to review your balances.',
      _SetupWizardStep.review =>
        'Review all accounts and opening balances before confirming.',
    };
  }

  String _allocateStableAccountId({String? preferredId}) {
    final existingIds = <String>{
      for (final acc in widget.controller.state.accounts) acc.id,
      for (final draft in _drafts) draft.id,
    };
    if (preferredId != null && !existingIds.contains(preferredId)) {
      return preferredId;
    }
    return 'acc-setup-${_uuid.v4()}';
  }

  void _openNewAccountEntry({
    required _SetupWizardStep backTo,
    _SetupAccountPreset? preset,
  }) {
    setState(() {
      _errorText = null;
      _editingIndex = null;
      _detailsBackStep = backTo;
      _afterSaveStep = _SetupWizardStep.addAnotherOrContinue;
      _pendingDraftId = _allocateStableAccountId(
        preferredId: preset?.preferredId,
      );
      _nameCtrl.text = preset?.name ?? '';
      _balanceCtrl.text = '';
      _subType = preset?.subType ?? AccountSubType.bank;
      _openingDate = CalendarDate.today();
      _suggestionDismissed = false;
      _suggestionAppliedKey = '';
      _step = _SetupWizardStep.enterDetails;
    });
  }

  void _openEditAccountEntry(
    int index, {
    required _SetupWizardStep backTo,
    required _SetupWizardStep afterSaveTo,
  }) {
    final draft = _drafts[index];
    setState(() {
      _errorText = null;
      _editingIndex = index;
      _detailsBackStep = backTo;
      _afterSaveStep = afterSaveTo;
      _pendingDraftId = draft.id;
      _nameCtrl.text = draft.name;
      _balanceCtrl.text = draft.balanceText;
      _subType = draft.subType;
      _openingDate = draft.openingDate;
      _step = _SetupWizardStep.enterDetails;
    });
  }

  void _saveAccountDetails() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = 'Enter a name for this account.');
      return;
    }
    final balanceRaw = _balanceCtrl.text.trim();
    final int? cents = balanceRaw.isEmpty
        ? 0
        : FinanceUiFormatters.parseEtbToCents(balanceRaw);
    if (cents == null || cents < 0) {
      setState(() {
        _errorText =
            'Invalid opening balance for "$name". Use numbers like 1500.00.';
      });
      return;
    }

    setState(() {
      _errorText = null;
      if (_editingIndex != null &&
          _editingIndex! >= 0 &&
          _editingIndex! < _drafts.length) {
        final target = _drafts[_editingIndex!];
        target.name = name;
        target.subType = _subType;
        target.balanceText = balanceRaw;
        target.openingBalanceCents = cents;
        target.openingDate = _openingDate;
      } else {
        final stableId = _pendingDraftId ?? _allocateStableAccountId();
        _drafts.add(
          _SetupAccountDraft(
            id: stableId,
            name: name,
            subType: _subType,
            balanceText: balanceRaw,
            openingBalanceCents: cents,
            openingDate: _openingDate,
          ),
        );
      }
      _editingIndex = null;
      _pendingDraftId = null;
      _step = _afterSaveStep;
    });
  }

  void _removeDraft(int index) {
    setState(() {
      _errorText = null;
      _drafts.removeAt(index);
      if (_drafts.isEmpty) {
        _step = _SetupWizardStep.addAccountPrompt;
      }
    });
  }

  Future<void> _finishSetup() async {
    if (_isSaving) return;
    if (_drafts.isEmpty) {
      setState(
        () => _errorText = 'Add at least one account or tap Skip Setup.',
      );
      return;
    }

    final models = <AccountModel>[
      for (final d in _drafts)
        AccountModel(
          id: d.id,
          name: d.name,
          type: d.accountType,
          subType: d.subType,
          currencyCode: 'ETB',
          openingBalanceCents: d.openingBalanceCents,
          openingBalanceDate: d.openingDate.toIsoString(),
        ),
    ];

    setState(() {
      _isSaving = true;
      _errorText = null;
    });
    await widget.controller.completeSetup(models);
    if (!mounted) return;
    final controllerErr = widget.controller.state.errorMessage;
    setState(() {
      _isSaving = false;
      if (controllerErr != null && controllerErr.trim().isNotEmpty) {
        _errorText = controllerErr;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = Builder(builder: _buildThemedBody);
    return DaywellFinanceTheme.isActive(context)
        ? body
        : FinanceThemeScope(child: body);
  }

  Widget _buildThemedBody(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    return ColoredBox(
      color: semantic.groupedBackground,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: SharedDesignTokens.breakpointMaxContentWidth,
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.all(metrics.screenMarginHorizontal),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DaywellCard(
                  color: semantic.groupedSecondaryBackground,
                  borderColor: semantic.separator,
                  borderWidth: hairline,
                  borderRadius: metrics.groupedSectionRadius,
                  elevation: metrics.elevationNone,
                  padding: EdgeInsets.all(metrics.spacingMd),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: metrics.spacingSm,
                        runSpacing: metrics.spacingSm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          DaywellStatusBadge.finance(
                            label: 'Step $_stepNumber of 4',
                            tone: DaywellStatusTone.info,
                            icon: DaywellIcons.wallet,
                          ),
                          DaywellButton.finance(
                            label: 'Skip Setup',
                            variant: DaywellFinanceButtonVariant.plain,
                            size: DaywellFinanceButtonSize.small,
                            onPressed: _isSaving
                                ? null
                                : widget.controller.dismissSetupWizard,
                          ),
                        ],
                      ),
                      SizedBox(height: metrics.spacingSm),
                      Text(
                        'Set up your accounts',
                        style: DaywellTypography.title2(
                          color: semantic.labelPrimary,
                        ).copyWith(fontWeight: FontWeight.w700),
                      ),
                      SizedBox(height: metrics.spacingXxs),
                      Text(
                        _stepSubtitle(),
                        style: DaywellTypography.footnote(
                          color: semantic.labelSecondary,
                        ),
                      ),
                      SizedBox(height: metrics.spacingCompact),
                      DaywellProgressBar.finance(
                        value: _stepNumber / 4.0,
                        label: 'Onboarding Progress',
                        valueText: '${((_stepNumber / 4.0) * 100).round()}%',
                      ),
                    ],
                  ),
                ),
                if (_errorText != null) ...[
                  SizedBox(height: metrics.spacingCompact),
                  DaywellStatusBanner.finance(
                    title: 'Check Setup Details',
                    message: _errorText!,
                    tone: DaywellStatusTone.error,
                    liveRegion: true,
                    onDismiss: () => setState(() => _errorText = null),
                  ),
                ],
                SizedBox(height: metrics.spacingCompact),
                switch (_step) {
                  _SetupWizardStep.addAccountPrompt =>
                    _buildStepAddPrompt(context),
                  _SetupWizardStep.enterDetails =>
                    _buildStepEnterDetails(context),
                  _SetupWizardStep.addAnotherOrContinue =>
                    _buildStepAddAnotherOrContinue(context),
                  _SetupWizardStep.review => _buildStepReview(context),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStepAddPrompt(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellCard(
          color: semantic.groupedSecondaryBackground,
          borderColor: semantic.separator,
          borderWidth: hairline,
          borderRadius: metrics.groupedSectionRadius,
          elevation: metrics.elevationNone,
          padding: EdgeInsets.all(metrics.spacingMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    DaywellIcons.wallet,
                    size: DaywellIconSize.lg,
                    color: semantic.tint,
                  ),
                  SizedBox(width: metrics.spacingCompact),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Add your first ETB account',
                          style: DaywellTypography.headline(
                            color: semantic.labelPrimary,
                          ),
                        ),
                        SizedBox(height: metrics.spacingXxs),
                        Text(
                          'Add accounts one at a time, then review all '
                          'balances before confirming.',
                          style: DaywellTypography.footnote(
                            color: semantic.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: metrics.spacingMd),
              DaywellButton.finance(
                label: 'Add an Account',
                leadingIcon: DaywellIcons.add,
                variant: DaywellFinanceButtonVariant.filled,
                size: DaywellFinanceButtonSize.large,
                fullWidth: true,
                onPressed: () => _openNewAccountEntry(
                  backTo: _SetupWizardStep.addAccountPrompt,
                ),
              ),
              if (_drafts.isNotEmpty) ...[
                SizedBox(height: metrics.spacingSm),
                DaywellButton.finance(
                  label: 'Continue with Added (${_drafts.length})',
                  trailingIcon: DaywellIcons.forward,
                  variant: DaywellFinanceButtonVariant.tinted,
                  size: DaywellFinanceButtonSize.medium,
                  fullWidth: true,
                  onPressed: () => setState(() {
                    _errorText = null;
                    _step = _SetupWizardStep.addAnotherOrContinue;
                  }),
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: metrics.spacingMd),
        DaywellGroupedSection(
          title: 'Quick Start Accounts',
          subtitle: 'Tap a template to enter its opening balance.',
          separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(
            context,
          ),
          children: [
            for (final preset in _presets)
              DaywellListRow(
                leadingIcon:
                    FinanceUiFormatters.accountSubTypeIcon(preset.subType),
                title: preset.name,
                subtitle: FinanceUiFormatters.accountSubTypeLabel(
                  preset.subType,
                ),
                showChevron: true,
                onTap: () => _openNewAccountEntry(
                  backTo: _SetupWizardStep.addAccountPrompt,
                  preset: preset,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildStepEnterDetails(BuildContext context) {
    final metrics = context.daywellMetrics;
    final isCreditCard = _subType == AccountSubType.creditCard;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellGroupedSection(
          title: _editingIndex == null ? 'Account Details' : 'Edit Account',
          children: [
            DaywellTextField.finance(
              style: DaywellFinanceTextFieldStyle.borderless,
              controller: _nameCtrl,
              label: 'Account Name',
              hintText: 'e.g. CBE, Telebirr, or Cash Wallet',
              isRequired: true,
              textInputAction: TextInputAction.next,
            ),
            DaywellDropdownField<AccountSubType>.finance(
              style: DaywellFinanceDropdownStyle.borderless,
              label: 'Account Kind',
              leadingIcon: FinanceUiFormatters.accountSubTypeIcon(_subType),
              value: _subType,
              items: const [
                DropdownMenuItem(
                  value: AccountSubType.bank,
                  child: Text('Bank Account (Liquid)'),
                ),
                DropdownMenuItem(
                  value: AccountSubType.cash,
                  child: Text('Cash Wallet (Liquid)'),
                ),
                DropdownMenuItem(
                  value: AccountSubType.mobileMoney,
                  child: Text('Mobile Money (Liquid)'),
                ),
                DropdownMenuItem(
                  value: AccountSubType.savingsVault,
                  child: Text('Savings Vault (Protected)'),
                ),
                DropdownMenuItem(
                  value: AccountSubType.creditCard,
                  child: Text('Credit Card (Short-Term Liability)'),
                ),
              ],
              onChanged: (val) {
                if (val != null) {
                  setState(() {
                    _subType = val;
                    _suggestionDismissed = false;
                  });
                }
              },
            ),
            DaywellTextField.finance(
              style: DaywellFinanceTextFieldStyle.borderless,
              controller: _balanceCtrl,
              label: isCreditCard
                  ? 'Current Amount Owed (ETB)'
                  : 'Opening Balance (ETB)',
              hintText: '0.00',
              helperText: 'Leave blank or 0.00 for a zero-balance account.',
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
            DaywellDatePickerField.finance(
              style: DaywellFinancePickerStyle.borderless,
              label: 'Opening Date',
              value: _openingDate,
              currentDate: CalendarDate.today(),
              showDualCalendar: true,
              useAmharic: false,
              onChanged: (CalendarDate? picked) {
                if (picked != null && mounted) {
                  setState(() => _openingDate = picked);
                }
              },
            ),
          ],
        ),
        if (_editingIndex == null && !_suggestionDismissed)
          Builder(
            builder: (_) {
              final stagedAccounts = <AccountModel>[
                ...widget.controller.state.accounts,
                for (final d in _drafts)
                  AccountModel(
                    id: d.id,
                    name: d.name,
                    type: d.accountType,
                    subType: d.subType,
                    currencyCode: 'ETB',
                    openingBalanceCents: d.openingBalanceCents,
                    openingBalanceDate: d.openingDate.toIsoString(),
                  ),
              ];
              final suggestionResult =
                  FinanceSmsBalanceSuggester.suggestForNewAccount(
                accountName: _nameCtrl.text,
                accountSubType: _subType,
                existingAccounts: stagedAccounts,
                smsDrafts: widget.controller.state.smsDrafts,
                rawInboxMessages: _rawInboxMessages,
                senderAliases:
                    widget.controller.state.smsScanCheckpoint.senderAliases,
                nowUtc: EthiopiaClock.nowUtc(),
              );
              final suggestion = suggestionResult.suggestion;
              final appliedKey = suggestion == null
                  ? ''
                  : '${suggestion.provider.dbValue}:'
                      '${suggestion.suggestedBalanceCents}:'
                      '${suggestion.balanceTimestampUtc.toIso8601String()}';
              return FinanceSmsBalanceSuggestionCard(
                result: suggestionResult,
                isApplied: suggestion != null &&
                    _suggestionAppliedKey == appliedKey &&
                    _balanceCtrl.text.trim() ==
                        FinanceUiFormatters.formatCentsAsInput(
                          suggestion.suggestedBalanceCents,
                        ),
                onUseSuggestion: (picked) {
                  setState(() {
                    _balanceCtrl.text = FinanceUiFormatters.formatCentsAsInput(
                      picked.suggestedBalanceCents,
                    );
                    _openingDate = picked.suggestedOpeningDate;
                    _suggestionAppliedKey =
                        '${picked.provider.dbValue}:'
                        '${picked.suggestedBalanceCents}:'
                        '${picked.balanceTimestampUtc.toIso8601String()}';
                    _errorText = null;
                  });
                },
                onDismiss: () {
                  setState(() => _suggestionDismissed = true);
                },
              );
            },
          ),
        SizedBox(height: metrics.spacingMd),
        _buildActionRow(
          context,
          onBack: handleBackStep,
          primary: DaywellButton.finance(
            label: _editingIndex == null ? 'Save Account' : 'Update Account',
            leadingIcon: DaywellIcons.check,
            variant: DaywellFinanceButtonVariant.filled,
            size: DaywellFinanceButtonSize.large,
            onPressed: _saveAccountDetails,
          ),
        ),
      ],
    );
  }

  Widget _buildStepAddAnotherOrContinue(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellGroupedSection(
          title: 'Added Accounts (${_drafts.length})',
          subtitle: 'Tap an account to edit its details.',
          separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(
            context,
          ),
          children: [
            for (var i = 0; i < _drafts.length; i++)
              _buildDraftAccountRow(
                context,
                draft: _drafts[i],
                onTap: () => _openEditAccountEntry(
                  i,
                  backTo: _SetupWizardStep.addAnotherOrContinue,
                  afterSaveTo: _SetupWizardStep.addAnotherOrContinue,
                ),
                trailingAccessory: DaywellIconButton(
                  icon: DaywellIcons.delete,
                  tooltip: 'Remove ${_drafts[i].name}',
                  semanticLabel: 'Remove ${_drafts[i].name}',
                  iconSize: DaywellIconSize.sm,
                  foregroundColor: semantic.destructive,
                  onPressed: () => _removeDraft(i),
                ),
              ),
          ],
        ),
        SizedBox(height: metrics.spacingCompact),
        DaywellButton.finance(
          label: 'Add Another Account',
          leadingIcon: DaywellIcons.add,
          variant: DaywellFinanceButtonVariant.tinted,
          size: DaywellFinanceButtonSize.medium,
          fullWidth: true,
          onPressed: () => _openNewAccountEntry(
            backTo: _SetupWizardStep.addAnotherOrContinue,
          ),
        ),
        SizedBox(height: metrics.spacingMd),
        _buildActionRow(
          context,
          onBack: handleBackStep,
          primary: DaywellButton.finance(
            label: 'Continue',
            trailingIcon: DaywellIcons.forward,
            variant: DaywellFinanceButtonVariant.filled,
            size: DaywellFinanceButtonSize.large,
            onPressed: _drafts.isEmpty
                ? () => setState(
                      () => _errorText = 'Add at least one account.',
                    )
                : () => setState(() {
                      _errorText = null;
                      _step = _SetupWizardStep.review;
                    }),
          ),
        ),
      ],
    );
  }

  Widget _buildStepReview(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    int totalLiquid = 0;
    int totalVault = 0;
    int totalCredit = 0;
    for (final d in _drafts) {
      if (d.subType.isLiquid) totalLiquid += d.openingBalanceCents;
      if (d.subType.isSavingsVault) totalVault += d.openingBalanceCents;
      if (d.subType.isCreditCard) totalCredit += d.openingBalanceCents;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellGroupedSection(
          title: 'Starting Balance Summary',
          showSeparators: false,
          cardPadding: EdgeInsets.all(metrics.spacingMd),
          children: [
            FinanceMetricRow(
              label: 'Everyday Cash',
              value: FinanceUiFormatters.formatEtbCents(totalLiquid),
              valueTone: FinanceAmountTone.income,
            ),
            FinanceMetricRow(
              label: 'Protected Vaults (Excluded from Available to Spend)',
              value: FinanceUiFormatters.formatEtbCents(totalVault),
              valueTone: FinanceAmountTone.transfer,
            ),
            if (totalCredit > 0)
              FinanceMetricRow(
                label: 'Credit Card Liability',
                value: '-${FinanceUiFormatters.formatEtbCents(totalCredit)}',
                valueTone: FinanceAmountTone.expense,
              ),
          ],
        ),
        SizedBox(height: metrics.spacingCompact),
        DaywellGroupedSection(
          title: 'Accounts to Confirm (${_drafts.length})',
          subtitle: 'Tap any account to edit details before confirming.',
          footerText:
              'Opening balances are posted only after you confirm setup.',
          separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(
            context,
          ),
          children: [
            for (var i = 0; i < _drafts.length; i++)
              _buildDraftAccountRow(
                context,
                draft: _drafts[i],
                showChevron: true,
                onTap: _isSaving
                    ? null
                    : () => _openEditAccountEntry(
                          i,
                          backTo: _SetupWizardStep.review,
                          afterSaveTo: _SetupWizardStep.review,
                        ),
                statusIndicator: _drafts[i].openingBalanceCents == 0
                    ? const DaywellStatusBadge.finance(
                        label: 'Zero balance',
                        neutral: true,
                        showIcon: false,
                        compact: true,
                      )
                    : null,
              ),
          ],
        ),
        SizedBox(height: metrics.spacingMd),
        _buildActionRow(
          context,
          onBack: _isSaving ? null : handleBackStep,
          primary: DaywellButton.finance(
            label: 'Confirm Setup',
            leadingIcon: DaywellIcons.checkCircleOutline,
            variant: DaywellFinanceButtonVariant.filled,
            size: DaywellFinanceButtonSize.large,
            isLoading: _isSaving,
            onPressed: _isSaving ? null : _finishSetup,
          ),
        ),
        SizedBox(height: metrics.spacingSm),
        Text(
          'Zero-balance accounts create no opening-balance entry.',
          textAlign: TextAlign.center,
          style: DaywellTypography.caption1(color: semantic.labelSecondary),
        ),
      ],
    );
  }

  Widget _buildDraftAccountRow(
    BuildContext context, {
    required _SetupAccountDraft draft,
    VoidCallback? onTap,
    Widget? trailingAccessory,
    Widget? statusIndicator,
    bool showChevron = false,
  }) {
    final semantic = context.daywellColors;
    final isLiability = draft.subType == AccountSubType.creditCard &&
        draft.openingBalanceCents > 0;
    final formattedValue = isLiability
        ? '-${FinanceUiFormatters.formatEtbCents(draft.openingBalanceCents)}'
        : FinanceUiFormatters.formatEtbCents(draft.openingBalanceCents);
    final openedDate = SharedDateFormatter.formatDual(
      draft.openingDate,
      useAmharic: false,
    );

    return DaywellListRow(
      leadingIcon: FinanceUiFormatters.accountSubTypeIcon(draft.subType),
      title: draft.name,
      subtitle:
          '${FinanceUiFormatters.accountSubTypeLabel(draft.subType)} · $openedDate',
      trailingValue: formattedValue,
      trailingValueColor:
          isLiability ? semantic.expense : semantic.labelPrimary,
      statusIndicator: statusIndicator,
      trailingAccessory: trailingAccessory,
      showChevron: showChevron,
      onTap: onTap,
    );
  }

  Widget _buildActionRow(
    BuildContext context, {
    required VoidCallback? onBack,
    required Widget primary,
  }) {
    final metrics = context.daywellMetrics;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final stack = constraints.hasBoundedWidth &&
            (constraints.maxWidth < 300.0 || textScale >= 1.6);
        final backBtn = DaywellButton.finance(
          label: 'Back',
          leadingIcon: DaywellIcons.back,
          variant: DaywellFinanceButtonVariant.gray,
          size: DaywellFinanceButtonSize.large,
          fullWidth: stack,
          onPressed: onBack,
        );
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              primary,
              SizedBox(height: metrics.spacingSm),
              backBtn,
            ],
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            backBtn,
            SizedBox(width: metrics.spacingSm),
            Flexible(child: primary),
          ],
        );
      },
    );
  }
}
