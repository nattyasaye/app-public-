import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../shared_ui_widgets.dart';

/// Shared layout constants and widget keys for [NotesWorkspaceNavPanel] and its
/// extracted child widgets.
abstract final class NotesWorkspaceNavKeys {
  static const double minRowHeight = 48.0;
  static const double leafSpacerWidth = SharedDesignTokens.spacingLg;
  static const double depthIndentStep = 12.0;
  static const double maxDepthIndent = 48.0;

  static const Key panelKey = ValueKey<String>('notes_nav_panel');
  static const Key allNotesKey = ValueKey<String>('notes_nav_all');
  static const Key favoritesKey = ValueKey<String>('notes_nav_favorites');
  static const Key recentKey = ValueKey<String>('notes_nav_recent');
  static const Key archiveSectionKey =
      ValueKey<String>('notes_nav_archive_trash_section');
  static const Key archiveKey = ValueKey<String>('notes_nav_archive');
  static const Key trashKey = ValueKey<String>('notes_nav_trash');
  static const Key closeButtonKey = ValueKey<String>('notes_nav_close_btn');
  static const Key newFolderButtonKey =
      ValueKey<String>('notes_nav_new_folder_btn');
  static const Key pinnedFoldersSectionKey =
      ValueKey<String>('notes_nav_pinned_folders_section');
  static const Key pinnedFolderActionsSheetKey =
      ValueKey<String>('notes_nav_pinned_actions_sheet');
  static const Key folderActionsSheetKey =
      ValueKey<String>('notes_nav_folder_actions_sheet');
  static const Key folderActionNewNoteKey =
      ValueKey<String>('notes_nav_action_new_note');
  static const Key folderActionNewSubfolderKey =
      ValueKey<String>('notes_nav_action_new_subfolder');
  static const Key folderActionRenameKey =
      ValueKey<String>('notes_nav_action_rename');
  static const Key folderActionMoveKey =
      ValueKey<String>('notes_nav_action_move');
  static const Key folderActionDeleteKey =
      ValueKey<String>('notes_nav_action_delete');
  static const Key folderDialogKey =
      ValueKey<String>('notes_nav_folder_dialog');
  static const Key folderDialogInputKey =
      ValueKey<String>('notes_nav_folder_dialog_input');
  static const Key folderDialogSubmitKey =
      ValueKey<String>('notes_nav_folder_dialog_submit');
  static const Key folderDialogCancelKey =
      ValueKey<String>('notes_nav_folder_dialog_cancel');
  static const Key folderRenameDialogKey =
      ValueKey<String>('notes_nav_folder_rename_dialog');
  static const Key folderRenameDialogInputKey =
      ValueKey<String>('notes_nav_folder_rename_input');
  static const Key folderRenameDialogSubmitKey =
      ValueKey<String>('notes_nav_folder_rename_submit');
  static const Key folderRenameDialogCancelKey =
      ValueKey<String>('notes_nav_folder_rename_cancel');
  static const Key folderMoveDialogKey =
      ValueKey<String>('notes_nav_folder_move_dialog');
  static const Key folderMoveRootOptionKey =
      ValueKey<String>('notes_nav_folder_move_root');
  static const Key folderMoveDialogSubmitKey =
      ValueKey<String>('notes_nav_folder_move_submit');
  static const Key folderMoveDialogCancelKey =
      ValueKey<String>('notes_nav_folder_move_cancel');
  static const Key folderDeleteBlockedDialogKey =
      ValueKey<String>('notes_nav_folder_delete_blocked_dialog');
  static const Key folderDeleteBlockedSheetKey =
      ValueKey<String>('notes_nav_folder_delete_blocked_sheet');
  static const Key folderDeleteBlockedMoveChildKey =
      ValueKey<String>('notes_nav_folder_delete_blocked_move_child');
  static const Key folderDeleteBlockedBackKey =
      ValueKey<String>('notes_nav_folder_delete_blocked_back');
  static const Key folderDeleteDialogKey =
      ValueKey<String>('notes_nav_folder_delete_dialog');
  static const Key folderDeleteSheetKey =
      ValueKey<String>('notes_nav_folder_delete_sheet');
  static const Key folderDeleteConfirmKey =
      ValueKey<String>('notes_nav_folder_delete_confirm');
  static const Key folderDeleteCancelKey =
      ValueKey<String>('notes_nav_folder_delete_cancel');

  static Key pinnedFolderItemKey(String folderId) =>
      ValueKey<String>('notes_nav_pinned_folder_$folderId');

  static Key pinnedFolderActionsKey(String folderId) =>
      ValueKey<String>('notes_nav_pinned_actions_$folderId');

  static Key pinnedFolderActionUnpinKey(String folderId) =>
      ValueKey<String>('notes_nav_pinned_action_unpin_$folderId');

  static Key folderActionPinKey(String folderId) =>
      ValueKey<String>('notes_nav_action_pin_$folderId');

  static Key folderPinnedIndicatorKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_pinned_$folderId');

  static Key folderItemKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_$folderId');

  static Key folderToggleKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_toggle_$folderId');

  static Key folderLeafSpacerKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_spacer_$folderId');

  static Key folderActionsKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_actions_$folderId');

  static Key folderMoveOptionKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_move_opt_$folderId');

  static Key folderDeleteOptionKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_delete_opt_$folderId');
}

/// Uppercase section header used inside [NotesWorkspaceNavPanel].
class NotesNavSectionHeader extends StatelessWidget {
  final String label;
  final Color color;
  final Widget? trailing;

  const NotesNavSectionHeader({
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

/// Top-level Quick Access / Archive / Trash navigation item inside
/// [NotesWorkspaceNavPanel].
class NotesNavRow extends StatelessWidget {
  final Key itemKey;
  final String label;
  final IconData icon;
  final int count;
  final bool isSelected;
  final ColorScheme colorScheme;
  final DaywellSemanticColors semantic;
  final TextTheme textTheme;
  final VoidCallback onTap;

  const NotesNavRow({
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
                minHeight: NotesWorkspaceNavKeys.minRowHeight,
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

/// Shared modal bottom-sheet action tile used by folder and pinned-folder
/// quick-action sheets.
class NotesFolderActionSheetTile extends StatelessWidget {
  final Key itemKey;
  final IconData icon;
  final Color iconColor;
  final String label;
  final Color textColor;
  final VoidCallback onTap;

  const NotesFolderActionSheetTile({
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
          minHeight: NotesWorkspaceNavKeys.minRowHeight,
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
