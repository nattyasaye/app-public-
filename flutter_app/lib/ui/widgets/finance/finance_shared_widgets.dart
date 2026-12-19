import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import '../shared_ui_widgets.dart';

/// Semantic financial display roles for amounts and summary readouts without
/// altering calculation logic or non-Finance styling.
enum FinanceAmountTone {
  neutral,
  income,
  expense,
  transfer,
  muted,
}

Color _resolveFinanceAmountColor(
  DaywellSemanticColors semantic, {
  required FinanceAmountTone tone,
  Color? override,
  bool isMuted = false,
}) {
  if (override != null) {
    return override;
  }
  if (isMuted || tone == FinanceAmountTone.muted) {
    return semantic.labelSecondary;
  }
  return switch (tone) {
    FinanceAmountTone.income => semantic.income,
    FinanceAmountTone.expense => semantic.expense,
    FinanceAmountTone.transfer => semantic.transfer,
    FinanceAmountTone.muted => semantic.labelSecondary,
    FinanceAmountTone.neutral => semantic.labelPrimary,
  };
}

/// Contextual Finance help button delegating to Stage 3.6
/// [DaywellMessageDialog.showFinanceInfo] with a `>=48dp` touch target.
class FinanceInfoButton extends StatelessWidget {
  final String title;
  final String message;
  final String? tooltip;

  const FinanceInfoButton({
    super.key,
    required this.title,
    required this.message,
    this.tooltip,
  });

  Future<void> _showInfoDialog(BuildContext context) {
    return DaywellMessageDialog.showFinanceInfo(
      context,
      title: title,
      message: message,
    );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    return DaywellIconButton(
      icon: DaywellIcons.infoRounded,
      tooltip: tooltip ?? 'About $title',
      semanticLabel: tooltip ?? 'More info about $title',
      iconSize: DaywellIconSize.sm,
      foregroundColor: semantic.labelTertiary,
      onPressed: () => _showInfoDialog(context),
    );
  }
}

/// Consistent Finance tabular numeric amount display enforcing
/// [FontFeature.tabularFigures] across hero, prominent, and standard figures.
class FinanceAmountText extends StatelessWidget {
  final String text;
  final Color? color;
  final FinanceAmountTone tone;
  final bool isHero;
  final bool isSectionTotal;
  final bool isProminent;
  final bool isMuted;
  final bool strikethrough;
  final TextAlign? textAlign;
  final int maxLines;

  const FinanceAmountText({
    super.key,
    required this.text,
    this.color,
    this.tone = FinanceAmountTone.neutral,
    this.isHero = false,
    this.isSectionTotal = false,
    this.isProminent = false,
    this.isMuted = false,
    this.strikethrough = false,
    this.textAlign,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final Color resolvedColor = _resolveFinanceAmountColor(
      semantic,
      tone: tone,
      override: color,
      isMuted: isMuted,
    );
    final TextDecoration? decoration =
        strikethrough ? TextDecoration.lineThrough : null;

    final bool useProminentScale = isSectionTotal || isProminent;
    final TextStyle baseStyle = isHero
        ? DaywellTypography.withTabularFigures(
            DaywellTypography.numericHero(color: resolvedColor),
          ).copyWith(decoration: decoration)
        : DaywellTypography.withTabularFigures(
            useProminentScale
                ? DaywellTypography.headline(color: resolvedColor)
                : DaywellTypography.subhead(color: resolvedColor),
          ).copyWith(
            fontWeight: useProminentScale ? FontWeight.w600 : FontWeight.w500,
            decoration: decoration,
          );

    return Text(
      text,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: baseStyle,
    );
  }
}

/// Crisp key/value row with right-aligned tabular numeric formatting for
/// breakdowns, previews, and audits, stacking cleanly on narrow/scaled widths.
class FinanceMetricRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final FinanceAmountTone valueTone;
  final IconData? leadingIcon;
  final Color? leadingIconColor;
  final bool emphasize;
  final bool showDivider;
  final EdgeInsetsGeometry padding;

