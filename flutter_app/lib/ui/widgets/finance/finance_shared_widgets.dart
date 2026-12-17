import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../shared_ui_widgets.dart';
import 'finance_modal_theme.dart';

/// Shared Finance UI visual primitives enforcing consistent hierarchy,
/// tabular numeric formatting, restrained surfaces, and progressive disclosure
/// across all Finance destinations using canonical Daywell tokens only.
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
    return showFinanceDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final semantic = dialogCtx.daywellColors;
        final textTheme = Theme.of(dialogCtx).textTheme;
        return AlertDialog(
          title: Text(
            title,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          content: Text(
            message,
            style: textTheme.bodyMedium?.copyWith(
              color: semantic.textSecondary,
            ),
          ),
          actions: [
            DaywellButton(
              label: 'Got it',
              variant: DaywellButtonVariant.text,
              size: DaywellButtonSize.compact,
              onPressed: () => Navigator.of(dialogCtx).pop(),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    return DaywellIconButton(
      icon: Icons.info_outline_rounded,
      tooltip: tooltip ?? 'About $title',
      semanticLabel: tooltip ?? 'More info about $title',
      iconSize: DaywellIconSize.sm,
      foregroundColor: semantic.textMuted,
      onPressed: () => _showInfoDialog(context),
    );
  }
}

/// Consistent Finance tabular numeric amount display.
class FinanceAmountText extends StatelessWidget {
  final String text;
  final Color? color;
  final bool isHero;
  final bool isProminent;
  final bool isMuted;
  final bool strikethrough;
  final TextAlign? textAlign;

  const FinanceAmountText({
    super.key,
    required this.text,
    this.color,
    this.isHero = false,
    this.isProminent = false,
    this.isMuted = false,
    this.strikethrough = false,
    this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final baseStyle = isHero
        ? DaywellTypography.numericHero(
            color: color ?? semantic.textPrimary,
          )
        : (isProminent ? textTheme.titleMedium : textTheme.bodyMedium)
            ?.copyWith(
            fontWeight: isProminent ? FontWeight.w700 : FontWeight.w600,
            color: color ??
                (isMuted ? semantic.textSecondary : semantic.textPrimary),
            fontFeatures: const [FontFeature.tabularFigures()],
            decoration: strikethrough ? TextDecoration.lineThrough : null,
          );

    return Text(
      text,
      textAlign: textAlign,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: baseStyle,
    );
  }
}

/// Crisp key/value row with tabular alignment for breakdowns, previews, and audits.
class FinanceMetricRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool emphasize;
  final EdgeInsetsGeometry padding;

  const FinanceMetricRow({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.emphasize = false,
    this.padding = const EdgeInsets.symmetric(vertical: 3),
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: padding,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(
                right: SharedDesignTokens.spacingSm,
              ),
              child: Text(
                label,
                style: (emphasize ? textTheme.bodyMedium : textTheme.bodySmall)
                    ?.copyWith(
                  fontWeight: emphasize ? FontWeight.w600 : FontWeight.normal,
                  color:
                      emphasize ? semantic.textPrimary : semantic.textSecondary,
                ),
              ),
            ),
          ),
          Flexible(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: (emphasize ? textTheme.bodyMedium : textTheme.bodySmall)
                  ?.copyWith(
                fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: valueColor ?? semantic.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact two-item or three-item summary stat cell for calm top summary strips.
class FinanceStatCell extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const FinanceStatCell({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(color: semantic.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: valueColor ?? semantic.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// Clean section heading row with optional count, contextual info trigger, and
/// trailing widget/action.
class FinanceSectionBar extends StatelessWidget {
  final String title;
  final int? count;
  final Widget? trailing;
  final String? infoTitle;
  final String? infoMessage;

  const FinanceSectionBar({
    super.key,
    required this.title,
    this.count,
    this.trailing,
    this.infoTitle,
    this.infoMessage,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final useWrap = textScale > 1.3 && trailing != null;

    final headerRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Semantics(
            header: true,
            child: Text(
              title,
              maxLines: useWrap ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: SharedDesignTokens.spacingSm),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: SharedDesignTokens.spacingSm,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            ),
            child: Text(
              '$count',
              style: DaywellTypography.caption(
                color: colorScheme.onPrimaryContainer,
              ).copyWith(fontWeight: FontWeight.w700),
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

    if (useWrap) {
      return Wrap(
        spacing: SharedDesignTokens.spacingSm,
        runSpacing: SharedDesignTokens.spacingXs,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          headerRow,
          trailing!,
        ],
      );
    }

    return Row(
      children: [
        Expanded(child: headerRow),
        if (trailing != null) ...[
          const SizedBox(width: SharedDesignTokens.spacingSm),
          trailing!,
        ],
      ],
    );
  }
}

/// Hairline collapsible card for secondary Finance sections (legacy archives,
/// double-entry postings, CSV tables) avoiding permanent visual noise.
class FinanceCollapsibleCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? badge;
  final bool isExpanded;
  final VoidCallback onToggle;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const FinanceCollapsibleCard({
    super.key,
    required this.title,
    this.subtitle,
    this.badge,
    required this.isExpanded,
    required this.onToggle,
    required this.child,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;

    return DaywellCard(
      borderColor: semantic.divider,
      padding:
          padding ?? const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            button: true,
            expanded: isExpanded,
            onTapHint: isExpanded ? 'Collapse section' : 'Expand section',
            child: InkWell(
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: SharedDesignTokens.spacingXs,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: SharedDesignTokens.spacingXs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  title,
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (badge != null) badge!,
                              ],
                            ),
                            if (subtitle != null && subtitle!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                subtitle!,
                                style: textTheme.bodySmall?.copyWith(
                                  color: semantic.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: SharedDesignTokens.spacingSm),
                      ExcludeSemantics(
                        child: Icon(
                          isExpanded ? Icons.expand_less : Icons.expand_more,
                          color: semantic.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (isExpanded) ...[
            Divider(color: semantic.divider),
            child,
          ],
        ],
      ),
    );
  }
}

/// Standardized 48dp overflow menu button replacing multi-button rows.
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
    this.icon = Icons.more_horiz_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    return PopupMenuButton<T>(
      tooltip: tooltip,
      icon: Icon(
        icon,
        size: DaywellIconSize.md,
        color: semantic.textSecondary,
      ),
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      onSelected: onSelected,
      itemBuilder: itemBuilder,
    );
  }
}
