import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_folder_models.dart';
import '../shared_ui_widgets.dart';
import 'notes_workspace_nav_primitives.dart';

/// Pinned folder shortcut row rendered in the `PINNED FOLDERS` section of
/// [NotesWorkspaceNavPanel].
class NotesPinnedFolderNavRow extends StatelessWidget {
  final NoteFolderEntity folder;
  final String? parentPath;
  final int count;
  final IconData icon;
  final bool isSelected;
  final ColorScheme colorScheme;
  final DaywellSemanticColors semantic;
  final TextTheme textTheme;
  final bool useBottomSheetActions;
  final VoidCallback onSelect;
  final VoidCallback? onUnpin;

  const NotesPinnedFolderNavRow({
    super.key,
    required this.folder,
    required this.parentPath,
    required this.count,
    required this.icon,
    required this.isSelected,
    required this.colorScheme,
    required this.semantic,
    required this.textTheme,
    required this.useBottomSheetActions,
    required this.onSelect,
    required this.onUnpin,
  });

  Future<void> _showPinnedActionsSheet(BuildContext context) async {
    if (onUnpin == null) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: semantic.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SharedDesignTokens.radiusSheet),
        ),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            key: NotesWorkspaceNavKeys.pinnedFolderActionsSheetKey,
            padding: const EdgeInsets.fromLTRB(
              SharedDesignTokens.spacingMd,
              SharedDesignTokens.spacingCompact,
              SharedDesignTokens.spacingMd,
              SharedDesignTokens.spacingMd,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      icon,
                      size: DaywellIconSize.md,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: SharedDesignTokens.spacingSm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            folder.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleSmall?.copyWith(
                              color: semantic.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            parentPath ??
                                (folder.isProtected
                                    ? 'Built-in folder · pinned'
                                    : 'Pinned folder'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DaywellTypography.caption(
                              color: semantic.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                Divider(height: 1, thickness: 1, color: semantic.divider),
                const SizedBox(height: SharedDesignTokens.spacingXs),
                DaywellWorkspaceActionSheetTile(
                  itemKey: NotesWorkspaceNavKeys.pinnedFolderActionUnpinKey(
                    folder.id,
                  ),
                  icon: Icons.push_pin_outlined,
                  iconColor: semantic.textSecondary,
                  label: 'Unpin Folder',
                  textColor: semantic.textPrimary,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    onUnpin?.call();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPinnedActionTrigger(BuildContext context) {
    final String actionsLabel = 'Pinned folder actions for ${folder.name}';
    if (useBottomSheetActions) {
      return DaywellIconButton(
        key: NotesWorkspaceNavKeys.pinnedFolderActionsKey(folder.id),
        icon: Icons.more_horiz_rounded,
        iconSize: DaywellIconSize.sm,
        tooltip: actionsLabel,
        semanticLabel: actionsLabel,
        foregroundColor: isSelected ? colorScheme.primary : semantic.textMuted,
        onPressed: () => unawaited(_showPinnedActionsSheet(context)),
      );
    }

    return PopupMenuButton<String>(
      key: NotesWorkspaceNavKeys.pinnedFolderActionsKey(folder.id),
      tooltip: actionsLabel,
      color: semantic.card,
      onSelected: (String value) {
        if (value == 'unpin_folder') {
          onUnpin?.call();
        }
      },
      itemBuilder: (_) => <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          key: NotesWorkspaceNavKeys.pinnedFolderActionUnpinKey(folder.id),
          value: 'unpin_folder',
          height: NotesWorkspaceNavKeys.minRowHeight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.push_pin_outlined,
                size: DaywellIconSize.sm,
                color: semantic.textSecondary,
              ),
              const SizedBox(width: SharedDesignTokens.spacingSm),
              Text(
                'Unpin Folder',
                style: textTheme.bodyMedium?.copyWith(
                  color: semantic.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
      child: SizedBox(
        width: NotesWorkspaceNavKeys.minRowHeight,
        height: NotesWorkspaceNavKeys.minRowHeight,
        child: Center(
          child: Icon(
            Icons.more_horiz_rounded,
            size: DaywellIconSize.sm,
            color: isSelected ? colorScheme.primary : semantic.textMuted,
            semanticLabel: actionsLabel,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(SharedDesignTokens.radiusSm);
    final bgColor = isSelected
        ? colorScheme.primaryContainer.withValues(alpha: 0.78)
        : semantic.surfaceSubtle;
    final iconColor = isSelected ? colorScheme.primary : semantic.textSecondary;
    final textColor =
        isSelected ? colorScheme.onPrimaryContainer : semantic.textPrimary;
    final String? resolvedParentPath = parentPath;
    final String selectLabel = [
      folder.name,
      if (resolvedParentPath != null) 'in $resolvedParentPath',
      if (count > 0) '$count',
    ].join(', ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 2.0),
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: isSelected
              ? BorderSide(color: colorScheme.primary.withValues(alpha: 0.35))
              : BorderSide.none,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: NotesWorkspaceNavKeys.minRowHeight,
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 3.0,
                height: isSelected ? 22.0 : 0.0,
                margin: const EdgeInsets.only(
                  left: SharedDesignTokens.spacingXs,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  borderRadius: BorderRadius.circular(
                    SharedDesignTokens.radiusFull,
                  ),
                ),
              ),
              Expanded(
                child: Semantics(
                  container: true,
                  button: true,
                  selected: isSelected,
                  label: selectLabel,
                  hint: 'Pinned folder shortcut',
                  onTap: onSelect,
                  excludeSemantics: true,
                  child: InkWell(
                    key: NotesWorkspaceNavKeys.pinnedFolderItemKey(folder.id),
                    borderRadius: radius,
                    onTap: onSelect,
                    onLongPress: onUnpin != null && useBottomSheetActions
                        ? () => unawaited(_showPinnedActionsSheet(context))
                        : null,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: NotesWorkspaceNavKeys.minRowHeight,
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          SharedDesignTokens.spacingSm,
                          SharedDesignTokens.spacingXs,
                          onUnpin != null ? 0.0 : SharedDesignTokens.spacingSm,
                          SharedDesignTokens.spacingXs,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              icon,
                              size: DaywellIconSize.sm,
                              color: iconColor,
                            ),
                            const SizedBox(
                              width: SharedDesignTokens.spacingSm,
                            ),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    folder.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: textColor,
                                      fontWeight: isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                  if (resolvedParentPath != null)
                                    Text(
                                      resolvedParentPath,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: DaywellTypography.caption(
                                        color: isSelected
                                            ? colorScheme.primary
                                                .withValues(alpha: 0.85)
                                            : semantic.textMuted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (count > 0) ...[
                              const SizedBox(
                                width: SharedDesignTokens.spacingXs,
                              ),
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
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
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
              if (onUnpin != null) _buildPinnedActionTrigger(context),
            ],
          ),
        ),
      ),
    );
  }
}