  const FinanceMetricRow({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.valueTone = FinanceAmountTone.neutral,
    this.leadingIcon,
    this.leadingIconColor,
    this.emphasize = false,
    this.showDivider = false,
    this.padding = const EdgeInsets.symmetric(vertical: 3),
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final double textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final Color resolvedValueColor = _resolveFinanceAmountColor(
      semantic,
      tone: valueTone,
      override: valueColor,
    );

    final TextStyle labelStyle = (emphasize
            ? DaywellTypography.subhead(color: semantic.labelPrimary)
            : DaywellTypography.footnote(color: semantic.labelSecondary))
        .copyWith(fontWeight: emphasize ? FontWeight.w600 : FontWeight.w400);

    final TextStyle valueStyle = DaywellTypography.withTabularFigures(
      emphasize
          ? DaywellTypography.subhead(color: resolvedValueColor)
          : DaywellTypography.footnote(color: resolvedValueColor),
    ).copyWith(fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600);

    final Widget labelContent = leadingIcon != null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                leadingIcon,
                size: DaywellIconSize.xs,
                color: leadingIconColor ?? semantic.labelSecondary,
              ),
              SizedBox(width: metrics.spacingXs),
              Flexible(child: Text(label, style: labelStyle)),
            ],
          )
        : Text(label, style: labelStyle);

    final Widget rowContent = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        if (!constraints.hasBoundedWidth) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(right: metrics.spacingSm),
                child: labelContent,
              ),
              Text(value, textAlign: TextAlign.end, style: valueStyle),
            ],
          );
        }

        final bool stackVertically =
            constraints.maxWidth < 240.0 || textScale >= 1.6;
        if (stackVertically) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              labelContent,
              SizedBox(height: metrics.spacingXxs),
              Text(
                value,
                textAlign: TextAlign.start,
                style: valueStyle,
              ),
            ],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              flex: 2,
              child: Padding(
                padding: EdgeInsets.only(right: metrics.spacingSm),
                child: labelContent,
              ),
            ),
            Flexible(
              flex: 3,
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: valueStyle,
              ),
            ),
          ],
        );
      },
    );

    if (!showDivider) {
      return Padding(padding: padding, child: rowContent);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: padding, child: rowContent),
        Divider(
          height: hairline,
          thickness: hairline,
          color: semantic.separator,
        ),
      ],
    );
  }
}

/// Compact summary stat cell for calm top summary strips with tabular figures,
/// optional icon, optional supporting figure, and optional status indicator.
class FinanceStatCell extends StatelessWidget {
  final String label;
  final String value;
  final String? supportingText;
  final IconData? icon;
  final Widget? statusBadge;
  final Color? valueColor;
  final FinanceAmountTone tone;
  final CrossAxisAlignment crossAxisAlignment;

  const FinanceStatCell({
    super.key,
    required this.label,
    required this.value,
    this.supportingText,
    this.icon,
    this.statusBadge,
    this.valueColor,
    this.tone = FinanceAmountTone.neutral,
    this.crossAxisAlignment = CrossAxisAlignment.start,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final Color resolvedValueColor = _resolveFinanceAmountColor(
      semantic,
      tone: tone,
      override: valueColor,
    );
    final TextAlign textAlign = crossAxisAlignment == CrossAxisAlignment.end
        ? TextAlign.end
        : TextAlign.start;

    return Column(
      crossAxisAlignment: crossAxisAlignment,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: DaywellIconSize.xs,
                color: semantic.labelSecondary,
              ),
              SizedBox(width: metrics.spacingXs),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: textAlign,
                style: DaywellTypography.caption1(
                  color: semantic.labelSecondary,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: metrics.spacingXxs),
        Text(
          value,
          textAlign: textAlign,
          style: DaywellTypography.withTabularFigures(
            DaywellTypography.headline(color: resolvedValueColor),
          ).copyWith(fontWeight: FontWeight.w700),
        ),
        if (supportingText != null && supportingText!.trim().isNotEmpty) ...[
          SizedBox(height: metrics.spacingXxs),
          Text(
            supportingText!,
            textAlign: textAlign,
            style: DaywellTypography.caption2(color: semantic.labelTertiary),
          ),
        ],
        if (statusBadge != null) ...[
          SizedBox(height: metrics.spacingXs),
          statusBadge!,
        ],
      ],
    );
  }
}

