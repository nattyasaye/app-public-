import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../../domain/finance/finance_sms_balance_suggester.dart';
import '../../../domain/finance/finance_sms_models.dart';
import '../../screens/finance/finance_composer_sheet.dart';
import '../../screens/finance/finance_formatters.dart';
import '../../screens/finance/finance_sms_drafts_sheet.dart';
import '../shared_ui_widgets.dart';
import 'finance_account_carousel.dart';
import 'finance_modal_theme.dart';
import 'finance_shared_widgets.dart';
import 'finance_transaction_detail_sheet.dart';

/// Shared Finance-scoped account modal sheets and lifecycle handlers reused by
/// [FinanceAccountsTab] and [FinanceAccountManagementScreen] so validation,
/// dirty-edit guards, confirmations, and double-entry invariants stay strictly
/// identical across everyday and Settings entry points.
class FinanceAccountSheets {
  const FinanceAccountSheets._();

  static Future<void> handleCardAction(
    BuildContext context, {
    required FinanceController controller,
    required AccountModel account,
    required AccountReconciliationSummary? summary,
    required FinanceAccountCardAction action,
    String? selectedAccountId,
    ValueChanged<String>? onSelectedAccountChanged,
    VoidCallback? onOpenTransactions,
    VoidCallback? onOpenMoreReconciliation,
    VoidCallback? onOpenSmsDrafts,
    void Function(String draftId)? onInspectSmsDraft,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
    bool Function()? isMounted,
  }) async {
    switch (action) {
      case FinanceAccountCardAction.details:
        await openAccountDetailSheet(
          context,
          controller: controller,
          account: account,
          initialSummary: summary,
          onOpenTransactions: onOpenTransactions,
          onOpenMoreReconciliation: onOpenMoreReconciliation,
          onOpenSmsDrafts: onOpenSmsDrafts,
          onInspectSmsDraft: onInspectSmsDraft,
          onOpenPeopleBalances: onOpenPeopleBalances,
        );
      case FinanceAccountCardAction.edit:
        await openAccountEditorSheet(
          context,
          controller: controller,
          existing: account,
        );
      case FinanceAccountCardAction.reviseOpeningBalance:
        await openOpeningBalanceRevisionSheet(
          context,
          controller: controller,
          account: account,
          summary: summary,
        );
      case FinanceAccountCardAction.archive:
        final selectedBeforeArchive = selectedAccountId ??
            controller.state.activeEtbUserAccounts.firstOrNull?.id;
        await controller.archiveAccount(account.id);
        final err = controller.state.errorMessage;
        if (err != null && context.mounted) {
          showFinanceSnackBar(context, message: err);
        } else if (err == null &&
            (isMounted?.call() ?? context.mounted) &&
            selectedBeforeArchive == account.id) {
          final remaining = controller.state.activeEtbUserAccounts;
          if (remaining.isNotEmpty) {
            onSelectedAccountChanged?.call(remaining.first.id);
          }
        }
      case FinanceAccountCardAction.unarchive:
        await controller.unarchiveAccount(account.id);
        final err = controller.state.errorMessage;
        if (err != null && context.mounted) {
          showFinanceSnackBar(context, message: err);
        }
      case FinanceAccountCardAction.delete:
        final confirmed = await showFinanceConfirmationDialog(
          context,
          title: 'Delete Account?',
          message:
              'Delete "${account.name}" permanently? Accounts with recorded '
              'transactions can be archived instead.',
          confirmLabel: 'Delete',
          isDestructive: true,
          icon: DaywellIcons.delete,
        );
        if (confirmed) {
          final selectedBeforeDelete = selectedAccountId ??
              controller.state.activeEtbUserAccounts.firstOrNull?.id;
          await controller.deleteAccount(account.id);
          final err = controller.state.errorMessage;
          if (err != null && context.mounted) {
            showFinanceSnackBar(context, message: err);
          } else if (err == null &&
              (isMounted?.call() ?? context.mounted) &&
              selectedBeforeDelete == account.id) {
            final remaining = controller.state.activeEtbUserAccounts;
            if (remaining.isNotEmpty) {
              onSelectedAccountChanged?.call(remaining.first.id);
            }
          }
        }
    }
  }

