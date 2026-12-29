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

  static _CashSettlementBreakdown _evaluateCashSettlementBreakdown({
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
    final parsedFee = trimmedFee.isEmpty
        ? 0
        : FinanceUiFormatters.parseEtbToCents(trimmedFee);
    final hasFeeError =
        trimmedFee.isNotEmpty && (parsedFee == null || parsedFee < 0);
    final feeErrorText = hasFeeError ? 'Enter valid non-negative fee.' : null;

    final hasBasicError = isPrincipalEmpty ||
        hasPrincipalError ||
        hasInterestError ||
        hasFeeError;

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

    return _CashSettlementBreakdown(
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

  /// Cash Settlement sheet separating Principal, Interest, and User Fee.
  static Future<bool> showCashSettlementSheet(
    BuildContext context, {
    required FinanceController controller,
    required DebtTimelineItem item,
  }) async {
    final debt = item.debt;
    final partyName = PeopleBalancesUiHelpers.partyDisplayNameForItem(item);
    final initialAccounts = controller.state.activeEtbSpendableAccounts;
    String? accountId =
        initialAccounts.isNotEmpty ? initialAccounts.first.id : null;
    bool accountWasInvalidated = false;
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

    final result = await showFinanceModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [principalCtrl, interestCtrl, feeCtrl, noteCtrl],
        child: ListenableBuilder(
          listenable: controller,
          builder: (listenableCtx, _) => StatefulBuilder(
            builder: (ctx, setModalState) {
              final semantic = ctx.daywellColors;
              final textTheme = Theme.of(ctx).textTheme;
              final liveState = controller.state;
              final accounts = liveState.activeEtbSpendableAccounts;

              DebtModel? liveDebt;
              for (final candidate in liveState.debts) {
                if (candidate.id == debt.id) {
                  liveDebt = candidate;
                  break;
                }
              }
              String? debtIneligibleReason;
              if (liveDebt == null) {
                debtIneligibleReason =
                    'This record is no longer available. Close this sheet and refresh.';
              } else if (liveDebt.status != DebtStatus.active ||
                  liveDebt.outstandingCents <= 0) {
                debtIneligibleReason =
                    'This record is no longer active with a remaining balance.';
              } else if (liveState.journalEntries.isNotEmpty) {
                try {
                  DoubleEntryEngine.assertEtbDebtEligible(
                    debt: liveDebt,
                    accounts: liveState.accounts,
                    entries: liveState.journalEntries,
                    postings: liveState.postings,
                    allocations: liveState.settlementAllocations,
                  );
                } on DoubleEntryValidationError catch (e) {
                  debtIneligibleReason = e.message;
                }
              }
              final effectiveDebt = liveDebt ?? debt;
              final isReceivable =
                  effectiveDebt.debtType == DebtType.receivable;

              final hasSelectedAccount =
                  accountId != null && accounts.any((a) => a.id == accountId);
              if (accountId != null && !hasSelectedAccount) {
                accountId = null;
                accountWasInvalidated = true;
              }
              final String? effectiveAccountId =
                  hasSelectedAccount ? accountId : null;
              final accountUnavailableWarning = accountWasInvalidated &&
                      effectiveAccountId == null &&
                      accounts.isNotEmpty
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

              final breakdown = _evaluateCashSettlementBreakdown(
                principalRaw: principalCtrl.text,
                interestRaw: interestCtrl.text,
                feeRaw: feeCtrl.text,
                isReceivable: isReceivable,
                maxPrincipalCents: debtIneligibleReason == null
                    ? effectiveDebt.outstandingCents
                    : null,
              );
              final canSubmit = !isSaving &&
                  debtIneligibleReason == null &&
                  effectiveAccountId != null &&
                  !breakdown.hasAnyError;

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
                          'Cash Settlement: $partyName',
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Outstanding: ${FinanceUiFormatters.formatEtbCents(effectiveDebt.outstandingCents)} · '
                          '${isReceivable ? 'Receiving reduces what $partyName owes you.' : 'Paying reduces what you owe $partyName.'}',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                        if (error != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            key: const ValueKey<String>(
                              'pb_cash_settle_error_banner',
                            ),
                            message: error!,
                            tone: DaywellStatusTone.error,
                          ),
                        ],
                        if (debtIneligibleReason != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            key: const ValueKey<String>(
                              'pb_cash_settle_ineligible_banner',
                            ),
                            message: debtIneligibleReason,
                            tone: DaywellStatusTone.warning,
                          ),
                        ],
                        if (accountUnavailableWarning != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            key: const ValueKey<String>(
                              'pb_cash_settle_account_unavailable_banner',
                            ),
                            message: accountUnavailableWarning,
                            tone: DaywellStatusTone.warning,
                          ),
                        ],
                        const SizedBox(
                          height: SharedDesignTokens.spacingCompact,
                        ),
                        if (accounts.isEmpty)
                          const DaywellStatusBanner(
                            key: ValueKey<String>(
                              'pb_cash_settle_no_accounts_banner',
                            ),
                            message:
                                'Add an active spendable ETB account to record a cash settlement.',
                            tone: DaywellStatusTone.warning,
                          )
                        else ...[
                          DaywellDropdownField<String>(
                            key: const ValueKey<String>(
                              'pb_cash_settle_account_field',
                            ),
                            label: isReceivable
                                ? 'Receive Into ETB Account'
                                : 'Pay From ETB Account',
                            hintText: 'Select an active ETB account',
                            value: effectiveAccountId,
                            errorText: accountUnavailableWarning != null
                                ? 'Select an available account.'
                                : null,
                            enabled: !isSaving && debtIneligibleReason == null,
                            isRequired: true,
                            items: [
                              for (final a in accounts)
                                DropdownMenuItem<String>(
                                  value: a.id,
                                  child: Text(a.name),
                                ),
                            ],
                            onChanged: (v) => setModalState(() {
                              accountId = v;
                              if (v != null) {
                                accountWasInvalidated = false;
                              }
                              error = null;
                            }),
                          ),
                          const SizedBox(
                            height: SharedDesignTokens.spacingCompact,
                          ),
                          Wrap(
                            spacing: SharedDesignTokens.spacingSm,
                            children: [
                              DaywellButton(
                                label: 'Full Balance',
                                variant: DaywellButtonVariant.outlined,
                                size: DaywellButtonSize.compact,
                                onPressed: isSaving ||
                                        debtIneligibleReason != null
                                    ? null
                                    : () {
                                        principalCtrl.text = FinanceUiFormatters
                                            .formatCentsAsInput(
                                          effectiveDebt.outstandingCents,
                                        );
                                        setModalState(() => error = null);
                                      },
                              ),
                              if (effectiveDebt.outstandingCents >= 200)
                                DaywellButton(
                                  label: '50%',
                                  variant: DaywellButtonVariant.outlined,
                                  size: DaywellButtonSize.compact,
                                  onPressed: isSaving ||
                                          debtIneligibleReason != null
                                      ? null
                                      : () {
                                          principalCtrl.text =
                                              FinanceUiFormatters
                                                  .formatCentsAsInput(
                                            effectiveDebt.outstandingCents ~/ 2,
                                          );
                                          setModalState(() => error = null);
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
                            errorText: breakdown.principalErrorText,
                            enabled: !isSaving && debtIneligibleReason == null,
                            isRequired: true,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) => setModalState(() => error = null),
                          ),
                          const SizedBox(
                            height: SharedDesignTokens.spacingCompact,
                          ),
                          DaywellTextField(
                            key: const ValueKey<String>(
                              'pb_cash_settle_interest_field',
                            ),
                            controller: interestCtrl,
                            label: 'Optional Interest (ETB)',
                            hintText: '0.00',
                            errorText: breakdown.interestErrorText,
                            enabled: !isSaving && debtIneligibleReason == null,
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
                              'pb_cash_settle_fee_field',
                            ),
                            controller: feeCtrl,
                            label: 'Optional Transaction Fee (ETB)',
                            hintText: '0.00',
                            helperText: feeHelperText,
                            errorText: breakdown.feeErrorText ??
                                breakdown.feeExceedsIncomingError,
                            enabled: !isSaving && debtIneligibleReason == null,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) => setModalState(() => error = null),
                          ),
                          if (!breakdown.hasFeeError &&
                              (breakdown.feeCents ?? 0) > 0 &&
                              feeCatItems.isNotEmpty) ...[
                            const SizedBox(
                              height: SharedDesignTokens.spacingCompact,
                            ),
                            DaywellDropdownField<String>(
                              label: 'Fee Category (Personal Expense)',
                              value: selectedFeeCat,
                              enabled:
                                  !isSaving && debtIneligibleReason == null,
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
                              'pb_cash_settle_note_field',
                            ),
                            controller: noteCtrl,
                            label: 'Description (optional)',
                            enabled: !isSaving && debtIneligibleReason == null,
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
                                onPressed: isSaving ||
                                        debtIneligibleReason != null
                                    ? null
                                    : () async {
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
                                  value: breakdown.hasPrincipalError
                                      ? 'Invalid amount'
                                      : breakdown.isPrincipalEmpty
                                          ? '—'
                                          : FinanceUiFormatters.formatEtbCents(
                                              breakdown.principalCents!,
                                            ),
                                ),
                                _SummaryLine(
                                  label: isReceivable
                                      ? 'Interest income'
                                      : 'Interest expense',
                                  value: breakdown.hasInterestError
                                      ? 'Invalid amount'
                                      : FinanceUiFormatters.formatEtbCents(
                                          breakdown.interestCents!,
                                        ),
                                ),
                                _SummaryLine(
                                  label: 'Transaction fee (your expense only)',
                                  value: breakdown.hasFeeError
                                      ? 'Invalid amount'
                                      : FinanceUiFormatters.formatEtbCents(
                                          breakdown.feeCents!,
                                        ),
                                ),
                                const Divider(height: 12),
                                _SummaryLine(
                                  label: isReceivable
                                      ? 'Net cash received'
                                      : 'Total cash paid',
                                  value: breakdown.netCashMovedCents == null
                                      ? '—'
                                      : FinanceUiFormatters.formatEtbCents(
                                          breakdown.netCashMovedCents!,
                                        ),
                                  isBold: true,
                                ),
                              ],
                            ),
                          ),
                          if (breakdown.feeExceedsIncomingError != null) ...[
                            const SizedBox(
                                height: SharedDesignTokens.spacingXs),
                            DaywellStatusBanner.financeCompact(
                              key: const ValueKey<String>(
                                'pb_cash_settle_fee_exceeds_banner',
                              ),
                              message: breakdown.feeExceedsIncomingError!,
                              tone: DaywellStatusTone.error,
                            ),
                          ],
                          const SizedBox(height: SharedDesignTokens.spacingMd),
                          DaywellButton(
                            key: const ValueKey<String>(
                              'pb_cash_settle_submit_btn',
                            ),
                            label: isReceivable
                                ? 'Record Repayment Received'
                                : 'Record Repayment Made',
                            fullWidth: true,
                            isLoading: isSaving,
                            onPressed: !canSubmit
                                ? null
                                : () async {
                                    final liveSubmitState = controller.state;
                                    DebtModel? liveSubmitDebt;
                                    for (final d in liveSubmitState.debts) {
                                      if (d.id == debt.id) {
                                        liveSubmitDebt = d;
                                        break;
                                      }
                                    }
                                    if (liveSubmitDebt == null ||
                                        liveSubmitDebt.status !=
                                            DebtStatus.active ||
                                        liveSubmitDebt.outstandingCents <= 0) {
                                      setModalState(
                                        () => error =
                                            'This record is no longer eligible for cash settlement.',
                                      );
                                      return;
                                    }
                                    if (liveSubmitState
                                        .journalEntries.isNotEmpty) {
                                      try {
                                        DoubleEntryEngine.assertEtbDebtEligible(
                                          debt: liveSubmitDebt,
                                          accounts: liveSubmitState.accounts,
                                          entries:
                                              liveSubmitState.journalEntries,
                                          postings: liveSubmitState.postings,
                                          allocations: liveSubmitState
                                              .settlementAllocations,
                                        );
                                      } on DoubleEntryValidationError catch (e) {
                                        setModalState(() => error = e.message);
                                        return;
                                      }
                                    }
                                    final liveSubmitAccounts = liveSubmitState
                                        .activeEtbSpendableAccounts;
                                    final chosenAccountId = accountId;
                                    if (chosenAccountId == null ||
                                        !liveSubmitAccounts.any(
                                          (a) => a.id == chosenAccountId,
                                        )) {
                                      accountId = null;
                                      accountWasInvalidated = true;
                                      setModalState(
                                        () => error =
                                            'The selected account is no longer available. Choose an active ETB account.',
                                      );
                                      return;
                                    }
                                    final submitBreakdown =
                                        _evaluateCashSettlementBreakdown(
                                      principalRaw: principalCtrl.text,
                                      interestRaw: interestCtrl.text,
                                      feeRaw: feeCtrl.text,
                                      isReceivable: liveSubmitDebt.debtType ==
                                          DebtType.receivable,
                                      maxPrincipalCents:
                                          liveSubmitDebt.outstandingCents,
                                    );
                                    if (submitBreakdown.hasAnyError) {
                                      setModalState(
                                        () => error = submitBreakdown
                                                .principalErrorText ??
                                            submitBreakdown.interestErrorText ??
                                            submitBreakdown.feeErrorText ??
                                            submitBreakdown
                                                .feeExceedsIncomingError ??
                                            'Enter principal between 0.01 and outstanding balance.',
                                      );
                                      return;
                                    }
                                    final submitFeeItems = FinanceUiFormatters
                                        .buildFeeCategoryDropdownItems(
                                      liveSubmitState.categories,
                                      preserveCategoryId: feeCategoryId,
                                    );
                                    final submitFeeCat = submitFeeItems.any(
                                      (i) => i.value == feeCategoryId,
                                    )
                                        ? feeCategoryId
                                        : (submitFeeItems.isEmpty
                                            ? feeCategoryId
                                            : (submitFeeItems.first.value ??
                                                feeCategoryId));
                                    final principal =
                                        submitBreakdown.principalCents!;
                                    final interest =
                                        submitBreakdown.interestCents!;
                                    final fee = submitBreakdown.feeCents!;

                                    setModalState(() {
                                      isSaving = true;
                                      error = null;
                                    });
                                    final cleanNote = noteCtrl.text.trim();
                                    final desc = cleanNote.isEmpty
                                        ? 'Settlement: $partyName'
                                        : 'Settlement: $partyName — $cleanNote';
                                    String? err;
                                    try {
                                      await controller
                                          .recordDoubleEntrySettlement(
                                        debt: liveSubmitDebt,
                                        settlementAssetAccountId:
                                            chosenAccountId,
                                        allocatedCents: principal,
                                        interestCents: interest,
                                        feeCents: fee,
                                        feeCategoryId:
                                            fee > 0 ? submitFeeCat : null,
                                        settlementDate: date.toIsoString(),
                                        description: desc,
                                      );
                                      err = controller.state.errorMessage;
                                    } catch (e) {
                                      err = e.toString();
                                    }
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
                ),
              );
            },
          ),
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
    bool accountWasInvalidated = false;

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
                final addedNewLoan = eligibleRows.any(
                  (row) => !initialDebtIds.contains(row.debt.id),
                );
                if (eligibleRows.isNotEmpty &&
                    (lostInitialLoan || balanceChanged)) {
                  return 'Eligible loan balances changed while this sheet was open. Review the updated amounts before confirming.';
                }
                if (addedNewLoan) {
                  return 'A new eligible loan was added while this sheet was open. Review the updated list before confirming.';
                }
                return null;
              }();

              // Keep account selection synchronized with active ETB accounts;
              // clear the selection permanently if it disappears mid-session so
              // later unarchiving never silently restores it.
              final hasSelectedAccount =
                  accountId != null && accounts.any((a) => a.id == accountId);
              if (accountId != null && !hasSelectedAccount) {
                accountId = null;
                accountWasInvalidated = true;
              }
              final String? effectiveAccountId =
                  hasSelectedAccount ? accountId : null;
              final accountUnavailableWarning = accountWasInvalidated &&
                      effectiveAccountId == null &&
                      accounts.isNotEmpty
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

              final breakdown = _evaluateCashSettlementBreakdown(
                principalRaw: principalCtrl.text,
                interestRaw: interestCtrl.text,
                feeRaw: feeCtrl.text,
                isReceivable: isReceivable,
              );
              final pCents = breakdown.principalCents ?? 0;
              final hasPrincipalError = breakdown.hasPrincipalError;
              final hasInterestError = breakdown.hasInterestError;
              final hasFeeError = breakdown.hasFeeError;
              final netCashMoved = breakdown.netCashMovedCents;

              // Live oldest-first preview via Stage 2A domain planner.
              MultiDebtSettlementPlan? oldestFirstPreview;
              String? previewError;
              if (strategy == DebtAllocationStrategy.oldestFirst &&
                  eligibleRows.isNotEmpty &&
                  breakdown.principalCents != null &&
                  breakdown.principalCents! > 0) {
                try {
                  oldestFirstPreview =
                      DoubleEntryEngine.planDebtSettlementAllocations(
                    partyId: partyId,
                    debtType: debtType,
                    repaymentPrincipalCents: breakdown.principalCents!,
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
                  breakdown.principalCents != null &&
                  breakdown.principalCents! > 0 &&
                  manualRemainderCents == 0;

              final canSubmit = !isSaving &&
                  eligibleRows.isNotEmpty &&
                  liveEligible.planWarning == null &&
                  effectiveAccountId != null &&
                  !breakdown.hasAnyError &&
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
                            enabled: !isSaving,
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
                              if (v != null) {
                                accountWasInvalidated = false;
                              }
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
                                onPressed: isSaving
                                    ? null
                                    : () {
                                        principalCtrl.text = FinanceUiFormatters
                                            .formatCentsAsInput(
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
                                  onPressed: isSaving
                                      ? null
                                      : () {
                                          principalCtrl.text =
                                              FinanceUiFormatters
                                                  .formatCentsAsInput(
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
                            errorText: breakdown.principalErrorText,
                            enabled: !isSaving,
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
                                onSelected: isSaving
                                    ? null
                                    : (_) => setModalState(() {
                                          strategy = DebtAllocationStrategy
                                              .oldestFirst;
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
                                onSelected: isSaving
                                    ? null
                                    : (_) => setModalState(() {
                                          strategy =
                                              DebtAllocationStrategy.manual;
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
                                              enabled: !isSaving,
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
                                        : breakdown.isPrincipalEmpty
                                            ? '—'
                                            : FinanceUiFormatters
                                                .formatEtbCents(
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
                                    value: (hasPrincipalError ||
                                            breakdown.isPrincipalEmpty)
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
                            errorText: breakdown.interestErrorText,
                            enabled: !isSaving,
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
                            errorText: breakdown.feeErrorText ??
                                breakdown.feeExceedsIncomingError,
                            enabled: !isSaving,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) => setModalState(() => error = null),
                          ),
                          if (!hasFeeError &&
                              (breakdown.feeCents ?? 0) > 0 &&
                              feeCatItems.isNotEmpty) ...[
                            const SizedBox(
                              height: SharedDesignTokens.spacingCompact,
                            ),
                            DaywellDropdownField<String>(
                              label: 'Fee Category (Personal Expense)',
                              value: selectedFeeCat,
                              enabled: !isSaving,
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
                            enabled: !isSaving,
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
                                onPressed: isSaving
                                    ? null
                                    : () async {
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
                                      : breakdown.isPrincipalEmpty
                                          ? '—'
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
                                          breakdown.interestCents!,
                                        ),
                                ),
                                _SummaryLine(
                                  label: 'Transaction fee (your expense only)',
                                  value: hasFeeError
                                      ? 'Invalid amount'
                                      : FinanceUiFormatters.formatEtbCents(
                                          breakdown.feeCents!,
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
                          if (breakdown.feeExceedsIncomingError != null) ...[
                            const SizedBox(
                                height: SharedDesignTokens.spacingXs),
                            DaywellStatusBanner.financeCompact(
                              key: const ValueKey<String>(
                                'pb_multi_fee_exceeds_banner',
                              ),
                              message: breakdown.feeExceedsIncomingError!,
                              tone: DaywellStatusTone.error,
                            ),
                          ],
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
                                    // Recompute ALL eligibility, account, breakdown,
                                    // and allocation values from live state at submit time.
                                    final liveSubmitState = controller.state;
                                    final liveSubmitEligible =
                                        resolveEligibleRows(liveSubmitState);
                                    if (liveSubmitEligible.planWarning !=
                                        null) {
                                      setModalState(
                                        () => error =
                                            liveSubmitEligible.planWarning,
                                      );
                                      return;
                                    }
                                    if (liveSubmitEligible.rows.isEmpty) {
                                      setModalState(
                                        () => error =
                                            'No eligible active ETB balances remain for this person and direction.',
                                      );
                                      return;
                                    }

                                    final liveSubmitAccounts = liveSubmitState
                                        .activeEtbSpendableAccounts;
                                    final chosenAccountId = accountId;
                                    if (chosenAccountId == null ||
                                        !liveSubmitAccounts.any(
                                          (a) => a.id == chosenAccountId,
                                        )) {
                                      accountId = null;
                                      accountWasInvalidated = true;
                                      setModalState(
                                        () => error =
                                            'The selected account is no longer available. Choose an active ETB account.',
                                      );
                                      return;
                                    }

                                    final submitBreakdown =
                                        _evaluateCashSettlementBreakdown(
                                      principalRaw: principalCtrl.text,
                                      interestRaw: interestCtrl.text,
                                      feeRaw: feeCtrl.text,
                                      isReceivable: isReceivable,
                                    );
                                    if (submitBreakdown.hasAnyError) {
                                      setModalState(
                                        () => error = submitBreakdown
                                                .principalErrorText ??
                                            submitBreakdown.interestErrorText ??
                                            submitBreakdown.feeErrorText ??
                                            submitBreakdown
                                                .feeExceedsIncomingError ??
                                            'Enter a repayment principal greater than 0.',
                                      );
                                      return;
                                    }

                                    final principal =
                                        submitBreakdown.principalCents!;
                                    final interest =
                                        submitBreakdown.interestCents!;
                                    final fee = submitBreakdown.feeCents!;

                                    final submitFeeItems = FinanceUiFormatters
                                        .buildFeeCategoryDropdownItems(
                                      liveSubmitState.categories,
                                      preserveCategoryId: feeCategoryId,
                                    );
                                    final submitFeeCat = submitFeeItems.any(
                                      (i) => i.value == feeCategoryId,
                                    )
                                        ? feeCategoryId
                                        : (submitFeeItems.isEmpty
                                            ? feeCategoryId
                                            : (submitFeeItems.first.value ??
                                                feeCategoryId));

                                    List<ManualDebtAllocationInput>?
                                        liveManualPayload;
                                    if (strategy ==
                                        DebtAllocationStrategy.oldestFirst) {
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
                                          strategy: DebtAllocationStrategy
                                              .oldestFirst,
                                        );
                                      } on DoubleEntryValidationError catch (e) {
                                        setModalState(() => error = e.message);
                                        return;
                                      }
                                    } else {
                                      final liveManualInputs =
                                          <ManualDebtAllocationInput>[];
                                      var liveManualTotal = 0;
                                      var liveHasManualError = false;
                                      for (final row
                                          in liveSubmitEligible.rows) {
                                        final raw =
                                            manualControllers[row.debt.id]
                                                    ?.text
                                                    .trim() ??
                                                '';
                                        if (raw.isEmpty) continue;
                                        final parsed =
                                            FinanceUiFormatters.parseEtbToCents(
                                          raw,
                                        );
                                        if (parsed == null || parsed < 0) {
                                          liveHasManualError = true;
                                          break;
                                        }
                                        if (parsed == 0) continue;
                                        if (parsed > row.outstandingCents) {
                                          liveHasManualError = true;
                                          break;
                                        }
                                        liveManualTotal += parsed;
                                        liveManualInputs.add(
                                          ManualDebtAllocationInput(
                                            debtId: row.debt.id,
                                            allocatedCents: parsed,
                                          ),
                                        );
                                      }
                                      if (liveHasManualError) {
                                        setModalState(
                                          () => error =
                                              'Fix invalid per-loan allocation amounts before confirming.',
                                        );
                                        return;
                                      }
                                      if (liveManualInputs.isEmpty ||
                                          liveManualTotal != principal) {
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
                                          manualAllocations: liveManualInputs,
                                        );
                                      } on DoubleEntryValidationError catch (e) {
                                        setModalState(() => error = e.message);
                                        return;
                                      }
                                      liveManualPayload = liveManualInputs;
                                    }

                                    setModalState(() {
                                      isSaving = true;
                                      error = null;
                                    });
                                    final cleanNote = noteCtrl.text.trim();
                                    final desc = cleanNote.isEmpty
                                        ? 'Settlement: $partyName'
                                        : 'Settlement: $partyName — $cleanNote';
                                    MultiDebtSettlementBuildResult? saved;
                                    String? err;
                                    try {
                                      saved = await controller
                                          .recordMultiDebtSettlement(
                                        partyId: partyId,
                                        debtType: debtType,
                                        settlementAssetAccountId:
                                            chosenAccountId,
                                        repaymentPrincipalCents: principal,
                                        strategy: strategy,
                                        manualAllocations: liveManualPayload,
                                        interestCents: interest,
                                        feeCents: fee,
                                        feeCategoryId:
                                            fee > 0 ? submitFeeCat : null,
                                        settlementDate: date.toIsoString(),
                                        description: desc,
                                      );
                                      err = controller.state.errorMessage;
                                    } catch (e) {
                                      saved = null;
                                      err = e.toString();
                                    }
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

  static _VoidSettlementInspection _inspectVoidSettlementState({
    required FinanceModuleState liveState,
    required DebtTimelineSettlementRecord record,
    String? expectedDebtId,
    String? expectedPartyId,
  }) {
    final issues = <String>[];
    final rawSettlementEntryId = record.allocation.settlementEntryId;
    final hasEntryIdWhitespace =
        rawSettlementEntryId != rawSettlementEntryId.trim();
    if (rawSettlementEntryId.trim().isEmpty) {
      issues.add('Settlement entry ID is missing or blank.');
      return _VoidSettlementInspection(
        settlementEntryId: rawSettlementEntryId,
        settlementEntry: null,
        groupedLoans: const <_VoidSettlementLoanSummary>[],
        allocationRowCount: 0,
        totalAllocatedCents: 0,
        hasNonPositiveAmount: false,
        hasDuplicateDebtReferences: false,
        issues: issues,
      );
    }
    if (hasEntryIdWhitespace) {
      issues.add(
        'Settlement entry ID contains leading or trailing whitespace.',
      );
    }

    final settlementEntryId = rawSettlementEntryId;
    final matchingEntries = liveState.journalEntries
        .where((e) => e.id == settlementEntryId)
        .toList();
    JournalEntryModel? settlementEntry;
    if (matchingEntries.isEmpty) {
      issues.add('The linked settlement journal entry could not be found.');
    } else if (matchingEntries.length > 1) {
      issues.add('Multiple journal entries share this settlement ID.');
    } else {
      settlementEntry = matchingEntries.single;
      if (settlementEntry.entryType != EntryType.settlement) {
        issues.add('The linked ledger entry is not a settlement record.');
      }
      if (settlementEntry.isVoided) {
        issues.add('This settlement has already been voided.');
      }
    }

    final linkedAllocations = liveState.settlementAllocations
        .where((a) => a.settlementEntryId == settlementEntryId)
        .toList();
    if (linkedAllocations.isEmpty) {
      issues.add(
        'No persisted settlement allocation records were found for this settlement.',
      );
    }

    final recordAllocId = record.allocation.id;
    if (recordAllocId.trim().isEmpty) {
      issues.add('The selected settlement allocation has a blank ID.');
    } else {
      if (recordAllocId != recordAllocId.trim()) {
        issues.add(
          'The selected settlement allocation ID contains leading or trailing whitespace.',
        );
      }
      if (linkedAllocations.isNotEmpty &&
          !linkedAllocations.any((a) => a.id == recordAllocId)) {
        issues.add(
          'The selected settlement allocation is no longer linked to this settlement.',
        );
      }
    }

    final hasExpectedDebtId =
        expectedDebtId != null && expectedDebtId.trim().isNotEmpty;
    final hasExpectedDebtWhitespace =
        expectedDebtId != null && expectedDebtId != expectedDebtId.trim();
    if (hasExpectedDebtWhitespace) {
      issues.add(
        'Expected loan ID contains leading or trailing whitespace.',
      );
    }

    final hasExpectedPartyId =
        expectedPartyId != null && expectedPartyId.trim().isNotEmpty;
    final hasExpectedPartyWhitespace =
        expectedPartyId != null && expectedPartyId != expectedPartyId.trim();
    if (hasExpectedPartyWhitespace) {
      issues.add(
        'Expected person ID contains leading or trailing whitespace.',
      );
    }

    final debtById = <String, DebtModel>{
      for (final d in liveState.debts) d.id: d,
    };
    final accountById = <String, AccountModel>{
      for (final a in liveState.accounts) a.id: a,
    };

    final seenAllocIds = <String>{};
    var hasBlankAllocId = false;
    var hasAllocIdWhitespace = false;
    var hasDuplicateAllocId = false;
    var hasBlankDebtId = false;
    var hasDebtIdWhitespace = false;
    var hasPartyIdWhitespace = false;
    var hasNonPositiveAmount = false;
    var hasMissingDebt = false;
    var hasUnrecognizedDebtType = false;
    var hasMixedDebtTypes = false;
    var hasPartyMismatch = false;
    var hasDuplicateDebtReferences = false;

    DebtType? inferredDebtType;
    String? inferredPartyId;
    var totalAllocatedCents = 0;
    final totalsByDebtKey = <String, int>{};
    final rowsByDebtKey = <String, int>{};
    final invalidAmtByDebtKey = <String, bool>{};
    final debtObjByKey = <String, DebtModel?>{};
    final debtIdByKey = <String, String>{};
    var matchedExpectedDebt = !hasExpectedDebtId;

    for (final alloc in linkedAllocations) {
      final allocId = alloc.id;
      if (allocId.trim().isEmpty) {
        hasBlankAllocId = true;
      } else {
        if (allocId != allocId.trim()) {
          hasAllocIdWhitespace = true;
        }
        if (!seenAllocIds.add(allocId)) {
          hasDuplicateAllocId = true;
        }
      }

      final allocDebtId = alloc.debtId;
      final isBlankDebtId = allocDebtId.trim().isEmpty;
      if (isBlankDebtId) {
        hasBlankDebtId = true;
      } else {
        if (allocDebtId != allocDebtId.trim()) {
          hasDebtIdWhitespace = true;
        }
        if (!matchedExpectedDebt &&
            hasExpectedDebtId &&
            allocDebtId == expectedDebtId) {
          matchedExpectedDebt = true;
        }
      }

      final isNonPositive = alloc.allocatedCents <= 0;
      if (isNonPositive) {
        hasNonPositiveAmount = true;
      }
      totalAllocatedCents += alloc.allocatedCents;

      final linkedDebt = isBlankDebtId ? null : debtById[allocDebtId];
      if (linkedDebt == null) {
        if (!isBlankDebtId) {
          hasMissingDebt = true;
        }
      } else {
        final dt = linkedDebt.debtType;
        if (!DebtType.values.contains(dt)) {
          hasUnrecognizedDebtType = true;
        } else if (inferredDebtType == null) {
          inferredDebtType = dt;
        } else if (inferredDebtType != dt) {
          hasMixedDebtTypes = true;
        }

        final debtPartyId = linkedDebt.partyId;
        if (debtPartyId != null && debtPartyId != debtPartyId.trim()) {
          hasPartyIdWhitespace = true;
        }
        if (hasExpectedPartyId) {
          if (debtPartyId == null || debtPartyId != expectedPartyId) {
            hasPartyMismatch = true;
          }
        } else if (linkedAllocations.length > 1) {
          if (debtPartyId == null || debtPartyId.trim().isEmpty) {
            hasPartyMismatch = true;
          } else if (inferredPartyId == null) {
            inferredPartyId = debtPartyId;
          } else if (inferredPartyId != debtPartyId) {
            hasPartyMismatch = true;
          }
        }
      }

      final groupKey = isBlankDebtId ? '__blank__:$allocId' : allocDebtId;
      debtObjByKey[groupKey] = linkedDebt;
      debtIdByKey[groupKey] = isBlankDebtId ? '' : allocDebtId;
      rowsByDebtKey[groupKey] = (rowsByDebtKey[groupKey] ?? 0) + 1;
      totalsByDebtKey[groupKey] =
          (totalsByDebtKey[groupKey] ?? 0) + alloc.allocatedCents;
      if (isNonPositive) {
        invalidAmtByDebtKey[groupKey] = true;
      }
      if (!isBlankDebtId && (rowsByDebtKey[groupKey] ?? 0) > 1) {
        hasDuplicateDebtReferences = true;
      }
    }

    if (hasBlankAllocId) {
      issues.add('One or more settlement allocation records have a blank ID.');
    }
    if (hasAllocIdWhitespace) {
      issues.add(
        'One or more settlement allocation IDs contain leading or trailing whitespace.',
      );
    }
    if (hasDuplicateAllocId) {
      issues.add('Duplicate settlement allocation IDs were detected.');
    }
    if (hasBlankDebtId) {
      issues.add(
        'One or more settlement allocations are missing a loan reference.',
      );
    }
    if (hasDebtIdWhitespace) {
      issues.add(
        'One or more settlement allocations have a loan ID with leading or trailing whitespace.',
      );
    }
    if (hasPartyIdWhitespace) {
      issues.add(
        'One or more linked loans have a person ID with leading or trailing whitespace.',
      );
    }
    if (hasNonPositiveAmount) {
      issues.add(
        'One or more settlement allocations have a zero or negative amount.',
      );
    }
    if (hasMissingDebt) {
      issues.add(
        'One or more loans referenced by this settlement could not be found.',
      );
    }
    if (hasUnrecognizedDebtType) {
      issues.add('One or more linked loans have an unrecognized direction.');
    }
    if (hasMixedDebtTypes) {
      issues.add(
        'Linked settlement allocations reference conflicting loan directions.',
      );
    }
    if (hasPartyMismatch) {
      issues.add(
        'Linked settlement allocations do not belong to the same person.',
      );
    }
    if (!matchedExpectedDebt && linkedAllocations.isNotEmpty) {
      issues.add('This settlement does not include the selected loan.');
    }
    if (hasDuplicateDebtReferences) {
      issues.add(
        'Duplicate allocation rows reference the same loan. Affected loans cannot be safely verified until repaired.',
      );
    }

    if (settlementEntry != null) {
      final entryPostings = liveState.postings
          .where((p) => p.entryId == settlementEntryId)
          .toList();
      if (entryPostings.isEmpty) {
        issues.add('No ledger postings were found for this settlement.');
      } else {
        var totalDebits = 0;
        var totalCredits = 0;
        var hasInvalidPostingId = false;
        var hasInvalidAccountId = false;
        var hasNonPositivePostingAmt = false;
        var hasLegacyClearing = false;

        for (final p in entryPostings) {
          if (p.id.trim().isEmpty || p.id != p.id.trim()) {
            hasInvalidPostingId = true;
          }
          if (p.accountId.trim().isEmpty || p.accountId != p.accountId.trim()) {
            hasInvalidAccountId = true;
          }
          final acc = accountById[p.accountId];
          if (p.accountId == SystemControlAccounts.legacyOffset ||
              acc?.subType == AccountSubType.legacyClearing) {
            hasLegacyClearing = true;
          }
          if (p.amountCents <= 0) {
            hasNonPositivePostingAmt = true;
          } else if (p.direction == PostingDirection.debit) {
            totalDebits += p.amountCents;
          } else {
            totalCredits += p.amountCents;
          }
        }

        if (hasInvalidPostingId) {
          issues.add(
            'One or more ledger postings have a blank or malformed ID.',
          );
        }
        if (hasInvalidAccountId) {
          issues.add(
            'One or more ledger postings have a blank or malformed account ID.',
          );
        }
        if (hasNonPositivePostingAmt) {
          issues.add(
            'One or more ledger postings have a zero or negative amount.',
          );
        }
        if (totalDebits <= 0 || totalDebits != totalCredits) {
          issues.add(
            'Ledger entry is unbalanced '
            '(debits ${FinanceUiFormatters.formatEtbCents(totalDebits)} vs '
            'credits ${FinanceUiFormatters.formatEtbCents(totalCredits)}).',
          );
        }
        if (hasLegacyClearing) {
          issues.add(
            'Legacy clearing offset entries are read-only and cannot be voided.',
          );
        } else if (inferredDebtType != null &&
            !hasMixedDebtTypes &&
            !hasNonPositiveAmount &&
            !hasNonPositivePostingAmt &&
            !hasInvalidAccountId &&
            linkedAllocations.isNotEmpty) {
          final isReceivable = inferredDebtType == DebtType.receivable;
          var expectedControlTotal = 0;
          var hasWrongTypeControl = false;
          var hasOpposingControl = false;
          var hasAssetPosting = false;
          var assetDebitTotal = 0;
          var assetCreditTotal = 0;
          var hasEquityPosting = false;
          var equityDebitTotal = 0;
          var equityCreditTotal = 0;
          var hasExpensePosting = false;
          var hasUnexpectedExpenseCredit = false;
          var feePostingTotal = 0;
          var interestExpenseTotal = 0;
          var plainExpenseDebitTotal = 0;
          var hasIncomePosting = false;
          var hasUnexpectedIncomeDebit = false;
          var hasMismatchedIncomeCategory = false;
          var interestIncomeTotal = 0;
          var unexpectedIncomeCreditTotal = 0;
          final unexpectedAccounts = <String>[];

          // Pre-scan for asset legs so fee-category distinction applies
          // cleanly to cash settlements without misclassifying a
          // receivable-funded expense offset assigned to cat-fees.
          final entryHasAssetLeg = entryPostings.any((p) {
            final acc = accountById[p.accountId];
            return acc != null &&
                !acc.isSystem &&
                !SystemControlAccounts.isSystemControlId(p.accountId) &&
                acc.type == AccountType.asset;
          });

          for (final p in entryPostings) {
            final acc = accountById[p.accountId];
            final isReceivableCtrl =
                p.accountId == SystemControlAccounts.receivable ||
                    acc?.subType == AccountSubType.receivable;
            final isPayableCtrl =
                p.accountId == SystemControlAccounts.payable ||
                    acc?.subType == AccountSubType.payable;
            final isEquityCtrl = p.accountId == SystemControlAccounts.equity ||
                acc?.subType == AccountSubType.openingEquity;
            final isIncomeCtrl = p.accountId == SystemControlAccounts.income ||
                acc?.subType == AccountSubType.nominalIncome;
            final isExpenseCtrl =
                p.accountId == SystemControlAccounts.expense ||
                    acc?.subType == AccountSubType.nominalExpense;
            final isAssetAcc = acc != null &&
                !acc.isSystem &&
                !SystemControlAccounts.isSystemControlId(p.accountId) &&
                acc.type == AccountType.asset;

            if (isReceivableCtrl) {
              if (!isReceivable) {
                hasWrongTypeControl = true;
              } else if (p.direction == PostingDirection.debit) {
                hasOpposingControl = true;
              } else {
                expectedControlTotal += p.amountCents;
              }
            } else if (isPayableCtrl) {
              if (isReceivable) {
                hasWrongTypeControl = true;
              } else if (p.direction == PostingDirection.credit) {
                hasOpposingControl = true;
              } else {
                expectedControlTotal += p.amountCents;
              }
            } else if (isAssetAcc) {
              hasAssetPosting = true;
              if (p.direction == PostingDirection.debit) {
                assetDebitTotal += p.amountCents;
              } else {
                assetCreditTotal += p.amountCents;
              }
            } else if (isEquityCtrl) {
              hasEquityPosting = true;
              if (p.direction == PostingDirection.debit) {
                equityDebitTotal += p.amountCents;
              } else {
                equityCreditTotal += p.amountCents;
              }
            } else if (isExpenseCtrl) {
              hasExpensePosting = true;
              if (p.direction != PostingDirection.debit) {
                hasUnexpectedExpenseCredit = true;
              } else {
                final cleanCat = p.categoryId?.trim();
                final isFee = DoubleEntryEngine.isExpenseFeePosting(p) ||
                    (entryHasAssetLeg &&
                        cleanCat == SystemControlAccounts.feeCategoryId);
                final isInterestExp = !isFee &&
                    (cleanCat ==
                            SystemControlAccounts.interestExpenseCategoryId ||
                        p.id.endsWith('-dr-interest') ||
                        p.id.contains('-interest'));
                if (isFee) {
                  feePostingTotal += p.amountCents;
                } else if (isInterestExp) {
                  interestExpenseTotal += p.amountCents;
                } else {
                  plainExpenseDebitTotal += p.amountCents;
                }
              }
            } else if (isIncomeCtrl) {
              hasIncomePosting = true;
              if (p.direction != PostingDirection.credit) {
                hasUnexpectedIncomeDebit = true;
              } else {
                final cleanCat = p.categoryId?.trim();
                if (cleanCat ==
                    SystemControlAccounts.interestExpenseCategoryId) {
                  hasMismatchedIncomeCategory = true;
                } else if (cleanCat ==
                        SystemControlAccounts.interestIncomeCategoryId ||
                    p.id.endsWith('-cr-interest') ||
                    p.id.contains('-interest')) {
                  interestIncomeTotal += p.amountCents;
                } else {
                  unexpectedIncomeCreditTotal += p.amountCents;
                }
              }
            } else {
              unexpectedAccounts.add(p.accountId);
            }
          }

          if (hasWrongTypeControl) {
            issues.add(
              isReceivable
                  ? 'Receivable settlement contains unexpected payable control postings.'
                  : 'Payable settlement contains unexpected receivable control postings.',
            );
          }
          if (hasOpposingControl) {
            issues.add(
              isReceivable
                  ? 'Receivable settlement contains opposing debit postings on the receivable control account.'
                  : 'Payable settlement contains opposing credit postings on the payable control account.',
            );
          }
          if (unexpectedAccounts.isNotEmpty) {
            issues.add(
              'Settlement contains unexpected or missing ledger account(s): '
              '${unexpectedAccounts.toSet().join(', ')}.',
            );
          }
          if (hasUnexpectedExpenseCredit) {
            issues.add(
              'Settlement contains an unexpected credit posting on an expense account.',
            );
          }
          if (hasUnexpectedIncomeDebit) {
            issues.add(
              'Settlement contains an unexpected debit posting on an income account.',
            );
          }
          if (hasMismatchedIncomeCategory) {
            issues.add(
              'Settlement income posting carries an interest expense category.',
            );
          }
          if (unexpectedIncomeCreditTotal > 0) {
            issues.add(
              'Settlement contains unexpected non-interest income postings.',
            );
          }
          if (expectedControlTotal <= 0 ||
              expectedControlTotal != totalAllocatedCents) {
            issues.add(
              'Settlement allocation total '
              '(${FinanceUiFormatters.formatEtbCents(totalAllocatedCents)}) '
              'does not match ledger principal postings '
              '(${FinanceUiFormatters.formatEtbCents(expectedControlTotal)}).',
            );
          }

          if (hasAssetPosting) {
            if (hasEquityPosting) {
              issues.add(
                'Cash settlement cannot include opening equity offset postings.',
              );
            }
            if (plainExpenseDebitTotal > 0) {
              issues.add(
                'Cash settlement contains unexpected non-fee, non-interest expense postings.',
              );
            }
            if (isReceivable) {
              if (interestExpenseTotal > 0) {
                issues.add(
                  'Receivable settlement cannot include interest expense postings.',
                );
              }
              final expectedGrossIn =
                  expectedControlTotal + interestIncomeTotal;
              if (assetDebitTotal != expectedGrossIn) {
                issues.add(
                  'Incoming cash postings '
                  '(${FinanceUiFormatters.formatEtbCents(assetDebitTotal)}) '
                  'do not match receivable principal plus interest '
                  '(${FinanceUiFormatters.formatEtbCents(expectedGrossIn)}).',
                );
              }
              if (assetCreditTotal != feePostingTotal) {
                issues.add(
                  'Fee cash outflow postings '
                  '(${FinanceUiFormatters.formatEtbCents(assetCreditTotal)}) '
                  'do not match fee expense postings '
                  '(${FinanceUiFormatters.formatEtbCents(feePostingTotal)}).',
                );
              }
              if (assetDebitTotal > 0 && feePostingTotal >= assetDebitTotal) {
                issues.add(
                  'Transaction fee consumes or exceeds the incoming receivable amount.',
                );
              }
            } else {
              if (interestIncomeTotal > 0) {
                issues.add(
                  'Payable settlement cannot include interest income postings.',
                );
              }
              if (assetDebitTotal > 0) {
                issues.add(
                  'Payable settlement contains unexpected incoming cash debit postings.',
                );
              }
              final expectedGrossOut =
                  expectedControlTotal + interestExpenseTotal + feePostingTotal;
              if (assetCreditTotal != expectedGrossOut) {
                issues.add(
                  'Outgoing cash postings '
                  '(${FinanceUiFormatters.formatEtbCents(assetCreditTotal)}) '
                  'do not match payable principal plus interest and fees '
                  '(${FinanceUiFormatters.formatEtbCents(expectedGrossOut)}).',
                );
              }
            }
          } else if (hasEquityPosting) {
            if (hasIncomePosting || hasExpensePosting) {
              issues.add(
                'Non-cash equity settlement cannot include income, expense, interest, or fee postings.',
              );
            }
            if (isReceivable) {
              if (equityCreditTotal != 0 ||
                  equityDebitTotal != expectedControlTotal) {
                issues.add(
                  'Non-cash receivable settlement equity postings do not match principal.',
                );
              }
            } else {
              if (equityDebitTotal != 0 ||
                  equityCreditTotal != expectedControlTotal) {
                issues.add(
                  'Non-cash payable settlement equity postings do not match principal.',
                );
              }
            }
          } else if (hasExpensePosting) {
            if (!isReceivable) {
              issues.add(
                'Expense offset settlements are only valid for receivable loans.',
              );
            }
            if (hasIncomePosting ||
                feePostingTotal > 0 ||
                interestExpenseTotal > 0) {
              issues.add(
                'Receivable-funded expense offset cannot include income, interest, or fee postings.',
              );
            }
            if (plainExpenseDebitTotal != expectedControlTotal) {
              issues.add(
                'Receivable-funded expense debit total '
                '(${FinanceUiFormatters.formatEtbCents(plainExpenseDebitTotal)}) '
                'does not match principal '
                '(${FinanceUiFormatters.formatEtbCents(expectedControlTotal)}).',
              );
            }
          } else {
            issues.add(
              'Settlement postings do not match a valid cash, equity offset, or expense offset structure.',
            );
          }
        }
      }
    }

    final groupedLoans = <_VoidSettlementLoanSummary>[
      for (final key in rowsByDebtKey.keys)
        _VoidSettlementLoanSummary(
          debtId: debtIdByKey[key] ?? '',
          debt: debtObjByKey[key],
          allocatedCents: totalsByDebtKey[key] ?? 0,
          allocationRowCount: rowsByDebtKey[key] ?? 1,
          hasNonPositiveAllocation: invalidAmtByDebtKey[key] ?? false,
        ),
    ];

    return _VoidSettlementInspection(
      settlementEntryId: settlementEntryId,
      settlementEntry: settlementEntry,
      groupedLoans: groupedLoans,
      allocationRowCount: linkedAllocations.length,
      totalAllocatedCents: totalAllocatedCents,
      hasNonPositiveAmount: hasNonPositiveAmount,
      hasDuplicateDebtReferences: hasDuplicateDebtReferences,
      issues: issues,
    );
  }

  /// Confirmation dialog for voiding an individual settlement allocation.
  static Future<bool> showVoidSettlementDialog(
    BuildContext context, {
    required FinanceController controller,
    required DebtTimelineSettlementRecord record,
    bool isExpenseOffset = false,
    String? expectedDebtId,
    String? expectedPartyId,
  }) async {
    final reasonCtrl = TextEditingController();
    var isSaving = false;
    var acknowledgedMultiLoan = false;
    var didSucceed = false;
    String? errorMessage;

    final kindCopy = isExpenseOffset
        ? 'receivable-funded expense offset '
        : (record.isNonCash ? 'non-cash ' : '');

    final result = await showFinanceDialog<bool>(
      context: context,
      builder: (dialogCtx) => FinanceModalDisposeScope(
        disposables: [reasonCtrl],
        child: ListenableBuilder(
          listenable: controller,
          builder: (listenableCtx, _) => StatefulBuilder(
            builder: (ctx, setDlgState) {
              final semantic = ctx.daywellColors;
              final textTheme = Theme.of(ctx).textTheme;
              final inspection = _inspectVoidSettlementState(
                liveState: controller.state,
                record: record,
                expectedDebtId: expectedDebtId,
                expectedPartyId: expectedPartyId,
              );
              final isCompletingVoid = (isSaving || didSucceed) &&
                  (inspection.settlementEntry?.isVoided ?? false);
              final hasIntegrityError =
                  !isCompletingVoid && inspection.hasIntegrityError;
              final isMultiLoan =
                  !hasIntegrityError && inspection.uniqueLoanCount > 1;
              final canConfirm = !isSaving &&
                  !didSucceed &&
                  !hasIntegrityError &&
                  (!isMultiLoan || acknowledgedMultiLoan);
              final settlementDateText =
                  inspection.settlementEntry?.occurrenceDate ??
                      record.allocation.settlementDate;

              return PopScope(
                canPop: !isSaving,
                child: AlertDialog(
                  scrollable: true,
                  title: Text(
                    hasIntegrityError
                        ? 'Cannot Safely Void Settlement'
                        : (isMultiLoan
                            ? 'Void Entire Settlement?'
                            : 'Void Settlement?'),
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
                        const SizedBox(
                          height: SharedDesignTokens.spacingCompact,
                        ),
                      ],
                      if (hasIntegrityError) ...[
                        const DaywellStatusBanner(
                          key: ValueKey<String>(
                            'pb_void_integrity_error_banner',
                          ),
                          message:
                              'The affected loans for this settlement cannot be safely identified. Voiding is blocked until this settlement record is verified.',
                          tone: DaywellStatusTone.error,
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        for (final issue in inspection.issues)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '• $issue',
                              style: textTheme.bodySmall?.copyWith(
                                color: semantic.error,
                              ),
                            ),
                          ),
                        if (inspection.groupedLoans.isNotEmpty) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellCard.finance(
                            key: const ValueKey<String>(
                              'pb_void_integrity_summary_card',
                            ),
                            color: semantic.surfaceSubtle,
                            padding: const EdgeInsets.all(
                              SharedDesignTokens.spacingCompact,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  inspection.hasDuplicateDebtReferences
                                      ? 'Duplicate Loan References (${inspection.uniqueLoanCount} unique loan(s) · ${inspection.allocationRowCount} allocation row(s))'
                                      : 'Detected Records (${inspection.uniqueLoanCount} unique loan(s) · ${inspection.allocationRowCount} allocation row(s))',
                                  style: textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: semantic.textSecondary,
                                  ),
                                ),
                                const SizedBox(
                                  height: SharedDesignTokens.spacingXs,
                                ),
                                for (final loan in inspection.groupedLoans) ...[
                                  () {
                                    final rawDesc =
                                        loan.debt?.description?.trim();
                                    final baseLabel = loan.debt == null
                                        ? (loan.debtId.isEmpty
                                            ? 'Missing loan reference'
                                            : 'Unavailable loan (${loan.debtId})')
                                        : ((rawDesc != null &&
                                                rawDesc.isNotEmpty)
                                            ? rawDesc
                                            : (loan.debt!.debtType ==
                                                    DebtType.payable
                                                ? 'Payable'
                                                : 'Receivable'));
                                    final label = loan.allocationRowCount > 1
                                        ? '$baseLabel (${loan.allocationRowCount} rows)'
                                        : baseLabel;
                                    final formattedAmount =
                                        FinanceUiFormatters.formatEtbCents(
                                      loan.allocatedCents,
                                    );
                                    return _SummaryLine(
                                      label: label,
                                      value: loan.hasNonPositiveAllocation
                                          ? '$formattedAmount (invalid)'
                                          : formattedAmount,
                                      intrinsicSafe: true,
                                    );
                                  }(),
                                ],
                                const Divider(height: 12),
                                _SummaryLine(
                                  label: 'Allocation sum',
                                  value: inspection.hasNonPositiveAmount
                                      ? '${FinanceUiFormatters.formatEtbCents(inspection.totalAllocatedCents)} (invalid)'
                                      : FinanceUiFormatters.formatEtbCents(
                                          inspection.totalAllocatedCents,
                                        ),
                                  isBold: true,
                                  intrinsicSafe: true,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ] else if (isMultiLoan) ...[
                        DaywellStatusBanner(
                          key: const ValueKey<String>(
                            'pb_void_multi_loan_warning_banner',
                          ),
                          message:
                              'This ${kindCopy}settlement is linked to ${inspection.uniqueLoanCount} loans (${FinanceUiFormatters.formatEtbCents(inspection.totalAllocatedCents)} total). Voiding reverses the entire entry and reopens or recomputes every affected loan balance.',
                          tone: DaywellStatusTone.warning,
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingSm),
                        DaywellCard.finance(
                          key:
                              const ValueKey<String>('pb_void_multi_loan_list'),
                          color: semantic.surfaceSubtle,
                          padding: const EdgeInsets.all(
                            SharedDesignTokens.spacingCompact,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Affected Loans (${inspection.uniqueLoanCount})',
                                style: textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: semantic.textSecondary,
                                ),
                              ),
                              const SizedBox(
                                height: SharedDesignTokens.spacingXs,
                              ),
                              for (final loan in inspection.groupedLoans) ...[
                                () {
                                  final linkedDebt = loan.debt!;
                                  final rawDesc =
                                      linkedDebt.description?.trim();
                                  final loanLabel = (rawDesc != null &&
                                          rawDesc.isNotEmpty)
                                      ? rawDesc
                                      : (linkedDebt.debtType == DebtType.payable
                                          ? 'Payable'
                                          : 'Receivable');
                                  return _SummaryLine(
                                    label: loanLabel,
                                    value: FinanceUiFormatters.formatEtbCents(
                                      loan.allocatedCents,
                                    ),
                                    intrinsicSafe: true,
                                  );
                                }(),
                              ],
                              const Divider(height: 12),
                              _SummaryLine(
                                label: 'Total settlement',
                                value: FinanceUiFormatters.formatEtbCents(
                                  inspection.totalAllocatedCents,
                                ),
                                isBold: true,
                                intrinsicSafe: true,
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
                                    () => acknowledgedMultiLoan =
                                        checked ?? false,
                                  ),
                          title: Text(
                            'I understand all ${inspection.uniqueLoanCount} affected loans will be reopened or recomputed.',
                            style: textTheme.bodySmall,
                          ),
                        ),
                      ] else
                        Text(
                          'Voiding this ${kindCopy}settlement of '
                          '${FinanceUiFormatters.formatEtbCents(inspection.totalAllocatedCents)} '
                          'from $settlementDateText will recompute the remaining balance.',
                        ),
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      DaywellTextField(
                        key: const ValueKey<String>(
                          'pb_void_settlement_reason_field',
                        ),
                        controller: reasonCtrl,
                        label: 'Void Reason',
                        hintText: 'e.g. Recorded in error',
                        enabled: !isSaving && !hasIntegrityError,
                      ),
                    ],
                  ),
                  actions: [
                    DaywellButton(
                      label: hasIntegrityError ? 'Close' : 'Cancel',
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
                              final liveInspection =
                                  _inspectVoidSettlementState(
                                liveState: controller.state,
                                record: record,
                                expectedDebtId: expectedDebtId,
                                expectedPartyId: expectedPartyId,
                              );
                              if (liveInspection.hasIntegrityError) {
                                setDlgState(
                                  () => errorMessage =
                                      liveInspection.issues.first,
                                );
                                return;
                              }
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
                                  settlementEntryId:
                                      liveInspection.settlementEntryId,
                                  voidReason: reason,
                                );
                                failure = controller.state.errorMessage;
                              } catch (e) {
                                ok = false;
                                failure = e.toString();
                              }
                              if (ok && failure == null) {
                                didSucceed = true;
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
    final isNonCash =
        isExpenseOffset || (resolution?.isNonCash ?? rec.isNonCash);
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
                      expectedDebtId: item.debt.id,
                      expectedPartyId: item.debt.partyId,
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
  final bool intrinsicSafe;

  const _SummaryLine({
    required this.label,
    required this.value,
    this.isBold = false,
    this.intrinsicSafe = false,
  });

  @override
  Widget build(BuildContext context) {
    if (!intrinsicSafe) {
      return FinanceMetricRow(
        label: label,
        value: value,
        emphasize: isBold,
        padding: const EdgeInsets.symmetric(vertical: 2),
      );
    }

    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final bool stackVertically = textScale >= 1.6;

    final TextStyle labelStyle = (isBold
            ? DaywellTypography.subhead(color: semantic.labelPrimary)
            : DaywellTypography.footnote(color: semantic.labelSecondary))
        .copyWith(fontWeight: isBold ? FontWeight.w600 : FontWeight.w400);

    final TextStyle valueStyle = DaywellTypography.withTabularFigures(
      isBold
          ? DaywellTypography.subhead(color: semantic.labelPrimary)
          : DaywellTypography.footnote(color: semantic.labelPrimary),
    ).copyWith(fontWeight: isBold ? FontWeight.w700 : FontWeight.w600);

    final Widget labelText = Text(label, style: labelStyle);
    final Widget valueText = Text(
      value,
      textAlign: stackVertically ? TextAlign.start : TextAlign.end,
      style: valueStyle,
    );

    final Widget content = stackVertically
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              labelText,
              SizedBox(height: metrics.spacingXxs),
              valueText,
            ],
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                flex: 2,
                child: Padding(
                  padding: EdgeInsets.only(right: metrics.spacingSm),
                  child: labelText,
                ),
              ),
              Flexible(flex: 3, child: valueText),
            ],
          );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: content,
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

class _CashSettlementBreakdown {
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

  const _CashSettlementBreakdown({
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

  bool get hasAnyError =>
      isPrincipalEmpty ||
      hasPrincipalError ||
      hasInterestError ||
      hasFeeError ||
      feeExceedsIncomingError != null;
}

class _VoidSettlementLoanSummary {
  final String debtId;
  final DebtModel? debt;
  final int allocatedCents;
  final int allocationRowCount;
  final bool hasNonPositiveAllocation;

  const _VoidSettlementLoanSummary({
    required this.debtId,
    required this.debt,
    required this.allocatedCents,
    required this.allocationRowCount,
    this.hasNonPositiveAllocation = false,
  });
}

class _VoidSettlementInspection {
  final String settlementEntryId;
  final JournalEntryModel? settlementEntry;
  final List<_VoidSettlementLoanSummary> groupedLoans;
  final int allocationRowCount;
  final int totalAllocatedCents;
  final bool hasNonPositiveAmount;
  final bool hasDuplicateDebtReferences;
  final List<String> issues;

  const _VoidSettlementInspection({
    required this.settlementEntryId,
    required this.settlementEntry,
    required this.groupedLoans,
    required this.allocationRowCount,
    required this.totalAllocatedCents,
    this.hasNonPositiveAmount = false,
    required this.hasDuplicateDebtReferences,
    required this.issues,
  });

  int get uniqueLoanCount => groupedLoans.length;

  bool get hasIntegrityError => issues.isNotEmpty;
}