/// Hairline inset summary tile pairing [DaywellCard] with [FinanceStatCell] for
/// consistent Finance summary grids and overview callouts.
class FinanceSummaryTile extends StatelessWidget {
  final String label;
  final String value;
  final String? supportingText;
  final IconData? icon;
  final Widget? statusBadge;
  final Color? valueColor;
  final FinanceAmountTone tone;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final EdgeInsetsGeometry? padding;

  const FinanceSummaryTile({
    super.key,
    required this.label,
    required this.value,
    this.supportingText,
    this.icon,
    this.statusBadge,
    this.valueColor,
    this.tone = FinanceAmountTone.neutral,
    this.onTap,
    this.semanticLabel,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    return DaywellCard(
      color: semantic.groupedSecondaryBackground,
      borderColor: semantic.separator,
      borderWidth: hairline,
      borderRadius: metrics.groupedSectionRadius,
      elevation: metrics.elevationNone,
      onTap: onTap,
      semanticLabel: semanticLabel ?? '$label: $value',
      padding: padding ?? EdgeInsets.all(metrics.spacingCompact),
      child: FinanceStatCell(
        label: label,
        value: value,
        supportingText: supportingText,
        icon: icon,
        statusBadge: statusBadge,
        valueColor: valueColor,
        tone: tone,
      ),
    );
  }
}

/// Clean section heading row with optional count badge, subtitle, contextual
/// info trigger, and trailing widget/action.
class FinanceSectionBar extends StatelessWidget {
  final String title;
  final String? subtitle;
  final int? count;
  final Widget? trailing;
  final String? infoTitle;
  final String? infoMessage;
  final bool prominent;

  const FinanceSectionBar({
    super.key,
    required this.title,
    this.subtitle,
    this.count,
    this.trailing,
    this.infoTitle,
    this.infoMessage,
    this.prominent = false,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final bool hasSubtitle = subtitle != null && subtitle!.trim().isNotEmpty;

    Widget buildHeaderCluster({required bool bounded, required bool wrap}) {
      final Widget titleText = Semantics(
        header: true,
        child: Text(
          title,
          maxLines: wrap ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: prominent
              ? DaywellTypography.headline(
                  color: semantic.labelPrimary,
                ).copyWith(fontWeight: FontWeight.w600)
              : DaywellTypography.footnote(
                  color: semantic.labelSecondary,
                ).copyWith(fontWeight: FontWeight.w500),
        ),
      );

      final Widget titleRow = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          bounded ? Flexible(child: titleText) : titleText,
          if (count != null) ...[
            SizedBox(width: metrics.spacingXs),
            Semantics(
              label: '$count items',
              excludeSemantics: true,
              child: Text(
                '· $count',
                style: DaywellTypography.withTabularFigures(
                  DaywellTypography.footnote(color: semantic.labelTertiary),
                ).copyWith(fontWeight: FontWeight.w500),
              ),
            ),
          ],
          if (infoTitle != null && infoMessage != null)
            FinanceInfoButton(
              title: infoTitle!,
              message: infoMessage!,
            ),
        ],
      );

      if (!hasSubtitle) {
        return titleRow;
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          titleRow,
          SizedBox(height: metrics.spacingXxs),
          Text(
            subtitle!,
            style: DaywellTypography.footnote(color: semantic.labelSecondary),
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool isBounded = constraints.hasBoundedWidth;
        if (!isBounded) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              buildHeaderCluster(bounded: false, wrap: false),
              if (trailing != null) ...[
                SizedBox(width: metrics.spacingSm),
                trailing!,
              ],
            ],
          );
        }

        final bool hasInfoButton = infoTitle != null && infoMessage != null;
        final double wrapThreshold = hasInfoButton ? 360.0 : 320.0;
        final bool useWrap = trailing != null &&
            (textScale > 1.3 || constraints.maxWidth < wrapThreshold);

        if (useWrap) {
          return Wrap(
            spacing: metrics.spacingSm,
            runSpacing: metrics.spacingXs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              buildHeaderCluster(bounded: true, wrap: true),
              trailing!,
            ],
          );
        }

