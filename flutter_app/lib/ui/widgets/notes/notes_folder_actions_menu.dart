import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_folder_models.dart';
import '../shared_ui_widgets.dart';
import 'notes_workspace_nav_primitives.dart';

/// Quick-action trigger (bottom sheet on compact/drawer layouts or popup menu on
/// wide layouts) and protected-folder guards for a folder row in
/// [NotesWorkspaceNavPanel].
class NotesFolderActionsTrigger extends StatelessWidget {
  final NoteFolderEntity folder;
  final bool isSelected;
  final bool isPinned;
  final ColorScheme colorScheme;
  final DaywellSemanticColors semantic;
  final TextTheme textTheme;
  final bool useBottomSheetActions;
  final VoidCallback? onTogglePinFolder;
  final VoidCallback? onCreateNoteInFolder;
  final VoidCallback? onCreateSubfolder;
  final VoidCallback? onRenameFolder;
  final VoidCallback? onMoveFolder;
  final VoidCallback? onDeleteFolder;

  const NotesFolderActionsTrigger({
    super.key,
    required this.folder,
    required this.isSelected,
    required this.isPinned,
    required this.colorScheme,
    required this.semantic,
    required this.textTheme,
    required this.useBottomSheetActions,
    required this.onTogglePinFolder,
    required this.onCreateNoteInFolder,
    required this.onCreateSubfolder,
    required this.onRenameFolder,
    required this.onMoveFolder,
    required this.onDeleteFolder,
  });

  static bool canRenameFolder(
    NoteFolderEntity folder,
    VoidCallback? onRenameFolder,
  ) =>
      onRenameFolder != null &&
      !folder.isProtected &&
      !BuiltInNoteFolderIds.isProtectedSystemId(folder.id);

  static bool canMoveFolder(
    NoteFolderEntity folder,
    VoidCallback? onMoveFolder,
  ) =>
      onMoveFolder != null &&
      !folder.isProtected &&
      !BuiltInNoteFolderIds.isProtectedSystemId(folder.id);

  static bool canDeleteFolder(
    NoteFolderEntity folder,
    VoidCallback? onDeleteFolder,
  ) =>
      onDeleteFolder != null &&
      !folder.isProtected &&
      !BuiltInNoteFolderIds.isProtectedSystemId(folder.id);

  static bool hasAnyQuickAction({
    required NoteFolderEntity folder,
    required VoidCallback? onCreateNoteInFolder,
    required VoidCallback? onCreateSubfolder,
    required VoidCallback? onTogglePinFolder,
    required VoidCallback? onRenameFolder,
    required VoidCallback? onMoveFolder,
    required VoidCallback? onDeleteFolder,
  }) =>
      onCreateNoteInFolder != null ||
      onCreateSubfolder != null ||
      onTogglePinFolder != null ||
      canRenameFolder(folder, onRenameFolder) ||
      canMoveFolder(folder, onMoveFolder) ||
      canDeleteFolder(folder, onDeleteFolder);

  bool get _canRename => canRenameFolder(folder, onRenameFolder);
  bool get _canMove => canMoveFolder(folder, onMoveFolder);
  bool get _canDelete => canDeleteFolder(folder, onDeleteFolder);

