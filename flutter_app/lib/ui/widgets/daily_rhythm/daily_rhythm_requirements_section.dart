import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../shared_ui_widgets.dart';

String? _formatEthiopiaTime(String? iso) {
  if (iso == null || iso.trim().isEmpty) return null;
  final parsed = LocalDateTime.tryParse(iso);
  if (parsed == null) return null;
  return DayTimeOfDay(hour: parsed.hour, minute: parsed.minute)
      .toDisplay12Hour();
}

/// Today's three Daily Rhythm requirements section:
/// - Faith: independent reversible controls for Bible study and Prayer.
/// - Tasks: review status + action opening Tasks Today (existing review flow).
/// - Finance: qualification status + direct close/reconfirm at any time of day
///   plus secondary link to view Finance.
class DailyRhythmRequirementsSection extends StatelessWidget {
  final DailyRhythmDashboardOverview overview;
  final bool isSaving;
  final bool? isFinanceSaving;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final ValueChanged<bool> onToggleBibleStudy;
  final ValueChanged<bool> onTogglePrayer;
  final VoidCallback onOpenTasksToday;
  final VoidCallback onConfirmFinanceClose;
  final VoidCallback onOpenFinance;

  const DailyRhythmRequirementsSection({
    super.key,
    required this.overview,
    this.isSaving = false,
    this.isFinanceSaving,
    this.errorMessage,
    this.onRetry,
    required this.onToggleBibleStudy,
    required this.onTogglePrayer,
    required this.onOpenTasksToday,
    required this.onConfirmFinanceClose,
    required this.onOpenFinance,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hairline = context.daywellHairline;
    final record = overview.todayRecord;

    final bibleTime = _formatEthiopiaTime(record.bibleStudyCompletedAt);
    final prayerTime = _formatEthiopiaTime(record.prayerCompletedAt);
    final taskTime = _formatEthiopiaTime(record.taskReviewedAt);
    final financeTime = _formatEthiopiaTime(record.financeClosedAt);

    final String financeButtonLabel = overview.financeNeedsReconfirmation
        ? 'Reconfirm day'
        : overview.financeComplete
            ? 'Reconfirm close'
            : overview.financeTodayTransactionCount > 0
                ? 'Close day'
                : 'Close (no transactions)';

    final String financeDetailText = overview.financeNeedsReconfirmation
        ? 'Today\'s qualifying ETB ledger changed after your previous close. '
            'Reconfirm when ready. Balances stay unchanged.'
        : overview.financeComplete
            ? (overview.financeCloseStatus ==
                    DailyRhythmFinanceCloseStatuses.closedNoTransactions
                ? (financeTime != null
                    ? 'Closed (no transactions) at $financeTime'
                    : 'Closed (no transactions) for today')
                : (financeTime != null
                    ? 'Closed (transactions reviewed) at $financeTime'
                    : 'Closed (transactions reviewed) for today'))
            : overview.financeTodayTransactionCount == 1
                ? '1 qualifying ETB transaction today · Ready to close anytime'
                : overview.financeTodayTransactionCount > 1
                    ? '${overview.financeTodayTransactionCount} qualifying ETB '
                        'transactions today · Ready to close anytime'
                    : 'No qualifying ETB transactions today · '
                        'Confirm explicitly to close';

    final String tasksDetailText = overview.tasksComplete
        ? (taskTime != null
            ? 'Reviewed at $taskTime'
            : 'Daily review confirmed for today')
        : 'Confirm your daily review (no need to finish every task) · '
            'Overdue ${overview.tasksOverdueCount} · '
            'Today ${overview.tasksTodayCount} · '
            'My Day ${overview.tasksPlannedCount}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (errorMessage != null && errorMessage!.trim().isNotEmpty) ...[
          DaywellStatusBanner(
            tone: DaywellStatusTone.error,
            liveRegion: true,
            message: errorMessage!,
            actionLabel: onRetry != null ? 'Retry' : null,
            onActionPressed: onRetry,
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
        ],
        DaywellGroupedSection(
          title: 'DAILY REQUIREMENTS',
          subtitle: 'All three are required to qualify today.',
          backgroundColor: semantic.groupedSecondaryBackground,
          borderColor: semantic.separator.withValues(
            alpha: isDark ? 0.85 : 0.7,
          ),
          borderWidth: hairline,
          separatorColor: semantic.separator,
          separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(
            context,
          ),
          children: [
            _FaithBlock(
              bibleStudyDone: overview.bibleStudyDone,
              prayerDone: overview.prayerDone,
              bibleTime: bibleTime,
              prayerTime: prayerTime,
              faithComplete: overview.faithComplete,
              faithProgressLabel: overview.faithProgressLabel,
              isSaving: isSaving,
              onToggleBibleStudy: onToggleBibleStudy,
              onTogglePrayer: onTogglePrayer,
              semantic: semantic,
              colorScheme: colorScheme,
              textTheme: textTheme,
            ),
            _ActionRequirementRow(
              icon: Icons.fact_check_outlined,
              title: 'Tasks',
              statusLabel: overview.tasksComplete ? 'Reviewed' : 'Pending',
              statusTone: overview.tasksComplete
                  ? DaywellStatusTone.success
                  : DaywellStatusTone.info,
              detail: tasksDetailText,
              primaryActionLabel: overview.tasksComplete
                  ? 'Review in Tasks Today'
                  : 'Open Tasks Today',
              primaryActionKey: const ValueKey<String>(
                'daily_rhythm_open_tasks_today',
              ),
              primaryActionVariant: overview.tasksComplete
                  ? DaywellButtonVariant.outlined
                  : DaywellButtonVariant.secondary,
              onPrimaryAction: onOpenTasksToday,
              semantic: semantic,
              colorScheme: colorScheme,
              textTheme: textTheme,
            ),
            _ActionRequirementRow(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Finance',
              statusLabel: overview.financeComplete
                  ? 'Closed'
                  : overview.financeNeedsReconfirmation
                      ? 'Reconfirm'
                      : 'Open',
              statusTone: overview.financeComplete
                  ? DaywellStatusTone.success
                  : overview.financeNeedsReconfirmation
                      ? DaywellStatusTone.warning
                      : DaywellStatusTone.info,
              detail: financeDetailText,
              primaryActionLabel: financeButtonLabel,
              primaryActionKey: const ValueKey<String>(
                'daily_rhythm_finance_close_button',
              ),
              primaryActionVariant: overview.financeComplete
                  ? DaywellButtonVariant.text
                  : DaywellButtonVariant.primary,
              isSaving: isFinanceSaving ?? isSaving,
              onPrimaryAction: isSaving ? null : onConfirmFinanceClose,
              secondaryActionLabel: 'View in Finance',
              secondaryActionKey: const ValueKey<String>(
                'daily_rhythm_view_in_finance',
              ),
              onSecondaryAction: onOpenFinance,
              highlightWarning: overview.financeNeedsReconfirmation,
              semantic: semantic,
              colorScheme: colorScheme,
              textTheme: textTheme,
            ),
          ],
        ),
      ],
    );
  }
}

