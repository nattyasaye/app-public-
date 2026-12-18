import 'package:flutter/material.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';

/// Section header displaying uniform title typography, optional subtitle,
/// optional count badge, and optional trailing navigation action or widget.
class DaywellSectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final int? count;
  final String? actionLabel;
  final VoidCallback? onActionPressed;
  final Key? actionKey;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  const DaywellSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.count,
    this.actionLabel,
    this.onActionPressed,
    this.actionKey,
    this.trailing,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final semantic = context.daywellColors;

    final hasSubtitle = subtitle != null && subtitle!.trim().isNotEmpty;
    final hasAction = actionLabel != null &&
        actionLabel!.trim().isNotEmpty &&
        onActionPressed != null;

    Widget buildTitleCluster({required bool isBounded}) {
      final titleText = Semantics(
        header: true,
        child: Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
      );

      final titleRow = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          isBounded ? Flexible(child: titleText) : titleText,
          if (count != null) ...[
            const SizedBox(width: SharedDesignTokens.spacingSm),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: SharedDesignTokens.spacingSm,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(
                  SharedDesignTokens.radiusSm,
                ),
              ),
              child: Text(
                '$count',
                style: DaywellTypography.caption(
                  color: colorScheme.onPrimaryContainer,
                ).copyWith(fontWeight: FontWeight.bold),
              ),
            ),
          ],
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
          const SizedBox(height: SharedDesignTokens.spacingXxs),
          Text(
            subtitle!,
            style: textTheme.bodySmall?.copyWith(
              color: semantic.textSecondary,
            ),
          ),
        ],
      );
    }

    final Widget? actionButton = hasAction
        ? DaywellButton(
            key: actionKey,
            label: actionLabel!,
            onPressed: onActionPressed,
            variant: DaywellButtonVariant.text,
            size: DaywellButtonSize.compact,
          )
        : null;

    final Widget? trailingWidget;
    if (actionButton != null && trailing != null) {
      trailingWidget = Wrap(
        spacing: SharedDesignTokens.spacingXs,
        runSpacing: SharedDesignTokens.spacingXs,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.end,
        children: [actionButton, trailing!],
      );
    } else {
      trailingWidget = trailing ?? actionButton;
    }

    Widget content = LayoutBuilder(
      builder: (context, constraints) {
        final isBounded = constraints.hasBoundedWidth;
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final shouldStack = isBounded &&
            trailingWidget != null &&
            (constraints.maxWidth < 260 ||
                (constraints.maxWidth < 360 && textScale >= 1.6));

        if (!isBounded) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              buildTitleCluster(isBounded: false),
              if (trailingWidget != null) ...[
                const SizedBox(width: SharedDesignTokens.spacingSm),
                trailingWidget,
              ],
            ],
          );
        }

        if (shouldStack && trailingWidget != null) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              buildTitleCluster(isBounded: true),
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: trailingWidget,
              ),
            ],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: buildTitleCluster(isBounded: true)),
            if (trailingWidget != null) ...[
              const SizedBox(width: SharedDesignTokens.spacingSm),
              ConstrainedBox(
                constraints:
                    BoxConstraints(maxWidth: constraints.maxWidth * 0.45),
                child: trailingWidget,
              ),
            ],
          ],
        );
      },
    );

    if (padding != null) {
      content = Padding(padding: padding!, child: content);
    }

    return content;
  }
}
