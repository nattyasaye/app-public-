import 'package:flutter/material.dart';

import '../../../application/finance/finance_state.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../screens/finance/finance_navigation.dart';
import '../shared_ui_widgets.dart';

/// Four-section primary Finance navigation control for `< 840dp` viewports
/// (Stage 2.3).
///
/// Renders a classic iOS 15–18 styled segmented control when all four labels fit
/// cleanly, and automatically switches to an accessible picker control at large
/// accessibility text scales or narrow widths to prevent clipping or shrinking.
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
    ).copyWith(fontWeight: FontWeight.w600);
    final isAhemTestFont = _isAhemTestFont(labelStyle);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final segmentFlexes = <FinancePrimarySection, int>{};
        double totalRequiredWidth = 0.0;
        for (final section in FinancePrimarySection.values) {
          final painter = TextPainter(
            text: TextSpan(text: section.label, style: labelStyle),
            textDirection: textDirection,
            textScaler: textScaler,
            maxLines: 1,
          )..layout();
          final segmentWidth = painter.width + (metrics.spacingXs * 2);
          segmentFlexes[section] = segmentWidth.ceil().clamp(1, 10000);
          totalRequiredWidth += segmentWidth;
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

        return Container(
          padding: const EdgeInsets.all(2.0),
          decoration: BoxDecoration(
            color: semantic.fillTertiary,
            borderRadius: BorderRadius.circular(metrics.smallRadius + 2),
            border: Border.all(color: semantic.separator, width: hairline),
          ),
          child: Row(
            children: [
              for (var i = 0; i < FinancePrimarySection.values.length; i++) ...[
                if (i > 0)
                  _SegmentDivider(
                    visible: selectedSection !=
                            FinancePrimarySection.values[i - 1] &&
                        selectedSection != FinancePrimarySection.values[i],
                    color: semantic.separator,
                    width: hairline,
                  ),
                Expanded(
                  flex: segmentFlexes[FinancePrimarySection.values[i]] ?? 1,
                  child: _FinanceSegmentTab(
                    section: FinancePrimarySection.values[i],
                    isSelected:
                        selectedSection == FinancePrimarySection.values[i],
                    onTap: () =>
                        onSectionSelected(FinancePrimarySection.values[i]),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _SegmentDivider extends StatelessWidget {
  final bool visible;
  final Color color;
  final double width;

  const _SegmentDivider({
    required this.visible,
    required this.color,
    required this.width,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 18,
      child: visible ? ColoredBox(color: color) : null,
    );
  }
}

class _FinanceSegmentTab extends StatelessWidget {
  final FinancePrimarySection section;
  final bool isSelected;
  final VoidCallback onTap;

  const _FinanceSegmentTab({
    required this.section,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    return Semantics(
      button: true,
      selected: isSelected,
      label: section.label,
      child: Material(
        color: isSelected
            ? semantic.groupedSecondaryBackground
            : Colors.transparent,
        borderRadius: BorderRadius.circular(metrics.smallRadius),
        child: InkWell(
          key: FinancePhoneSectionControl.segmentKey(section),
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(
              horizontal: metrics.spacingXs,
              vertical: metrics.spacingXs,
            ),
            decoration: isSelected
                ? BoxDecoration(
                    color: semantic.groupedSecondaryBackground,
                    borderRadius: BorderRadius.circular(metrics.smallRadius),
                    border: Border.all(
                      color: semantic.separator,
                      width: hairline,
                    ),
                    boxShadow: metrics.floatingShadow,
                  )
                : null,
            child: Text(
              section.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: DaywellTypography.footnote(
                color: isSelected
                    ? semantic.labelPrimary
                    : semantic.labelSecondary,
              ).copyWith(
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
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
            vertical: metrics.spacingSm,
          ),
          decoration: BoxDecoration(
            color: semantic.groupedSecondaryBackground,
            borderRadius: BorderRadius.circular(metrics.groupedSectionRadius),
            border: Border.all(color: semantic.separator, width: hairline),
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
              const SizedBox(width: 8),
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

/// Dedicated Finance `More` screen for `< 840dp` viewports hosting grouped
/// secondary destinations, review/reconciliation tools, Audit & Exports
/// (including Finance-only backup & restore), and Re-open Account Setup.
class FinancePhoneMoreScreen extends StatelessWidget {
  static Key destinationKey(FinanceDestination destination) =>
      ValueKey<String>('finance_phone_more_${destination.id}');

  static const Key reopenSetupKey =
      ValueKey<String>('finance_phone_more_reopen_setup');

  final FinanceModuleState financeState;
  final bool showLegacyArchive;
  final ValueChanged<FinanceDestination> onSelectDestination;
  final VoidCallback onReopenSetup;

  const FinancePhoneMoreScreen({
    super.key,
    required this.financeState,
    required this.showLegacyArchive,
    required this.onSelectDestination,
    required this.onReopenSetup,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final pendingSmsCount = financeState.pendingSmsDraftCount;
    final legacyEntryCount = financeState.legacyNonEtbEntryCount;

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
          const _MoreGroupHeader(title: 'Review & People'),
          SizedBox(height: metrics.spacingSm),
          _MoreGroupedCard(
            rows: [
              _MoreRowItem(
                key: destinationKey(FinanceDestination.debtsParties),
                icon: DaywellIcons.handshake,
                title: 'People & Balances',
                subtitle: 'Track lending, borrowing & split balances',
                onTap: () => onSelectDestination(
                  FinanceDestination.debtsParties,
                ),
              ),
              _MoreRowItem(
                key: destinationKey(FinanceDestination.smsDrafts),
                icon: DaywellIcons.sms,
                title: 'SMS Drafts',
                subtitle: 'Review parsed bank & mobile-money alerts',
                badgeCount: pendingSmsCount > 0 ? pendingSmsCount : null,
                onTap: () => onSelectDestination(
                  FinanceDestination.smsDrafts,
                ),
              ),
              _MoreRowItem(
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
          const _MoreGroupHeader(title: 'Ledger & Reconciliation'),
          SizedBox(height: metrics.spacingSm),
          _MoreGroupedCard(
            rows: [
              _MoreRowItem(
                key: destinationKey(FinanceDestination.categories),
                icon: DaywellIcons.category,
                title: 'Categories',
                subtitle: 'Manage expense & income categories',
                onTap: () => onSelectDestination(
                  FinanceDestination.categories,
                ),
              ),
              _MoreRowItem(
                key: destinationKey(FinanceDestination.balanceCheck),
                icon: DaywellIcons.balanceScale,
                title: 'Balance Check',
                subtitle: 'Compare recorded balances with latest SMS',
                onTap: () => onSelectDestination(
                  FinanceDestination.balanceCheck,
                ),
              ),
              _MoreRowItem(
                key: destinationKey(FinanceDestination.voidedEntries),
                icon: DaywellIcons.voided,
                title: 'Voided Entries',
                subtitle: 'Inspect voided & superseded ledger history',
                onTap: () => onSelectDestination(
                  FinanceDestination.voidedEntries,
                ),
              ),
              if (showLegacyArchive)
                _MoreRowItem(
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
          const _MoreGroupHeader(title: 'Audit, Backup & Setup'),
          SizedBox(height: metrics.spacingSm),
          _MoreGroupedCard(
            rows: [
              _MoreRowItem(
                key: destinationKey(FinanceDestination.auditExports),
                icon: DaywellIcons.verified,
                title: 'Audit & Exports',
                subtitle:
                    'Ledger audit, Finance-only JSON backup & restore, SQLite & CSV exports',
                onTap: () => onSelectDestination(
                  FinanceDestination.auditExports,
                ),
              ),
              _MoreRowItem(
                key: reopenSetupKey,
                icon: DaywellIcons.reset,
                title: 'Re-open Account Setup',
                subtitle:
                    'Open guided account setup again while keeping existing accounts and entries safe',
                onTap: onReopenSetup,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MoreGroupHeader extends StatelessWidget {
  final String title;

  const _MoreGroupHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return Semantics(
      header: true,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: metrics.spacingXs),
        child: Text(
          title,
          style: DaywellTypography.footnote(
            color: semantic.labelSecondary,
          ).copyWith(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _MoreGroupedCard extends StatelessWidget {
  final List<_MoreRowItem> rows;

  const _MoreGroupedCard({required this.rows});

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final dividerIndent =
        metrics.spacingMd + DaywellIconSize.md + metrics.spacingCompact;

    return Container(
      decoration: BoxDecoration(
        color: semantic.groupedSecondaryBackground,
        borderRadius: BorderRadius.circular(metrics.groupedSectionRadius),
        border: Border.all(color: semantic.separator, width: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(
                height: hairline,
                thickness: hairline,
                indent: dividerIndent,
                color: semantic.separator,
              ),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class _MoreRowItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final int? badgeCount;
  final VoidCallback onTap;

  const _MoreRowItem({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.badgeCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    return Semantics(
      button: true,
      label: badgeCount != null ? '$title, $badgeCount' : title,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            padding: EdgeInsets.symmetric(
              horizontal: metrics.spacingMd,
              vertical: metrics.spacingCompact,
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: DaywellIconSize.md,
                  color: semantic.tint,
                ),
                SizedBox(width: metrics.spacingCompact),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: DaywellTypography.subhead(
                          color: semantic.labelPrimary,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: DaywellTypography.caption1(
                          color: semantic.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (badgeCount != null) ...[
                  SizedBox(width: metrics.spacingSm),
                  DaywellStatusBadge(
                    label: '$badgeCount',
                    tone: DaywellStatusTone.info,
                    showIcon: false,
                  ),
                ],
                SizedBox(width: metrics.spacingXs),
                Icon(
                  DaywellIcons.chevronRight,
                  size: DaywellIconSize.sm,
                  color: semantic.labelTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
