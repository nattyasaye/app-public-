import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';
import 'finance_shared_widgets.dart';

/// Pure presentation record for a single chronological event inside a person's
/// unified Financial History (built from [UnifiedTransactionPresenter] in
/// `PeopleBalancesWorkspace` without duplicating transaction engines).
class PersonFinancialHistoryEntry {
  final String keyId;
  final String kindLabel;
  final String title;
  final String dateIso;
  final int amountCents;
  final String? currencyCode;
  final bool isEtb;
  final bool isSmsOriginated;
  final bool isVoided;
  final bool isCorrected;
  final bool isNonCash;
  final bool isDebtOnly;
  final DebtTimelineItem debtItem;
  final String? resolvedEntryId;
  final int? manualPortionIndex;

  const PersonFinancialHistoryEntry({
    required this.keyId,
    required this.kindLabel,
    required this.title,
    required this.dateIso,
    required this.amountCents,
    this.currencyCode,
    required this.isEtb,
    required this.isSmsOriginated,
    required this.isVoided,
    required this.isCorrected,
    required this.isNonCash,
    required this.isDebtOnly,
    required this.debtItem,
    this.resolvedEntryId,
    this.manualPortionIndex,
  });
}

enum _DebtCardMenuAction {
  nonCashSettle,
  editMetadata,
  inspectDetails,
  writeOff,
}

/// Pure presentation helpers for the Stage P5 People & Balances UI.
class PeopleBalancesUiHelpers {
  const PeopleBalancesUiHelpers._();

  static String? displayCurrencyForItem(DebtTimelineItem item) {
    if (item.isEligibleEtb) return 'ETB';
    final clsNative = item.currencyClassification?.nativeCurrencyCode;
    if (clsNative != null && clsNative.trim().isNotEmpty) {
      return clsNative;
    }
    return item.debt.currencyCode;
  }

  static String formatDebtAmount(DebtTimelineItem item, int cents) {
    return FinanceUiFormatters.formatCurrencyCents(
      cents,
      currencyCode: displayCurrencyForItem(item),
    );
  }

  static String formatSourceType(String? sourceType) {
    final clean = (sourceType ?? '').trim().toLowerCase();
    switch (clean) {
      case 'opening_balance':
        return 'Opening Balance';
      case 'sms_split':
        return 'SMS Split';
      case 'manual_split':
        return 'Manual Split';
      case 'split_expense':
        return 'Split Expense';
      case 'manual':
        return 'Manual';
      case '':
        return 'Ledger Entry';
      default:
        final words = clean
            .split('_')
            .where((w) => w.isNotEmpty)
            .map((w) => '${w[0].toUpperCase()}${w.substring(1)}');
        return words.isEmpty ? 'Ledger Entry' : words.join(' ');
    }
  }

  static String formatPartyType(String partyType) {
    final clean = partyType.trim().toLowerCase();
    switch (clean) {
      case 'person':
        return 'Person';
      case 'friend':
        return 'Friend';
      case 'colleague':
        return 'Colleague';
      case 'merchant':
        return 'Merchant';
      case 'organization':
        return 'Organization';
      case '':
        return 'Person';
      default:
        return '${clean[0].toUpperCase()}${clean.substring(1)}';
    }
  }

  static String formatDebtStatus(DebtStatus status) {
    switch (status) {
      case DebtStatus.active:
        return 'Active';
      case DebtStatus.settled:
        return 'Settled';
      case DebtStatus.writtenOff:
        return 'Written Off';
      case DebtStatus.voided:
        return 'Voided';
    }
  }

  static DaywellStatusTone statusToneForDebt(DebtTimelineItem item) {
    if (item.isExcludedHistoricalOrNonEtb) return DaywellStatusTone.warning;
    switch (item.debt.status) {
      case DebtStatus.active:
        return DaywellStatusTone.info;
      case DebtStatus.settled:
        return DaywellStatusTone.success;
      case DebtStatus.writtenOff:
        return DaywellStatusTone.warning;
      case DebtStatus.voided:
        return DaywellStatusTone.error;
    }
  }

  static String partyDisplayNameForItem(DebtTimelineItem item) {
    if (item.debt.isUnassignedReceivable) return 'Unassigned';
    final name = item.party?.name.trim();
    if (name != null && name.isNotEmpty) return name;
    return item.debt.partyId != null
        ? 'Person (${item.debt.partyId})'
        : 'Unassigned';
  }