  static Future<void> openAccountDetailSheet(
    BuildContext context, {
    required FinanceController controller,
    required AccountModel account,
    AccountReconciliationSummary? initialSummary,
    VoidCallback? onOpenTransactions,
    VoidCallback? onOpenMoreReconciliation,
    VoidCallback? onOpenSmsDrafts,
    void Function(String draftId)? onInspectSmsDraft,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
  }) async {
    var isOpeningDetail = false;

    void dismissAccountSheet(BuildContext sheetCtx) {
      final route = ModalRoute.of(sheetCtx);
      if (route != null && route.isActive) {
        if (route.isCurrent) {
          Navigator.of(sheetCtx).pop();
        } else {
          Navigator.of(sheetCtx).removeRoute(route);
        }
      }
    }

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.large,
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      scrollableBuilder: (BuildContext sheetCtx, ScrollController scrollCtrl) {
        return ListenableBuilder(
          listenable: controller,
          builder: (sheetCtx, _) {
            final state = controller.state;
            final currentAccount =
                state.accounts.where((a) => a.id == account.id).firstOrNull ??
                    account;
            final balanceCents = state.getAccountBalanceCents(currentAccount);
            final accountById = {for (final a in state.accounts) a.id: a};
            final summary = FinanceReconciliationHelper.buildAccountSummaries(
                  accounts: state.accounts,
                  entries: state.journalEntries,
                  postings: state.postings,
                  smsDrafts: state.smsDrafts,
                ).where((s) => s.accountId == currentAccount.id).firstOrNull ??
                initialSummary;

            final relatedEntryIds = state.postings
                .where((p) => p.accountId == currentAccount.id)
                .map((p) => p.entryId)
                .toSet();
            final recentEntries = state.journalEntries
                .where((e) => !e.isVoided && relatedEntryIds.contains(e.id))
                .toList()
              ..sort((a, b) {
                final cmp = b.occurrenceDate.compareTo(a.occurrenceDate);
                return cmp != 0 ? cmp : b.createdAt.compareTo(a.createdAt);
              });
            final displayEntries =
                recentEntries.take(8).toList(growable: false);

            final semantic = sheetCtx.daywellColors;
            final metrics = sheetCtx.daywellMetrics;
            final hairline = sheetCtx.daywellHairline;
            final isLiability = currentAccount.type == AccountType.liability;
            final Color accentColor = isLiability
                ? (balanceCents < 0 ? semantic.income : semantic.expense)
                : (currentAccount.subType.isSavingsVault
                    ? semantic.transfer
                    : semantic.tint);

            return ListView(
              controller: scrollCtrl,
              padding: EdgeInsets.fromLTRB(
                metrics.spacingMd,
                metrics.spacingXs,
                metrics.spacingMd,
                metrics.spacingMd,
              ),
              children: [
                Row(
                  children: [
                    Container(
                      width: 36.0,
                      height: 36.0,
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(
                          metrics.smallRadius,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        FinanceUiFormatters.accountSubTypeIcon(
                          currentAccount.subType,
                        ),
                        size: DaywellIconSize.compact,
                        color: accentColor,
                      ),
                    ),
                    SizedBox(width: metrics.spacingCompact),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            currentAccount.name,
                            style: DaywellTypography.title3(
                              color: semantic.labelPrimary,
                            ).copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            FinanceUiFormatters.accountSubTypeLabel(
                              currentAccount.subType,
                            ),
                            style: DaywellTypography.footnote(
                              color: semantic.labelSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    DaywellIconButton(
                      icon: DaywellIcons.close,
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(sheetCtx).pop(),
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingCompact),
                DaywellCard(
                  color: semantic.groupedSecondaryBackground,
                  borderColor: semantic.separator,
                  borderWidth: hairline,
                  borderRadius: metrics.groupedSectionRadius,
                  elevation: metrics.elevationNone,
                  padding: EdgeInsets.all(metrics.spacingCompact),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isLiability
                            ? 'Recorded Amount Owed'
                            : 'Recorded Balance',
                        style: DaywellTypography.caption1(
                          color: semantic.labelSecondary,
                        ),
                      ),
                      SizedBox(height: metrics.spacingXxs),
                      FinanceAmountText(
                        text: FinanceUiFormatters.formatEtbCents(balanceCents),
                        tone: isLiability && balanceCents > 0
                            ? FinanceAmountTone.expense
                            : (currentAccount.subType.isCreditCard &&
                                    balanceCents < 0
                                ? FinanceAmountTone.income
                                : FinanceAmountTone.neutral),
                        isProminent: true,
                      ),
                      SizedBox(height: metrics.spacingXs),
                      Text(
                        'Starting balance: '
                        '${FinanceUiFormatters.formatEtbCents(currentAccount.openingBalanceCents)} '
                        'on ${currentAccount.openingBalanceDate}',
                        style: DaywellTypography.footnote(
                          color: semantic.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: metrics.spacingCompact),
                DaywellCard(
                  color: semantic.groupedSecondaryBackground,
                  borderColor: semantic.separator,
                  borderWidth: hairline,
                  borderRadius: metrics.groupedSectionRadius,
                  elevation: metrics.elevationNone,
                  padding: EdgeInsets.all(metrics.spacingCompact),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    'SMS Balance Check',
                                    style: DaywellTypography.subhead(
                                      color: semantic.labelPrimary,
                                    ).copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                                const FinanceInfoButton(
                                  title: 'SMS Balance Check',
                                  message:
                                      'Compares your recorded balance against '
                                      'the latest SMS alert. Imported SMS '
                                      'balances never alter your recorded '
                                      'ledger automatically.',
                                ),
                              ],
                            ),
                          ),
                          if (summary?.reportedBalanceCents != null)
                            DaywellStatusBadge.finance(
                              label: summary!.isDiscrepancy
                                  ? 'Difference'
                                  : 'Matched',
                              tone: summary.isDiscrepancy
                                  ? DaywellStatusTone.warning
                                  : DaywellStatusTone.success,
                              showIcon: false,
                              compact: true,
                            ),
                        ],
                      ),
                      SizedBox(height: metrics.spacingXs),
                      if (summary?.reportedBalanceCents == null)
                        Text(
                          'No SMS balance reported yet.',
                          style: DaywellTypography.footnote(
                            color: semantic.labelSecondary,
                          ),
                        )
                      else ...[
                        FinanceMetricRow(
                          label: 'Latest SMS '
                              '(${summary!.latestProviderLabel ?? 'SMS'} · '
                              '${summary.latestReportedAtLabel ?? ''})',
                          value: FinanceUiFormatters.formatEtbCents(
                            summary.reportedBalanceCents!,
                          ),
                        ),
                        if (summary.differenceCents != null &&
                            summary.differenceCents != 0)
                          FinanceMetricRow(
                            label: 'Difference (SMS − Recorded)',
                            value: FinanceUiFormatters.formatEtbCents(
                              summary.differenceCents!,
                              includePlusSign: true,
                            ),
                            valueColor: semantic.warning,
                            emphasize: true,
                          ),
                      ],
                      SizedBox(height: metrics.spacingSm),
                      Wrap(
                        spacing: metrics.spacingXs,
                        runSpacing: metrics.spacingXs,
                        children: [
                          if (summary?.reportedBalanceCents != null ||
                              (summary?.differenceCents != null &&
                                  summary!.differenceCents != 0) ||
                              controller.state.pendingSmsDraftCount > 0)
                            DaywellButton.finance(
                              label: 'Open SMS Inbox',
                              variant: DaywellFinanceButtonVariant.tinted,
                              size: DaywellFinanceButtonSize.small,
                              onPressed: () {
                                Navigator.of(sheetCtx).pop();
                                if (onOpenSmsDrafts != null) {
                                  onOpenSmsDrafts();
                                } else {
                                  FinanceSmsDraftsSheet.openReviewScreen(
                                    context,
                                    controller: controller,
                                    startInSingleDraftReview: false,
                                  );
                                }
                              },
                            ),
                          DaywellButton.finance(
                            label: 'Add Missing Entry',
                            variant: DaywellFinanceButtonVariant.gray,
                            size: DaywellFinanceButtonSize.small,
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              FinanceComposerSheet.show(
                                context,
                                controller: controller,
                              );
                            },
                          ),
                          DaywellButton.finance(
                            label: 'Adjust Starting Balance',
                            variant: DaywellFinanceButtonVariant.plain,
                            size: DaywellFinanceButtonSize.small,
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              openOpeningBalanceRevisionSheet(
                                context,
                                controller: controller,
                                account: currentAccount,
                                summary: summary,
                                fromReconciliation: true,
                              );
                            },
                          ),
                          if (onOpenMoreReconciliation != null)
                            DaywellButton.finance(
                              label: 'Full Balance Check',
                              variant: DaywellFinanceButtonVariant.plain,
                              size: DaywellFinanceButtonSize.small,
                              onPressed: () {
                                Navigator.of(sheetCtx).pop();
                                onOpenMoreReconciliation();
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(height: metrics.spacingMd),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Recent Transactions',
                      style: DaywellTypography.subhead(
                        color: semantic.labelPrimary,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                    if (onOpenTransactions != null)
                      DaywellButton.finance(
                        label: 'All Transactions',
                        variant: DaywellFinanceButtonVariant.plain,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () {
                          Navigator.of(sheetCtx).pop();
                          onOpenTransactions();
                        },
                      ),
                  ],
                ),
                SizedBox(height: metrics.spacingXs),
                if (displayEntries.isEmpty)
                  Text(
                    'No transactions recorded for this account yet.',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  )
                else
                  DaywellGroupedSection(
                    margin: EdgeInsets.zero,
                    showSeparators: true,
                    children: [
                      for (final entry in displayEntries)
                        Builder(
                          builder: (_) {
                            final entryPostings = state.postings
                                .where((p) => p.entryId == entry.id)
                                .toList(growable: false);
                            final netForAccount = entryPostings
                                .where((p) => p.accountId == currentAccount.id)
                                .fold<int>(
                                  0,
                                  (sum, p) =>
                                      sum +
                                      (p.direction == PostingDirection.debit
                                          ? p.amountCents
                                          : -p.amountCents),
                                );
                            final title = DoubleEntryEngine
                                .resolveDescriptionPreservingLegacyNote(
                              description: entry.description,
                              legacyNote: DoubleEntryEngine
                                  .resolveUnambiguousHistoricalPostingNote(
                                entryPostings,
                              ),
                            );
                            final endpoints =
                                entry.entryType == EntryType.transfer
                                    ? DoubleEntryEngine
                                        .resolveTransferDisplayEndpoints(
                                        postings: entryPostings,
                                        accounts: accountById.values,
                                      )
                                    : null;
                            final subLabel =
                                endpoints != null && endpoints.isUnambiguous
                                    ? '${entry.occurrenceDate} · '
                                        '${endpoints.sourceName} → '
                                        '${endpoints.destinationName}'
                                    : entry.occurrenceDate;
                            final signedNet =
                                isLiability ? -netForAccount : netForAccount;
                            final displayAmountText =
                                FinanceUiFormatters.formatEtbCents(
                              signedNet,
                              includePlusSign: true,
                            );

                            return DaywellListRow(
                              title: title,
                              titleMaxLines: 1,
                              subtitle: subLabel,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: metrics.spacingMd,
                                vertical: metrics.spacingXs,
                              ),
                              minHeight: metrics.minTouchTarget,
                              trailing: FinanceAmountText(
                                text: displayAmountText,
                                tone: signedNet >= 0
                                    ? FinanceAmountTone.income
                                    : FinanceAmountTone.expense,
                                textAlign: TextAlign.end,
                              ),
                              showChevron: true,
                              semanticLabel:
                                  '$title, $displayAmountText, $subLabel',
                              onTap: () {
                                if (isOpeningDetail) return;
                                isOpeningDetail = true;
                                unawaited(
                                  FinanceTransactionDetailSheet.show(
                                    sheetCtx,
                                    controller: controller,
                                    initialEntryId: entry.id,
                                    onOpenSmsDrafts: onOpenSmsDrafts != null
                                        ? () {
                                            dismissAccountSheet(sheetCtx);
                                            onOpenSmsDrafts();
                                          }
                                        : null,
                                    onInspectSmsDraft: onInspectSmsDraft != null
                                        ? (draftId) {
                                            dismissAccountSheet(sheetCtx);
                                            onInspectSmsDraft(draftId);
                                          }
                                        : null,
                                    onOpenPeopleBalances:
                                        onOpenPeopleBalances != null
                                            ? ({partyId, debtId}) {
                                                dismissAccountSheet(sheetCtx);
                                                onOpenPeopleBalances(
                                                  partyId: partyId,
                                                  debtId: debtId,
                                                );
                                              }
                                            : null,
                                  ).whenComplete(() {
                                    isOpeningDetail = false;
                                  }),
                                );
                              },
                            );
                          },
                        ),
                    ],
                  ),
                SizedBox(height: metrics.spacingSm),
                Row(
                  children: [
                    Expanded(
                      child: DaywellButton.finance(
                        label: 'Edit Account',
                        variant: DaywellFinanceButtonVariant.tinted,
                        size: DaywellFinanceButtonSize.medium,
                        onPressed: () {
                          Navigator.of(sheetCtx).pop();
                          openAccountEditorSheet(
                            context,
                            controller: controller,
                            existing: currentAccount,
                          );
                        },
                      ),
                    ),
                    SizedBox(width: metrics.spacingSm),
                    Expanded(
                      child: DaywellButton.finance(
                        label: 'Starting Balance History',
                        variant: DaywellFinanceButtonVariant.plain,
                        size: DaywellFinanceButtonSize.medium,
                        onPressed: () {
                          Navigator.of(sheetCtx).pop();
                          openOpeningBalanceRevisionSheet(
                            context,
                            controller: controller,
                            account: currentAccount,
                            summary: summary,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  static Future<void> openOpeningBalanceRevisionSheet(
    BuildContext context, {
    required FinanceController controller,
    required AccountModel account,
    AccountReconciliationSummary? summary,
    bool fromReconciliation = false,
  }) async {
    final initialProposedOpening = (fromReconciliation &&
            summary?.differenceCents != null &&
            summary!.differenceCents != 0)
        ? account.openingBalanceCents + summary.differenceCents!
        : account.openingBalanceCents;
    final initialBalText =
        FinanceUiFormatters.formatCentsAsInput(initialProposedOpening);
    final initialReasonText = (fromReconciliation &&
            summary?.differenceCents != null &&
            summary!.differenceCents != 0)
        ? 'Reconcile starting balance with latest SMS balance'
        : '';
    final initialOpeningDate = SharedDateFormatter.parseFlexibleToCalendarDate(
      account.openingBalanceDate,
    );

    final balCtrl = TextEditingController(text: initialBalText);
    final reasonCtrl = TextEditingController(text: initialReasonText);
    var openingDate = initialOpeningDate;
    String? error;
    var didSave = false;

    bool hasUnsaved() {
      if (didSave) return false;
      return balCtrl.text.trim() != initialBalText.trim() ||
          reasonCtrl.text.trim() != initialReasonText.trim() ||
          openingDate != initialOpeningDate;
    }

    final history = await controller.getOpeningBalanceHistory(account.id);
    if (!context.mounted) {
      balCtrl.dispose();
      reasonCtrl.dispose();
      return;
    }

    final currentRecordedCents = summary?.recordedBalanceCents ??
        controller.state.getAccountBalanceCents(account);

    Widget buildSheet(BuildContext sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final semantic = ctx.daywellColors;
          final metrics = ctx.daywellMetrics;
          final parsedNewOpening =
              FinanceUiFormatters.parseEtbToCents(balCtrl.text);
          final adjustmentDelta = parsedNewOpening != null
              ? parsedNewOpening - account.openingBalanceCents
              : null;
          final resultingBalance = adjustmentDelta != null
              ? currentRecordedCents + adjustmentDelta
              : null;

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              metrics.spacingMd,
              metrics.spacingXs,
              metrics.spacingMd,
              metrics.spacingMd,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Starting Balance · ${account.name}',
                        style: DaywellTypography.title3(
                          color: semantic.labelPrimary,
                        ).copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const FinanceInfoButton(
                      title: 'Starting Balance Revision',
                      message: 'Posts an auditable opening revision without '
                          'altering existing transactions.',
                    ),
                    DaywellIconButton(
                      icon: DaywellIcons.close,
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(sheetCtx).maybePop(),
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingCompact),
                DaywellGroupedSection(
                  title: 'Adjustment Preview',
                  margin: EdgeInsets.zero,
                  showSeparators: false,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: metrics.spacingMd,
                        vertical: metrics.spacingSm,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FinanceMetricRow(
                            label: 'Current Recorded Balance',
                            value: FinanceUiFormatters.formatEtbCents(
                              currentRecordedCents,
                            ),
                          ),
                          if (summary?.reportedBalanceCents != null)
                            FinanceMetricRow(
                              label: 'Latest SMS Balance '
                                  '(${summary!.latestProviderLabel ?? 'SMS'})',
                              value: FinanceUiFormatters.formatEtbCents(
                                summary.reportedBalanceCents!,
                              ),
                            ),
                          FinanceMetricRow(
                            label: 'Current Starting Balance',
                            value: FinanceUiFormatters.formatEtbCents(
                              account.openingBalanceCents,
                            ),
                          ),
                          if (adjustmentDelta != null &&
                              resultingBalance != null) ...[
                            FinanceMetricRow(
                              label: 'Proposed Adjustment',
                              value: FinanceUiFormatters.formatEtbCents(
                                adjustmentDelta,
                                includePlusSign: true,
                              ),
                              emphasize: true,
                            ),
                            FinanceMetricRow(
                              label: 'Resulting Recorded Balance',
                              value: FinanceUiFormatters.formatEtbCents(
                                resultingBalance,
                              ),
                              emphasize: true,
                              showDivider: true,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (error != null) ...[
                  SizedBox(height: metrics.spacingSm),
                  DaywellStatusBanner.finance(
                    message: error!,
                    tone: DaywellStatusTone.error,
                  ),
                ],
                SizedBox(height: metrics.spacingCompact),
                DaywellGroupedSection(
                  margin: EdgeInsets.zero,
                  showSeparators: true,
                  children: [
                    DaywellTextField.finance(
                      style: DaywellFinanceTextFieldStyle.borderless,
                      controller: balCtrl,
                      label: account.type == AccountType.liability
                          ? 'Starting Amount Owed (ETB)'
                          : 'Starting Balance (ETB)',
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setModalState(() {}),
                    ),
                    DaywellDatePickerField.finance(
                      style: DaywellFinancePickerStyle.borderless,
                      label: 'Starting Date',
                      value: openingDate,
                      showDualCalendar: true,
                      useAmharic: false,
                      onTap: () async {
                        final picked =
                            await FinanceUiFormatters.pickCalendarDate(
                          ctx,
                          initialDate: openingDate,
                        );
                        if (picked != null) {
                          setModalState(() => openingDate = picked);
                        }
                      },
                    ),
                    DaywellTextField.finance(
                      style: DaywellFinanceTextFieldStyle.borderless,
                      controller: reasonCtrl,
                      label: 'Reason for Adjustment',
                      hintText: 'e.g. Initial bank statement check',
                      isRequired: true,
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingMd),
                DaywellButton.finance(
                  label: 'Review & Save Adjustment',
                  variant: DaywellFinanceButtonVariant.filled,
                  size: DaywellFinanceButtonSize.large,
                  fullWidth: true,
                  onPressed: () async {
                    final cents =
                        FinanceUiFormatters.parseEtbToCents(balCtrl.text);
                    if (cents == null) {
                      setModalState(
                        () => error = 'Enter a valid decimal ETB balance.',
                      );
                      return;
                    }
                    if (reasonCtrl.text.trim().isEmpty) {
                      setModalState(
                        () => error = 'Enter a reason for this adjustment.',
                      );
                      return;
                    }
                    final delta = cents - account.openingBalanceCents;
                    final nextRecorded = currentRecordedCents + delta;
                    final smsInfo = summary?.reportedBalanceCents != null
                        ? 'Latest SMS balance: '
                            '${FinanceUiFormatters.formatEtbCents(summary!.reportedBalanceCents!)}. '
                        : '';
                    final confirmed = await showFinanceConfirmationDialog(
                      ctx,
                      title: 'Confirm Starting Balance Adjustment',
                      message:
                          'Recorded balance: ${FinanceUiFormatters.formatEtbCents(currentRecordedCents)}. '
                          '$smsInfo'
                          'Starting balance changes from ${FinanceUiFormatters.formatEtbCents(account.openingBalanceCents)} '
                          'to ${FinanceUiFormatters.formatEtbCents(cents)} '
                          '(adjustment ${FinanceUiFormatters.formatEtbCents(delta, includePlusSign: true)}), '
                          'resulting in ${FinanceUiFormatters.formatEtbCents(nextRecorded)}. '
                          'This posts an auditable opening-balance journal revision and leaves historical transactions unchanged.',
                      confirmLabel: 'Confirm Adjustment',
                      icon: DaywellIcons.balanceScale,
                    );
                    if (!confirmed || !ctx.mounted) return;
                    await controller.reviseOpeningBalance(
                      accountId: account.id,
                      newOpeningBalanceCents: cents,
                      effectiveDate: openingDate,
                      reason: reasonCtrl.text.trim(),
                    );
                    final err = controller.state.errorMessage;
                    if (err != null) {
                      setModalState(() => error = err);
                      return;
                    }
                    didSave = true;
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  },
                ),
                if (history.isNotEmpty) ...[
                  SizedBox(height: metrics.spacingMd),
                  DaywellGroupedSection(
                    title: 'Adjustment History',
                    margin: EdgeInsets.zero,
                    showSeparators: true,
                    children: [
                      for (final item in history)
                        DaywellListRow(
                          title: item.description,
                          subtitle: item.voidReason != null
                              ? '${item.occurrenceDate} · ${item.voidReason}'
                              : item.occurrenceDate,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: metrics.spacingMd,
                            vertical: metrics.spacingXs,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      );
    }

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      handleKeyboardInsets: true,
      hasUnsavedChanges: hasUnsaved,
      unsavedChangesTitle: 'Discard Adjustment?',
      unsavedChangesMessage:
          'Discard your starting balance adjustment changes?',
      unsavedChangesDiscardLabel: 'Discard',
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [balCtrl, reasonCtrl],
        child: buildSheet(sheetCtx),
      ),
    );
  }

  static Future<void> openAccountEditorSheet(
    BuildContext context, {
    required FinanceController controller,
    AccountModel? existing,
  }) async {
    final initialName = existing?.name ?? '';
    final initialBalanceText = existing != null
        ? FinanceUiFormatters.formatCentsAsInput(existing.openingBalanceCents)
        : '0.00';
    final initialSubType = existing?.subType ?? AccountSubType.bank;
    final initialOpeningDate = existing != null
        ? SharedDateFormatter.parseFlexibleToCalendarDate(
            existing.openingBalanceDate,
          )
        : CalendarDate.today();

    final nameCtrl = TextEditingController(text: initialName);
    final balCtrl = TextEditingController(text: initialBalanceText);
    var subType = initialSubType;
    var openingDate = initialOpeningDate;
    String? error;
    var didSave = false;
    Future<void> Function()? saveHandler;

    bool hasUnsaved() {
      if (didSave) return false;
      return nameCtrl.text.trim() != initialName.trim() ||
          balCtrl.text.trim() != initialBalanceText.trim() ||
          subType != initialSubType ||
          openingDate != initialOpeningDate;
    }

    final isLegacyLockedCurrency =
        existing != null && !DoubleEntryEngine.isEtb(existing.currencyCode);
    final currencyBadgeLabel = existing == null
        ? 'ETB'
        : FinanceUiFormatters.currencyDisplayLabel(existing.currencyCode);
    final currencySuffix = isLegacyLockedCurrency ? currencyBadgeLabel : 'ETB';
    var rawInboxMessages = const <SmsInboxMessage>[];
    var didKickOffInboxLoad = false;
    var suggestionDismissed = false;
    var suggestionAppliedKey = '';

    Widget buildSheet(BuildContext sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final semantic = ctx.daywellColors;
          final metrics = ctx.daywellMetrics;

          if (existing == null && !didKickOffInboxLoad) {
            didKickOffInboxLoad = true;
            unawaited(
              controller.readRawInboxMessagesForBalanceSuggestion().then(
                (loaded) {
                  if (!ctx.mounted || loaded.isEmpty) return;
                  setModalState(() => rawInboxMessages = loaded);
                },
              ),
            );
          }

          final balanceSuggestionResult = existing == null
              ? FinanceSmsBalanceSuggester.suggestForNewAccount(
                  accountName: nameCtrl.text,
                  accountSubType: subType,
                  existingAccounts: controller.state.accounts,
                  smsDrafts: controller.state.smsDrafts,
                  rawInboxMessages: rawInboxMessages,
                  senderAliases:
                      controller.state.smsScanCheckpoint.senderAliases,
                  nowUtc: EthiopiaClock.nowUtc(),
                )
              : null;

          Future<void> submitAccount() async {
            final name = nameCtrl.text.trim();
            if (name.isEmpty) {
              setModalState(() => error = 'Enter an account name.');
              return;
            }
            if (isLegacyLockedCurrency) {
              await controller.updateAccount(
                existing.copyWith(
                  name: name,
                  subType: subType,
                ),
              );
              final err = controller.state.errorMessage;
              if (err != null) {
                setModalState(() => error = err);
                return;
              }
              didSave = true;
              if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
              return;
            }
            final rawBal = balCtrl.text.trim();
            final cents = rawBal.isEmpty
                ? 0
                : FinanceUiFormatters.parseEtbToCents(rawBal);
            if (cents == null) {
              setModalState(
                () => error = 'Enter a valid decimal balance.',
              );
              return;
            }
            final type = subType == AccountSubType.creditCard
                ? AccountType.liability
                : AccountType.asset;
            if (existing == null) {
              await controller.addAccount(
                name: name,
                type: type,
                subType: subType,
                currencyCode: 'ETB',
                openingBalanceCents: cents,
                openingBalanceDate: openingDate.toIsoString(),
              );
            } else {
              final nextDateIso = openingDate.toIsoString();
              final openingChanged = existing.openingBalanceCents != cents ||
                  existing.openingBalanceDate != nextDateIso;
              if (openingChanged) {
                final recordedNow =
                    controller.state.getAccountBalanceCents(existing);
                final delta = cents - existing.openingBalanceCents;
                final nextRecorded = recordedNow + delta;
                final confirmed = await showFinanceConfirmationDialog(
                  ctx,
                  title: 'Confirm Starting Balance Adjustment',
                  message:
                      'Recorded balance: ${FinanceUiFormatters.formatEtbCents(recordedNow)}. '
                      'Starting balance changes from ${FinanceUiFormatters.formatEtbCents(existing.openingBalanceCents)} '
                      'to ${FinanceUiFormatters.formatEtbCents(cents)} '
                      '(adjustment ${FinanceUiFormatters.formatEtbCents(delta, includePlusSign: true)}), '
                      'resulting in ${FinanceUiFormatters.formatEtbCents(nextRecorded)}. '
                      'Historical transactions remain unchanged.',
                  confirmLabel: 'Confirm Adjustment',
                  icon: DaywellIcons.balanceScale,
                );
                if (!confirmed || !ctx.mounted) return;
              }
              await controller.updateAccount(
                existing.copyWith(
                  name: name,
                  type: type,
                  subType: subType,
                  openingBalanceCents: cents,
                  openingBalanceDate: nextDateIso,
                ),
              );
            }
            final err = controller.state.errorMessage;
            if (err != null) {
              setModalState(() => error = err);
              return;
            }
            didSave = true;
            if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
          }

          saveHandler = submitAccount;

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              metrics.spacingMd,
              metrics.spacingXs,
              metrics.spacingMd,
              metrics.spacingMd,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        existing == null ? 'New Account' : 'Edit Account',
                        style: DaywellTypography.title3(
                          color: semantic.labelPrimary,
                        ).copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    DaywellIconButton(
                      icon: DaywellIcons.close,
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(sheetCtx).maybePop(),
                    ),
                  ],
                ),
                if (error != null) ...[
                  SizedBox(height: metrics.spacingSm),
                  DaywellStatusBanner.finance(
                    message: error!,
                    tone: DaywellStatusTone.error,
                  ),
                ],
                if (isLegacyLockedCurrency) ...[
                  SizedBox(height: metrics.spacingSm),
                  DaywellStatusBanner.finance(
                    tone: DaywellStatusTone.warning,
                    title: 'Legacy Account ($currencyBadgeLabel)',
                    message:
                        'Historical non-ETB balances are preserved read-only '
                        'and excluded from ETB totals.',
                  ),
                ],
                SizedBox(height: metrics.spacingCompact),
                DaywellGroupedSection(
                  margin: EdgeInsets.zero,
                  showSeparators: true,
                  children: [
                    DaywellTextField.finance(
                      style: DaywellFinanceTextFieldStyle.borderless,
                      controller: nameCtrl,
                      label: 'Account Name',
                      isRequired: true,
                      onChanged: existing == null
                          ? (_) => setModalState(() {
                                suggestionDismissed = false;
                              })
                          : null,
                    ),
                    DaywellDropdownField<AccountSubType>.finance(
                      style: DaywellFinanceDropdownStyle.borderless,
                      label: 'Account Kind',
                      value: subType,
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
                          setModalState(() {
                            subType = val;
                            suggestionDismissed = false;
                          });
                        }
                      },
                    ),
                    DaywellTextField.finance(
                      style: DaywellFinanceTextFieldStyle.borderless,
                      controller: balCtrl,
                      enabled: !isLegacyLockedCurrency,
                      readOnly: isLegacyLockedCurrency,
                      label: subType == AccountSubType.creditCard
                          ? 'Starting Amount Owed ($currencySuffix)'
                          : 'Starting Balance ($currencySuffix)',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                    DaywellDatePickerField.finance(
                      style: DaywellFinancePickerStyle.borderless,
                      label: 'Starting Date',
                      value: openingDate,
                      enabled: !isLegacyLockedCurrency,
                      showDualCalendar: true,
                      useAmharic: false,
                      onTap: isLegacyLockedCurrency
                          ? null
                          : () async {
                              final picked =
                                  await FinanceUiFormatters.pickCalendarDate(
                                ctx,
                                initialDate: openingDate,
                              );
                              if (picked != null) {
                                setModalState(() => openingDate = picked);
                              }
                            },
                    ),
                  ],
                ),
                if (existing == null &&
                    balanceSuggestionResult != null &&
                    !suggestionDismissed) ...[
                  FinanceSmsBalanceSuggestionCard(
                    result: balanceSuggestionResult,
                    isApplied: balanceSuggestionResult.suggestion != null &&
                        suggestionAppliedKey ==
                            '${balanceSuggestionResult.suggestion!.provider.dbValue}:'
                                '${balanceSuggestionResult.suggestion!.suggestedBalanceCents}:'
                                '${balanceSuggestionResult.suggestion!.balanceTimestampUtc.toIso8601String()}' &&
                        balCtrl.text.trim() ==
                            FinanceUiFormatters.formatCentsAsInput(
                              balanceSuggestionResult
                                  .suggestion!.suggestedBalanceCents,
                            ),
                    onUseSuggestion: (suggestion) {
                      setModalState(() {
                        balCtrl.text = FinanceUiFormatters.formatCentsAsInput(
                          suggestion.suggestedBalanceCents,
                        );
                        openingDate = suggestion.suggestedOpeningDate;
                        suggestionAppliedKey = '${suggestion.provider.dbValue}:'
                            '${suggestion.suggestedBalanceCents}:'
                            '${suggestion.balanceTimestampUtc.toIso8601String()}';
                        error = null;
                      });
                    },
                    onDismiss: () {
                      setModalState(() => suggestionDismissed = true);
                    },
                  ),
                ],
                SizedBox(height: metrics.spacingMd),
                DaywellButton.finance(
                  label: existing == null ? 'Create Account' : 'Save Account',
                  variant: DaywellFinanceButtonVariant.filled,
                  size: DaywellFinanceButtonSize.large,
                  fullWidth: true,
                  onPressed: submitAccount,
                ),
              ],
            ),
          );
        },
      );
    }

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      handleKeyboardInsets: true,
      hasUnsavedChanges: hasUnsaved,
      onSaveUnsavedChanges: (_) async => await saveHandler?.call(),
      unsavedChangesTitle:
          existing == null ? 'Discard Account?' : 'Discard Account Changes?',
      unsavedChangesMessage: 'Save this account or discard your changes?',
      unsavedChangesSaveLabel:
          existing == null ? 'Create Account' : 'Save Account',
      unsavedChangesDiscardLabel: 'Discard',
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [nameCtrl, balCtrl],
        child: buildSheet(sheetCtx),
      ),
    );
    saveHandler = null;
  }

  static Widget buildLegacyAccountRow(
    BuildContext context, {
    required FinanceController controller,
    required AccountModel account,
  }) {
    final state = controller.state;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final balanceCents = state.getAccountBalanceCents(account);
    final currencyTier =
        DoubleEntryEngine.classifyCurrencyCode(account.currencyCode);
    final normalizedCode =
        DoubleEntryEngine.normalizeCurrencyCode(account.currencyCode);
    final formattedBal = FinanceUiFormatters.formatCurrencyCents(
      balanceCents,
      currencyCode: account.currencyCode,
    );

    return DaywellCard(
      color: semantic.groupedSecondaryBackground,
      borderColor: semantic.separator,
      borderWidth: hairline,
      borderRadius: metrics.groupedSectionRadius,
      elevation: metrics.elevationNone,
      padding: EdgeInsets.all(metrics.spacingMd),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: metrics.spacingXs,
                  runSpacing: metrics.spacingXs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      account.name,
                      style: DaywellTypography.subhead(
                        color: semantic.labelPrimary,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                    DaywellStatusBadge.finance(
                      label:
                          currencyTier == CurrencyValidationTier.verifiedNonEtb
                              ? 'Legacy ($normalizedCode) · Read-only'
                              : 'Legacy · Read-only',
                      tone: DaywellStatusTone.warning,
                      showIcon: false,
                      compact: true,
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingXxs),
                Text(
                  '${FinanceUiFormatters.accountSubTypeLabel(account.subType)}'
                  '${account.isArchived ? ' · Archived' : ''}',
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: metrics.spacingSm),
          FinanceAmountText(
            text: account.type == AccountType.liability
                ? 'Owed: $formattedBal'
                : formattedBal,
            tone: FinanceAmountTone.muted,
          ),
        ],
      ),
    );
  }
}

/// Compact, token-compliant suggestion card shown when creating a new
/// supported bank or mobile-money account.
///
/// Strictly hidden for cash accounts, never auto-confirms an opening balance,
/// and displays source timestamp, association confidence, staleness, and
/// double-counting cut-off warnings transparently.
class FinanceSmsBalanceSuggestionCard extends StatelessWidget {
  final SmsOpeningBalanceSuggestionResult result;
  final ValueChanged<SmsOpeningBalanceSuggestion> onUseSuggestion;
  final VoidCallback onDismiss;
  final bool isApplied;

  const FinanceSmsBalanceSuggestionCard({
    super.key,
    required this.result,
    required this.onUseSuggestion,
    required this.onDismiss,
    this.isApplied = false,
  });

  static String _formatEatTimestamp(DateTime utc) {
    final ldt = LocalDateTime.fromUtcInstant(utc);
    final hh = ldt.hour.toString().padLeft(2, '0');
    final mm = ldt.minute.toString().padLeft(2, '0');
    return '${ldt.date.toIsoString()} $hh:$mm EAT';
  }

  @override
  Widget build(BuildContext context) {
    if (result.status == SmsOpeningBalanceSuggestionStatus.unavailable) {
      final reason = result.reason;
      if (reason ==
              SmsBalanceSuggestionUnavailableReason.cashAccountManualOnly ||
          reason ==
              SmsBalanceSuggestionUnavailableReason.unsupportedAccountType ||
          reason == SmsBalanceSuggestionUnavailableReason.unsupportedProvider ||
          reason == SmsBalanceSuggestionUnavailableReason.noMatchingSmsFound ||
          result.explanation == null) {
        return const SizedBox.shrink();
      }
      final metrics = context.daywellMetrics;
      return Padding(
        padding: EdgeInsets.only(top: metrics.spacingSm),
        child: DaywellStatusBanner.finance(
          tone: DaywellStatusTone.info,
          title: 'Enter Balance Manually',
          message: result.explanation!,
        ),
      );
    }

    if (result.status == SmsOpeningBalanceSuggestionStatus.ambiguous) {
      final metrics = context.daywellMetrics;
      final hints = result.detectedAccountHints.isEmpty
          ? ''
          : ' Detected: ${result.detectedAccountHints.join(', ')}.';
      return Padding(
        padding: EdgeInsets.only(top: metrics.spacingSm),
        child: DaywellStatusBanner.finance(
          tone: DaywellStatusTone.warning,
          title: 'Multiple SMS Accounts Found',
          message: '${result.explanation ?? ''}$hints',
        ),
      );
    }

    final suggestion = result.suggestion;
    if (suggestion == null) return const SizedBox.shrink();

    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final formattedAmount = FinanceUiFormatters.formatEtbCents(
      suggestion.suggestedBalanceCents,
    );
    final hintLabel = suggestion.maskedAccountHint != null &&
            suggestion.maskedAccountHint!.trim().isNotEmpty
        ? ' · ${suggestion.maskedAccountHint}'
        : '';

    return Padding(
      padding: EdgeInsets.only(top: metrics.spacingSm),
      child: DaywellCard(
        key: const Key('finance_sms_balance_suggestion_card'),
        color: semantic.groupedSecondaryBackground,
        borderColor: suggestion.isStale ||
                suggestion.doubleCountingRisk ==
                    SmsOpeningBalanceDoubleCountingRisk.earlierSmsDraftsExist
            ? semantic.warning
            : semantic.tint.withValues(alpha: 0.45),
        borderWidth: hairline,
        borderRadius: metrics.groupedSectionRadius,
        elevation: metrics.elevationNone,
        padding: EdgeInsets.all(metrics.spacingCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Suggested from ${suggestion.provider.displayName} SMS',
                    style: DaywellTypography.subhead(
                      color: semantic.labelPrimary,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                DaywellStatusBadge.finance(
                  label: suggestion.isStale
                      ? 'Older SMS'
                      : (suggestion.associationConfirmed
                          ? 'Matched'
                          : 'Check match'),
                  tone: suggestion.isStale
                      ? DaywellStatusTone.warning
                      : (suggestion.associationConfirmed
                          ? DaywellStatusTone.success
                          : DaywellStatusTone.warning),
                  showIcon: false,
                  compact: true,
                ),
              ],
            ),
            SizedBox(height: metrics.spacingXxs),
            FinanceAmountText(
              text: formattedAmount,
              tone: FinanceAmountTone.neutral,
              isProminent: true,
            ),
            SizedBox(height: metrics.spacingXxs),
            Text(
              'From SMS balance message$hintLabel · '
              '${_formatEatTimestamp(suggestion.balanceTimestampUtc)}',
              style: DaywellTypography.footnote(
                color: semantic.labelSecondary,
              ),
            ),
            if (suggestion.isStale) ...[
              SizedBox(height: metrics.spacingXs),
              Text(
                'This SMS balance is older. Verify it matches your current '
                'balance before saving.',
                style: DaywellTypography.footnote(
                  color: semantic.warning,
                ),
              ),
            ],
            if (suggestion.doubleCountingExplanation != null) ...[
              SizedBox(height: metrics.spacingXs),
              Text(
                suggestion.doubleCountingExplanation!,
                style: DaywellTypography.footnote(
                  color: suggestion.doubleCountingRisk ==
                          SmsOpeningBalanceDoubleCountingRisk
                              .earlierSmsDraftsExist
                      ? semantic.warning
                      : semantic.labelSecondary,
                ),
              ),
            ],
            SizedBox(height: metrics.spacingSm),
            Wrap(
              spacing: metrics.spacingXs,
              runSpacing: metrics.spacingXs,
              children: [
                DaywellButton.finance(
                  key: const Key('finance_use_sms_balance_btn'),
                  label: isApplied ? 'SMS Balance Applied' : 'Use SMS Balance',
                  variant: isApplied
                      ? DaywellFinanceButtonVariant.tinted
                      : DaywellFinanceButtonVariant.filled,
                  size: DaywellFinanceButtonSize.small,
                  onPressed: () => onUseSuggestion(suggestion),
                ),
                DaywellButton.finance(
                  key: const Key('finance_dismiss_sms_balance_btn'),
                  label: 'Enter Manually',
                  variant: DaywellFinanceButtonVariant.plain,
                  size: DaywellFinanceButtonSize.small,
                  onPressed: onDismiss,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