class _FaithBlock extends StatelessWidget {
  final bool bibleStudyDone;
  final bool prayerDone;
  final String? bibleTime;
  final String? prayerTime;
  final bool faithComplete;
  final String faithProgressLabel;
  final bool isSaving;
  final ValueChanged<bool> onToggleBibleStudy;
  final ValueChanged<bool> onTogglePrayer;
  final DaywellSemanticColors semantic;
  final ColorScheme colorScheme;
  final TextTheme textTheme;

  const _FaithBlock({
    required this.bibleStudyDone,
    required this.prayerDone,
    required this.bibleTime,
    required this.prayerTime,
    required this.faithComplete,
    required this.faithProgressLabel,
    required this.isSaving,
    required this.onToggleBibleStudy,
    required this.onTogglePrayer,
    required this.semantic,
    required this.colorScheme,
    required this.textTheme,
  });

  @override
  Widget build(BuildContext context) {
    final bool hasOneDone = bibleStudyDone || prayerDone;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SharedDesignTokens.spacingMd,
        SharedDesignTokens.spacingMd,
        SharedDesignTokens.spacingMd,
        SharedDesignTokens.spacingSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              final bool stackBadge =
                  constraints.maxWidth < 290 || textScale >= 1.5;
              final badge = DaywellStatusBadge(
                label: faithComplete ? 'Complete' : faithProgressLabel,
                tone: faithComplete
                    ? DaywellStatusTone.success
                    : hasOneDone
                        ? DaywellStatusTone.warning
                        : DaywellStatusTone.info,
                compact: true,
              );
              final titleRow = Row(
                children: [
                  Icon(
                    Icons.menu_book_outlined,
                    size: DaywellIconSize.md,
                    color:
                        faithComplete ? semantic.success : colorScheme.primary,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingCompact),
                  Expanded(
                    child: Text(
                      'Faith',
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ),
                  if (!stackBadge) ...[
                    const SizedBox(width: SharedDesignTokens.spacingSm),
                    badge,
                  ],
                ],
              );
              if (stackBadge) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    titleRow,
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    badge,
                  ],
                );
              }
              return titleRow;
            },
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          _FaithCheckRow(
            toggleKey: const ValueKey<String>(
              'daily_rhythm_toggle_bible_study',
            ),
            label: 'Bible study',
            subtitle: bibleStudyDone
                ? (bibleTime != null
                    ? 'Completed at $bibleTime · Tap to undo'
                    : 'Completed today · Tap to undo')
                : 'Required for today',
            checked: bibleStudyDone,
            enabled: !isSaving,
            onChanged: onToggleBibleStudy,
            semantic: semantic,
            colorScheme: colorScheme,
            textTheme: textTheme,
          ),
          _FaithCheckRow(
            toggleKey: const ValueKey<String>('daily_rhythm_toggle_prayer'),
            label: 'Prayer',
            subtitle: prayerDone
                ? (prayerTime != null
                    ? 'Completed at $prayerTime · Tap to undo'
                    : 'Completed today · Tap to undo')
                : 'Required for today',
            checked: prayerDone,
            enabled: !isSaving,
            onChanged: onTogglePrayer,
            semantic: semantic,
            colorScheme: colorScheme,
            textTheme: textTheme,
          ),
        ],
      ),
    );
  }
}