  static String originDateLabel(DebtTimelineItem item) {
    final occ = item.originEntry?.occurrenceDate;
    if (occ != null && occ.trim().isNotEmpty) return occ;
    final dt = item.debt.createdAt;
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static bool isSmsOriginated(DebtTimelineItem item) {
    final clean = (item.debt.sourceType ?? '').trim().toLowerCase();
    return clean.startsWith('sms');
  }

  static String netRelationshipLabel(PersonBalanceSummary summary) {
    if (!summary.hasOpenEtbBalances) return 'Settled';
    final net = summary.netPositionCents;
    if (net > 0) {
      return 'Owes you ${FinanceUiFormatters.formatEtbCents(net)}';
    }
    if (net < 0) {
      return 'You owe ${FinanceUiFormatters.formatEtbCents(-net)}';
    }
    return 'Even (offsetting)';
  }

  static DaywellStatusTone netRelationshipTone(PersonBalanceSummary summary) {
    if (!summary.hasOpenEtbBalances) return DaywellStatusTone.success;
    final net = summary.netPositionCents;
    if (net > 0) return DaywellStatusTone.info;
    if (net < 0) return DaywellStatusTone.warning;
    return DaywellStatusTone.info;
  }
}

/// Overview section showing Owed to Me, I Owe, Display-only Net Position,
/// active & overdue counts, Unassigned review card, Historical read-only
/// entry, and quick actions.
class PeopleBalancesOverviewView extends StatelessWidget {
  final PeopleBalancesSummary summary;
  final VoidCallback onAddBalance;
  final VoidCallback onNewPerson;
  final VoidCallback onReviewUnassigned;
  final VoidCallback onOpenHistorical;
  final VoidCallback onOpenAllPeople;
  final ValueChanged<String> onSelectPerson;
  final bool showActivePeopleList;

  const PeopleBalancesOverviewView({
    super.key,
    required this.summary,
    required this.onAddBalance,
    required this.onNewPerson,
    required this.onReviewUnassigned,
    required this.onOpenHistorical,
    required this.onOpenAllPeople,
    required this.onSelectPerson,
    this.showActivePeopleList = true,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final openPeople = summary.peopleWithOpenBalances;
    final totalActiveCount =
        summary.activeReceivableCount + summary.activePayableCount;
    final totalOverdueCount =
        summary.overdueReceivableCount + summary.overduePayableCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellCard.finance(
          padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'People & Balances',
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        Text(
                          '$totalActiveCount active ETB balance(s)'
                          '${totalOverdueCount > 0 ? ' · $totalOverdueCount overdue' : ''}',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              Wrap(
                spacing: SharedDesignTokens.spacingSm,
                runSpacing: SharedDesignTokens.spacingSm,
                children: [
                  DaywellButton(
                    key: const ValueKey<String>('pb_add_balance_btn'),
                    label: 'Add Balance',
                    leadingIcon: Icons.add_circle_outline,
                    variant: DaywellButtonVariant.primary,
                    size: DaywellButtonSize.compact,
                    onPressed: onAddBalance,
                  ),
                  DaywellButton(
                    key: const ValueKey<String>('pb_new_person_btn'),
                    label: 'New Person',
                    leadingIcon: Icons.person_add_outlined,
                    variant: DaywellButtonVariant.secondary,
                    size: DaywellButtonSize.compact,
                    onPressed: onNewPerson,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        LayoutBuilder(
          builder: (context, constraints) {
            final useGrid = constraints.maxWidth >= 560;
            final owedCard = _BalanceMetricCard(
              cardKey: const ValueKey<String>('pb_overview_owed_to_me_card'),
              title: 'Owed to Me',
              amountText: FinanceUiFormatters.formatEtbCents(
                summary.grossReceivablesCents,
              ),
              amountColor: semantic.income,
              subtitle: '${summary.activeReceivableCount} active receivable(s)',
              overdueText: summary.overdueReceivableCount > 0
                  ? '${summary.overdueReceivableCount} overdue (${FinanceUiFormatters.formatEtbCents(summary.overdueReceivableCents)})'
                  : null,
            );
            final oweCard = _BalanceMetricCard(
              cardKey: const ValueKey<String>('pb_overview_i_owe_card'),
              title: 'I Owe',
              amountText: FinanceUiFormatters.formatEtbCents(
                summary.grossPayablesCents,
              ),
              amountColor: semantic.expense,
              subtitle: '${summary.activePayableCount} active payable(s)',
              overdueText: summary.overduePayableCount > 0
                  ? '${summary.overduePayableCount} overdue (${FinanceUiFormatters.formatEtbCents(summary.overduePayableCents)})'
                  : null,
            );
            final netCard = _BalanceMetricCard(
              cardKey: const ValueKey<String>('pb_overview_net_position_card'),
              title: 'Net Position',
              badgeLabel: 'Display only',
              infoTitle: 'About Net Position',
              infoMessage:
                  'Receivables minus payables for reference only. Separate debts are never automatically offset.',
              amountText: FinanceUiFormatters.formatEtbCents(
                summary.netPositionCents,
                includePlusSign: true,
              ),
              amountColor: summary.netPositionCents >= 0
                  ? semantic.income
                  : semantic.expense,
            );

            if (useGrid) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: owedCard),
                      const SizedBox(width: SharedDesignTokens.spacingCompact),
                      Expanded(child: oweCard),
                    ],
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  netCard,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                owedCard,
                const SizedBox(height: SharedDesignTokens.spacingSm),
                oweCard,
                const SizedBox(height: SharedDesignTokens.spacingSm),
                netCard,
              ],
            );
          },
        ),
        if (summary.unassignedReceivableCount > 0) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellCard(
            key: const ValueKey<String>('pb_overview_unassigned_card'),
            padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
            borderColor: semantic.warning,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Unassigned Receivables (${summary.unassignedReceivableCount})',
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    FinanceAmountText(
                      text: FinanceUiFormatters.formatEtbCents(
                        summary.unassignedReceivableCents,
                      ),
                      color: semantic.warning,
                    ),
                  ],
                ),
                const SizedBox(height: SharedDesignTokens.spacingXs),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Waiting for person assignment.',
                        style: textTheme.bodySmall?.copyWith(
                          color: semantic.textSecondary,
                        ),
                      ),
                    ),
                    DaywellButton(
                      label: 'Review & Assign',
                      leadingIcon: Icons.person_search_outlined,
                      variant: DaywellButtonVariant.secondary,
                      size: DaywellButtonSize.compact,
                      onPressed: onReviewUnassigned,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (summary.excludedHistoricalOrNonEtbCount > 0) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellCard(
            key: const ValueKey<String>('pb_overview_historical_card'),
            borderColor: semantic.divider,
            padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const DaywellStatusBadge(
                      label: 'Excluded from ETB Totals · Read-only',
                      tone: DaywellStatusTone.warning,
                    ),
                    const Spacer(),
                    Text(
                      '${summary.excludedHistoricalOrNonEtbCount} record(s)',
                      style: textTheme.labelMedium?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellButton(
                  label: 'View Historical & Non-ETB',
                  leadingIcon: Icons.history_outlined,
                  variant: DaywellButtonVariant.outlined,
                  size: DaywellButtonSize.compact,
                  onPressed: onOpenHistorical,
                ),
              ],
            ),
          ),
        ],
        if (showActivePeopleList) ...[
          const SizedBox(height: SharedDesignTokens.spacingMd),
          DaywellSectionHeader(
            title: 'Active Balances by Person',
            count: openPeople.length,
            actionLabel: summary.people.isNotEmpty ? 'All People' : null,
            onActionPressed: summary.people.isNotEmpty ? onOpenAllPeople : null,
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          if (openPeople.isEmpty)
            DaywellEmptyState.finance(
              icon: DaywellIcons.handshake,
              message: 'No active person balances',
              subtitle:
                  'Add a new balance when you lend, borrow, or record an opening balance.',
              actionLabel: 'Add Balance',
              actionIcon: DaywellIcons.add,
              onActionPressed: onAddBalance,
              compact: true,
              grouped: true,
            )
          else
            for (final person in openPeople) ...[
              PersonSummaryTile(
                summary: person,
                onTap: () => onSelectPerson(person.party.id),
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
            ],
        ],
      ],
    );
  }
}

