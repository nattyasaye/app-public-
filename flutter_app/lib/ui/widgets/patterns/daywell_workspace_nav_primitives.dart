import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../constants/daywell_icon_size.dart';

/// Uppercase section header used inside Daywell workspace navigation panels.
class DaywellWorkspaceNavSectionHeader extends StatelessWidget {
  final String label;
  final Color color;
  final Widget? trailing;

  const DaywellWorkspaceNavSectionHeader({
    super.key,
    required this.label,
    required this.color,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    if (trailing == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          SharedDesignTokens.spacingSm,
          SharedDesignTokens.spacingXs,
          SharedDesignTokens.spacingSm,
          0,
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DaywellTypography.caption(color: color).copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SharedDesignTokens.spacingSm,
        0,
        0,
        0,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DaywellTypography.caption(color: color).copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
              ),
            ),
          ),
          trailing!,
        ],
      ),
    );
  }
}

/// Top-level navigation destination row used inside Daywell workspace
/// navigation panels.
class DaywellWorkspaceNavRow extends StatelessWidget {
  static const double minRowHeight = 48.0;

  final Key itemKey;
  final String label;
  final IconData icon;
  final int count;
  final bool isSelected;
  final ColorScheme colorScheme;
  final DaywellSemanticColors semantic;
  final TextTheme textTheme;
  final VoidCallback onTap;

  const DaywellWorkspaceNavRow({
    super.key,
    required this.itemKey,
    required this.label,
    required this.icon,
    required this.count,
    required this.isSelected,
    required this.colorScheme,
    required this.semantic,
    required this.textTheme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(SharedDesignTokens.radiusSm);
    final bgColor = isSelected
        ? colorScheme.primaryContainer.withValues(alpha: 0.78)
        : semantic.surfaceSubtle;
    final iconColor = isSelected ? colorScheme.primary : semantic.textSecondary;
    final textColor =
        isSelected ? colorScheme.onPrimaryContainer : semantic.textPrimary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 2.0),
      child: Semantics(
        container: true,
        button: true,
        selected: isSelected,
        label: count > 0 ? '$label, $count' : label,
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: bgColor,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: isSelected
                ? BorderSide(color: colorScheme.primary.withValues(alpha: 0.35))
                : BorderSide.none,
          ),
          child: InkWell(
            key: itemKey,
            borderRadius: radius,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: minRowHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  SharedDesignTokens.spacingXs,
                  SharedDesignTokens.spacingXs,
                  SharedDesignTokens.spacingSm,
                  SharedDesignTokens.spacingXs,
                ),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 3.0,
                      height: isSelected ? 20.0 : 0.0,
                      margin: const EdgeInsets.only(
                        right: SharedDesignTokens.spacingSm,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        borderRadius: BorderRadius.circular(
                          SharedDesignTokens.radiusFull,
                        ),
                      ),
                    ),
                    Icon(
                      icon,
                      size: DaywellIconSize.sm,
                      color: iconColor,
                    ),
                    const SizedBox(width: SharedDesignTokens.spacingCompact),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          color: textColor,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (count > 0) ...[
                      const SizedBox(width: SharedDesignTokens.spacingXs),
                      Container(
                        padding: isSelected
                            ? const EdgeInsets.symmetric(
                                horizontal: 6.0,
                                vertical: 2.0,
                              )
                            : EdgeInsets.zero,
                        decoration: isSelected
                            ? BoxDecoration(
                                color: colorScheme.primary.withValues(
                                  alpha: 0.14,
                                ),
                                borderRadius: BorderRadius.circular(
                                  SharedDesignTokens.radiusFull,
                                ),
                              )
                            : null,
                        child: Text(
                          '$count',
                          style: DaywellTypography.caption(
                            color: isSelected
                                ? colorScheme.primary
                                : semantic.textMuted,
                          ).copyWith(
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared modal bottom-sheet action tile used inside workspace navigation
/// quick-action sheets.
class DaywellWorkspaceActionSheetTile extends StatelessWidget {
  final Key itemKey;
  final IconData icon;
  final Color iconColor;
  final String label;
  final Color textColor;
  final VoidCallback onTap;

  const DaywellWorkspaceActionSheetTile({
    super.key,
    required this.itemKey,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.textColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(SharedDesignTokens.radiusSm);
    return InkWell(
      key: itemKey,
      borderRadius: radius,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: DaywellWorkspaceNavRow.minRowHeight,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingSm,
            vertical: SharedDesignTokens.spacingCompact,
          ),
          child: Row(
            children: [
              Icon(icon, size: DaywellIconSize.md, color: iconColor),
              const SizedBox(width: SharedDesignTokens.spacingCompact),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: textColor,
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