  static void _triggerRenameWithGuard(
    BuildContext context,
    NoteFolderEntity folder,
    VoidCallback? onRenameFolder,
  ) {
    if (folder.isProtected ||
        BuiltInNoteFolderIds.isProtectedSystemId(folder.id)) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Built-in system folder "${folder.name}" cannot be renamed.',
          ),
        ),
      );
      return;
    }
    onRenameFolder?.call();
  }

  static void _triggerMoveWithGuard(
    BuildContext context,
    NoteFolderEntity folder,
    VoidCallback? onMoveFolder,
  ) {
    if (folder.isProtected ||
        BuiltInNoteFolderIds.isProtectedSystemId(folder.id)) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Built-in system folder "${folder.name}" cannot be moved.',
          ),
        ),
      );
      return;
    }
    onMoveFolder?.call();
  }

  static void _triggerDeleteWithGuard(
    BuildContext context,
    NoteFolderEntity folder,
    VoidCallback? onDeleteFolder,
  ) {
    if (folder.isProtected ||
        BuiltInNoteFolderIds.isProtectedSystemId(folder.id)) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Built-in system folder "${folder.name}" cannot be deleted.',
          ),
        ),
      );
      return;
    }
    onDeleteFolder?.call();
  }

  static Future<void> showFolderActionsSheet(
    BuildContext context, {
    required NoteFolderEntity folder,
    required bool isPinned,
    required ColorScheme colorScheme,
    required DaywellSemanticColors semantic,
    required TextTheme textTheme,
    required VoidCallback? onTogglePinFolder,
    required VoidCallback? onCreateNoteInFolder,
    required VoidCallback? onCreateSubfolder,
    required VoidCallback? onRenameFolder,
    required VoidCallback? onMoveFolder,
    required VoidCallback? onDeleteFolder,
  }) async {
    final bool canRename = canRenameFolder(folder, onRenameFolder);
    final bool canMove = canMoveFolder(folder, onMoveFolder);
    final bool canDelete = canDeleteFolder(folder, onDeleteFolder);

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
          child: SingleChildScrollView(
            key: NotesWorkspaceNavKeys.folderActionsSheetKey,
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
                      Icons.folder_outlined,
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
                            folder.isProtected
                                ? 'Built-in folder · protected'
                                : 'Folder actions',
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
                if (onCreateNoteInFolder != null)
                  DaywellWorkspaceActionSheetTile(
                    itemKey: NotesWorkspaceNavKeys.folderActionNewNoteKey,
                    icon: Icons.note_add_outlined,
                    iconColor: colorScheme.primary,
                    label: 'New Note Here',
                    textColor: semantic.textPrimary,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onCreateNoteInFolder();
                    },
                  ),
                if (onCreateSubfolder != null)
                  DaywellWorkspaceActionSheetTile(
                    itemKey: NotesWorkspaceNavKeys.folderActionNewSubfolderKey,
                    icon: Icons.create_new_folder_outlined,
                    iconColor: semantic.textSecondary,
                    label: 'New Subfolder',
                    textColor: semantic.textPrimary,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onCreateSubfolder();
                    },
                  ),
                if (onTogglePinFolder != null)
                  DaywellWorkspaceActionSheetTile(
                    itemKey:
                        NotesWorkspaceNavKeys.folderActionPinKey(folder.id),
                    icon: isPinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    iconColor:
                        isPinned ? colorScheme.primary : semantic.textSecondary,
                    label: isPinned ? 'Unpin Folder' : 'Pin Folder',
                    textColor: semantic.textPrimary,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onTogglePinFolder();
                    },
                  ),
                if (canRename)
                  DaywellWorkspaceActionSheetTile(
                    itemKey: NotesWorkspaceNavKeys.folderActionRenameKey,
                    icon: Icons.drive_file_rename_outline_rounded,
                    iconColor: semantic.textSecondary,
                    label: 'Rename Folder',
                    textColor: semantic.textPrimary,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _triggerRenameWithGuard(context, folder, onRenameFolder);
                    },
                  ),
                if (canMove)
                  DaywellWorkspaceActionSheetTile(
                    itemKey: NotesWorkspaceNavKeys.folderActionMoveKey,
                    icon: Icons.drive_file_move_outlined,
                    iconColor: semantic.textSecondary,
                    label: 'Move Folder',
                    textColor: semantic.textPrimary,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _triggerMoveWithGuard(context, folder, onMoveFolder);
                    },
                  ),
                if (canDelete)
                  DaywellWorkspaceActionSheetTile(
                    itemKey: NotesWorkspaceNavKeys.folderActionDeleteKey,
                    icon: Icons.delete_outline_rounded,
                    iconColor: colorScheme.error,
                    label: 'Delete Folder',
                    textColor: colorScheme.error,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _triggerDeleteWithGuard(context, folder, onDeleteFolder);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final String actionsLabel = 'Folder actions for ${folder.name}';
    if (useBottomSheetActions) {
      return DaywellIconButton(
        key: NotesWorkspaceNavKeys.folderActionsKey(folder.id),
        icon: Icons.more_horiz_rounded,
        iconSize: DaywellIconSize.sm,
        tooltip: actionsLabel,
        semanticLabel: actionsLabel,
        foregroundColor: isSelected ? colorScheme.primary : semantic.textMuted,
        onPressed: () => unawaited(
          showFolderActionsSheet(
            context,
            folder: folder,
            isPinned: isPinned,
            colorScheme: colorScheme,
            semantic: semantic,
            textTheme: textTheme,
            onTogglePinFolder: onTogglePinFolder,
            onCreateNoteInFolder: onCreateNoteInFolder,
            onCreateSubfolder: onCreateSubfolder,
            onRenameFolder: onRenameFolder,
            onMoveFolder: onMoveFolder,
            onDeleteFolder: onDeleteFolder,
          ),
        ),
      );
    }

    return PopupMenuButton<String>(
      key: NotesWorkspaceNavKeys.folderActionsKey(folder.id),
      tooltip: actionsLabel,
      color: semantic.card,
      onSelected: (String value) {
        if (value == 'new_note') {
          onCreateNoteInFolder?.call();
        } else if (value == 'new_subfolder') {
          onCreateSubfolder?.call();
        } else if (value == 'toggle_pin') {
          onTogglePinFolder?.call();
        } else if (value == 'rename_folder') {
          _triggerRenameWithGuard(context, folder, onRenameFolder);
        } else if (value == 'move_folder') {
          _triggerMoveWithGuard(context, folder, onMoveFolder);
        } else if (value == 'delete_folder') {
          _triggerDeleteWithGuard(context, folder, onDeleteFolder);
        }
      },
      itemBuilder: (_) => <PopupMenuEntry<String>>[
        if (onCreateNoteInFolder != null)
          PopupMenuItem<String>(
            key: NotesWorkspaceNavKeys.folderActionNewNoteKey,
            value: 'new_note',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.note_add_outlined,
                  size: DaywellIconSize.sm,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: SharedDesignTokens.spacingSm),
                Text(
                  'New Note Here',
                  style: textTheme.bodyMedium?.copyWith(
                    color: semantic.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        if (onCreateSubfolder != null)
          PopupMenuItem<String>(
            key: NotesWorkspaceNavKeys.folderActionNewSubfolderKey,
            value: 'new_subfolder',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.create_new_folder_outlined,
                  size: DaywellIconSize.sm,
                  color: semantic.textSecondary,
                ),
                const SizedBox(width: SharedDesignTokens.spacingSm),
                Text(
                  'New Subfolder',
                  style: textTheme.bodyMedium?.copyWith(
                    color: semantic.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        if (onTogglePinFolder != null)
          PopupMenuItem<String>(
            key: NotesWorkspaceNavKeys.folderActionPinKey(folder.id),
            value: 'toggle_pin',
            height: NotesWorkspaceNavKeys.minRowHeight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                  size: DaywellIconSize.sm,
                  color:
                      isPinned ? colorScheme.primary : semantic.textSecondary,
                ),
                const SizedBox(width: SharedDesignTokens.spacingSm),
                Text(
                  isPinned ? 'Unpin Folder' : 'Pin Folder',
                  style: textTheme.bodyMedium?.copyWith(
                    color: semantic.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        if (_canRename)
          PopupMenuItem<String>(
            key: NotesWorkspaceNavKeys.folderActionRenameKey,
            value: 'rename_folder',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.drive_file_rename_outline_rounded,
                  size: DaywellIconSize.sm,
                  color: semantic.textSecondary,
                ),
                const SizedBox(width: SharedDesignTokens.spacingSm),
                Text(
                  'Rename Folder',
                  style: textTheme.bodyMedium?.copyWith(
                    color: semantic.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        if (_canMove)
          PopupMenuItem<String>(
            key: NotesWorkspaceNavKeys.folderActionMoveKey,
            value: 'move_folder',
            height: NotesWorkspaceNavKeys.minRowHeight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.drive_file_move_outlined,
                  size: DaywellIconSize.sm,
                  color: semantic.textSecondary,
                ),
                const SizedBox(width: SharedDesignTokens.spacingSm),
                Text(
                  'Move Folder',
                  style: textTheme.bodyMedium?.copyWith(
                    color: semantic.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        if (_canDelete)
          PopupMenuItem<String>(
            key: NotesWorkspaceNavKeys.folderActionDeleteKey,
            value: 'delete_folder',
            height: NotesWorkspaceNavKeys.minRowHeight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.delete_outline_rounded,
                  size: DaywellIconSize.sm,
                  color: colorScheme.error,
                ),
                const SizedBox(width: SharedDesignTokens.spacingSm),
                Text(
                  'Delete Folder',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.error,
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
}