class _BalanceMetricCard extends StatelessWidget {
  final Key? cardKey;
  final String title;
  final String? badgeLabel;
  final String? infoTitle;
  final String? infoMessage;
  final String amountText;
  final Color amountColor;
  final String? subtitle;
  final String? overdueText;

  const _BalanceMetricCard({
    this.cardKey,
    required this.title,
    this.badgeLabel,
    this.infoTitle,
    this.infoMessage,
    required this.amountText,
    required this.amountColor,
    this.subtitle,
    this.overdueText,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;

    return DaywellCard.finance(
      key: cardKey,
      padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: SharedDesignTokens.spacingSm,
            runSpacing: SharedDesignTokens.spacingXs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                title,
                style: textTheme.labelLarge?.copyWith(
                  color: semantic.textSecondary,
                ),
              ),
              if (badgeLabel != null)
                DaywellStatusBadge(
                  label: badgeLabel!,
                  tone: DaywellStatusTone.info,
                  showIcon: false,
                ),
              if (infoTitle != null && infoMessage != null)
                FinanceInfoButton(
                  title: infoTitle!,
                  message: infoMessage!,
                ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          Text(
            amountText,
            style: DaywellTypography.numericHero(color: amountColor).copyWith(
              fontSize: 22.0,
              height: 1.25,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(
              subtitle!,
              style:
                  textTheme.bodySmall?.copyWith(color: semantic.textSecondary),
            ),
          ],
          if (overdueText != null) ...[
            const SizedBox(height: SharedDesignTokens.spacingXs),
            DaywellStatusBadge(
              label: overdueText!,
              tone: DaywellStatusTone.warning,
              showIcon: false,
            ),
          ],
        ],
      ),
    );
  }
}

