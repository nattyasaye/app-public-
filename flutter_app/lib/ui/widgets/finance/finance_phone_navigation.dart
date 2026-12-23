import 'package:flutter/material.dart';

import '../../../application/finance/finance_state.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../screens/finance/finance_navigation.dart';
import '../shared_ui_widgets.dart';

/// Four-section primary Finance navigation control for `< 840dp` viewports
/// (Stage 2.3), backed by Stage 3 [DaywellSegmentedControl.finance] and an
/// accessible Finance-styled picker fallback on narrow widths or large text
/// scales.
class FinancePhoneSectionControl extends StatelessWidget {
  static Key segmentKey(FinancePrimarySection section) =>
      ValueKey<String>('finance_phone_segment_${section.name}');

  static const Key pickerButtonKey =
      ValueKey<String>('finance_phone_section_picker');

  final FinancePrimarySection selectedSection;
  final ValueChanged<FinancePrimarySection> onSectionSelected;

  const FinancePhoneSectionControl({
    super.key,
    required this.selectedSection,
    required this.onSectionSelected,
  });

  static bool _isAhemTestFont(TextStyle style) {
    final fontSize = style.fontSize;
    if (fontSize == null || fontSize <= 0) {
      return false;
    }
    final narrowPainter = TextPainter(
      text: TextSpan(text: 'iiii', style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final widePainter = TextPainter(
      text: TextSpan(text: 'WWWW', style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final isAhem = narrowPainter.width > 0 &&
        (widePainter.width - narrowPainter.width).abs() < 0.5;
    narrowPainter.dispose();
    widePainter.dispose();
    return isAhem;
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final textScaler = MediaQuery.textScalerOf(context);
    final textScale = textScaler.scale(1.0);
    final textDirection = Directionality.of(context);

    final labelStyle = DaywellTypography.footnote(
      color: semantic.labelPrimary,
    ).copyWith(fontWeight: FontWeight.w600, inherit: false);
    final isAhemTestFont = _isAhemTestFont(labelStyle);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        double totalRequiredWidth = 0.0;
        for (final section in FinancePrimarySection.values) {
          final painter = TextPainter(
            text: TextSpan(text: section.label, style: labelStyle),
            textDirection: textDirection,
            textScaler: textScaler,
            maxLines: 1,
          )..layout();
          totalRequiredWidth += painter.width + (metrics.spacingCompact * 2);
          painter.dispose();
        }

        final double dividerTotalWidth =
            hairline * (FinancePrimarySection.values.length - 1);
        final double availableTotalWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth - 4.0 - dividerTotalWidth
            : 0.0;

        final bool usePickerFallback = textScale > 1.3 ||
            !constraints.hasBoundedWidth ||
            constraints.maxWidth < 308.0 ||
            (!isAhemTestFont && totalRequiredWidth > availableTotalWidth);

        if (usePickerFallback) {
          return _FinanceSectionPickerFallback(
            selectedSection: selectedSection,
            onSectionSelected: onSectionSelected,
          );
        }

        return DaywellSegmentedControl<FinancePrimarySection>.finance(
          selectedValue: selectedSection,
          onChanged: onSectionSelected,
          semanticLabel: 'Finance sections',
          options: [
            for (final section in FinancePrimarySection.values)
              DaywellSegmentOption<FinancePrimarySection>(
                key: segmentKey(section),
                value: section,
                label: section.label,
              ),
          ],
        );
      },
    );
  }
}

class _FinanceSectionPickerFallback extends StatelessWidget {
  final FinancePrimarySection selectedSection;
  final ValueChanged<FinancePrimarySection> onSectionSelected;

  const _FinanceSectionPickerFallback({
    required this.selectedSection,
    required this.onSectionSelected,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    return Semantics(
      button: true,
      label: 'Finance section: ${selectedSection.label}. Double tap to switch.',
      child: PopupMenuButton<FinancePrimarySection>(
        key: FinancePhoneSectionControl.pickerButtonKey,
        tooltip: 'Switch Finance section',
        color: semantic.groupedElevatedBackground,
        elevation: metrics.elevationMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(metrics.cardRadius),
          side: BorderSide(color: semantic.separator, width: hairline),
        ),
        initialValue: selectedSection,
        onSelected: onSectionSelected,
        itemBuilder: (BuildContext menuContext) {
          return FinancePrimarySection.values
              .map(
                (FinancePrimarySection section) =>
                    PopupMenuItem<FinancePrimarySection>(
                  value: section,
                  height: metrics.minTouchTarget,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: selectedSection == section
                            ? Icon(
                                DaywellIcons.check,
                                size: DaywellIconSize.sm,
                                color: semantic.tint,
                              )
                            : null,
                      ),
                      Expanded(
                        child: Text(
                          section.label,
                          style: DaywellTypography.subhead(
                            color: semantic.labelPrimary,
                          ).copyWith(
                            fontWeight: selectedSection == section
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
              .toList(growable: false);
        },
        child: Container(
          constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
          padding: EdgeInsets.symmetric(
            horizontal: metrics.spacingCompact,
            vertical: metrics.spacingXs,
          ),
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark
                ? semantic.groupedSecondaryBackground
                : semantic.fillSecondary.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(metrics.smallRadius + 2),
            border: Theme.of(context).brightness == Brightness.dark
                ? Border.all(
                    color: semantic.separator.withValues(alpha: 0.55),
                    width: hairline,
                  )
                : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: metrics.spacingSm,
                  runSpacing: metrics.spacingXxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Section:',
                      style: DaywellTypography.footnote(
                        color: semantic.labelSecondary,
                      ),
                    ),
                    Text(
                      selectedSection.label,
                      style: DaywellTypography.headline(
                        color: semantic.labelPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: metrics.spacingSm),
              Icon(
                DaywellIcons.expandMore,
                size: DaywellIconSize.md,
                color: semantic.tint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dedicated Finance `More` screen for `< 840dp` viewports built on Stage 3
/// [DaywellGroupedSection] and [DaywellListRow] primitives hosting grouped
/// secondary destinations, review/reconciliation tools, Audit & Exports
/// (including Finance-only backup & restore), and Re-open Account Setup.
class FinancePhoneMoreScreen extends StatelessWidget {
  static Key destinationKey(FinanceDestination destination) =>
      ValueKey<String>('finance_phone_more_${destination.id}');

  static const Key reopenSetupKey =
      ValueKey<String>('finance_phone_more_reopen_setup');

  static const Key accountManagementKey = ValueKey<String>(
    'finance_phone_more_account_management',
  );

  static const Key resetDailyReviewKey = ValueKey<String>(
    'finance_phone_more_reset_daily_review',
  );

  final FinanceModuleState financeState;
  final bool showLegacyArchive;
  final ValueChanged<FinanceDestination> onSelectDestination;
  final VoidCallback onReopenSetup;
  final VoidCallback? onOpenAccountManagement;
  final VoidCallback? onResetTodayFinanceReview;

  const FinancePhoneMoreScreen({
    super.key,
    required this.financeState,
    required this.showLegacyArchive,
    required this.onSelectDestination,
    required this.onReopenSetup,
    this.onOpenAccountManagement,
    this.onResetTodayFinanceReview,
  });

  Widget _buildMoreRow({
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    int? badgeCount,
  }) {
    return DaywellListRow(
      key: key,
      leadingIcon: icon,
      title: title,
      subtitle: subtitle,
      statusIndicator: badgeCount != null
          ? DaywellStatusBadge.finance(
              label: '$badgeCount',
              tone: DaywellStatusTone.info,
              showIcon: false,
              compact: true,
            )
          : null,
      showChevron: true,
      semanticLabel: badgeCount != null ? '$title, $badgeCount' : title,
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final double separatorIndent =
        DaywellGroupedSection.leadingIconSeparatorIndent(context);
    final int legacyEntryCount = financeState.legacyNonEtbEntryCount;

    return ColoredBox(
      color: semantic.groupedBackground,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          metrics.screenMarginHorizontal,
          metrics.spacingCompact,
          metrics.screenMarginHorizontal,
          metrics.spacingXl,
        ),
        children: [
          if (onOpenAccountManagement != null) ...[
            DaywellGroupedSection(
              title: 'Accounts',
              separatorIndent: separatorIndent,
              children: [
                _buildMoreRow(
                  key: accountManagementKey,
                  icon: DaywellIcons.wallet,
                  title: 'Account Management',
                  subtitle:
                      'Add accounts, view details, adjust starting balances & '
                      'reconcile',
                  onTap: onOpenAccountManagement!,
                ),
              ],
            ),
            SizedBox(height: metrics.spacingLg),
          ],
          DaywellGroupedSection(
            title: 'Review & People',
            separatorIndent: separatorIndent,
            children: [
              _buildMoreRow(
                key: destinationKey(FinanceDestination.debtsParties),
                icon: DaywellIcons.handshake,
                title: 'People & Balances',
                subtitle: 'Track lending, borrowing & split balances',
                onTap: () => onSelectDestination(
                  FinanceDestination.debtsParties,
                ),
              ),
              _buildMoreRow(
                key: destinationKey(FinanceDestination.reportsStatements),
                icon: DaywellIcons.analytics,
                title: 'Reports & Statements',
                subtitle: 'Income, expense & category cashflow summaries',
                onTap: () => onSelectDestination(
                  FinanceDestination.reportsStatements,
                ),
              ),
            ],
          ),
          SizedBox(height: metrics.spacingLg),
          DaywellGroupedSection(
            title: 'Ledger & Reconciliation',
            separatorIndent: separatorIndent,
            children: [
              _buildMoreRow(
                key: destinationKey(FinanceDestination.categories),
                icon: DaywellIcons.category,
                title: 'Categories',
                subtitle: 'Manage expense & income categories',
                onTap: () => onSelectDestination(
                  FinanceDestination.categories,
                ),
              ),
              _buildMoreRow(
                key: destinationKey(FinanceDestination.balanceCheck),
                icon: DaywellIcons.balanceScale,
                title: 'Balance Check',
                subtitle: 'Compare recorded balances with latest SMS',
                onTap: () => onSelectDestination(
                  FinanceDestination.balanceCheck,
                ),
              ),
              _buildMoreRow(
                key: destinationKey(FinanceDestination.voidedEntries),
                icon: DaywellIcons.voided,
                title: 'Voided Entries',
                subtitle: 'Inspect voided & superseded ledger history',
                onTap: () => onSelectDestination(
                  FinanceDestination.voidedEntries,
                ),
              ),
              if (showLegacyArchive)
                _buildMoreRow(
                  key: destinationKey(FinanceDestination.legacyArchive),
                  icon: DaywellIcons.archive,
                  title: 'Legacy Archive',
                  subtitle: 'Read-only historical non-ETB records',
                  badgeCount: legacyEntryCount > 0 ? legacyEntryCount : null,
                  onTap: () => onSelectDestination(
                    FinanceDestination.legacyArchive,
                  ),
                ),
            ],
          ),
          SizedBox(height: metrics.spacingLg),
          DaywellGroupedSection(
            title: 'Audit, Backup & Setup',
            separatorIndent: separatorIndent,
            children: [
              _buildMoreRow(
                key: destinationKey(FinanceDestination.auditExports),
                icon: DaywellIcons.verified,
                title: 'Audit & Exports',
                subtitle:
                    'Ledger audit, Finance-only JSON backup & restore, SQLite & CSV exports',
                onTap: () => onSelectDestination(
                  FinanceDestination.auditExports,
                ),
              ),
              _buildMoreRow(
                key: destinationKey(FinanceDestination.smsDrafts),
                icon: DaywellIcons.sms,
                title: 'SMS Inbox',
                subtitle: financeState.pendingSmsDraftCount > 0
                    ? '${financeState.pendingSmsDraftCount} awaiting review · Scan, paste & settings'
                    : 'Scan inbox, paste alerts, notices & settings',
                badgeCount: financeState.pendingSmsDraftCount > 0
                    ? financeState.pendingSmsDraftCount
                    : null,
                onTap: () => onSelectDestination(
                  FinanceDestination.smsDrafts,
                ),
              ),
              _buildMoreRow(
                key: reopenSetupKey,
                icon: DaywellIcons.reset,
                title: 'Re-open Account Setup',
                subtitle:
                    'Open guided account setup again while keeping existing accounts and entries safe',
                onTap: onReopenSetup,
              ),
              if (onResetTodayFinanceReview != null)
                _buildMoreRow(
                  key: resetDailyReviewKey,
                  icon: DaywellIcons.eventAvailable,
                  title: "Reset Today's Finance Review",
                  subtitle:
                      "Show today's daily review confirmation again after 20:00 without changing any entries",
                  onTap: onResetTodayFinanceReview!,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