class _FaithCheckRow extends StatelessWidget {
  final Key toggleKey;
  final String label;
  final String subtitle;
  final bool checked;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final DaywellSemanticColors semantic;
  final ColorScheme colorScheme;
  final TextTheme textTheme;

  const _FaithCheckRow({
    required this.toggleKey,
    required this.label,
    required this.subtitle,
    required this.checked,
    required this.enabled,
    required this.onChanged,
    required this.semantic,
    required this.colorScheme,
    required this.textTheme,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final transitionDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 160);

    return Semantics(
      toggled: checked,
      enabled: enabled,
      label: '$label. $subtitle',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: toggleKey,
          onTap: enabled ? () => onChanged(!checked) : null,
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SharedDesignTokens.spacingXs,
                vertical: SharedDesignTokens.spacingXs,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ExcludeSemantics(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: Checkbox(
                        value: checked,
                        onChanged: enabled
                            ? (bool? val) => onChanged(val ?? !checked)
                            : null,
                        activeColor: semantic.success,
                      ),
                    ),
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingCompact),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: transitionDuration,
                          style: (textTheme.bodyMedium ??
                                  DaywellTypography.semanticBody(
                                    color: semantic.textPrimary,
                                  ))
                              .copyWith(
                            fontWeight: FontWeight.w600,
                            color: checked
                                ? semantic.textSecondary
                                : semantic.textPrimary,
                            decoration:
                                checked ? TextDecoration.lineThrough : null,
                            decorationColor: semantic.textMuted,
                          ),
                          child: Text(label),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: textTheme.bodySmall?.copyWith(
                            color:
                                checked ? semantic.success : semantic.textMuted,
                          ),
                        ),
                      ],
                    ),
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