/// Compact selectable person row displaying gross owed, gross owing, and
/// display-only net position, active debt count, and overdue indicator.
class PersonSummaryTile extends StatelessWidget {
  final PersonBalanceSummary summary;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onArchiveToggle;

  const PersonSummaryTile({
    super.key,
    required this.summary,
    this.isSelected = false,
    required this.onTap,
    this.onArchiveToggle,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final party = summary.party;
    final activeCount =
        summary.activeReceivableCount + summary.activePayableCount;

    final contactBits = <String>[
      if (party.partyType != 'person')
        PeopleBalancesUiHelpers.formatPartyType(party.partyType),
      if (party.phone != null && party.phone!.trim().isNotEmpty)
        party.phone!.trim(),
    ];

    return Semantics(
      button: true,
      selected: isSelected,
      label:
          '${party.name}, Owed to me ${FinanceUiFormatters.formatEtbCents(summary.grossReceivablesCents)}, '
          'I owe ${FinanceUiFormatters.formatEtbCents(summary.grossPayablesCents)}, '
          '$activeCount active balance(s)',
      child: DaywellCard.finance(
        key: ValueKey<String>('pb_person_tile_${party.id}'),
        color: isSelected
            ? colorScheme.primaryContainer.withValues(alpha: 0.45)
            : null,
        bordered: isSelected,
        borderColor: isSelected ? colorScheme.primary : null,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: SharedDesignTokens.spacingSm,
                        runSpacing: SharedDesignTokens.spacingXs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            party.name,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          DaywellStatusBadge(
                            label: PeopleBalancesUiHelpers.netRelationshipLabel(
                              summary,
                            ),
                            tone: PeopleBalancesUiHelpers.netRelationshipTone(
                              summary,
                            ),
                            showIcon: false,
                          ),
                          if (party.isArchived)
                            const DaywellStatusBadge(
                              label: 'Archived',
                              tone: DaywellStatusTone.warning,
                              showIcon: false,
                            ),
                          if (summary.totalOverdueCount > 0)
                            DaywellStatusBadge(
                              label: '${summary.totalOverdueCount} overdue',
                              tone: DaywellStatusTone.warning,
                              showIcon: false,
                            ),
                        ],
                      ),
                      if (contactBits.isNotEmpty) ...[
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        Text(
                          contactBits.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (onArchiveToggle != null)
                  DaywellIconButton(
                    icon: party.isArchived
                        ? Icons.unarchive_outlined
                        : Icons.archive_outlined,
                    tooltip: party.isArchived
                        ? 'Unarchive person'
                        : 'Archive person',
                    iconSize: DaywellIconSize.sm,
                    onPressed: onArchiveToggle,
                  ),
              ],
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
            Wrap(
              spacing: SharedDesignTokens.spacingMd,
              runSpacing: SharedDesignTokens.spacingXs,
              children: [
                _LabeledFigure(
                  label: 'Owed to me',
                  value: FinanceUiFormatters.formatEtbCents(
                    summary.grossReceivablesCents,
                  ),
                  valueColor: summary.grossReceivablesCents > 0
                      ? semantic.income
                      : semantic.textSecondary,
                ),
                _LabeledFigure(
                  label: 'I owe',
                  value: FinanceUiFormatters.formatEtbCents(
                    summary.grossPayablesCents,
                  ),
                  valueColor: summary.grossPayablesCents > 0
                      ? semantic.expense
                      : semantic.textSecondary,
                ),
                _LabeledFigure(
                  label: 'Net (Display)',
                  value: FinanceUiFormatters.formatEtbCents(
                    summary.netPositionCents,
                    includePlusSign: true,
                  ),
                  valueColor: summary.netPositionCents >= 0
                      ? semantic.income
                      : semantic.expense,
                ),
                _LabeledFigure(
                  label: 'Active',
                  value: '$activeCount',
                  valueColor: semantic.textPrimary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LabeledFigure extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _LabeledFigure({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: DaywellTypography.caption(color: semantic.textMuted),
        ),
        Text(
          value,
          style: DaywellTypography.numericBody(color: valueColor).copyWith(
            fontSize: 13.0,
          ),
        ),
      ],
    );
  }
}

/// Complete debt record card with provenance, progress, status, and actions.
class DebtTimelineCard extends StatelessWidget {
  final DebtTimelineItem item;
  final bool showPartyName;
  final bool readOnly;
  final VoidCallback onInspectDetails;
  final VoidCallback? onCashSettle;
  final VoidCallback? onNonCashSettle;
  final VoidCallback? onEditMetadata;
  final VoidCallback? onWriteOff;
  final VoidCallback? onAssignPerson;

  const DebtTimelineCard({
    super.key,
    required this.item,
    this.showPartyName = true,
    this.readOnly = false,
    required this.onInspectDetails,
    this.onCashSettle,
    this.onNonCashSettle,
    this.onEditMetadata,
    this.onWriteOff,
    this.onAssignPerson,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final debt = item.debt;
    final isReceivable = debt.debtType == DebtType.receivable;
    final partyLabel = PeopleBalancesUiHelpers.partyDisplayNameForItem(item);
    final titleText = (debt.description != null && debt.description!.isNotEmpty)
        ? debt.description!
        : (isReceivable ? 'Receivable' : 'Payable');
    final progress = debt.principalCents > 0
        ? ((debt.principalCents - debt.outstandingCents) / debt.principalCents)
            .clamp(0.0, 1.0)
        : 0.0;
    final settledPercent = (progress * 100).round();
    final canMutateEtb = !readOnly && item.isEligibleEtb;

    return DaywellCard.finance(
      key: ValueKey<String>('pb_debt_card_${debt.id}'),
      onTap: onInspectDetails,
      padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titleText,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (showPartyName) ...[
                      const SizedBox(height: 2),
                      Text(
                        partyLabel,
                        style: textTheme.bodySmall?.copyWith(
                          color: semantic.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: SharedDesignTokens.spacingSm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FinanceAmountText(
                    text: PeopleBalancesUiHelpers.formatDebtAmount(
                      item,
                      debt.outstandingCents,
                    ),
                    color: item.isExcludedHistoricalOrNonEtb
                        ? semantic.warning
                        : (debt.status == DebtStatus.active
                            ? (isReceivable
                                ? semantic.income
                                : semantic.expense)
                            : semantic.textSecondary),
                  ),
                  Text(
                    'of ${PeopleBalancesUiHelpers.formatDebtAmount(item, debt.principalCents)}',
                    style: DaywellTypography.caption(
                      color: semantic.textMuted,
                    ).copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          Wrap(
            spacing: SharedDesignTokens.spacingSm,
            runSpacing: SharedDesignTokens.spacingXs,
            children: [
              DaywellStatusBadge(
                label: isReceivable ? 'Owed to Me' : 'I Owe',
                tone: isReceivable
                    ? DaywellStatusTone.info
                    : DaywellStatusTone.warning,
                showIcon: false,
              ),
              DaywellStatusBadge(
                label: PeopleBalancesUiHelpers.formatDebtStatus(debt.status),
                tone: PeopleBalancesUiHelpers.statusToneForDebt(item),
                showIcon: false,
              ),
              if (PeopleBalancesUiHelpers.isSmsOriginated(item))
                const DaywellStatusBadge(
                  label: 'SMS',
                  tone: DaywellStatusTone.info,
                  showIcon: false,
                ),
              if (item.isOverdue)
                const DaywellStatusBadge(
                  label: 'Overdue',
                  tone: DaywellStatusTone.warning,
                  showIcon: false,
                ),
              if (debt.isUnassignedReceivable)
                const DaywellStatusBadge(
                  label: 'Unassigned',
                  tone: DaywellStatusTone.warning,
                  showIcon: false,
                ),
              if (item.isExcludedHistoricalOrNonEtb)
                DaywellStatusBadge(
                  label:
                      'Read-only (${PeopleBalancesUiHelpers.displayCurrencyForItem(item) ?? 'Unverified'})',
                  tone: DaywellStatusTone.warning,
                ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          if (debt.principalCents > 0 && debt.status != DebtStatus.voided) ...[
            DaywellProgressBar(
              value: progress,
              label: '$settledPercent% settled',
              valueText:
                  'Settled ${PeopleBalancesUiHelpers.formatDebtAmount(item, item.activeSettledCents)}',
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
          ],
          Wrap(
            spacing: SharedDesignTokens.spacingMd,
            runSpacing: SharedDesignTokens.spacingXs,
            children: [
              Text(
                '${PeopleBalancesUiHelpers.formatSourceType(debt.sourceType)} · Created ${PeopleBalancesUiHelpers.originDateLabel(item)}',
                style: textTheme.bodySmall?.copyWith(
                  color: semantic.textSecondary,
                ),
              ),
              if (debt.dueDate != null)
                Text(
                  'Due: ${debt.dueDate}',
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textSecondary,
                    fontWeight: item.isOverdue ? FontWeight.w600 : null,
                  ),
                ),
              if (item.settlements.isNotEmpty)
                Text(
                  '${item.settlements.length} settlement record(s)',
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textSecondary,
                  ),
                ),
              if (item.originEntry != null)
                Text(
                  'Linked transaction · Tap for history',
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.tint,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
          if (item.isExcludedHistoricalOrNonEtb &&
              item.currencyClassification?.reason != null) ...[
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(
              item.currencyClassification!.reason!,
              style: textTheme.bodySmall?.copyWith(
                color: semantic.warning,
              ),
            ),
          ],
          const SizedBox(height: SharedDesignTokens.spacingSm),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: SharedDesignTokens.spacingSm,
                  runSpacing: SharedDesignTokens.spacingXs,
                  children: [
                    if (canMutateEtb &&
                        debt.isUnassignedReceivable &&
                        debt.status != DebtStatus.voided &&
                        onAssignPerson != null)
                      DaywellButton(
                        label: 'Assign Person',
                        leadingIcon: Icons.person_add_outlined,
                        variant: DaywellButtonVariant.primary,
                        size: DaywellButtonSize.compact,
                        onPressed: onAssignPerson,
                      ),
                    if (canMutateEtb &&
                        debt.status == DebtStatus.active &&
                        onCashSettle != null)
                      DaywellButton(
                        label: 'Cash Settle',
                        leadingIcon: Icons.payments_outlined,
                        variant: DaywellButtonVariant.secondary,
                        size: DaywellButtonSize.compact,
                        onPressed: onCashSettle,
                      ),
                  ],
                ),
              ),
              FinanceOverflowMenuButton<_DebtCardMenuAction>(
                key: ValueKey<String>('pb_debt_more_${debt.id}'),
                tooltip: 'More balance actions',
                onSelected: (action) {
                  switch (action) {
                    case _DebtCardMenuAction.nonCashSettle:
                      onNonCashSettle?.call();
                    case _DebtCardMenuAction.editMetadata:
                      onEditMetadata?.call();
                    case _DebtCardMenuAction.inspectDetails:
                      onInspectDetails();
                    case _DebtCardMenuAction.writeOff:
                      onWriteOff?.call();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem<_DebtCardMenuAction>(
                    value: _DebtCardMenuAction.inspectDetails,
                    child: Text('History & Details'),
                  ),
                  if (canMutateEtb &&
                      debt.status == DebtStatus.active &&
                      onNonCashSettle != null)
                    const PopupMenuItem<_DebtCardMenuAction>(
                      value: _DebtCardMenuAction.nonCashSettle,
                      child: Text('Non-Cash Settle'),
                    ),
                  if (canMutateEtb &&
                      debt.status != DebtStatus.voided &&
                      onEditMetadata != null)
                    const PopupMenuItem<_DebtCardMenuAction>(
                      value: _DebtCardMenuAction.editMetadata,
                      child: Text('Edit Info'),
                    ),
                  if (canMutateEtb &&
                      debt.status == DebtStatus.active &&
                      onWriteOff != null)
                    PopupMenuItem<_DebtCardMenuAction>(
                      value: _DebtCardMenuAction.writeOff,
                      child: Text(
                        'Write Off',
                        style: TextStyle(color: semantic.error),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Complete Person Detail workspace pane showing person metadata, archive/edit
/// actions, plain-language relationship summary with gross underlying totals,
/// They owe me, I owe them, progressive-disclosure Financial History, and
/// Closed/Historical records.
class PersonDetailContent extends StatefulWidget {
  final PersonBalanceSummary summary;
  final VoidCallback? onBack;
  final VoidCallback onEditPerson;
  final VoidCallback onArchiveToggle;
  final VoidCallback onAddBalanceForPerson;
  final ValueChanged<DebtTimelineItem> onInspectDebt;
  final ValueChanged<DebtTimelineItem> onCashSettle;
  final ValueChanged<DebtTimelineItem> onNonCashSettle;
  final ValueChanged<DebtTimelineItem> onEditDebtMetadata;
  final ValueChanged<DebtTimelineItem> onWriteOffDebt;
  final List<PersonFinancialHistoryEntry> financialHistory;
  final void Function(String entryId, {int? manualPortionIndex})?
      onInspectTransaction;

  const PersonDetailContent({
    super.key,
    required this.summary,
    this.onBack,
    required this.onEditPerson,
    required this.onArchiveToggle,
    required this.onAddBalanceForPerson,
    required this.onInspectDebt,
    required this.onCashSettle,
    required this.onNonCashSettle,
    required this.onEditDebtMetadata,
    required this.onWriteOffDebt,
    this.financialHistory = const <PersonFinancialHistoryEntry>[],
    this.onInspectTransaction,
  });

  @override
  State<PersonDetailContent> createState() => _PersonDetailContentState();
}

class _PersonDetailContentState extends State<PersonDetailContent> {
  bool _showHistory = false;

  @override
  void didUpdateWidget(covariant PersonDetailContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.summary.party.id != widget.summary.party.id) {
      _showHistory = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    final onBack = widget.onBack;
    final onEditPerson = widget.onEditPerson;
    final onArchiveToggle = widget.onArchiveToggle;
    final onAddBalanceForPerson = widget.onAddBalanceForPerson;
    final onInspectDebt = widget.onInspectDebt;
    final onCashSettle = widget.onCashSettle;
    final onNonCashSettle = widget.onNonCashSettle;
    final onEditDebtMetadata = widget.onEditDebtMetadata;
    final onWriteOffDebt = widget.onWriteOffDebt;
    final financialHistory = widget.financialHistory;
    final onInspectTransaction = widget.onInspectTransaction;
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final party = summary.party;
    final theyOweMe = summary.activeEtbDebts
        .where((item) => item.debt.debtType == DebtType.receivable)
        .toList(growable: false);
    final iOweThem = summary.activeEtbDebts
        .where((item) => item.debt.debtType == DebtType.payable)
        .toList(growable: false);

    return Column(
      key: ValueKey<String>('pb_person_detail_${party.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (onBack != null) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: DaywellButton(
              key: const ValueKey<String>('pb_person_back_btn'),
              label: 'Back to People',
              leadingIcon: Icons.arrow_back,
              variant: DaywellButtonVariant.text,
              size: DaywellButtonSize.compact,
              onPressed: onBack,
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
        ],
        DaywellCard.finance(
          padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: SharedDesignTokens.spacingSm,
                runSpacing: SharedDesignTokens.spacingXs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    party.name,
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  DaywellStatusBadge(
                    label: PeopleBalancesUiHelpers.formatPartyType(
                      party.partyType,
                    ),
                    tone: DaywellStatusTone.info,
                    showIcon: false,
                  ),
                  DaywellStatusBadge(
                    key: const ValueKey<String>('pb_person_net_status_badge'),
                    label: PeopleBalancesUiHelpers.netRelationshipLabel(
                      summary,
                    ),
                    tone: PeopleBalancesUiHelpers.netRelationshipTone(summary),
                    showIcon: false,
                  ),
                  if (party.isArchived)
                    const DaywellStatusBadge(
                      label: 'Archived',
                      tone: DaywellStatusTone.warning,
                    ),
                ],
              ),
              if (party.phone != null && party.phone!.trim().isNotEmpty) ...[
                const SizedBox(height: SharedDesignTokens.spacingXs),
                Text(
                  'Phone: ${party.phone!}',
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textSecondary,
                  ),
                ),
              ],
              if (party.notes != null && party.notes!.trim().isNotEmpty) ...[
                const SizedBox(height: SharedDesignTokens.spacingXs),
                Text(
                  party.notes!,
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textSecondary,
                  ),
                ),
              ],
              if (party.isArchived && summary.hasOpenEtbBalances) ...[
                const SizedBox(height: SharedDesignTokens.spacingSm),
                const DaywellStatusBanner(
                  message:
                      'This person is archived, and their open ETB balances remain included in global totals.',
                  tone: DaywellStatusTone.warning,
                ),
              ],
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              Wrap(
                spacing: SharedDesignTokens.spacingSm,
                runSpacing: SharedDesignTokens.spacingSm,
                children: [
                  DaywellButton(
                    label: 'Add Balance',
                    leadingIcon: Icons.add_circle_outline,
                    variant: DaywellButtonVariant.primary,
                    size: DaywellButtonSize.compact,
                    onPressed: onAddBalanceForPerson,
                  ),
                  DaywellButton(
                    label: 'Edit Person',
                    leadingIcon: Icons.edit_outlined,
                    variant: DaywellButtonVariant.outlined,
                    size: DaywellButtonSize.compact,
                    onPressed: onEditPerson,
                  ),
                  DaywellButton(
                    label: party.isArchived ? 'Unarchive' : 'Archive',
                    leadingIcon: party.isArchived
                        ? Icons.unarchive_outlined
                        : Icons.archive_outlined,
                    variant: DaywellButtonVariant.text,
                    size: DaywellButtonSize.compact,
                    onPressed: onArchiveToggle,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        DaywellCard.finance(
          padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: SharedDesignTokens.spacingLg,
                      runSpacing: SharedDesignTokens.spacingSm,
                      children: [
                        _LabeledFigure(
                          label:
                              'Owed to Me (${summary.activeReceivableCount})',
                          value: FinanceUiFormatters.formatEtbCents(
                            summary.grossReceivablesCents,
                          ),
                          valueColor: semantic.income,
                        ),
                        _LabeledFigure(
                          label: 'I Owe (${summary.activePayableCount})',
                          value: FinanceUiFormatters.formatEtbCents(
                            summary.grossPayablesCents,
                          ),
                          valueColor: semantic.expense,
                        ),
                        _LabeledFigure(
                          label: 'Net Position (Display only)',
                          value: FinanceUiFormatters.formatEtbCents(
                            summary.netPositionCents,
                            includePlusSign: true,
                          ),
                          valueColor: summary.netPositionCents >= 0
                              ? semantic.income
                              : semantic.expense,
                        ),
                      ],
                    ),
                  ),
                  const FinanceInfoButton(
                    title: 'About Net Position',
                    message:
                        'Display-only net comparison. Receivables and payables stay separate unless settled.',
                  ),
                ],
              ),
              if (summary.totalOverdueCount > 0) ...[
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellStatusBadge(
                  label:
                      '${summary.totalOverdueCount} overdue (${FinanceUiFormatters.formatEtbCents(summary.totalOverdueCents)})',
                  tone: DaywellStatusTone.warning,
                  showIcon: false,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: SharedDesignTokens.spacingMd),
        DaywellSectionHeader(
          title: 'They owe me',
          count: theyOweMe.length,
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        if (theyOweMe.isEmpty)
          const DaywellCard(
            padding: EdgeInsets.all(SharedDesignTokens.spacingCompact),
            child: Text('No active receivables with this person.'),
          )
        else
          for (final item in theyOweMe) ...[
            DebtTimelineCard(
              item: item,
              showPartyName: false,
              onInspectDetails: () => onInspectDebt(item),
              onCashSettle: () => onCashSettle(item),
              onNonCashSettle: () => onNonCashSettle(item),
              onEditMetadata: () => onEditDebtMetadata(item),
              onWriteOff: () => onWriteOffDebt(item),
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
        const SizedBox(height: SharedDesignTokens.spacingMd),
        DaywellSectionHeader(
          title: 'I owe them',
          count: iOweThem.length,
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        if (iOweThem.isEmpty)
          const DaywellCard(
            padding: EdgeInsets.all(SharedDesignTokens.spacingCompact),
            child: Text('No active payables owed to this person.'),
          )
        else
          for (final item in iOweThem) ...[
            DebtTimelineCard(
              item: item,
              showPartyName: false,
              onInspectDetails: () => onInspectDebt(item),
              onCashSettle: () => onCashSettle(item),
              onNonCashSettle: () => onNonCashSettle(item),
              onEditMetadata: () => onEditDebtMetadata(item),
              onWriteOff: () => onWriteOffDebt(item),
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
        if (financialHistory.isNotEmpty) ...[
          const SizedBox(height: SharedDesignTokens.spacingMd),
          FinanceCollapsibleCard(
            key: const ValueKey<String>('pb_person_financial_history_card'),
            title: 'Financial History (${financialHistory.length})',
            subtitle: 'Lent, borrowed, repayments, settlements & write-offs',
            leadingIcon: Icons.history_outlined,
            isExpanded: _showHistory,
            onToggle: () => setState(() => _showHistory = !_showHistory),
            padding: EdgeInsets.zero,
            child: DaywellGroupedSection.finance(
              children: [
                for (final event in financialHistory)
                  DaywellListRow(
                    key: ValueKey<String>('pb_history_event_${event.keyId}'),
                    title: event.title,
                    subtitle: [
                      event.kindLabel,
                      event.dateIso,
                      if (event.isSmsOriginated) 'SMS',
                      if (event.isNonCash) 'Non-cash',
                      if (event.isVoided) 'Voided',
                      if (event.isCorrected) 'Edited',
                      if (event.isDebtOnly) 'Debt-only',
                    ].join(' · '),
                    trailing: FinanceAmountText(
                      text: event.isEtb
                          ? FinanceUiFormatters.formatEtbCents(
                              event.amountCents,
                            )
                          : FinanceUiFormatters.formatCurrencyCents(
                              event.amountCents,
                              currencyCode: event.currencyCode,
                            ),
                      color: event.isVoided
                          ? semantic.textMuted
                          : semantic.textPrimary,
                    ),
                    showChevron: true,
                    onTap: () {
                      final entryId = event.resolvedEntryId;
                      if (entryId != null && onInspectTransaction != null) {
                        onInspectTransaction(
                          entryId,
                          manualPortionIndex: event.manualPortionIndex,
                        );
                      } else {
                        onInspectDebt(event.debtItem);
                      }
                    },
                  ),
              ],
            ),
          ),
        ],
        if (summary.settledOrClosedDebts.isNotEmpty) ...[
          const SizedBox(height: SharedDesignTokens.spacingMd),
          DaywellSectionHeader(
            title: 'Closed records',
            count: summary.settledOrClosedDebts.length,
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          for (final item in summary.settledOrClosedDebts) ...[
            DebtTimelineCard(
              item: item,
              showPartyName: false,
              onInspectDetails: () => onInspectDebt(item),
              onEditMetadata:
                  item.isEligibleEtb && item.debt.status != DebtStatus.voided
                      ? () => onEditDebtMetadata(item)
                      : null,
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
        ],
        if (summary.excludedHistoricalOrNonEtbDebts.isNotEmpty) ...[
          const SizedBox(height: SharedDesignTokens.spacingMd),
          DaywellSectionHeader(
            title: 'Historical & Non-ETB (Read-only)',
            count: summary.excludedHistoricalOrNonEtbDebts.length,
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          for (final item in summary.excludedHistoricalOrNonEtbDebts) ...[
            DebtTimelineCard(
              item: item,
              showPartyName: false,
              readOnly: true,
              onInspectDetails: () => onInspectDebt(item),
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
        ],
      ],
    );
  }
}