        final double minHeaderWidth = hasInfoButton ? 96.0 : 48.0;
        final double maxTrailingWidth =
            (constraints.maxWidth - minHeaderWidth - metrics.spacingSm)
                .clamp(0.0, constraints.maxWidth);

        return Row(
          children: [
            Expanded(child: buildHeaderCluster(bounded: true, wrap: false)),
            if (trailing != null) ...[
              SizedBox(width: metrics.spacingSm),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxTrailingWidth),
                child: trailing!,
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Hairline collapsible card for secondary Finance sections (legacy archives,
/// double-entry postings, CSV tables) built on Stage 3 [DaywellCard] and
/// DPR-aware [DaywellHairline] separators.
class FinanceCollapsibleCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? leadingIcon;
  final Color? leadingIconColor;
  final Widget? badge;
  final bool isExpanded;
  final VoidCallback onToggle;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const FinanceCollapsibleCard({
    super.key,
    required this.title,
    this.subtitle,
    this.leadingIcon,
    this.leadingIconColor,
    this.badge,
    required this.isExpanded,
    required this.onToggle,
    required this.child,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    return DaywellCard.finance(
      padding: padding ??
          EdgeInsets.symmetric(
            horizontal: metrics.spacingCompact,
            vertical: metrics.spacingXxs,
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            button: true,
            expanded: isExpanded,
            onTapHint: isExpanded ? 'Collapse section' : 'Expand section',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(metrics.smallRadius),
                onTap: onToggle,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: metrics.minTouchTarget,
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: metrics.spacingXs),
                    child: Row(
                      children: [
                        if (leadingIcon != null) ...[
                          Icon(
                            leadingIcon,
                            size: DaywellIconSize.compact,
                            color: leadingIconColor ?? semantic.labelSecondary,
                          ),
                          SizedBox(width: metrics.spacingCompact),
                        ],
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: metrics.spacingXs,
                                runSpacing: metrics.spacingXxs,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    title,
                                    style: DaywellTypography.subhead(
                                      color: semantic.labelPrimary,
                                    ).copyWith(fontWeight: FontWeight.w500),
                                  ),
                                  if (badge != null) badge!,
                                ],
                              ),
                              if (subtitle != null && subtitle!.isNotEmpty) ...[
                                SizedBox(height: metrics.spacingXxs),
                                Text(
                                  subtitle!,
                                  style: DaywellTypography.footnote(
                                    color: semantic.labelSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        SizedBox(width: metrics.spacingSm),
                        ExcludeSemantics(
                          child: Icon(
                            isExpanded
                                ? DaywellIcons.expandLess
                                : DaywellIcons.expandMore,
                            color: semantic.labelTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (isExpanded) ...[
            Divider(
              height: hairline,
              thickness: hairline,
              color: semantic.separator.withValues(alpha: 0.65),
            ),
            SizedBox(height: metrics.spacingSm),
            child,
            SizedBox(height: metrics.spacingSm),
          ],
        ],
      ),
    );
  }
}

/// Standardized 48dp overflow menu button replacing multi-button rows, themed
/// with Stage 3.6 Finance popup surface and hairline border styling.
class FinanceOverflowMenuButton<T> extends StatelessWidget {
  final String tooltip;
  final ValueChanged<T> onSelected;
  final PopupMenuItemBuilder<T> itemBuilder;
  final IconData icon;

  const FinanceOverflowMenuButton({
    super.key,
    required this.tooltip,
    required this.onSelected,
    required this.itemBuilder,
    this.icon = DaywellIcons.moreActions,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    return PopupMenuButton<T>(
      tooltip: tooltip,
      color: semantic.groupedElevatedBackground,
      elevation: metrics.elevationMedium,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.cardRadius),
        side: BorderSide(color: semantic.separator, width: hairline),
      ),
      icon: Icon(
        icon,
        size: DaywellIconSize.md,
        color: semantic.labelSecondary,
      ),
      constraints: BoxConstraints(
        minWidth: metrics.minTouchTarget,
        minHeight: metrics.minTouchTarget,
      ),
      onSelected: onSelected,
      itemBuilder: itemBuilder,
    );
  }
}