class _ActionRequirementRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String statusLabel;
  final DaywellStatusTone statusTone;
  final String detail;
  final String primaryActionLabel;
  final Key primaryActionKey;
  final DaywellButtonVariant primaryActionVariant;
  final bool isSaving;
  final VoidCallback? onPrimaryAction;
  final String? secondaryActionLabel;
  final Key? secondaryActionKey;
  final VoidCallback? onSecondaryAction;
  final bool highlightWarning;
  final DaywellSemanticColors semantic;
  final ColorScheme colorScheme;
  final TextTheme textTheme;

  const _ActionRequirementRow({
    required this.icon,
    required this.title,
    required this.statusLabel,
    required this.statusTone,
    required this.detail,
    required this.primaryActionLabel,
    required this.primaryActionKey,
    required this.primaryActionVariant,
    this.isSaving = false,
    required this.onPrimaryAction,
    this.secondaryActionLabel,
    this.secondaryActionKey,
    this.onSecondaryAction,
    this.highlightWarning = false,
    required this.semantic,
    required this.colorScheme,
    required this.textTheme,
  });

  @override
  Widget build(BuildContext context) {
    final bool isComplete = statusTone == DaywellStatusTone.success;
    final bool isWarning = statusTone == DaywellStatusTone.warning;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return Container(
      color: highlightWarning
          ? semantic.warningContainer.withValues(alpha: isDark ? 0.25 : 0.35)
          : Colors.transparent,
      padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double contentIndent =
              (constraints.maxWidth < 310 || textScale >= 1.5)
                  ? 0.0
                  : DaywellIconSize.md + SharedDesignTokens.spacingCompact;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Builder(
                builder: (BuildContext context) {
                  final bool stackBadge =
                      constraints.maxWidth < 290 || textScale >= 1.5;
                  final badge = DaywellStatusBadge(
                    label: statusLabel,
                    tone: statusTone,
                    compact: true,
                  );
                  final titleRow = Row(
                    children: [
                      Icon(
                        icon,
                        size: DaywellIconSize.md,
                        color: isComplete
                            ? semantic.success
                            : isWarning
                                ? semantic.warning
                                : colorScheme.primary,
                      ),
                      const SizedBox(width: SharedDesignTokens.spacingCompact),
                      Expanded(
                        child: Text(
                          title,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: semantic.textPrimary,
                          ),
                        ),
                      ),
                      if (!stackBadge) ...[
                        const SizedBox(width: SharedDesignTokens.spacingSm),
                        badge,
                      ],
                    ],
                  );
                  if (stackBadge) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        titleRow,
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        badge,
                      ],
                    );
                  }
                  return titleRow;
                },
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Padding(
                padding: EdgeInsets.only(left: contentIndent),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      detail,
                      style: textTheme.bodySmall?.copyWith(
                        color: isWarning
                            ? semantic.warning
                            : semantic.textSecondary,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      runSpacing: SharedDesignTokens.spacingSm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        DaywellButton(
                          key: primaryActionKey,
                          label: primaryActionLabel,
                          variant: primaryActionVariant,
                          size: DaywellButtonSize.compact,
                          isLoading: isSaving,
                          onPressed: onPrimaryAction,
                        ),
                        if (secondaryActionLabel != null &&
                            onSecondaryAction != null)
                          DaywellButton(
                            key: secondaryActionKey,
                            label: secondaryActionLabel!,
                            variant: DaywellButtonVariant.text,
                            size: DaywellButtonSize.compact,
                            onPressed: onSecondaryAction,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
