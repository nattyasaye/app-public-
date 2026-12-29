import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../widgets/finance/finance_modal_theme.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/finance/finance_transaction_detail_sheet.dart';
import '../../widgets/finance/people_balances_cards.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_formatters.dart';

enum _AddBalanceMode { cashNow, openingBefore }

/// Modal sheets and confirmation dialogs for Stage P5 People & Balances.
class PeopleBalancesSheets {
  const PeopleBalancesSheets._();

  static const String feeHelperText =
      "Your expense only — this does not change the person's balance.";

  static const List<(String value, String label)> _partyTypeChoices = [
    ('person', 'Person'),
    ('friend', 'Friend'),
    ('colleague', 'Colleague'),
    ('merchant', 'Merchant'),
    ('organization', 'Organization'),
  ];

  static PartyModel? _findDuplicatePartyName(
    List<PartyModel> parties,
    String candidateName, {
    String? excludePartyId,
  }) {
    final normalized = candidateName.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    for (final p in parties) {
      if (excludePartyId != null && p.id == excludePartyId) continue;
      if (p.name.trim().toLowerCase() == normalized) {
        return p;
      }
    }
    return null;
  }

  /// Creates or edits a person (`PartyModel`), warning without blocking on
  /// duplicate names.
  static Future<PartyModel?> showPartyFormSheet(
    BuildContext context, {
    required FinanceController controller,
    PartyModel? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    var partyType = existing?.partyType ?? 'person';
    var isSaving = false;
    String? error;

    final typeItems = <DropdownMenuItem<String>>[
      for (final entry in _partyTypeChoices)
        DropdownMenuItem<String>(value: entry.$1, child: Text(entry.$2)),
      if (!_partyTypeChoices.any((e) => e.$1 == partyType))
        DropdownMenuItem<String>(
          value: partyType,
          child: Text(PeopleBalancesUiHelpers.formatPartyType(partyType)),
        ),
    ];

    return showFinanceModalBottomSheet<PartyModel?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [nameCtrl, phoneCtrl, notesCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final duplicate = _findDuplicatePartyName(
              controller.state.parties,
              nameCtrl.text,
              excludePartyId: existing?.id,
            );
            return Padding(
              padding: EdgeInsets.only(
                left: SharedDesignTokens.spacingMd,
                right: SharedDesignTokens.spacingMd,
                top: SharedDesignTokens.spacingMd,
                bottom: MediaQuery.viewInsetsOf(ctx).bottom +
                    SharedDesignTokens.spacingMd,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      existing == null ? 'New Person' : 'Edit Person',
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellStatusBanner(
                        message: error!,
                        tone: DaywellStatusTone.error,
                      ),
                    ],
                    if (duplicate != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellStatusBanner(
                        key: const ValueKey<String>(
                          'pb_duplicate_party_warning',
                        ),
                        message:
                            'A person named "${duplicate.name}" already exists'
                            '${duplicate.isArchived ? ' (archived)' : ''}. '
                            'You can still save if this is a different person.',
                        tone: DaywellStatusTone.warning,
                      ),
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      key: const ValueKey<String>('pb_party_name_field'),
                      controller: nameCtrl,
                      label: 'Name',
                      hintText: 'e.g. Abebe Kebede',
                      isRequired: true,
                      onChanged: (_) => setModalState(() {}),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellDropdownField<String>(
                      key: const ValueKey<String>('pb_party_type_field'),
                      label: 'Type',
                      value: partyType,
                      items: typeItems,
                      onChanged: (v) {
                        if (v != null) setModalState(() => partyType = v);
                      },
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      key: const ValueKey<String>('pb_party_phone_field'),
                      controller: phoneCtrl,
                      label: 'Phone (optional)',
                      keyboardType: TextInputType.phone,
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      key: const ValueKey<String>('pb_party_notes_field'),
                      controller: notesCtrl,
                      label: 'Notes (optional)',
                      maxLines: 3,
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    DaywellButton(
                      key: const ValueKey<String>('pb_party_save_btn'),
                      label:
                          existing == null ? 'Create Person' : 'Save Changes',
                      fullWidth: true,
                      isLoading: isSaving,
                      onPressed: isSaving
                          ? null
                          : () async {
                              final cleanName = nameCtrl.text.trim();
                              if (cleanName.isEmpty) {
                                setModalState(
                                  () => error = 'Enter a person name.',
                                );
                                return;
                              }
                              setModalState(() {
                                isSaving = true;
                                error = null;
                              });
                              final cleanPhone = phoneCtrl.text.trim().isEmpty
                                  ? null
                                  : phoneCtrl.text.trim();
                              final cleanNotes = notesCtrl.text.trim().isEmpty
                                  ? null
                                  : notesCtrl.text.trim();
                              PartyModel? savedParty;
                              if (existing == null) {
                                savedParty = await controller.createParty(
                                  name: cleanName,
                                  partyType: partyType,
                                  phone: cleanPhone,
                                  notes: cleanNotes,
                                );
                              } else {
                                final updatedModel = PartyModel(
                                  id: existing.id,
                                  name: cleanName,
                                  partyType: partyType,
                                  phone: cleanPhone,
                                  notes: cleanNotes,
                                  isArchived: existing.isArchived,
                                  createdAt: existing.createdAt,
                                  updatedAt: EthiopiaClock.nowUtc(),
                                );
                                await controller.updateParty(updatedModel);
                                if (controller.state.errorMessage == null) {
                                  savedParty = updatedModel;
                                }
                              }
                              final err = controller.state.errorMessage;
                              if (err != null || savedParty == null) {
                                if (ctx.mounted) {
                                  setModalState(() {
                                    isSaving = false;
                                    error = err ?? 'Unable to save person.';
                                  });
                                }
                                return;
                              }
                              if (sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop(savedParty);
                              }
                            },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Unified Add Balance sheet supporting:
  /// - Direction: Someone owes me (`receivable`) vs I owe someone (`payable`)
  /// - Mode A: Money moved now (`lendMoney` / `borrowMoney`)
  /// - Mode B: Existing balance from before (`recordOpeningDebt`)
  static Future<DebtModel?> showAddBalanceSheet(
    BuildContext context, {
    required FinanceController controller,
    String? preselectedPartyId,
    DebtType initialDirection = DebtType.receivable,
  }) async {
    final state = controller.state;
    final accounts = state.activeEtbSpendableAccounts;
    final activeParties =
        state.parties.where((p) => !p.isArchived).toList(growable: false);

    var direction = initialDirection;
    var mode = _AddBalanceMode.cashNow;
    String? accountId = accounts.isNotEmpty ? accounts.first.id : null;
    String? partyId = preselectedPartyId != null &&
            activeParties.any((p) => p.id == preselectedPartyId)
        ? preselectedPartyId
        : (activeParties.isNotEmpty ? activeParties.first.id : null);
    var isUnassigned = partyId == null && direction == DebtType.receivable;
    var creatingNewParty = false;

    final amountCtrl = TextEditingController();
    final feeCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final newPartyNameCtrl = TextEditingController();
    final newPartyPhoneCtrl = TextEditingController();
    String feeCategoryId = SystemControlAccounts.feeCategoryId;

    var date = CalendarDate.today();
    var movementDate = CalendarDate.today();
    CalendarDate? dueDate;
    var isSaving = false;
    String? error;

    final feeCatItems = FinanceUiFormatters.buildFeeCategoryDropdownItems(
      state.categories,
      preserveCategoryId: feeCategoryId,
    );

    return showFinanceModalBottomSheet<DebtModel?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [
          amountCtrl,
          feeCtrl,
          descCtrl,
          newPartyNameCtrl,
          newPartyPhoneCtrl,
        ],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final semantic = ctx.daywellColors;
            final textTheme = Theme.of(ctx).textTheme;
            final isReceivable = direction == DebtType.receivable;
            final isCashMode = mode == _AddBalanceMode.cashNow;
            final parsedFee = feeCtrl.text.trim().isEmpty
                ? 0
                : (FinanceUiFormatters.parseEtbToCents(feeCtrl.text) ?? 0);
            final duplicateNewParty = creatingNewParty
                ? _findDuplicatePartyName(
                    controller.state.parties,
                    newPartyNameCtrl.text,
                  )
                : null;
            final hasFeeCat = feeCatItems.any((i) => i.value == feeCategoryId);
            final fallbackFeeCat = feeCatItems.isEmpty
                ? feeCategoryId
                : (feeCatItems.first.value ?? feeCategoryId);
            final selectedFeeCat = hasFeeCat ? feeCategoryId : fallbackFeeCat;

            return Padding(
              padding: EdgeInsets.only(
                left: SharedDesignTokens.spacingMd,
                right: SharedDesignTokens.spacingMd,
                top: SharedDesignTokens.spacingMd,
                bottom: MediaQuery.viewInsetsOf(ctx).bottom +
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
                                'Add Balance',
                                style: textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                isCashMode
                                    ? (isReceivable
                                        ? 'Money leaving your account increases what they owe you.'
                                        : 'Money entering your account increases what you owe them.')
                                    : (isReceivable
                                        ? 'Logs a prior amount owed to you without moving cash.'
                                        : 'Logs a prior amount you owe without moving cash.'),
                                style: textTheme.bodySmall?.copyWith(
                                  color: semantic.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const FinanceInfoButton(
                          title: 'About Adding a Balance',
                          message:
                              'Choose whether someone owes you or you owe them, then record either money moving today or a pre-existing balance.',
                        ),
                      ],
                    ),
                    if (error != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellStatusBanner(
                        message: error!,
                        tone: DaywellStatusTone.error,
                      ),
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Text(
                      'Direction',
                      style: textTheme.labelMedium?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      runSpacing: SharedDesignTokens.spacingXs,
                      children: [
                        ChoiceChip(
                          key: const ValueKey<String>('pb_dir_receivable_chip'),
                          label: const Text('Someone owes me'),
                          selected: isReceivable,
                          onSelected: (_) => setModalState(() {
                            direction = DebtType.receivable;
                            error = null;
                          }),
                        ),
                        ChoiceChip(
                          key: const ValueKey<String>('pb_dir_payable_chip'),
                          label: const Text('I owe someone'),
                          selected: !isReceivable,
                          onSelected: (_) => setModalState(() {
                            direction = DebtType.payable;
                            if (isUnassigned) {
                              isUnassigned = false;
                              if (activeParties.isEmpty) {
                                creatingNewParty = true;
                              } else {
                                partyId ??= activeParties.first.id;
                              }
                            }
                            error = null;
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Text(
                      'Balance Mode',
                      style: textTheme.labelMedium?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      runSpacing: SharedDesignTokens.spacingXs,
                      children: [
                        ChoiceChip(
                          key: const ValueKey<String>('pb_mode_cash_chip'),
                          label: const Text('Money moved now'),
                          selected: isCashMode,
                          onSelected: (_) => setModalState(() {
                            mode = _AddBalanceMode.cashNow;
                            error = null;
                          }),
                        ),
                        ChoiceChip(
                          key: const ValueKey<String>('pb_mode_opening_chip'),
                          label: const Text('Existing balance from before'),
                          selected: !isCashMode,
                          onSelected: (_) => setModalState(() {
                            mode = _AddBalanceMode.openingBefore;
                            error = null;
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    if (!isCashMode) ...[
                      const DaywellStatusBanner.financeCompact(
                        key: ValueKey<String>('pb_opening_mode_banner'),
                        message:
                            'Prior balance only · No cash movement, income, or expense posted.',
                        tone: DaywellStatusTone.info,
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                    ] else if (accounts.isEmpty) ...[
                      const DaywellStatusBanner(
                        message:
                            'No active spendable ETB account is available. Add an ETB account or use "Existing balance from before".',
                        tone: DaywellStatusTone.warning,
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                    ] else ...[
                      DaywellDropdownField<String>(
                        key: const ValueKey<String>('pb_cash_account_field'),
                        label: isReceivable
                            ? 'Source ETB Account (Money left from)'
                            : 'Destination ETB Account (Money entered)',
                        value: accounts.any((a) => a.id == accountId)
                            ? accountId
                            : accounts.first.id,
                        isRequired: true,
                        items: [
                          for (final a in accounts)
                            DropdownMenuItem<String>(
                              value: a.id,
                              child: Text(
                                a.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setModalState(() => accountId = v),
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                    ],
                    // Person Selection (Unassigned allowed ONLY for receivable)
                    if (isReceivable)
                      DaywellSwitchTile(
                        key: const ValueKey<String>(
                          'pb_unassigned_toggle',
                        ),
                        title: 'Leave unassigned (identify person later)',
                        subtitle:
                            'Allowed only when someone owes you; can be assigned later.',
                        value: isUnassigned,
                        contentPadding: EdgeInsets.zero,
                        onChanged: (v) => setModalState(() {
                          isUnassigned = v;
                          if (v) creatingNewParty = false;
                        }),
                      ),
                    if (!isUnassigned) ...[
                      if (!creatingNewParty && activeParties.isNotEmpty) ...[
                        DaywellDropdownField<String>(
                          key: const ValueKey<String>('pb_person_dropdown'),
                          label: 'Person',
                          isRequired: !isReceivable,
                          value: activeParties.any((p) => p.id == partyId)
                              ? partyId
                              : activeParties.first.id,
                          items: [
                            for (final p in activeParties)
                              DropdownMenuItem<String>(
                                value: p.id,
                                child: Text(
                                  p.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) => setModalState(() => partyId = v),
                        ),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: DaywellButton(
                            label: '+ Create New Person',
                            variant: DaywellButtonVariant.text,
                            size: DaywellButtonSize.compact,
                            onPressed: () =>
                                setModalState(() => creatingNewParty = true),
                          ),
                        ),
                      ] else ...[
                        if (duplicateNewParty != null) ...[
                          DaywellStatusBanner(
                            message:
                                'A person named "${duplicateNewParty.name}" already exists. You can still create this entry or choose the existing person.',
                            tone: DaywellStatusTone.warning,
                          ),
                          const SizedBox(height: SharedDesignTokens.spacingXs),
                        ],
                        DaywellTextField(
                          key: const ValueKey<String>(
                            'pb_inline_new_person_field',
                          ),
                          controller: newPartyNameCtrl,
                          label: 'New Person Name',
                          isRequired: true,
                          onChanged: (_) => setModalState(() {}),
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingSm),
                        DaywellTextField(
                          controller: newPartyPhoneCtrl,
                          label: 'Phone (optional)',
                          keyboardType: TextInputType.phone,
                        ),
                        if (activeParties.isNotEmpty)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: DaywellButton(
                              label: 'Choose Existing Person',
                              variant: DaywellButtonVariant.text,
                              size: DaywellButtonSize.compact,
                              onPressed: () =>
                                  setModalState(() => creatingNewParty = false),
                            ),
                          ),
                      ],
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                    ],
                    DaywellTextField(
                      key: const ValueKey<String>('pb_principal_field'),
                      controller: amountCtrl,
                      label: 'Principal Amount (ETB)',
                      hintText: '0.00',
                      isRequired: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setModalState(() {}),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      key: const ValueKey<String>('pb_description_field'),
                      controller: descCtrl,
                      label:
                          isCashMode ? 'Description' : 'Reason / Description',
                      hintText: isReceivable
                          ? (isCashMode
                              ? 'e.g. Lunch split or loan'
                              : 'e.g. Existing loan before Daywell')
                          : (isCashMode
                              ? 'e.g. Borrowed for travel'
                              : 'e.g. Prior unpaid balance'),
                      isRequired: !isCashMode,
                    ),
                    if (isCashMode) ...[
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      DaywellTextField(
                        key: const ValueKey<String>('pb_cash_fee_field'),
                        controller: feeCtrl,
                        label: 'Optional Transaction Fee (ETB)',
                        hintText: '0.00',
                        helperText: feeHelperText,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setModalState(() {}),
                      ),
                      if (parsedFee > 0 && feeCatItems.isNotEmpty) ...[
                        const SizedBox(
                          height: SharedDesignTokens.spacingCompact,
                        ),
                        DaywellDropdownField<String>(
                          label: 'Fee Category (Personal Expense)',
                          value: selectedFeeCat,
                          items: feeCatItems,
                          onChanged: (v) {
                            if (v != null) {
                              setModalState(() => feeCategoryId = v);
                            }
                          },
                        ),
                      ],
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                    Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      runSpacing: SharedDesignTokens.spacingXs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('Date: ${date.toIsoString()}'),
                        DaywellButton(
                          label: 'Change Date',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: () async {
                            final picked =
                                await FinanceUiFormatters.pickCalendarDate(
                              ctx,
                              initialDate: date,
                            );
                            if (picked != null) {
                              setModalState(() {
                                if (movementDate == date) {
                                  movementDate = picked;
                                }
                                date = picked;
                              });
                            }
                          },
                        ),
                        if (isCashMode) ...[
                          Text(
                            'Account Movement: ${movementDate.toIsoString()}',
                          ),
                          DaywellButton(
                            label: 'Change Movement',
                            variant: DaywellButtonVariant.text,
                            size: DaywellButtonSize.compact,
                            onPressed: () async {
                              final picked =
                                  await FinanceUiFormatters.pickCalendarDate(
                                ctx,
                                initialDate: movementDate,
                              );
                              if (picked != null) {
                                setModalState(() => movementDate = picked);
                              }
                            },
                          ),
                        ],
                        Text(
                          dueDate == null
                              ? 'Due: Optional'
                              : 'Due: ${dueDate!.toIsoString()}',
                        ),
                        DaywellButton(
                          label: dueDate == null ? 'Set Due' : 'Change Due',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: () async {
                            final picked =
                                await FinanceUiFormatters.pickCalendarDate(
                              ctx,
                              initialDate: dueDate ?? date.addDays(14),
                            );
                            if (picked != null) {
                              setModalState(() => dueDate = picked);
                            }
                          },
                        ),
                        if (dueDate != null)
                          DaywellButton(
                            label: 'Clear Due',
                            variant: DaywellButtonVariant.text,
                            size: DaywellButtonSize.compact,
                            onPressed: () =>
                                setModalState(() => dueDate = null),
                          ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    Builder(
                      builder: (_) {
                        final previewCents =
                            FinanceUiFormatters.parseEtbToCents(
                          amountCtrl.text,
                        );
                        if (previewCents == null || previewCents <= 0) {
                          return const SizedBox.shrink();
                        }
                        final whoLabel = isUnassigned
                            ? 'Unassigned'
                            : (creatingNewParty || activeParties.isEmpty
                                ? (newPartyNameCtrl.text.trim().isEmpty
                                    ? 'new person'
                                    : newPartyNameCtrl.text.trim())
                                : (activeParties
                                        .where((p) => p.id == partyId)
                                        .firstOrNull
                                        ?.name ??
                                    'person'));
                        final amountTxt =
                            FinanceUiFormatters.formatEtbCents(previewCents);
                        final dirTxt = isReceivable
                            ? '$whoLabel owes you $amountTxt'
                            : 'You owe $whoLabel $amountTxt';
                        final tailTxt = isCashMode
                            ? (parsedFee > 0
                                ? ' · +${FinanceUiFormatters.formatEtbCents(parsedFee)} your fee'
                                : '')
                            : ' · no cash moved';
                        return Padding(
                          padding: const EdgeInsets.only(
                            bottom: SharedDesignTokens.spacingSm,
                          ),
                          child: Text(
                            '$dirTxt$tailTxt',
                            key: const ValueKey<String>(
                              'pb_add_balance_preview_text',
                            ),
                            textAlign: TextAlign.center,
                            style: textTheme.bodySmall?.copyWith(
                              color: semantic.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        );
                      },
                    ),
                    DaywellButton(
                      key: const ValueKey<String>('pb_add_balance_submit_btn'),
                      label: isCashMode
                          ? (isReceivable
                              ? 'Record Loan Given'
                              : 'Record Loan Taken')
                          : 'Record Existing Balance',
                      fullWidth: true,
                      isLoading: isSaving,
                      onPressed: isSaving || (isCashMode && accounts.isEmpty)
                          ? null
                          : () async {
                              final principalCents =
                                  FinanceUiFormatters.parseEtbToCents(
                                amountCtrl.text,
                              );
                              if (principalCents == null ||
                                  principalCents <= 0) {
                                setModalState(
                                  () => error =
                                      'Enter a principal amount greater than 0.',
                                );
                                return;
                              }

                              int feeCents = 0;
                              if (isCashMode &&
                                  feeCtrl.text.trim().isNotEmpty) {
                                final parsed =
                                    FinanceUiFormatters.parseEtbToCents(
                                  feeCtrl.text,
                                );
                                if (parsed == null || parsed < 0) {
                                  setModalState(
                                    () => error =
                                        'Enter a valid non-negative fee.',
                                  );
                                  return;
                                }
                                feeCents = parsed;
                              }

                              final rawDesc = descCtrl.text.trim();
                              if (!isCashMode && rawDesc.isEmpty) {
                                setModalState(
                                  () => error =
                                      'Enter a description for the existing balance.',
                                );
                                return;
                              }

                              String? resolvedPartyId;
                              if (isUnassigned) {
                                if (!isReceivable) {
                                  setModalState(
                                    () => error =
                                        'A person is required when you owe someone.',
                                  );
                                  return;
                                }
                                resolvedPartyId = null;
                              } else if (creatingNewParty ||
                                  activeParties.isEmpty) {
                                final newName = newPartyNameCtrl.text.trim();
                                if (newName.isEmpty) {
                                  setModalState(
                                    () => error = 'Enter the person name.',
                                  );
                                  return;
                                }
                                setModalState(() {
                                  isSaving = true;
                                  error = null;
                                });
                                final created = await controller.createParty(
                                  name: newName,
                                  phone: newPartyPhoneCtrl.text.trim().isEmpty
                                      ? null
                                      : newPartyPhoneCtrl.text.trim(),
                                );
                                if (created == null) {
                                  if (ctx.mounted) {
                                    setModalState(() {
                                      isSaving = false;
                                      error = controller.state.errorMessage ??
                                          'Unable to create person.';
                                    });
                                  }
                                  return;
                                }
                                resolvedPartyId = created.id;
                              } else {
                                resolvedPartyId =
                                    partyId ?? activeParties.first.id;
                              }

                              setModalState(() {
                                isSaving = true;
                                error = null;
                              });

                              final effectiveDesc = rawDesc.isNotEmpty
                                  ? rawDesc
                                  : (isReceivable
                                      ? 'Money Lent'
                                      : 'Money Borrowed');

                              DebtModel? savedDebt;
                              if (isCashMode) {
                                if (isReceivable) {
                                  savedDebt = await controller.lendMoney(
                                    partyId: resolvedPartyId,
                                    sourceAccountId: accountId!,
                                    amountCents: principalCents,
                                    feeCents: feeCents,
                                    feeCategoryId:
                                        feeCents > 0 ? feeCategoryId : null,
                                    date: date,
                                    movementDate: movementDate,
                                    dueDate: dueDate,
                                    description: effectiveDesc,
                                  );
                                } else {
                                  savedDebt = await controller.borrowMoney(
                                    partyId: resolvedPartyId!,
                                    destinationAccountId: accountId!,
                                    amountCents: principalCents,
                                    feeCents: feeCents,
                                    feeCategoryId:
                                        feeCents > 0 ? feeCategoryId : null,
                                    date: date,
                                    movementDate: movementDate,
                                    dueDate: dueDate,
                                    description: effectiveDesc,
                                  );
                                }
                              } else {
                                savedDebt = await controller.recordOpeningDebt(
                                  debtType: direction,
                                  partyId: resolvedPartyId,
                                  principalCents: principalCents,
                                  date: date,
                                  dueDate: dueDate,
                                  description: effectiveDesc,
                                  currencyCode: 'ETB',
                                );
                              }

                              final err = controller.state.errorMessage;
                              if (savedDebt == null || err != null) {
                                if (ctx.mounted) {
                                  setModalState(() {
                                    isSaving = false;
                                    error = err ?? 'Unable to record balance.';
                                  });
                                }
                                return;
                              }
                              if (sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop(savedDebt);
                              }
                            },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Cash Settlement sheet separating Principal, Interest, and User Fee.
  static Future<bool> showCashSettlementSheet(
    BuildContext context, {
    required FinanceController controller,
    required DebtTimelineItem item,
  }) async {
    final debt = item.debt;
    final partyName = PeopleBalancesUiHelpers.partyDisplayNameForItem(item);
    final accounts = controller.state.activeEtbSpendableAccounts;
    String? accountId = accounts.isNotEmpty ? accounts.first.id : null;
    final principalCtrl = TextEditingController(
      text: FinanceUiFormatters.formatCentsAsInput(debt.outstandingCents),
    );
    final interestCtrl = TextEditingController();
    final feeCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String feeCategoryId = SystemControlAccounts.feeCategoryId;
    var date = CalendarDate.today();
    var isSaving = false;
    String? error;

    final feeCatItems = FinanceUiFormatters.buildFeeCategoryDropdownItems(
      controller.state.categories,
      preserveCategoryId: feeCategoryId,
    );

    final result = await showFinanceModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [principalCtrl, interestCtrl, feeCtrl, noteCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final semantic = ctx.daywellColors;
            final textTheme = Theme.of(ctx).textTheme;
            final pCents =
                FinanceUiFormatters.parseEtbToCents(principalCtrl.text) ?? 0;
            final iCents = interestCtrl.text.trim().isEmpty
                ? 0
                : (FinanceUiFormatters.parseEtbToCents(interestCtrl.text) ?? 0);
            final fCents = feeCtrl.text.trim().isEmpty
                ? 0
                : (FinanceUiFormatters.parseEtbToCents(feeCtrl.text) ?? 0);
            final netCashMoved = debt.debtType == DebtType.payable
                ? pCents + iCents + fCents
                : pCents + iCents - fCents;
            final hasFeeCat = feeCatItems.any((i) => i.value == feeCategoryId);
            final fallbackFeeCat = feeCatItems.isEmpty
                ? feeCategoryId
                : (feeCatItems.first.value ?? feeCategoryId);
            final selectedFeeCat = hasFeeCat ? feeCategoryId : fallbackFeeCat;

            return Padding(
              padding: EdgeInsets.only(
                left: SharedDesignTokens.spacingMd,
                right: SharedDesignTokens.spacingMd,
                top: SharedDesignTokens.spacingMd,
                bottom: MediaQuery.viewInsetsOf(ctx).bottom +
                    SharedDesignTokens.spacingMd,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Cash Settlement: $partyName',
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Outstanding: ${FinanceUiFormatters.formatEtbCents(debt.outstandingCents)} · '
                      '${debt.debtType == DebtType.payable ? 'Paying reduces what you owe $partyName.' : 'Receiving reduces what $partyName owes you.'}',
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellStatusBanner(
                        message: error!,
                        tone: DaywellStatusTone.error,
                      ),
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    if (accounts.isEmpty)
                      const DaywellStatusBanner(
                        message:
                            'Add an active spendable ETB account to record a cash settlement.',
                        tone: DaywellStatusTone.warning,
                      )
                    else ...[
                      DaywellDropdownField<String>(
                        key: const ValueKey<String>(
                          'pb_cash_settle_account_field',
                        ),
                        label: debt.debtType == DebtType.payable
                            ? 'Pay From ETB Account'
                            : 'Receive Into ETB Account',
                        value: accountId ?? accounts.first.id,
                        isRequired: true,
                        items: [
                          for (final a in accounts)
                            DropdownMenuItem<String>(
                              value: a.id,
                              child: Text(a.name),
                            ),
                        ],
                        onChanged: (v) => setModalState(() => accountId = v),
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      Wrap(
                        spacing: SharedDesignTokens.spacingSm,
                        children: [
                          DaywellButton(
                            label: 'Full Balance',
                            variant: DaywellButtonVariant.outlined,
                            size: DaywellButtonSize.compact,
                            onPressed: () {
                              principalCtrl.text =
                                  FinanceUiFormatters.formatCentsAsInput(
                                debt.outstandingCents,
                              );
                              setModalState(() {});
                            },
                          ),
                          if (debt.outstandingCents >= 200)
                            DaywellButton(
                              label: '50%',
                              variant: DaywellButtonVariant.outlined,
                              size: DaywellButtonSize.compact,
                              onPressed: () {
                                principalCtrl.text =
                                    FinanceUiFormatters.formatCentsAsInput(
                                  debt.outstandingCents ~/ 2,
                                );
                                setModalState(() {});
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellTextField(
                        key: const ValueKey<String>(
                          'pb_cash_settle_principal_field',
                        ),
                        controller: principalCtrl,
                        label: 'Principal Settled (ETB)',
                        isRequired: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setModalState(() {}),
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      DaywellTextField(
                        key: const ValueKey<String>(
                          'pb_cash_settle_interest_field',
                        ),
                        controller: interestCtrl,
                        label: 'Optional Interest (ETB)',
                        hintText: '0.00',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setModalState(() {}),
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      Divider(color: semantic.divider),
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      DaywellTextField(
                        key: const ValueKey<String>(
                          'pb_cash_settle_fee_field',
                        ),
                        controller: feeCtrl,
                        label: 'Optional Transaction Fee (ETB)',
                        hintText: '0.00',
                        helperText: feeHelperText,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setModalState(() {}),
                      ),
                      if (fCents > 0 && feeCatItems.isNotEmpty) ...[
                        const SizedBox(
                          height: SharedDesignTokens.spacingCompact,
                        ),
                        DaywellDropdownField<String>(
                          label: 'Fee Category (Personal Expense)',
                          value: selectedFeeCat,
                          items: feeCatItems,
                          onChanged: (v) {
                            if (v != null) {
                              setModalState(() => feeCategoryId = v);
                            }
                          },
                        ),
                      ],
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      DaywellTextField(
                        key: const ValueKey<String>(
                          'pb_cash_settle_note_field',
                        ),
                        controller: noteCtrl,
                        label: 'Description (optional)',
                        maxLines: 2,
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      Wrap(
                        spacing: SharedDesignTokens.spacingSm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('Settlement Date: ${date.toIsoString()}'),
                          DaywellButton(
                            label: 'Pick Date',
                            variant: DaywellButtonVariant.text,
                            size: DaywellButtonSize.compact,
                            onPressed: () async {
                              final picked =
                                  await FinanceUiFormatters.pickCalendarDate(
                                ctx,
                                initialDate: date,
                              );
                              if (picked != null) {
                                setModalState(() => date = picked);
                              }
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      DaywellCard.finance(
                        key: const ValueKey<String>(
                          'pb_cash_settle_breakdown_card',
                        ),
                        color: semantic.surfaceSubtle,
                        padding: const EdgeInsets.all(
                          SharedDesignTokens.spacingCompact,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Settlement Breakdown',
                              style: textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(
                              height: SharedDesignTokens.spacingXs,
                            ),
                            _SummaryLine(
                              label: 'Principal reduction (person balance)',
                              value: FinanceUiFormatters.formatEtbCents(pCents),
                            ),
                            _SummaryLine(
                              label: debt.debtType == DebtType.payable
                                  ? 'Interest expense'
                                  : 'Interest income',
                              value: FinanceUiFormatters.formatEtbCents(iCents),
                            ),
                            _SummaryLine(
                              label: 'Transaction fee (your expense only)',
                              value: FinanceUiFormatters.formatEtbCents(fCents),
                            ),
                            const Divider(height: 12),
                            _SummaryLine(
                              label: debt.debtType == DebtType.payable
                                  ? 'Total cash paid'
                                  : 'Net cash received',
                              value: FinanceUiFormatters.formatEtbCents(
                                netCashMoved,
                              ),
                              isBold: true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingMd),
                      DaywellButton(
                        key: const ValueKey<String>(
                          'pb_cash_settle_submit_btn',
                        ),
                        label: debt.debtType == DebtType.payable
                            ? 'Record Repayment Made'
                            : 'Record Repayment Received',
                        fullWidth: true,
                        isLoading: isSaving,
                        onPressed: isSaving
                            ? null
                            : () async {
                                final principal =
                                    FinanceUiFormatters.parseEtbToCents(
                                  principalCtrl.text,
                                );
                                final interestRaw = interestCtrl.text.trim();
                                final interest = interestRaw.isEmpty
                                    ? 0
                                    : FinanceUiFormatters.parseEtbToCents(
                                        interestRaw,
                                      );
                                final feeRaw = feeCtrl.text.trim();
                                final fee = feeRaw.isEmpty
                                    ? 0
                                    : FinanceUiFormatters.parseEtbToCents(
                                        feeRaw,
                                      );
                                if (principal == null ||
                                    principal <= 0 ||
                                    principal > debt.outstandingCents) {
                                  setModalState(
                                    () => error =
                                        'Enter principal between 0.01 and outstanding balance.',
                                  );
                                  return;
                                }
                                if (interest == null || interest < 0) {
                                  setModalState(
                                    () => error =
                                        'Enter valid non-negative interest.',
                                  );
                                  return;
                                }
                                if (fee == null || fee < 0) {
                                  setModalState(
                                    () =>
                                        error = 'Enter valid non-negative fee.',
                                  );
                                  return;
                                }
                                setModalState(() {
                                  isSaving = true;
                                  error = null;
                                });
                                final cleanNote = noteCtrl.text.trim();
                                final desc = cleanNote.isEmpty
                                    ? 'Settlement: $partyName'
                                    : 'Settlement: $partyName — $cleanNote';
                                await controller.recordDoubleEntrySettlement(
                                  debt: debt,
                                  settlementAssetAccountId: accountId!,
                                  allocatedCents: principal,
                                  interestCents: interest,
                                  feeCents: fee,
                                  feeCategoryId: fee > 0 ? feeCategoryId : null,
                                  settlementDate: date.toIsoString(),
                                  description: desc,
                                );
                                final err = controller.state.errorMessage;
                                if (err != null) {
                                  if (ctx.mounted) {
                                    setModalState(() {
                                      isSaving = false;
                                      error = err;
                                    });
                                  }
                                  return;
                                }
                                if (sheetCtx.mounted) {
                                  Navigator.of(sheetCtx).pop(true);
                                }
                              },
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    return result ?? false;
  }

  /// Consolidated multi-loan cash repayment sheet for one person and one
  /// direction (`receivable` or `payable`).
  ///
  /// Uses [DoubleEntryEngine.planDebtSettlementAllocations] for deterministic
  /// oldest-first preview and manual validation, and persists atomically via
  /// [FinanceController.recordMultiDebtSettlement].
  static Future<MultiDebtSettlementBuildResult?> showMultiDebtSettlementSheet(
    BuildContext context, {
    required FinanceController controller,
    required PersonBalanceSummary person,
    required DebtType debtType,
  }) async {
    final partyId = person.party.id;
    final partyName = person.party.name;
    final isReceivable = debtType == DebtType.receivable;
    final initialState = controller.state;
    final initialAccounts = initialState.activeEtbSpendableAccounts;
    String? accountId =
        initialAccounts.isNotEmpty ? initialAccounts.first.id : null;
    bool hadExplicitAccount = accountId != null;

    ({
      List<({DebtModel debt, String originDate, int outstandingCents})> rows,
      int totalEligibleCents,
      String? planWarning,
    }) resolveEligibleRows(FinanceModuleState liveState) {
      final entryById = <String, JournalEntryModel>{
        for (final e in liveState.journalEntries) e.id: e,
      };
      final candidates = liveState.debts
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
        return (
          rows: const <({
            DebtModel debt,
            String originDate,
            int outstandingCents,
          })>[],
          totalEligibleCents: 0,
          planWarning: null,
        );
      }

      try {
        final baselinePlan = DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: partyId,
          debtType: debtType,
          repaymentPrincipalCents: rawTotal,
          debts: liveState.debts,
          entries: liveState.journalEntries,
          postings: liveState.postings,
          accounts: liveState.accounts,
          existingAllocations: liveState.settlementAllocations,
          strategy: DebtAllocationStrategy.oldestFirst,
        );
        final rows = <({
          DebtModel debt,
          String originDate,
          int outstandingCents,
        })>[
          for (final alloc in baselinePlan.allocations)
            (
              debt: alloc.debt,
              originDate: alloc.originOccurrenceDate,
              outstandingCents: alloc.reconciledOutstandingBeforeCents,
            ),
        ];
        final total = rows.fold<int>(
          0,
          (sum, row) => sum + row.outstandingCents,
        );
        return (rows: rows, totalEligibleCents: total, planWarning: null);
      } on DoubleEntryValidationError catch (e) {
        return (
          rows: const <({
            DebtModel debt,
            String originDate,
            int outstandingCents,
          })>[],
          totalEligibleCents: 0,
          planWarning: e.message,
        );
      }
    }

    final initialEligible = resolveEligibleRows(initialState);
    final initialTotalCents = initialEligible.totalEligibleCents;
    final initialDebtIds = {
      for (final row in initialEligible.rows) row.debt.id,
    };
    final initialOutstandingById = <String, int>{
      for (final row in initialEligible.rows) row.debt.id: row.outstandingCents,
    };

    final principalCtrl = TextEditingController(
      text: initialTotalCents > 0
          ? FinanceUiFormatters.formatCentsAsInput(initialTotalCents)
          : '',
    );
    final interestCtrl = TextEditingController();
    final feeCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final manualControllers = <String, TextEditingController>{
      for (final row in initialEligible.rows)
        row.debt.id: TextEditingController(),
    };
    String feeCategoryId = SystemControlAccounts.feeCategoryId;
    var strategy = DebtAllocationStrategy.oldestFirst;
    var date = CalendarDate.today();
    var isSaving = false;
    String? error = initialEligible.planWarning;

    final disposables = <ChangeNotifier>[
      principalCtrl,
      interestCtrl,
      feeCtrl,
      noteCtrl,
      ...manualControllers.values,
    ];

    TextEditingController controllerForDebt(String debtId) {
      final existing = manualControllers[debtId];
      if (existing != null) return existing;
      final created = TextEditingController();
      manualControllers[debtId] = created;
      disposables.add(created);
      return created;
    }

    return showFinanceModalBottomSheet<MultiDebtSettlementBuildResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: disposables,
        child: ListenableBuilder(
          listenable: controller,
          builder: (listenableCtx, _) => StatefulBuilder(
            builder: (ctx, setModalState) {
              final semantic = ctx.daywellColors;
              final textTheme = Theme.of(ctx).textTheme;
              final liveState = controller.state;
              final accounts = liveState.activeEtbSpendableAccounts;
              final liveEligible = resolveEligibleRows(liveState);
              final eligibleRows = liveEligible.rows;
              final totalEligibleCents = liveEligible.totalEligibleCents;
              final liveDebtIds = {for (final row in eligibleRows) row.debt.id};
              final liveStateChangedWarning = () {
                final hadEditedRemovedLoan = manualControllers.entries.any(
                  (entry) =>
                      !liveDebtIds.contains(entry.key) &&
                      entry.value.text.trim().isNotEmpty,
                );
                if (hadEditedRemovedLoan) {
                  return 'One or more loans you allocated to were settled, voided, or became ineligible. Review the remaining loans before confirming.';
                }
                final lostInitialLoan =
                    initialDebtIds.any((id) => !liveDebtIds.contains(id));
                final balanceChanged = eligibleRows.any(
                  (row) =>
                      initialOutstandingById.containsKey(row.debt.id) &&
                      initialOutstandingById[row.debt.id] !=
                          row.outstandingCents,
                );
                if (eligibleRows.isNotEmpty &&
                    (lostInitialLoan || balanceChanged)) {
                  return 'Eligible loan balances changed while this sheet was open. Review the updated amounts before confirming.';
                }
                return null;
              }();

              // Keep account selection synchronized with active ETB accounts;
              // never silently substitute another account if the user's
              // selected account disappears mid-session.
              final hasSelectedAccount = accountId != null &&
                  accounts.any((a) => a.id == accountId);
              final String? effectiveAccountId =
                  hasSelectedAccount ? accountId : null;
              final accountUnavailableWarning =
                  hadExplicitAccount && !hasSelectedAccount && accounts.isNotEmpty
                      ? 'The previously selected account is no longer available. Choose an active ETB account to continue.'
                      : null;

              final feeCatItems =
                  FinanceUiFormatters.buildFeeCategoryDropdownItems(
                liveState.categories,
                preserveCategoryId: feeCategoryId,
              );
              final hasFeeCat =
                  feeCatItems.any((i) => i.value == feeCategoryId);
              final fallbackFeeCat = feeCatItems.isEmpty
                  ? feeCategoryId
                  : (feeCatItems.first.value ?? feeCategoryId);
              final selectedFeeCat = hasFeeCat ? feeCategoryId : fallbackFeeCat;

              final principalRaw = principalCtrl.text.trim();
              final parsedPrincipal = principalRaw.isEmpty
                  ? null
                  : FinanceUiFormatters.parseEtbToCents(principalRaw);
              final hasPrincipalError = principalRaw.isNotEmpty &&
                  (parsedPrincipal == null || parsedPrincipal <= 0);
              final pCents =
                  (parsedPrincipal != null && parsedPrincipal > 0)
                      ? parsedPrincipal
                      : 0;

              final interestRaw = interestCtrl.text.trim();
              final parsedInterest = interestRaw.isEmpty
                  ? 0
                  : FinanceUiFormatters.parseEtbToCents(interestRaw);
              final hasInterestError = interestRaw.isNotEmpty &&
                  (parsedInterest == null || parsedInterest < 0);

              final feeRaw = feeCtrl.text.trim();
              final parsedFee = feeRaw.isEmpty
                  ? 0
                  : FinanceUiFormatters.parseEtbToCents(feeRaw);
              final hasFeeError =
                  feeRaw.isNotEmpty && (parsedFee == null || parsedFee < 0);

              final hasBreakdownInputError = principalRaw.isEmpty ||
                  hasPrincipalError ||
                  hasInterestError ||
                  hasFeeError;
              final int? netCashMoved = hasBreakdownInputError
                  ? null
                  : (isReceivable
                      ? pCents + parsedInterest! - parsedFee!
                      : pCents + parsedInterest! + parsedFee!);

              // Live oldest-first preview via Stage 2A domain planner.
              MultiDebtSettlementPlan? oldestFirstPreview;
              String? previewError;
              if (strategy == DebtAllocationStrategy.oldestFirst &&
                  eligibleRows.isNotEmpty &&
                  parsedPrincipal != null &&
                  parsedPrincipal > 0) {
                try {
                  oldestFirstPreview =
                      DoubleEntryEngine.planDebtSettlementAllocations(
                    partyId: partyId,
                    debtType: debtType,
                    repaymentPrincipalCents: parsedPrincipal,
                    debts: liveState.debts,
                    entries: liveState.journalEntries,
                    postings: liveState.postings,
                    accounts: liveState.accounts,
                    existingAllocations: liveState.settlementAllocations,
                    strategy: DebtAllocationStrategy.oldestFirst,
                  );
                } on DoubleEntryValidationError catch (e) {
                  previewError = e.message;
                }
              }

              // Live manual allocation totals and per-loan validation
              // strictly restricted to currently eligible live loans.
              final manualPerLoanErrors = <String, String>{};
              final manualInputs = <ManualDebtAllocationInput>[];
              var manualAllocatedTotal = 0;
              var hasManualInputError = false;
              for (final row in eligibleRows) {
                final raw = controllerForDebt(row.debt.id).text.trim();
                if (raw.isEmpty) continue;
                final parsed = FinanceUiFormatters.parseEtbToCents(raw);
                if (parsed == null || parsed < 0) {
                  manualPerLoanErrors[row.debt.id] = 'Enter a valid amount.';
                  hasManualInputError = true;
                  continue;
                }
                if (parsed == 0) continue;
                if (parsed > row.outstandingCents) {
                  manualPerLoanErrors[row.debt.id] =
                      'Exceeds ${FinanceUiFormatters.formatEtbCents(row.outstandingCents)} remaining.';
                  hasManualInputError = true;
                }
                manualAllocatedTotal += parsed;
                manualInputs.add(
                  ManualDebtAllocationInput(
                    debtId: row.debt.id,
                    allocatedCents: parsed,
                  ),
                );
              }
              final manualRemainderCents = pCents - manualAllocatedTotal;
              final manualReconciled = !hasManualInputError &&
                  manualInputs.isNotEmpty &&
                  parsedPrincipal != null &&
                  parsedPrincipal > 0 &&
                  manualRemainderCents == 0;

              final canSubmit = !isSaving &&
                  eligibleRows.isNotEmpty &&
                  liveEligible.planWarning == null &&
                  effectiveAccountId != null &&
                  !hasBreakdownInputError &&
                  (strategy == DebtAllocationStrategy.oldestFirst
                      ? (previewError == null && oldestFirstPreview != null)
                      : manualReconciled);

              return PopScope(
                canPop: !isSaving,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: SharedDesignTokens.spacingMd,
                    right: SharedDesignTokens.spacingMd,
                    top: SharedDesignTokens.spacingMd,
                    bottom: MediaQuery.viewInsetsOf(ctx).bottom +
                        SharedDesignTokens.spacingMd,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          isReceivable
                              ? 'Collect Repayment: $partyName'
                              : 'Pay Back Debt: $partyName',
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Total ${isReceivable ? 'owed to you' : 'you owe'}: '
                          '${FinanceUiFormatters.formatEtbCents(totalEligibleCents)} '
                          'across ${eligibleRows.length} active record(s).',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                        if (error != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            key: const ValueKey<String>(
                              'pb_multi_settle_error_banner',
                            ),
                            message: error!,
                            tone: DaywellStatusTone.error,
                          ),
                        ],
                        if (liveEligible.planWarning != null &&
                            liveEligible.planWarning != error) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            key: const ValueKey<String>(
                              'pb_multi_live_plan_warning_banner',
                            ),
                            message: liveEligible.planWarning!,
                            tone: DaywellStatusTone.warning,
                          ),
                        ],
                        if (liveStateChangedWarning != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            key: const ValueKey<String>(
                              'pb_multi_live_state_warning_banner',
                            ),
                            message: liveStateChangedWarning,
                            tone: DaywellStatusTone.warning,
                          ),
                        ],
                        if (accountUnavailableWarning != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            key: const ValueKey<String>(
                              'pb_multi_account_unavailable_banner',
                            ),
                            message: accountUnavailableWarning,
                            tone: DaywellStatusTone.warning,
                          ),
                        ],
                        const SizedBox(
                          height: SharedDesignTokens.spacingCompact,
                        ),
                        if (eligibleRows.isEmpty)
                          DaywellStatusBanner(
                            key: const ValueKey<String>(
                              'pb_multi_no_eligible_banner',
                            ),
                            message: liveEligible.planWarning != null
                                ? 'Repayment cannot be completed until eligible ETB balances are verified.'
                                : 'No eligible active ETB balances remain for this person and direction.',
                            tone: DaywellStatusTone.warning,
                          )
                        else if (accounts.isEmpty)
                          const DaywellStatusBanner(
                            key: ValueKey<String>(
                              'pb_multi_no_accounts_banner',
                            ),
                            message:
                                'Add an active spendable ETB account to record a repayment.',
                            tone: DaywellStatusTone.warning,
                          )
                        else ...[
                          DaywellDropdownField<String>(
                            key: const ValueKey<String>(
                              'pb_multi_settle_account_field',
                            ),
                            label: isReceivable
                                ? 'Receive Into ETB Account'
                                : 'Pay From ETB Account',
                            hintText: 'Select an active ETB account',
                            value: effectiveAccountId,
                            errorText: accountUnavailableWarning != null
                                ? 'Select an available account.'
                                : null,
                            isRequired: true,
                            items: [
                              for (final a in accounts)
                                DropdownMenuItem<String>(
                                  value: a.id,
                                  child: Text(
                                    a.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (v) => setModalState(() {
                              accountId = v;
                              hadExplicitAccount = v != null;
                              error = null;
                            }),
                          ),
                          const SizedBox(
                            height: SharedDesignTokens.spacingCompact,
                          ),
                          Wrap(
                            spacing: SharedDesignTokens.spacingSm,
                            runSpacing: SharedDesignTokens.spacingXs,
                            children: [
                              DaywellButton(
                                key: const ValueKey<String>(
                                  'pb_multi_settle_full_btn',
                                ),
                                label: 'Full Total',
                                variant: DaywellButtonVariant.outlined,
                                size: DaywellButtonSize.compact,
                                onPressed: () {
                                  principalCtrl.text =
                                      FinanceUiFormatters.formatCentsAsInput(
                                    totalEligibleCents,
                                  );
                                  setModalState(() => error = null);
                                },
                              ),
                              if (totalEligibleCents >= 200)
                                DaywellButton(
                                  key: const ValueKey<String>(
                                    'pb_multi_settle_half_btn',
                                  ),
                                  label: '50%',
                                  variant: DaywellButtonVariant.outlined,
                                  size: DaywellButtonSize.compact,
                                  onPressed: () {
                                    principalCtrl.text =
                                        FinanceUiFormatters.formatCentsAsInput(
                                      totalEligibleCents ~/ 2,
                                    );
                                    setModalState(() => error = null);
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellTextField(
                            key: const ValueKey<String>(
                              'pb_multi_settle_amount_field',
                            ),
                            controller: principalCtrl,
                            label: 'Repayment Principal (ETB)',
                            hintText: '0.00',
                            errorText: hasPrincipalError
                                ? 'Enter a repayment principal greater than 0.'
                                : null,
                            isRequired: true,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) => setModalState(() => error = null),
                          ),
                          const SizedBox(
                            height: SharedDesignTokens.spacingCompact,
                          ),
                          Text(
                            'Allocation Method',
                            style: textTheme.labelMedium?.copyWith(
                              color: semantic.textSecondary,
                            ),
                          ),
                          const SizedBox(height: SharedDesignTokens.spacingXs),
                          Wrap(
                            spacing: SharedDesignTokens.spacingSm,
                            runSpacing: SharedDesignTokens.spacingXs,
                            children: [
                              ChoiceChip(
                                key: const ValueKey<String>(
                                  'pb_multi_strategy_oldest_chip',
                                ),
                                label: const Text('Oldest first'),
                                selected: strategy ==
                                    DebtAllocationStrategy.oldestFirst,
                                onSelected: (_) => setModalState(() {
                                  strategy = DebtAllocationStrategy.oldestFirst;
                                  error = null;
                                }),
                              ),
                              ChoiceChip(
                                key: const ValueKey<String>(
                                  'pb_multi_strategy_manual_chip',
                                ),
                                label: const Text('Manual'),
                                selected:
                                    strategy == DebtAllocationStrategy.manual,
                                onSelected: (_) => setModalState(() {
                                  strategy = DebtAllocationStrategy.manual;
                                  error = null;
                                }),
                              ),
                            ],
                          ),
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          if (strategy ==
                              DebtAllocationStrategy.oldestFirst) ...[
                            if (previewError != null)
                              DaywellStatusBanner.financeCompact(
                                key: const ValueKey<String>(
                                  'pb_multi_preview_error_banner',
                                ),
                                message: previewError,
                                tone: DaywellStatusTone.warning,
                              )
                            else if (oldestFirstPreview != null)
                              DaywellCard.finance(
                                key: const ValueKey<String>(
                                  'pb_multi_oldest_preview_card',
                                ),
                                color: semantic.surfaceSubtle,
                                padding: const EdgeInsets.all(
                                  SharedDesignTokens.spacingCompact,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'Allocation Preview (Oldest First)',
                                      style: textTheme.labelLarge?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(
                                      height: SharedDesignTokens.spacingXs,
                                    ),
                                    for (final alloc
                                        in oldestFirstPreview.allocations) ...[
                                      _MultiDebtPreviewRow(
                                        key: ValueKey<String>(
                                          'pb_multi_preview_row_${alloc.debt.id}',
                                        ),
                                        allocation: alloc,
                                        isReceivable: isReceivable,
                                      ),
                                      const SizedBox(
                                        height: SharedDesignTokens.spacingXs,
                                      ),
                                    ],
                                    const Divider(height: 12),
                                    _SummaryLine(
                                      label:
                                          'Remaining ${isReceivable ? 'owed to you' : 'you owe'} after',
                                      value: FinanceUiFormatters.formatEtbCents(
                                        oldestFirstPreview
                                            .remainingPersonOutstandingCents,
                                      ),
                                      isBold: true,
                                    ),
                                  ],
                                ),
                              ),
                          ] else ...[
                            DaywellCard.finance(
                              key: const ValueKey<String>(
                                'pb_multi_manual_card',
                              ),
                              color: semantic.surfaceSubtle,
                              padding: const EdgeInsets.all(
                                SharedDesignTokens.spacingCompact,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Manual Loan Allocation',
                                    style: textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(
                                    height: SharedDesignTokens.spacingXs,
                                  ),
                                  for (final row in eligibleRows) ...[
                                    Builder(
                                      builder: (_) {
                                        final loanTitle =
                                            (row.debt.description != null &&
                                                    row.debt.description!
                                                        .trim()
                                                        .isNotEmpty)
                                                ? row.debt.description!.trim()
                                                : (isReceivable
                                                    ? 'Receivable'
                                                    : 'Payable');
                                        final loanCtrl =
                                            controllerForDebt(row.debt.id);
                                        final currentRaw = loanCtrl.text.trim();
                                        final currentParsed = currentRaw.isEmpty
                                            ? 0
                                            : FinanceUiFormatters
                                                .parseEtbToCents(currentRaw);
                                        final currentVal =
                                            (currentParsed != null &&
                                                    currentParsed > 0)
                                                ? currentParsed
                                                : 0;
                                        final otherAllocated =
                                            manualAllocatedTotal - currentVal;
                                        final target = pCents;
                                        final availableToFill =
                                            target - otherAllocated;
                                        final remainingUnallocated =
                                            target - manualAllocatedTotal;
                                        final fillCents = availableToFill > 0
                                            ? (availableToFill <
                                                    row.outstandingCents
                                                ? availableToFill
                                                : row.outstandingCents)
                                            : 0;
                                        final canFill = !isSaving &&
                                            target > 0 &&
                                            availableToFill > 0 &&
                                            remainingUnallocated > 0 &&
                                            fillCents > 0 &&
                                            (currentParsed == null ||
                                                currentVal < fillCents);
                                        final loanErr =
                                            manualPerLoanErrors[row.debt.id];
                                        return Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        loanTitle,
                                                        style: textTheme
                                                            .bodyMedium
                                                            ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                      Text(
                                                        '${row.originDate} · Remaining ${FinanceUiFormatters.formatEtbCents(row.outstandingCents)}',
                                                        style: textTheme
                                                            .bodySmall
                                                            ?.copyWith(
                                                          color: semantic
                                                              .textSecondary,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                DaywellButton(
                                                  key: ValueKey<String>(
                                                    'pb_manual_fill_btn_${row.debt.id}',
                                                  ),
                                                  label: 'Fill',
                                                  variant:
                                                      DaywellButtonVariant.text,
                                                  size:
                                                      DaywellButtonSize.compact,
                                                  onPressed: canFill
                                                      ? () {
                                                          loanCtrl.text =
                                                              FinanceUiFormatters
                                                                  .formatCentsAsInput(
                                                            fillCents,
                                                          );
                                                          setModalState(
                                                            () => error = null,
                                                          );
                                                        }
                                                      : null,
                                                ),
                                              ],
                                            ),
                                            const SizedBox(
                                              height:
                                                  SharedDesignTokens.spacingXxs,
                                            ),
                                            DaywellTextField(
                                              key: ValueKey<String>(
                                                'pb_manual_alloc_field_${row.debt.id}',
                                              ),
                                              controller: loanCtrl,
                                              label: 'Allocate (ETB)',
                                              hintText: '0.00',
                                              errorText: loanErr,
                                              keyboardType: const TextInputType
                                                  .numberWithOptions(
                                                decimal: true,
                                              ),
                                              onChanged: (_) => setModalState(
                                                () => error = null,
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                    const SizedBox(
                                      height: SharedDesignTokens.spacingCompact,
                                    ),
                                  ],
                                  const Divider(height: 12),
                                  _SummaryLine(
                                    label: 'Target repayment',
                                    value: hasPrincipalError
                                        ? 'Invalid amount'
                                        : FinanceUiFormatters.formatEtbCents(
                                            pCents,
                                          ),
                                  ),
                                  _SummaryLine(
                                    label: 'Allocated total',
                                    value: FinanceUiFormatters.formatEtbCents(
                                      manualAllocatedTotal,
                                    ),
                                  ),
                                  _SummaryLine(
                                    label: manualRemainderCents < 0
                                        ? 'Over-allocated'
                                        : 'Remaining to allocate',
                                    value: hasPrincipalError
                                        ? '—'
                                        : FinanceUiFormatters.formatEtbCents(
                                            manualRemainderCents.abs(),
                                          ),
                                    isBold: true,
                                  ),
                                  if (pCents > 0 &&
                                      manualRemainderCents != 0) ...[
                                    const SizedBox(
                                      height: SharedDesignTokens.spacingXs,
                                    ),
                                    DaywellStatusBanner.financeCompact(
                                      key: const ValueKey<String>(
                                        'pb_multi_manual_mismatch_banner',
                                      ),
                                      message: manualRemainderCents > 0
                                          ? 'Allocate the remaining ${FinanceUiFormatters.formatEtbCents(manualRemainderCents)} to match the repayment total.'
                                          : 'Reduce allocations by ${FinanceUiFormatters.formatEtbCents(-manualRemainderCents)} to match the repayment total.',
                                      tone: DaywellStatusTone.warning,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(
                            height: SharedDesignTokens.spacingCompact,
                          ),
                          DaywellTextField(
                            key: const ValueKey<String>(
                              'pb_multi_settle_interest_field',
                            ),
                            controller: interestCtrl,
                            label: 'Optional Interest (ETB)',
                            hintText: '0.00',
                            errorText: hasInterestError
                                ? 'Enter valid non-negative interest.'
                                : null,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) => setModalState(() => error = null),
                          ),
                          const SizedBox(
                            height: SharedDesignTokens.spacingCompact,
                          ),
                          Divider(color: semantic.divider),
                          const SizedBox(height: SharedDesignTokens.spacingXs),
                          DaywellTextField(
                            key: const ValueKey<String>(
                              'pb_multi_settle_fee_field',
                            ),
                            controller: feeCtrl,
                            label: 'Optional Transaction Fee (ETB)',
                            hintText: '0.00',
                            helperText: feeHelperText,
                            errorText: hasFeeError
                                ? 'Enter valid non-negative fee.'
                                : null,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) => setModalState(() => error = null),
                          ),
                          if (!hasFeeError &&
                              parsedFee != null &&
                              parsedFee > 0 &&
                              feeCatItems.isNotEmpty) ...[
                            const SizedBox(
                              height: SharedDesignTokens.spacingCompact,
                            ),
                            DaywellDropdownField<String>(
                              label: 'Fee Category (Personal Expense)',
                              value: selectedFeeCat,
                              items: feeCatItems,
                              onChanged: (v) {
                                if (v != null) {
                                  setModalState(() => feeCategoryId = v);
                                }
                              },
                            ),
                          ],
                          const SizedBox(
                            height: SharedDesignTokens.spacingCompact,
                          ),
                          DaywellTextField(
                            key: const ValueKey<String>(
                              'pb_multi_settle_note_field',
                            ),
                            controller: noteCtrl,
                            label: 'Description (optional)',
                            maxLines: 2,
                          ),
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          Wrap(
                            spacing: SharedDesignTokens.spacingSm,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text('Settlement Date: ${date.toIsoString()}'),
                              DaywellButton(
                                label: 'Pick Date',
                                variant: DaywellButtonVariant.text,
                                size: DaywellButtonSize.compact,
                                onPressed: () async {
                                  final picked = await FinanceUiFormatters
                                      .pickCalendarDate(
                                    ctx,
                                    initialDate: date,
                                  );
                                  if (picked != null) {
                                    setModalState(() => date = picked);
                                  }
                                },
                              ),
                            ],
                          ),
                          const SizedBox(
                            height: SharedDesignTokens.spacingCompact,
                          ),
                          DaywellCard.finance(
                            key: const ValueKey<String>(
                              'pb_multi_breakdown_card',
                            ),
                            color: semantic.surfaceSubtle,
                            padding: const EdgeInsets.all(
                              SharedDesignTokens.spacingCompact,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Settlement Breakdown',
                                  style: textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(
                                  height: SharedDesignTokens.spacingXs,
                                ),
                                _SummaryLine(
                                  label: 'Principal reduction (person balance)',
                                  value: hasPrincipalError
                                      ? 'Invalid amount'
                                      : FinanceUiFormatters.formatEtbCents(
                                          pCents,
                                        ),
                                ),
                                _SummaryLine(
                                  label: isReceivable
                                      ? 'Interest income'
                                      : 'Interest expense',
                                  value: hasInterestError
                                      ? 'Invalid amount'
                                      : FinanceUiFormatters.formatEtbCents(
                                          parsedInterest!,
                                        ),
                                ),
                                _SummaryLine(
                                  label: 'Transaction fee (your expense only)',
                                  value: hasFeeError
                                      ? 'Invalid amount'
                                      : FinanceUiFormatters.formatEtbCents(
                                          parsedFee!,
                                        ),
                                ),
                                const Divider(height: 12),
                                _SummaryLine(
                                  label: isReceivable
                                      ? 'Net cash received'
                                      : 'Total cash paid',
                                  value: netCashMoved == null
                                      ? '—'
                                      : FinanceUiFormatters.formatEtbCents(
                                          netCashMoved,
                                        ),
                                  isBold: true,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: SharedDesignTokens.spacingMd),
                          DaywellButton(
                            key: const ValueKey<String>(
                              'pb_multi_settle_submit_btn',
                            ),
                            label: isReceivable
                                ? 'Confirm Repayment Received'
                                : 'Confirm Repayment Made',
                            fullWidth: true,
                            isLoading: isSaving,
                            onPressed: !canSubmit
                                ? null
                                : () async {
                                    final liveSubmitState = controller.state;
                                    final liveSubmitAccounts = liveSubmitState
                                        .activeEtbSpendableAccounts;
                                    final chosenAccountId = effectiveAccountId;
                                    if (chosenAccountId == null ||
                                        !liveSubmitAccounts.any(
                                          (a) => a.id == chosenAccountId,
                                        )) {
                                      setModalState(
                                        () => error =
                                            'The selected account is no longer available. Choose an active ETB account.',
                                      );
                                      return;
                                    }
                                    final principal =
                                        FinanceUiFormatters.parseEtbToCents(
                                      principalCtrl.text,
                                    );
                                    final iRaw = interestCtrl.text.trim();
                                    final interest = iRaw.isEmpty
                                        ? 0
                                        : FinanceUiFormatters.parseEtbToCents(
                                            iRaw,
                                          );
                                    final fRaw = feeCtrl.text.trim();
                                    final fee = fRaw.isEmpty
                                        ? 0
                                        : FinanceUiFormatters.parseEtbToCents(
                                            fRaw,
                                          );
                                    if (principal == null || principal <= 0) {
                                      setModalState(
                                        () => error =
                                            'Enter a repayment principal greater than 0.',
                                      );
                                      return;
                                    }
                                    if (interest == null || interest < 0) {
                                      setModalState(
                                        () => error =
                                            'Enter valid non-negative interest.',
                                      );
                                      return;
                                    }
                                    if (fee == null || fee < 0) {
                                      setModalState(
                                        () => error =
                                            'Enter valid non-negative fee.',
                                      );
                                      return;
                                    }
                                    if (strategy ==
                                        DebtAllocationStrategy.oldestFirst) {
                                      if (previewError != null) {
                                        setModalState(
                                          () => error = previewError,
                                        );
                                        return;
                                      }
                                    } else {
                                      if (hasManualInputError) {
                                        setModalState(
                                          () => error =
                                              'Fix invalid per-loan allocation amounts before confirming.',
                                        );
                                        return;
                                      }
                                      if (manualInputs.isEmpty ||
                                          manualAllocatedTotal != principal) {
                                        setModalState(
                                          () => error =
                                              'Manual allocations must add up exactly to the repayment principal.',
                                        );
                                        return;
                                      }
                                      try {
                                        DoubleEntryEngine
                                            .planDebtSettlementAllocations(
                                          partyId: partyId,
                                          debtType: debtType,
                                          repaymentPrincipalCents: principal,
                                          debts: liveSubmitState.debts,
                                          entries:
                                              liveSubmitState.journalEntries,
                                          postings: liveSubmitState.postings,
                                          accounts: liveSubmitState.accounts,
                                          existingAllocations: liveSubmitState
                                              .settlementAllocations,
                                          strategy:
                                              DebtAllocationStrategy.manual,
                                          manualAllocations: manualInputs,
                                        );
                                      } on DoubleEntryValidationError catch (e) {
                                        setModalState(() => error = e.message);
                                        return;
                                      }
                                    }

                                    setModalState(() {
                                      isSaving = true;
                                      error = null;
                                    });
                                    final cleanNote = noteCtrl.text.trim();
                                    final desc = cleanNote.isEmpty
                                        ? 'Settlement: $partyName'
                                        : 'Settlement: $partyName — $cleanNote';
                                    final saved = await controller
                                        .recordMultiDebtSettlement(
                                      partyId: partyId,
                                      debtType: debtType,
                                      settlementAssetAccountId: chosenAccountId,
                                      repaymentPrincipalCents: principal,
                                      strategy: strategy,
                                      manualAllocations: strategy ==
                                              DebtAllocationStrategy.manual
                                          ? manualInputs
                                          : null,
                                      interestCents: interest,
                                      feeCents: fee,
                                      feeCategoryId:
                                          fee > 0 ? selectedFeeCat : null,
                                      settlementDate: date.toIsoString(),
                                      description: desc,
                                    );
                                    final err = controller.state.errorMessage;
                                    if (saved == null || err != null) {
                                      if (ctx.mounted) {
                                        setModalState(() {
                                          isSaving = false;
                                          error = err ??
                                              'Unable to record multi-loan repayment.';
                                        });
                                      }
                                      return;
                                    }
                                    if (sheetCtx.mounted) {
                                      Navigator.of(sheetCtx).pop(saved);
                                    }
                                  },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Non-cash settlement sheet without account or fee inputs.
  static Future<bool> showNonCashSettlementSheet(
    BuildContext context, {
    required FinanceController controller,
    required DebtTimelineItem item,
  }) async {
    final debt = item.debt;
    final partyName = PeopleBalancesUiHelpers.partyDisplayNameForItem(item);
    final principalCtrl = TextEditingController(
      text: FinanceUiFormatters.formatCentsAsInput(debt.outstandingCents),
    );
    final noteCtrl = TextEditingController();
    var date = CalendarDate.today();
    var isSaving = false;
    String? error;

    final result = await showFinanceModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [principalCtrl, noteCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final semantic = ctx.daywellColors;
            final textTheme = Theme.of(ctx).textTheme;

            return Padding(
              padding: EdgeInsets.only(
                left: SharedDesignTokens.spacingMd,
                right: SharedDesignTokens.spacingMd,
                top: SharedDesignTokens.spacingMd,
                bottom: MediaQuery.viewInsetsOf(ctx).bottom +
                    SharedDesignTokens.spacingMd,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Non-Cash Settlement: $partyName',
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Outstanding: ${FinanceUiFormatters.formatEtbCents(debt.outstandingCents)} · '
                      '${debt.debtType == DebtType.payable ? 'Reduces what you owe $partyName without moving cash.' : 'Reduces what $partyName owes you without moving cash.'}',
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                    const DaywellStatusBanner.financeCompact(
                      key: ValueKey<String>('pb_non_cash_explanation_banner'),
                      message:
                          'Non-cash offset or agreement · No accounts or fees posted.',
                      tone: DaywellStatusTone.info,
                    ),
                    if (error != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellStatusBanner(
                        message: error!,
                        tone: DaywellStatusTone.error,
                      ),
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      children: [
                        DaywellButton(
                          label: 'Full Balance',
                          variant: DaywellButtonVariant.outlined,
                          size: DaywellButtonSize.compact,
                          onPressed: () {
                            principalCtrl.text =
                                FinanceUiFormatters.formatCentsAsInput(
                              debt.outstandingCents,
                            );
                            setModalState(() {});
                          },
                        ),
                        if (debt.outstandingCents >= 200)
                          DaywellButton(
                            label: '50%',
                            variant: DaywellButtonVariant.outlined,
                            size: DaywellButtonSize.compact,
                            onPressed: () {
                              principalCtrl.text =
                                  FinanceUiFormatters.formatCentsAsInput(
                                debt.outstandingCents ~/ 2,
                              );
                              setModalState(() {});
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                    DaywellTextField(
                      key: const ValueKey<String>(
                        'pb_non_cash_principal_field',
                      ),
                      controller: principalCtrl,
                      label: 'Principal Settled (ETB)',
                      isRequired: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      key: const ValueKey<String>('pb_non_cash_note_field'),
                      controller: noteCtrl,
                      label: 'Description (optional)',
                      hintText: 'Reason or reference',
                      maxLines: 2,
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                    Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('Settlement Date: ${date.toIsoString()}'),
                        DaywellButton(
                          label: 'Pick Date',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: () async {
                            final picked =
                                await FinanceUiFormatters.pickCalendarDate(
                              ctx,
                              initialDate: date,
                            );
                            if (picked != null) {
                              setModalState(() => date = picked);
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    DaywellButton(
                      key: const ValueKey<String>(
                        'pb_non_cash_submit_btn',
                      ),
                      label: 'Record Non-Cash Settlement',
                      fullWidth: true,
                      isLoading: isSaving,
                      onPressed: isSaving
                          ? null
                          : () async {
                              final principal =
                                  FinanceUiFormatters.parseEtbToCents(
                                principalCtrl.text,
                              );
                              if (principal == null ||
                                  principal <= 0 ||
                                  principal > debt.outstandingCents) {
                                setModalState(
                                  () => error =
                                      'Enter principal between 0.01 and outstanding balance.',
                                );
                                return;
                              }
                              setModalState(() {
                                isSaving = true;
                                error = null;
                              });
                              final cleanNote = noteCtrl.text.trim();
                              final desc = cleanNote.isEmpty
                                  ? 'Non-Cash Settlement: $partyName'
                                  : 'Non-Cash Settlement: $partyName — $cleanNote';
                              final ok =
                                  await controller.recordNonCashSettlement(
                                debt: debt,
                                allocatedCents: principal,
                                settlementDate: date.toIsoString(),
                                description: desc,
                                note: cleanNote.isEmpty ? null : cleanNote,
                              );
                              final err = controller.state.errorMessage;
                              if (!ok || err != null) {
                                if (ctx.mounted) {
                                  setModalState(() {
                                    isSaving = false;
                                    error = err ??
                                        'Unable to record non-cash settlement.';
                                  });
                                }
                                return;
                              }
                              if (sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop(true);
                              }
                            },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    return result ?? false;
  }

  /// Edits debt metadata (`description`, `dueDate`) safely via
  /// `updateDebtMetadata`, clearing any legacy debt `notes`.
  static Future<DebtModel?> showEditDebtMetadataSheet(
    BuildContext context, {
    required FinanceController controller,
    required DebtTimelineItem item,
  }) async {
    final debt = item.debt;
    final descCtrl = TextEditingController(text: debt.description ?? '');
    CalendarDate? dueDate = debt.dueDate != null
        ? SharedDateFormatter.tryParseFlexibleToCalendarDate(debt.dueDate)
        : null;
    var isSaving = false;
    String? error;

    return showFinanceModalBottomSheet<DebtModel?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [descCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) => Padding(
            padding: EdgeInsets.only(
              left: SharedDesignTokens.spacingMd,
              right: SharedDesignTokens.spacingMd,
              top: SharedDesignTokens.spacingMd,
              bottom: MediaQuery.viewInsetsOf(ctx).bottom +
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
                          'Edit Balance Details',
                          style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                      ),
                      const FinanceInfoButton(
                        title: 'Editing Balance Details',
                        message:
                            'Updates description and due date without altering principal or accounting postings.',
                      ),
                    ],
                  ),
                  if (error != null) ...[
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                    DaywellStatusBanner(
                      message: error!,
                      tone: DaywellStatusTone.error,
                    ),
                  ],
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  DaywellTextField(
                    key: const ValueKey<String>('pb_edit_debt_desc_field'),
                    controller: descCtrl,
                    label: 'Description',
                    isRequired: true,
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  Wrap(
                    spacing: SharedDesignTokens.spacingSm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        dueDate == null
                            ? 'Due Date: None'
                            : 'Due Date: ${dueDate!.toIsoString()}',
                      ),
                      DaywellButton(
                        label: dueDate == null ? 'Set Due' : 'Change Due',
                        variant: DaywellButtonVariant.text,
                        size: DaywellButtonSize.compact,
                        onPressed: () async {
                          final picked =
                              await FinanceUiFormatters.pickCalendarDate(
                            ctx,
                            initialDate: dueDate ?? CalendarDate.today(),
                          );
                          if (picked != null) {
                            setModalState(() => dueDate = picked);
                          }
                        },
                      ),
                      if (dueDate != null)
                        DaywellButton(
                          label: 'Clear Due',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: () => setModalState(() => dueDate = null),
                        ),
                    ],
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingMd),
                  DaywellButton(
                    key: const ValueKey<String>('pb_edit_debt_save_btn'),
                    label: 'Save Details',
                    fullWidth: true,
                    isLoading: isSaving,
                    onPressed: isSaving
                        ? null
                        : () async {
                            final cleanDesc = descCtrl.text.trim();
                            if (cleanDesc.isEmpty) {
                              setModalState(
                                () => error = 'Description cannot be blank.',
                              );
                              return;
                            }
                            setModalState(() {
                              isSaving = true;
                              error = null;
                            });
                            final updated = await controller.updateDebtMetadata(
                              debtId: debt.id,
                              description: cleanDesc,
                              dueDate: dueDate?.toIsoString(),
                              clearDueDate: dueDate == null,
                              notes: null,
                              clearNotes: true,
                            );
                            final err = controller.state.errorMessage;
                            if (updated == null || err != null) {
                              if (ctx.mounted) {
                                setModalState(() {
                                  isSaving = false;
                                  error = err ?? 'Unable to update details.';
                                });
                              }
                              return;
                            }
                            if (sheetCtx.mounted) {
                              Navigator.of(sheetCtx).pop(updated);
                            }
                          },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Assigns an unassigned receivable to an existing or newly created person
  /// without creating any new debts, journal entries, postings, or allocations.
  static Future<DebtModel?> showAssignPersonSheet(
    BuildContext context, {
    required FinanceController controller,
    required DebtTimelineItem item,
  }) async {
    final activeParties = controller.state.parties
        .where((p) => !p.isArchived)
        .toList(growable: false);
    String? selectedPartyId =
        activeParties.isNotEmpty ? activeParties.first.id : null;
    var creatingNew = activeParties.isEmpty;
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    var isSaving = false;
    String? error;

    return showFinanceModalBottomSheet<DebtModel?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [nameCtrl, phoneCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final duplicate = creatingNew
                ? _findDuplicatePartyName(
                    controller.state.parties,
                    nameCtrl.text,
                  )
                : null;
            return Padding(
              padding: EdgeInsets.only(
                left: SharedDesignTokens.spacingMd,
                right: SharedDesignTokens.spacingMd,
                top: SharedDesignTokens.spacingMd,
                bottom: MediaQuery.viewInsetsOf(ctx).bottom +
                    SharedDesignTokens.spacingMd,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Assign Person',
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    Text(
                      '${item.debt.description ?? 'Unassigned Receivable'} · '
                      '${PeopleBalancesUiHelpers.formatDebtAmount(item, item.debt.outstandingCents)}',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    if (error != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellStatusBanner(
                        message: error!,
                        tone: DaywellStatusTone.error,
                      ),
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    if (!creatingNew && activeParties.isNotEmpty) ...[
                      DaywellDropdownField<String>(
                        key: const ValueKey<String>(
                          'pb_assign_existing_dropdown',
                        ),
                        label: 'Existing Person',
                        value: selectedPartyId ?? activeParties.first.id,
                        items: [
                          for (final p in activeParties)
                            DropdownMenuItem<String>(
                              value: p.id,
                              child: Text(p.name),
                            ),
                        ],
                        onChanged: (v) =>
                            setModalState(() => selectedPartyId = v),
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: DaywellButton(
                          key: const ValueKey<String>(
                            'pb_assign_switch_new_btn',
                          ),
                          label: '+ Create New Person',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: () =>
                              setModalState(() => creatingNew = true),
                        ),
                      ),
                    ] else ...[
                      if (duplicate != null) ...[
                        DaywellStatusBanner(
                          message:
                              'A person named "${duplicate.name}" already exists. Saving creates another record.',
                          tone: DaywellStatusTone.warning,
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                      ],
                      DaywellTextField(
                        key: const ValueKey<String>('pb_assign_new_name_field'),
                        controller: nameCtrl,
                        label: 'New Person Name',
                        isRequired: true,
                        onChanged: (_) => setModalState(() {}),
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellTextField(
                        controller: phoneCtrl,
                        label: 'Phone (optional)',
                        keyboardType: TextInputType.phone,
                      ),
                      if (activeParties.isNotEmpty)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: DaywellButton(
                            label: 'Choose Existing Person',
                            variant: DaywellButtonVariant.text,
                            size: DaywellButtonSize.compact,
                            onPressed: () =>
                                setModalState(() => creatingNew = false),
                          ),
                        ),
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    DaywellButton(
                      key: const ValueKey<String>('pb_assign_submit_btn'),
                      label: 'Assign Person',
                      fullWidth: true,
                      isLoading: isSaving,
                      onPressed: isSaving
                          ? null
                          : () async {
                              String? targetPartyId = selectedPartyId;
                              if (creatingNew) {
                                final cleanName = nameCtrl.text.trim();
                                if (cleanName.isEmpty) {
                                  setModalState(
                                    () => error = 'Enter a person name.',
                                  );
                                  return;
                                }
                                setModalState(() {
                                  isSaving = true;
                                  error = null;
                                });
                                final created = await controller.createParty(
                                  name: cleanName,
                                  phone: phoneCtrl.text.trim().isEmpty
                                      ? null
                                      : phoneCtrl.text.trim(),
                                );
                                if (created == null) {
                                  if (ctx.mounted) {
                                    setModalState(() {
                                      isSaving = false;
                                      error = controller.state.errorMessage ??
                                          'Unable to create person.';
                                    });
                                  }
                                  return;
                                }
                                targetPartyId = created.id;
                              }
                              if (targetPartyId == null ||
                                  targetPartyId.isEmpty) {
                                setModalState(
                                  () => error = 'Select a person first.',
                                );
                                return;
                              }
                              setModalState(() {
                                isSaving = true;
                                error = null;
                              });
                              final updated = await controller.assignDebtParty(
                                debtId: item.debt.id,
                                partyId: targetPartyId,
                              );
                              final err = controller.state.errorMessage;
                              if (updated == null || err != null) {
                                if (ctx.mounted) {
                                  setModalState(() {
                                    isSaving = false;
                                    error = err ?? 'Unable to assign person.';
                                  });
                                }
                                return;
                              }
                              if (sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop(updated);
                              }
                            },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Explicit separate write-off confirmation dialog.
  static Future<bool> showWriteOffDialog(
    BuildContext context, {
    required FinanceController controller,
    required DebtTimelineItem item,
  }) async {
    final debt = item.debt;
    final partyName = PeopleBalancesUiHelpers.partyDisplayNameForItem(item);
    final reasonCtrl = TextEditingController();
    var isSaving = false;

    final result = await showFinanceDialog<bool>(
      context: context,
      builder: (dialogCtx) => FinanceModalDisposeScope(
        disposables: [reasonCtrl],
        child: StatefulBuilder(
          builder: (ctx, setDlgState) => AlertDialog(
            scrollable: true,
            title: Text('Write Off Debt ($partyName)?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Remaining ${PeopleBalancesUiHelpers.formatDebtAmount(item, debt.outstandingCents)} will be written off as a separate balanced write-off entry (not a settlement).',
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                DaywellTextField(
                  key: const ValueKey<String>('pb_write_off_reason_field'),
                  controller: reasonCtrl,
                  label: 'Write-Off Reason',
                  hintText: 'e.g. Forgiven or uncollectible',
                ),
              ],
            ),
            actions: [
              DaywellButton(
                label: 'Cancel',
                variant: DaywellButtonVariant.text,
                size: DaywellButtonSize.compact,
                onPressed:
                    isSaving ? null : () => Navigator.of(dialogCtx).pop(false),
              ),
              DaywellButton(
                key: const ValueKey<String>('pb_write_off_confirm_btn'),
                label: 'Write Off',
                variant: DaywellButtonVariant.destructive,
                size: DaywellButtonSize.compact,
                isLoading: isSaving,
                onPressed: isSaving
                    ? null
                    : () async {
                        setDlgState(() => isSaving = true);
                        final reason = reasonCtrl.text.trim().isEmpty
                            ? 'Written off'
                            : reasonCtrl.text.trim();
                        await controller.writeOffDebt(
                          debtId: debt.id,
                          reason: reason,
                        );
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop(
                            controller.state.errorMessage == null,
                          );
                        }
                      },
              ),
            ],
          ),
        ),
      ),
    );
    return result ?? false;
  }

  /// Confirmation dialog for voiding an individual settlement allocation.
  static Future<bool> showVoidSettlementDialog(
    BuildContext context, {
    required FinanceController controller,
    required DebtTimelineSettlementRecord record,
    bool isExpenseOffset = false,
  }) async {
    final reasonCtrl = TextEditingController();
    var isSaving = false;
    var acknowledgedMultiLoan = false;
    String? errorMessage;

    final settlementEntryId = record.allocation.settlementEntryId;
    final seenAllocationIds = <String>{};
    final linkedAllocations = <SettlementAllocationModel>[];
    for (final alloc in controller.state.settlementAllocations) {
      if (alloc.settlementEntryId == settlementEntryId &&
          seenAllocationIds.add(alloc.id)) {
        linkedAllocations.add(alloc);
      }
    }
    if (linkedAllocations.isEmpty) {
      linkedAllocations.add(record.allocation);
    }

    final debtById = <String, DebtModel>{
      for (final d in controller.state.debts) d.id: d,
    };
    final isMultiLoan = linkedAllocations.length > 1;
    final totalSettlementCents = linkedAllocations.fold<int>(
      0,
      (sum, a) => sum + a.allocatedCents,
    );
    final kindCopy = isExpenseOffset
        ? 'receivable-funded expense offset '
        : (record.isNonCash ? 'non-cash ' : '');

    final result = await showFinanceDialog<bool>(
      context: context,
      builder: (dialogCtx) => FinanceModalDisposeScope(
        disposables: [reasonCtrl],
        child: StatefulBuilder(
          builder: (ctx, setDlgState) {
            final semantic = ctx.daywellColors;
            final textTheme = Theme.of(ctx).textTheme;
            final canConfirm =
                !isSaving && (!isMultiLoan || acknowledgedMultiLoan);

            return PopScope(
              canPop: !isSaving,
              child: AlertDialog(
                scrollable: true,
                title: Text(
                  isMultiLoan ? 'Void Entire Settlement?' : 'Void Settlement?',
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (errorMessage != null) ...[
                      DaywellStatusBanner(
                        key: const ValueKey<String>(
                          'pb_void_settlement_error_banner',
                        ),
                        message: errorMessage!,
                        tone: DaywellStatusTone.error,
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                    ],
                    if (isMultiLoan) ...[
                      DaywellStatusBanner(
                        key: const ValueKey<String>(
                          'pb_void_multi_loan_warning_banner',
                        ),
                        message:
                            'This ${kindCopy}settlement is linked to ${linkedAllocations.length} loans (${FinanceUiFormatters.formatEtbCents(totalSettlementCents)} total). Voiding reverses the entire entry and reopens or recomputes every affected loan balance.',
                        tone: DaywellStatusTone.warning,
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellCard.finance(
                        key: const ValueKey<String>('pb_void_multi_loan_list'),
                        color: semantic.surfaceSubtle,
                        padding: const EdgeInsets.all(
                          SharedDesignTokens.spacingCompact,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Affected Loans (${linkedAllocations.length})',
                              style: textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: semantic.textSecondary,
                              ),
                            ),
                            const SizedBox(
                              height: SharedDesignTokens.spacingXs,
                            ),
                            for (final alloc in linkedAllocations) ...[
                              () {
                                final linkedDebt = debtById[alloc.debtId];
                                final rawDesc = linkedDebt?.description?.trim();
                                final loanLabel =
                                    (rawDesc != null && rawDesc.isNotEmpty)
                                        ? rawDesc
                                        : (linkedDebt?.debtType ==
                                                DebtType.payable
                                            ? 'Payable'
                                            : 'Receivable');
                                return _SummaryLine(
                                  label: loanLabel,
                                  value: FinanceUiFormatters.formatEtbCents(
                                    alloc.allocatedCents,
                                  ),
                                );
                              }(),
                            ],
                            const Divider(height: 12),
                            _SummaryLine(
                              label: 'Total settlement',
                              value: FinanceUiFormatters.formatEtbCents(
                                totalSettlementCents,
                              ),
                              isBold: true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      CheckboxListTile(
                        key: const ValueKey<String>(
                          'pb_void_multi_loan_confirm_checkbox',
                        ),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: acknowledgedMultiLoan,
                        onChanged: isSaving
                            ? null
                            : (checked) => setDlgState(
                                  () => acknowledgedMultiLoan = checked ?? false,
                                ),
                        title: Text(
                          'I understand all ${linkedAllocations.length} affected loans will be reopened or recomputed.',
                          style: textTheme.bodySmall,
                        ),
                      ),
                    ] else
                      Text(
                        'Voiding this ${kindCopy}settlement of '
                        '${FinanceUiFormatters.formatEtbCents(record.allocation.allocatedCents)} '
                        'from ${record.allocation.settlementDate} will recompute the remaining balance.',
                      ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      key: const ValueKey<String>(
                        'pb_void_settlement_reason_field',
                      ),
                      controller: reasonCtrl,
                      label: 'Void Reason',
                      hintText: 'e.g. Recorded in error',
                      enabled: !isSaving,
                    ),
                  ],
                ),
                actions: [
                  DaywellButton(
                    label: 'Cancel',
                    variant: DaywellButtonVariant.text,
                    size: DaywellButtonSize.compact,
                    onPressed: isSaving
                        ? null
                        : () => Navigator.of(dialogCtx).pop(false),
                  ),
                  DaywellButton(
                    key: const ValueKey<String>(
                      'pb_void_settlement_confirm_btn',
                    ),
                    label: isMultiLoan
                        ? 'Void Entire Settlement'
                        : 'Void Settlement',
                    variant: DaywellButtonVariant.destructive,
                    size: DaywellButtonSize.compact,
                    isLoading: isSaving,
                    onPressed: !canConfirm
                        ? null
                        : () async {
                            setDlgState(() {
                              isSaving = true;
                              errorMessage = null;
                            });
                            final reason = reasonCtrl.text.trim().isEmpty
                                ? 'Voided settlement'
                                : reasonCtrl.text.trim();
                            bool ok = false;
                            String? failure;
                            try {
                              ok = await controller.voidDebtSettlement(
                                settlementEntryId: settlementEntryId,
                                voidReason: reason,
                              );
                              failure = controller.state.errorMessage;
                            } catch (e) {
                              ok = false;
                              failure = e.toString();
                            }
                            if (ok && failure == null) {
                              if (dialogCtx.mounted) {
                                Navigator.of(dialogCtx).pop(true);
                              }
                              return;
                            }
                            if (ctx.mounted) {
                              setDlgState(() {
                                isSaving = false;
                                errorMessage = failure ??
                                    'Unable to void this settlement. Please try again.';
                              });
                            }
                          },
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    return result ?? false;
  }

  /// Full Debt Detail & Settlement History sheet inspecting provenance,
  /// metadata, active/voided/non-cash settlements, ledger transaction links,
  /// and guarded actions.
  static Future<void> showDebtDetailHistorySheet(
    BuildContext context, {
    required FinanceController controller,
    required String debtId,
    VoidCallback? onOpenSmsDrafts,
    void Function(String draftId)? onInspectSmsDraft,
  }) async {
    await showFinanceModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => ListenableBuilder(
        listenable: controller,
        builder: (ctx, _) {
          final summary = controller.peopleBalancesSummary;
          DebtTimelineItem? currentItem;
          for (final p in summary.people) {
            for (final candidate in [
              ...p.activeEtbDebts,
              ...p.settledOrClosedDebts,
              ...p.excludedHistoricalOrNonEtbDebts,
            ]) {
              if (candidate.debt.id == debtId) {
                currentItem = candidate;
                break;
              }
            }
            if (currentItem != null) break;
          }
          currentItem ??= summary.unassignedEtbRecords
              .where((d) => d.debt.id == debtId)
              .firstOrNull;
          currentItem ??= summary.unassignedReceivables
              .where((d) => d.debt.id == debtId)
              .firstOrNull;
          currentItem ??= summary.excludedHistoricalOrNonEtbDebts
              .where((d) => d.debt.id == debtId)
              .firstOrNull;

          if (currentItem == null) {
            return Padding(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const DaywellStatusBanner(
                    message: 'This balance record is no longer available.',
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

          final item = currentItem;
          final debt = item.debt;
          final state = controller.state;
          final historyResolution =
              UnifiedTransactionPresenter.resolveDebtHistoryTransactions(
            debt: debt,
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
          final textTheme = Theme.of(ctx).textTheme;
          final canMutateEtb = item.isEligibleEtb;

          final partyLabel =
              PeopleBalancesUiHelpers.partyDisplayNameForItem(item);
          final statusLabel =
              PeopleBalancesUiHelpers.formatDebtStatus(debt.status);
          final currencyCodeLabel =
              PeopleBalancesUiHelpers.displayCurrencyForItem(item);

          Future<void> openTransactionDetail(
            String entryId, {
            int? manualPortionIndex,
          }) async {
            await FinanceTransactionDetailSheet.show(
              ctx,
              controller: controller,
              initialEntryId: entryId,
              initialInspectManualPortionIndex: manualPortionIndex,
              onOpenSmsDrafts: onOpenSmsDrafts == null
                  ? null
                  : () {
                      if (sheetCtx.mounted && Navigator.of(sheetCtx).canPop()) {
                        Navigator.of(sheetCtx).pop();
                      }
                      onOpenSmsDrafts();
                    },
              onInspectSmsDraft: onInspectSmsDraft == null
                  ? null
                  : (draftId) {
                      if (sheetCtx.mounted && Navigator.of(sheetCtx).canPop()) {
                        Navigator.of(sheetCtx).pop();
                      }
                      onInspectSmsDraft(draftId);
                    },
              onOpenPeopleBalances: null,
            );
          }

          final scrollableBody = Builder(
            builder: (_) => SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (item.isExcludedHistoricalOrNonEtb) ...[
                    DaywellStatusBanner(
                      message: item.currencyClassification?.reason ??
                          'Historical or non-ETB record. Kept read-only and excluded from ETB totals.',
                      tone: DaywellStatusTone.info,
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                  ],
                  DaywellCard.finance(
                    padding: const EdgeInsets.all(
                      SharedDesignTokens.spacingCompact,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SummaryLine(
                          label: 'Person',
                          value: partyLabel,
                        ),
                        _SummaryLine(
                          label: 'Direction',
                          value: debt.debtType == DebtType.receivable
                              ? 'Owed to Me'
                              : 'I Owe',
                        ),
                        _SummaryLine(
                          label: 'Status',
                          value: statusLabel,
                        ),
                        if (item.isExcludedHistoricalOrNonEtb)
                          _SummaryLine(
                            label: 'Currency',
                            value: FinanceUiFormatters.currencyDisplayLabel(
                              currencyCodeLabel,
                            ),
                          ),
                        _SummaryLine(
                          label: 'Principal',
                          value: PeopleBalancesUiHelpers.formatDebtAmount(
                            item,
                            debt.principalCents,
                          ),
                        ),
                        _SummaryLine(
                          label: 'Settled (active)',
                          value: PeopleBalancesUiHelpers.formatDebtAmount(
                            item,
                            item.activeSettledCents,
                          ),
                        ),
                        _SummaryLine(
                          label: 'Outstanding',
                          value: PeopleBalancesUiHelpers.formatDebtAmount(
                            item,
                            debt.outstandingCents,
                          ),
                          isBold: true,
                        ),
                        _SummaryLine(
                          label: 'Created Date',
                          value: PeopleBalancesUiHelpers.originDateLabel(item),
                        ),
                        if (debt.dueDate != null)
                          _SummaryLine(
                            label: 'Due Date',
                            value: debt.dueDate!,
                          ),
                        _SummaryLine(
                          label: 'Source',
                          value: PeopleBalancesUiHelpers.formatSourceType(
                            debt.sourceType,
                          ),
                        ),
                        if (debt.sourceRef != null &&
                            debt.sourceRef!.trim().isNotEmpty &&
                            debt.sourceType != 'sms_split')
                          _SummaryLine(
                            label: 'Source Ref',
                            value: debt.sourceRef!,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  _buildLinkedTransactionTile(
                    ctx,
                    tileKey: ValueKey<String>('pb_origin_entry_${debt.id}'),
                    kindLabel: 'Original transaction',
                    resolution: historyResolution.origin,
                    item: item,
                    unavailableMessage:
                        historyResolution.origin.originalEntryId == null
                            ? 'Debt-only record — no linked ledger transaction.'
                            : 'Original ledger transaction is unavailable.',
                    onInspect: openTransactionDetail,
                  ),
                  if (historyResolution.writeOff != null) ...[
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    _buildLinkedTransactionTile(
                      ctx,
                      tileKey: ValueKey<String>('pb_writeoff_entry_${debt.id}'),
                      kindLabel: 'Write-off',
                      resolution: historyResolution.writeOff!,
                      item: item,
                      unavailableMessage: historyResolution
                                  .writeOff!.originalEntryId ==
                              null
                          ? 'Write-off recorded without a linked ledger transaction.'
                          : 'Write-off ledger transaction is unavailable.',
                      onInspect: openTransactionDetail,
                    ),
                  ],
                  if (canMutateEtb) ...[
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      runSpacing: SharedDesignTokens.spacingXs,
                      children: [
                        if (debt.isUnassignedReceivable &&
                            debt.status != DebtStatus.voided)
                          DaywellButton(
                            label: 'Assign Person',
                            leadingIcon: Icons.person_add_outlined,
                            variant: DaywellButtonVariant.primary,
                            size: DaywellButtonSize.compact,
                            onPressed: () => showAssignPersonSheet(
                              ctx,
                              controller: controller,
                              item: item,
                            ),
                          ),
                        if (debt.status == DebtStatus.active) ...[
                          DaywellButton(
                            label: 'Cash Settle',
                            leadingIcon: Icons.payments_outlined,
                            variant: DaywellButtonVariant.secondary,
                            size: DaywellButtonSize.compact,
                            onPressed: () => showCashSettlementSheet(
                              ctx,
                              controller: controller,
                              item: item,
                            ),
                          ),
                          DaywellButton(
                            label: 'Non-Cash Settle',
                            leadingIcon: Icons.handshake_outlined,
                            variant: DaywellButtonVariant.outlined,
                            size: DaywellButtonSize.compact,
                            onPressed: () => showNonCashSettlementSheet(
                              ctx,
                              controller: controller,
                              item: item,
                            ),
                          ),
                        ],
                        if (debt.status != DebtStatus.voided)
                          DaywellButton(
                            label: 'Edit Info',
                            variant: DaywellButtonVariant.outlined,
                            size: DaywellButtonSize.compact,
                            onPressed: () => showEditDebtMetadataSheet(
                              ctx,
                              controller: controller,
                              item: item,
                            ),
                          ),
                        if (debt.status == DebtStatus.active)
                          DaywellButton(
                            label: 'Write Off',
                            variant: DaywellButtonVariant.destructive,
                            size: DaywellButtonSize.compact,
                            onPressed: () => showWriteOffDialog(
                              ctx,
                              controller: controller,
                              item: item,
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: SharedDesignTokens.spacingMd),
                  DaywellSectionHeader(
                    title: 'Settlement & Repayment History',
                    count: item.settlements.length,
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  if (item.settlements.isEmpty)
                    const DaywellCard(
                      padding: EdgeInsets.all(
                        SharedDesignTokens.spacingCompact,
                      ),
                      child: Text('No repayments or settlements recorded yet.'),
                    )
                  else
                    for (final rec in item.settlements) ...[
                      _buildSettlementHistoryCard(
                        ctx,
                        controller: controller,
                        item: item,
                        rec: rec,
                        resolution: historyResolution.settlementForAllocation(
                          rec.allocation.id,
                        ),
                        canMutateEtb: canMutateEtb,
                        onInspectTransaction: openTransactionDetail,
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                    ],
                ],
              ),
            ),
          );

          return Padding(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        debt.description ??
                            (debt.debtType == DebtType.receivable
                                ? 'Receivable'
                                : 'Payable'),
                        style: textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    DaywellIconButton(
                      icon: Icons.close,
                      tooltip: 'Close details',
                      onPressed: () => Navigator.of(sheetCtx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                Flexible(child: scrollableBody),
              ],
            ),
          );
        },
      ),
    );
  }

  static Widget _buildLinkedTransactionTile(
    BuildContext context, {
    required Key tileKey,
    required String kindLabel,
    required UnifiedDebtHistoryEntryResolution resolution,
    required DebtTimelineItem item,
    required String unavailableMessage,
    required Future<void> Function(String entryId, {int? manualPortionIndex})
        onInspect,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final vm = resolution.vm;
    final resolvedEntryId = resolution.resolvedEntryId;

    if (!resolution.available || resolvedEntryId == null || vm == null) {
      return DaywellCard(
        key: tileKey,
        borderColor: semantic.divider,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              kindLabel,
              style: textTheme.labelMedium?.copyWith(
                color: semantic.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              unavailableMessage,
              style: textTheme.bodySmall?.copyWith(
                color: semantic.textMuted,
              ),
            ),
          ],
        ),
      );
    }

    UnifiedSplitPortionSummary? originPortion;
    if (vm.isManualSplit && resolution.splitPortionIndex != null) {
      for (final p
          in vm.splitGroup?.portions ?? const <UnifiedSplitPortionSummary>[]) {
        if (p.available && p.portionIndex == resolution.splitPortionIndex) {
          originPortion = p;
          break;
        }
      }
    }
    final int? targetManualPortionIndex = vm.isManualSplit
        ? (originPortion?.portionIndex ?? resolution.splitPortionIndex)
        : null;
    final displayTitle = originPortion?.title ?? vm.title;
    final displayAmountCents = originPortion?.principalCents ?? vm.amountCents;
    final totalPortionsCount = vm.splitGroup?.portions.length ?? 1;
    final displaySubtitle = originPortion != null
        ? 'Split ${originPortion.portionIndex + 1}/$totalPortionsCount · ${originPortion.typeLabel} · ${vm.occurrenceDate}'
        : '${vm.typeLabel} · ${vm.occurrenceDate}';

    final displayAmount = vm.isEtb
        ? FinanceUiFormatters.formatEtbCents(displayAmountCents)
        : PeopleBalancesUiHelpers.formatDebtAmount(item, displayAmountCents);
    final isVoided = vm.isVoided;
    final isSuperseded = vm.isSuperseded;

    return DaywellCard(
      key: tileKey,
      borderColor: semantic.divider,
      padding: EdgeInsets.zero,
      child: Semantics(
        button: true,
        label: 'Inspect $kindLabel: $displayTitle',
        child: InkWell(
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
          onTap: () => onInspect(
            resolvedEntryId,
            manualPortionIndex: targetManualPortionIndex,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: SharedDesignTokens.spacingXs,
                          runSpacing: SharedDesignTokens.spacingXs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              kindLabel,
                              style: textTheme.labelMedium?.copyWith(
                                color: semantic.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (isVoided)
                              const DaywellStatusBadge(
                                label: 'Voided',
                                tone: DaywellStatusTone.error,
                                showIcon: false,
                              )
                            else if (resolution.wasCorrected && !isSuperseded)
                              const DaywellStatusBadge(
                                label: 'Edited',
                                tone: DaywellStatusTone.success,
                                showIcon: false,
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          displayTitle,
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          displaySubtitle,
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  FinanceAmountText(
                    text: displayAmount,
                    color: isVoided ? semantic.textMuted : semantic.textPrimary,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Icon(
                    Icons.chevron_right,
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

  static Widget _buildSettlementHistoryCard(
    BuildContext context, {
    required FinanceController controller,
    required DebtTimelineItem item,
    required DebtTimelineSettlementRecord rec,
    UnifiedDebtHistoryEntryResolution? resolution,
    required bool canMutateEtb,
    Future<void> Function(String entryId)? onInspectTransaction,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final entry = rec.settlementEntry;
    final resolvedVm = resolution?.vm;
    final voidReason = (resolvedVm?.voidReason ?? entry?.voidReason)?.trim();
    final isVoided = resolution?.isVoided ?? rec.isVoided;
    final isExpenseOffset =
        resolution?.kind == UnifiedDebtHistoryEntryKind.receivableExpenseOffset;
    final isNonCash = isExpenseOffset || (resolution?.isNonCash ?? rec.isNonCash);
    final amountColor = isVoided ? semantic.textMuted : semantic.textPrimary;
    final resolvedSettlementEntryId =
        (resolution != null && resolution.available)
            ? resolution.resolvedEntryId
            : null;
    final inspectHandler =
        resolvedSettlementEntryId != null ? onInspectTransaction : null;
    final kindLabel = isExpenseOffset
        ? 'Receivable-funded expense offset'
        : (isNonCash
            ? 'Non-cash settlement'
            : (item.debt.debtType == DebtType.payable
                ? 'Repayment made'
                : 'Repayment received'));
    final badgeLabel =
        isExpenseOffset ? 'Expense Offset' : (isNonCash ? 'Non-Cash' : 'Cash');
    final nonCashNote = isExpenseOffset
        ? 'Offset against an expense · No cash received'
        : (isNonCash ? 'Equity / non-cash settlement · No cash moved' : null);
    final summaryTitle = resolvedVm?.title ?? entry?.description;

    return DaywellCard.finance(
      key: ValueKey<String>('pb_settlement_row_${rec.allocation.id}'),
      padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kindLabel,
                      style: textTheme.labelMedium?.copyWith(
                        color: semantic.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      PeopleBalancesUiHelpers.formatDebtAmount(
                        item,
                        rec.allocation.allocatedCents,
                      ),
                      style: DaywellTypography.numericBody(
                        color: amountColor,
                      ).copyWith(
                        decoration:
                            isVoided ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                resolvedVm?.occurrenceDate ?? rec.allocation.settlementDate,
                style: textTheme.bodySmall?.copyWith(
                  color: semantic.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          Wrap(
            spacing: SharedDesignTokens.spacingSm,
            runSpacing: SharedDesignTokens.spacingXs,
            children: [
              DaywellStatusBadge.finance(
                label: badgeLabel,
                tone: isNonCash
                    ? DaywellStatusTone.info
                    : DaywellStatusTone.success,
                neutral: isNonCash,
                showIcon: false,
                compact: true,
              ),
              if (isVoided)
                const DaywellStatusBadge.finance(
                  label: 'Voided',
                  tone: DaywellStatusTone.error,
                  showIcon: false,
                  compact: true,
                )
              else if (resolution?.wasCorrected ?? false)
                const DaywellStatusBadge.finance(
                  label: 'Edited',
                  tone: DaywellStatusTone.success,
                  showIcon: false,
                  compact: true,
                ),
            ],
          ),
          if (nonCashNote != null) ...[
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(
              nonCashNote,
              style: textTheme.bodySmall?.copyWith(
                color: semantic.textMuted,
              ),
            ),
          ],
          if (summaryTitle != null && summaryTitle.trim().isNotEmpty) ...[
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(
              summaryTitle,
              style: textTheme.bodySmall?.copyWith(
                color: semantic.textSecondary,
              ),
            ),
            if (isVoided && voidReason != null && voidReason.isNotEmpty)
              Text(
                'Void reason: $voidReason',
                style: textTheme.bodySmall?.copyWith(color: semantic.error),
              ),
          ],
          if (inspectHandler == null) ...[
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(
              key: ValueKey<String>(
                'pb_settlement_unavailable_${rec.allocation.id}',
              ),
              'Linked ledger transaction is unavailable.',
              style: textTheme.bodySmall?.copyWith(color: semantic.textMuted),
            ),
          ],
          if (inspectHandler != null || (canMutateEtb && !isVoided)) ...[
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Wrap(
              spacing: SharedDesignTokens.spacingSm,
              runSpacing: SharedDesignTokens.spacingXs,
              children: [
                if (inspectHandler != null && resolvedSettlementEntryId != null)
                  DaywellButton(
                    key: ValueKey<String>(
                      'pb_inspect_settlement_btn_${rec.allocation.id}',
                    ),
                    label: 'Inspect transaction',
                    leadingIcon: Icons.receipt_long_outlined,
                    variant: DaywellButtonVariant.outlined,
                    size: DaywellButtonSize.regular,
                    onPressed: () => inspectHandler(resolvedSettlementEntryId),
                  ),
                if (canMutateEtb && !isVoided)
                  DaywellButton(
                    key: ValueKey<String>(
                      'pb_void_settlement_btn_${rec.allocation.id}',
                    ),
                    label: 'Void Settlement',
                    variant: DaywellButtonVariant.destructive,
                    size: DaywellButtonSize.regular,
                    onPressed: () => showVoidSettlementDialog(
                      context,
                      controller: controller,
                      record: rec,
                      isExpenseOffset: isExpenseOffset,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  final String label;
  final String value;
  final bool isBold;

  const _SummaryLine({
    required this.label,
    required this.value,
    this.isBold = false,
  });

  @override
  Widget build(BuildContext context) {
    return FinanceMetricRow(
      label: label,
      value: value,
      emphasize: isBold,
      padding: const EdgeInsets.symmetric(vertical: 2),
    );
  }
}

class _MultiDebtPreviewRow extends StatelessWidget {
  final PlannedDebtAllocation allocation;
  final bool isReceivable;

  const _MultiDebtPreviewRow({
    super.key,
    required this.allocation,
    required this.isReceivable,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final rawDesc = allocation.debt.description?.trim();
    final title = (rawDesc != null && rawDesc.isNotEmpty)
        ? rawDesc
        : (isReceivable ? 'Receivable' : 'Payable');
    final settledFully = allocation.resultingStatus == DebtStatus.settled;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '${allocation.originOccurrenceDate} · '
                '${FinanceUiFormatters.formatEtbCents(allocation.reconciledOutstandingBeforeCents)} → '
                '${FinanceUiFormatters.formatEtbCents(allocation.remainingOutstandingAfterCents)}',
                style: textTheme.bodySmall?.copyWith(
                  color: semantic.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: SharedDesignTokens.spacingSm),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              FinanceUiFormatters.formatEtbCents(allocation.allocatedCents),
              style: DaywellTypography.numericBody(
                color: isReceivable ? semantic.income : semantic.expense,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
            DaywellStatusBadge.finance(
              label: settledFully ? 'Settled' : 'Partial',
              tone: settledFully
                  ? DaywellStatusTone.success
                  : DaywellStatusTone.info,
              quiet: !settledFully,
              showIcon: false,
              compact: true,
            ),
          ],
        ),
      ],
    );
  }
}
