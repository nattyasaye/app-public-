import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/notes/notes_state.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_folder_models.dart';
import '../shared_ui_widgets.dart';

/// Dedicated Notion-inspired Notes workspace navigation panel
/// (Stages 3E.1–3E.4.1).
///
/// Renders Quick Access (`All Notes`, `Favorites`, `Recently Opened`),
/// interactive nested `Folders` tree connected to
/// [NotesModuleState.visibleFlattenedFolders], root-folder creation, and
/// compact folder quick actions (`New Note Here`, `New Subfolder`, plus
/// `Rename Folder`, `Move Folder`, and `Delete Folder` on non-protected
/// folders).
class NotesWorkspaceNavPanel extends StatelessWidget {
  static const double sidebarWidth = 248.0;
  static const double _minRowHeight = 48.0;
  static const double _leafSpacerWidth = SharedDesignTokens.spacingLg;
  static const double _depthIndentStep = 12.0;
  static const double _maxDepthIndent = 48.0;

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
  static const Key folderDialogKey = ValueKey<String>('notes_nav_folder_dialog');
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

  final NotesModuleState moduleState;
  final VoidCallback onSelectAllNotes;
  final VoidCallback onSelectFavorites;
  final VoidCallback onSelectRecentlyOpened;
  final VoidCallback? onSelectArchive;
  final VoidCallback? onSelectTrash;
  final ValueChanged<String> onSelectFolder;
  final ValueChanged<String>? onToggleFolderExpanded;
  final ValueChanged<String>? onTogglePinFolder;
  final ValueChanged<String>? onUnpinFolder;
  final VoidCallback? onCreateRootFolder;
  final ValueChanged<String>? onCreateSubfolder;
  final ValueChanged<String>? onCreateNoteInFolder;
  final ValueChanged<String>? onRenameFolder;
  final ValueChanged<String>? onMoveFolder;
  final ValueChanged<String>? onDeleteFolder;
  final bool isDrawer;
  final bool showCloseButton;
  final VoidCallback? onClose;

  const NotesWorkspaceNavPanel({
    super.key,
    required this.moduleState,
    required this.onSelectAllNotes,
    required this.onSelectFavorites,
    required this.onSelectRecentlyOpened,
    this.onSelectArchive,
    this.onSelectTrash,
    required this.onSelectFolder,
    this.onToggleFolderExpanded,
    this.onTogglePinFolder,
    this.onUnpinFolder,
    this.onCreateRootFolder,
    this.onCreateSubfolder,
    this.onCreateNoteInFolder,
    this.onRenameFolder,
    this.onMoveFolder,
    this.onDeleteFolder,
    this.isDrawer = false,
    this.showCloseButton = false,
    this.onClose,
  });

  IconData _folderIcon(
    NoteFolderEntity folder, {
    required bool isSelected,
    required bool isExpanded,
    required bool hasChildren,
  }) {
    switch (folder.id) {
      case BuiltInNoteFolderIds.general:
        return isSelected ? Icons.inbox_rounded : Icons.inbox_outlined;
      case BuiltInNoteFolderIds.reference:
        return isSelected
            ? Icons.menu_book_rounded
            : Icons.menu_book_outlined;
      case BuiltInNoteFolderIds.reflection:
        return isSelected
            ? Icons.auto_stories_rounded
            : Icons.auto_stories_outlined;
      case BuiltInNoteFolderIds.learning:
        return isSelected ? Icons.school_rounded : Icons.school_outlined;
      default:
        if (hasChildren && isExpanded) {
          return isSelected
              ? Icons.folder_open_rounded
              : Icons.folder_open_outlined;
        }
        return isSelected ? Icons.folder_rounded : Icons.folder_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final semantic = context.daywellColors;
    final useBottomSheetActions = isDrawer ||
        MediaQuery.sizeOf(context).width < SharedDesignTokens.breakpointMedium;

    final selectedFolderId = moduleState.selectedFolderId;
    final isFolderSectionActive = moduleState.sectionFilter == 'active';
    final isAllActive = selectedFolderId == null &&
        isFolderSectionActive &&
        moduleState.categoryFilter == 'all';
    final isFavoritesActive =
        selectedFolderId == null && moduleState.sectionFilter == 'favorites';
    final isRecentActive =
        selectedFolderId == null && moduleState.sectionFilter == 'recent';
    final isArchiveActive =
        selectedFolderId == null && moduleState.sectionFilter == 'archive';
    final isTrashActive =
        selectedFolderId == null && moduleState.sectionFilter == 'trash';
    final pinnedFolders = moduleState.pinnedFolders;
    final visibleFolders = moduleState.visibleFlattenedFolders;

    return ColoredBox(
      key: panelKey,
      color: semantic.surfaceSubtle,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SharedDesignTokens.spacingMd,
                SharedDesignTokens.spacingCompact,
                SharedDesignTokens.spacingXs,
                SharedDesignTokens.spacingXs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'WORKSPACE',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.caption(
                            color: semantic.textMuted,
                          ).copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                          ),
                        ),
                        if (showCloseButton)
                          Text(
                            'Notes Navigation',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: semantic.textPrimary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (showCloseButton && onClose != null)
                    DaywellIconButton(
                      key: closeButtonKey,
                      icon: Icons.close_rounded,
                      tooltip: 'Close navigation',
                      semanticLabel: 'Close workspace navigation',
                      onPressed: onClose,
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  SharedDesignTokens.spacingSm,
                  SharedDesignTokens.spacingXs,
                  SharedDesignTokens.spacingSm,
                  SharedDesignTokens.spacingLg,
                ),
                children: [
                  _SectionHeader(
                    label: 'QUICK ACCESS',
                    color: semantic.textMuted,
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  _NavRow(
                    itemKey: allNotesKey,
                    label: 'All Notes',
                    icon: isAllActive
                        ? Icons.description_rounded
                        : Icons.description_outlined,
                    count: moduleState.activeNotesCount,
                    isSelected: isAllActive,
                    colorScheme: colorScheme,
                    semantic: semantic,
                    textTheme: textTheme,
                    onTap: onSelectAllNotes,
                  ),
                  _NavRow(
                    itemKey: favoritesKey,
                    label: 'Favorites',
                    icon: isFavoritesActive
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    count: moduleState.favoriteNotesCount,
                    isSelected: isFavoritesActive,
                    colorScheme: colorScheme,
                    semantic: semantic,
                    textTheme: textTheme,
                    onTap: onSelectFavorites,
                  ),
                  _NavRow(
                    itemKey: recentKey,
                    label: 'Recently Opened',
                    icon: Icons.history_rounded,
                    count: moduleState.recentlyOpenedNotesCount,
                    isSelected: isRecentActive,
                    colorScheme: colorScheme,
                    semantic: semantic,
                    textTheme: textTheme,
                    onTap: onSelectRecentlyOpened,
                  ),
                  if (pinnedFolders.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SharedDesignTokens.spacingSm,
                        vertical: SharedDesignTokens.spacingCompact,
                      ),
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: semantic.divider,
                      ),
                    ),
                    Column(
                      key: pinnedFoldersSectionKey,
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SectionHeader(
                          label: 'PINNED FOLDERS',
                          color: semantic.textMuted,
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        for (final folder in pinnedFolders) ...[
                          Builder(
                            builder: (_) {
                              final breadcrumbs =
                                  moduleState.folderBreadcrumbs(folder.id);
                              final String? parentPath =
                                  breadcrumbs.length > 1
                                      ? breadcrumbs
                                          .take(breadcrumbs.length - 1)
                                          .map((f) => f.name)
                                          .join(' / ')
                                      : null;
                              final bool isSelected = isFolderSectionActive &&
                                  selectedFolderId == folder.id;
                              final VoidCallback? unpinHandler =
                                  onUnpinFolder != null
                                      ? () => onUnpinFolder!(folder.id)
                                      : (onTogglePinFolder != null
                                          ? () => onTogglePinFolder!(folder.id)
                                          : null);
                              return _PinnedFolderNavRow(
                                folder: folder,
                                parentPath: parentPath,
                                count: moduleState.noteCountInFolder(folder.id),
                                icon: _folderIcon(
                                  folder,
                                  isSelected: isSelected,
                                  isExpanded: false,
                                  hasChildren: false,
                                ),
                                isSelected: isSelected,
                                colorScheme: colorScheme,
                                semantic: semantic,
                                textTheme: textTheme,
                                useBottomSheetActions: useBottomSheetActions,
                                onSelect: () => onSelectFolder(folder.id),
                                onUnpin: unpinHandler,
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ],
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SharedDesignTokens.spacingSm,
                      vertical: SharedDesignTokens.spacingCompact,
                    ),
                    child: Divider(
                      height: 1,
                      thickness: 1,
                      color: semantic.divider,
                    ),
                  ),
                  _SectionHeader(
                    label: 'FOLDERS',
                    color: semantic.textMuted,
                    trailing: onCreateRootFolder == null
                        ? null
                        : DaywellIconButton(
                            key: newFolderButtonKey,
                            icon: Icons.create_new_folder_outlined,
                            iconSize: DaywellIconSize.sm,
                            tooltip: 'New Folder',
                            semanticLabel: 'New Folder',
                            foregroundColor: colorScheme.primary,
                            onPressed: onCreateRootFolder,
                          ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  if (visibleFolders.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SharedDesignTokens.spacingSm,
                        vertical: SharedDesignTokens.spacingSm,
                      ),
                      child: Text(
                        'No folders yet',
                        style: DaywellTypography.caption(
                          color: semantic.textMuted,
                        ),
                      ),
                    )
                  else
                    for (final entry in visibleFolders) ...[
                      _FolderNavRow(
                        folder: entry.folder,
                        depth: entry.depth,
                        hasChildren: entry.hasChildren,
                        isExpanded: entry.hasChildren &&
                            moduleState.isFolderExpanded(entry.folder.id),
                        isSelected: isFolderSectionActive &&
                            selectedFolderId == entry.folder.id,
                        isPinned: moduleState.isFolderPinned(entry.folder.id),
                        count: moduleState.noteCountInFolder(entry.folder.id),
                        icon: _folderIcon(
                          entry.folder,
                          isSelected: isFolderSectionActive &&
                              selectedFolderId == entry.folder.id,
                          isExpanded: entry.hasChildren &&
                              moduleState.isFolderExpanded(entry.folder.id),
                          hasChildren: entry.hasChildren,
                        ),
                        colorScheme: colorScheme,
                        semantic: semantic,
                        textTheme: textTheme,
                        useBottomSheetActions: useBottomSheetActions,
                        onSelect: () => onSelectFolder(entry.folder.id),
                        onToggleExpanded: entry.hasChildren &&
                                onToggleFolderExpanded != null
                            ? () => onToggleFolderExpanded!(entry.folder.id)
                            : null,
                        onTogglePinFolder: onTogglePinFolder == null
                            ? null
                            : () => onTogglePinFolder!(entry.folder.id),
                        onCreateNoteInFolder: onCreateNoteInFolder == null
                            ? null
                            : () => onCreateNoteInFolder!(entry.folder.id),
                        onCreateSubfolder: onCreateSubfolder == null
                            ? null
                            : () => onCreateSubfolder!(entry.folder.id),
                        onRenameFolder: onRenameFolder == null ||
                                entry.folder.isProtected ||
                                BuiltInNoteFolderIds.isProtectedSystemId(
                                  entry.folder.id,
                                )
                            ? null
                            : () => onRenameFolder!(entry.folder.id),
                        onMoveFolder: onMoveFolder == null ||
                                entry.folder.isProtected ||
                                BuiltInNoteFolderIds.isProtectedSystemId(
                                  entry.folder.id,
                                )
                            ? null
                            : () => onMoveFolder!(entry.folder.id),
                        onDeleteFolder: onDeleteFolder == null ||
                                entry.folder.isProtected ||
                                BuiltInNoteFolderIds.isProtectedSystemId(
                                  entry.folder.id,
                                )
                            ? null
                            : () => onDeleteFolder!(entry.folder.id),
                      ),
                    ],
                  if (onSelectArchive != null || onSelectTrash != null) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SharedDesignTokens.spacingSm,
                        vertical: SharedDesignTokens.spacingCompact,
                      ),
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: semantic.divider,
                      ),
                    ),
                    Column(
                      key: archiveSectionKey,
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SectionHeader(
                          label: 'ARCHIVE & TRASH',
                          color: semantic.textMuted,
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        if (onSelectArchive != null)
                          _NavRow(
                            itemKey: archiveKey,
                            label: 'Archive',
                            icon: isArchiveActive
                                ? Icons.archive_rounded
                                : Icons.archive_outlined,
                            count: moduleState.archivedNotesCount,
                            isSelected: isArchiveActive,
                            colorScheme: colorScheme,
                            semantic: semantic,
                            textTheme: textTheme,
                            onTap: onSelectArchive!,
                          ),
                        if (onSelectTrash != null)
                          _NavRow(
                            itemKey: trashKey,
                            label: 'Trash',
                            icon: isTrashActive
                                ? Icons.delete_rounded
                                : Icons.delete_outline_rounded,
                            count: moduleState.trashedNotesCount,
                            isSelected: isTrashActive,
                            colorScheme: colorScheme,
                            semantic: semantic,
                            textTheme: textTheme,
                            onTap: onSelectTrash!,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String label;
  final Color color;
  final Widget? trailing;

  const _SectionHeader({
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

class _NavRow extends StatelessWidget {
  final Key itemKey;
  final String label;
  final IconData icon;
  final int count;
  final bool isSelected;
  final ColorScheme colorScheme;
  final DaywellSemanticColors semantic;
  final TextTheme textTheme;
  final VoidCallback onTap;

  const _NavRow({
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
    final iconColor =
        isSelected ? colorScheme.primary : semantic.textSecondary;
    final textColor =
        isSelected ? colorScheme.onPrimaryContainer : semantic.textPrimary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 2.0),
      child: Semantics(
        button: true,
        selected: isSelected,
        label: count > 0 ? '$label, $count' : label,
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
                minHeight: NotesWorkspaceNavPanel._minRowHeight,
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

class _FolderNavRow extends StatelessWidget {
  final NoteFolderEntity folder;
  final int depth;
  final bool hasChildren;
  final bool isExpanded;
  final bool isSelected;
  final bool isPinned;
  final int count;
  final IconData icon;
  final ColorScheme colorScheme;
  final DaywellSemanticColors semantic;
  final TextTheme textTheme;
  final bool useBottomSheetActions;
  final VoidCallback onSelect;
  final VoidCallback? onToggleExpanded;
  final VoidCallback? onTogglePinFolder;
  final VoidCallback? onCreateNoteInFolder;
  final VoidCallback? onCreateSubfolder;
  final VoidCallback? onRenameFolder;
  final VoidCallback? onMoveFolder;
  final VoidCallback? onDeleteFolder;

  const _FolderNavRow({
    required this.folder,
    required this.depth,
    required this.hasChildren,
    required this.isExpanded,
    required this.isSelected,
    required this.isPinned,
    required this.count,
    required this.icon,
    required this.colorScheme,
    required this.semantic,
    required this.textTheme,
    required this.useBottomSheetActions,
    required this.onSelect,
    required this.onToggleExpanded,
    required this.onTogglePinFolder,
    required this.onCreateNoteInFolder,
    required this.onCreateSubfolder,
    required this.onRenameFolder,
    required this.onMoveFolder,
    required this.onDeleteFolder,
  });

  bool get _canRename =>
      onRenameFolder != null &&
      !folder.isProtected &&
      !BuiltInNoteFolderIds.isProtectedSystemId(folder.id);

  bool get _canMove =>
      onMoveFolder != null &&
      !folder.isProtected &&
      !BuiltInNoteFolderIds.isProtectedSystemId(folder.id);

  bool get _canDelete =>
      onDeleteFolder != null &&
      !folder.isProtected &&
      !BuiltInNoteFolderIds.isProtectedSystemId(folder.id);

  bool get _hasQuickActions =>
      onCreateNoteInFolder != null ||
      onCreateSubfolder != null ||
      onTogglePinFolder != null ||
      _canRename ||
      _canMove ||
      _canDelete;

  void _triggerRenameWithGuard(BuildContext context) {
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

  void _triggerMoveWithGuard(BuildContext context) {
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

  void _triggerDeleteWithGuard(BuildContext context) {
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

  Future<void> _showFolderActionsSheet(BuildContext context) async {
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
            key: NotesWorkspaceNavPanel.folderActionsSheetKey,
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
                  _FolderActionSheetTile(
                    itemKey: NotesWorkspaceNavPanel.folderActionNewNoteKey,
                    icon: Icons.note_add_outlined,
                    iconColor: colorScheme.primary,
                    label: 'New Note Here',
                    textColor: semantic.textPrimary,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onCreateNoteInFolder!();
                    },
                  ),
                if (onCreateSubfolder != null)
                  _FolderActionSheetTile(
                    itemKey: NotesWorkspaceNavPanel.folderActionNewSubfolderKey,
                    icon: Icons.create_new_folder_outlined,
                    iconColor: semantic.textSecondary,
                    label: 'New Subfolder',
                    textColor: semantic.textPrimary,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onCreateSubfolder!();
                    },
                  ),
                if (onTogglePinFolder != null)
                  _FolderActionSheetTile(
                    itemKey: NotesWorkspaceNavPanel.folderActionPinKey(folder.id),
                    icon: isPinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    iconColor:
                        isPinned ? colorScheme.primary : semantic.textSecondary,
                    label: isPinned ? 'Unpin Folder' : 'Pin Folder',
                    textColor: semantic.textPrimary,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onTogglePinFolder!();
                    },
                  ),
                if (_canRename)
                  _FolderActionSheetTile(
                    itemKey: NotesWorkspaceNavPanel.folderActionRenameKey,
                    icon: Icons.drive_file_rename_outline_rounded,
                    iconColor: semantic.textSecondary,
                    label: 'Rename Folder',
                    textColor: semantic.textPrimary,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _triggerRenameWithGuard(context);
                    },
                  ),
                if (_canMove)
                  _FolderActionSheetTile(
                    itemKey: NotesWorkspaceNavPanel.folderActionMoveKey,
                    icon: Icons.drive_file_move_outlined,
                    iconColor: semantic.textSecondary,
                    label: 'Move Folder',
                    textColor: semantic.textPrimary,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _triggerMoveWithGuard(context);
                    },
                  ),
                if (_canDelete)
                  _FolderActionSheetTile(
                    itemKey: NotesWorkspaceNavPanel.folderActionDeleteKey,
                    icon: Icons.delete_outline_rounded,
                    iconColor: colorScheme.error,
                    label: 'Delete Folder',
                    textColor: colorScheme.error,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _triggerDeleteWithGuard(context);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildQuickActionTrigger(BuildContext context) {
    final String actionsLabel = 'Folder actions for ${folder.name}';
    if (useBottomSheetActions) {
      return DaywellIconButton(
        key: NotesWorkspaceNavPanel.folderActionsKey(folder.id),
        icon: Icons.more_horiz_rounded,
        iconSize: DaywellIconSize.sm,
        tooltip: actionsLabel,
        semanticLabel: actionsLabel,
        foregroundColor: isSelected ? colorScheme.primary : semantic.textMuted,
        onPressed: () => unawaited(_showFolderActionsSheet(context)),
      );
    }

    return PopupMenuButton<String>(
      key: NotesWorkspaceNavPanel.folderActionsKey(folder.id),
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
          _triggerRenameWithGuard(context);
        } else if (value == 'move_folder') {
          _triggerMoveWithGuard(context);
        } else if (value == 'delete_folder') {
          _triggerDeleteWithGuard(context);
        }
      },
      itemBuilder: (_) => <PopupMenuEntry<String>>[
        if (onCreateNoteInFolder != null)
          PopupMenuItem<String>(
            key: NotesWorkspaceNavPanel.folderActionNewNoteKey,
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
            key: NotesWorkspaceNavPanel.folderActionNewSubfolderKey,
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
            key: NotesWorkspaceNavPanel.folderActionPinKey(folder.id),
            value: 'toggle_pin',
            height: NotesWorkspaceNavPanel._minRowHeight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isPinned
                      ? Icons.push_pin_rounded
                      : Icons.push_pin_outlined,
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
            key: NotesWorkspaceNavPanel.folderActionRenameKey,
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
            key: NotesWorkspaceNavPanel.folderActionMoveKey,
            value: 'move_folder',
            height: NotesWorkspaceNavPanel._minRowHeight,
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
            key: NotesWorkspaceNavPanel.folderActionDeleteKey,
            value: 'delete_folder',
            height: NotesWorkspaceNavPanel._minRowHeight,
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
        width: NotesWorkspaceNavPanel._minRowHeight,
        height: NotesWorkspaceNavPanel._minRowHeight,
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
    final iconColor =
        isSelected ? colorScheme.primary : semantic.textSecondary;
    final textColor =
        isSelected ? colorScheme.onPrimaryContainer : semantic.textPrimary;
    final double indentWidth = (depth * NotesWorkspaceNavPanel._depthIndentStep)
        .clamp(0.0, NotesWorkspaceNavPanel._maxDepthIndent)
        .toDouble();
    final int visibleGuideCount =
        indentWidth ~/ NotesWorkspaceNavPanel._depthIndentStep;
    final String toggleLabel =
        isExpanded ? 'Collapse ${folder.name}' : 'Expand ${folder.name}';
    final String selectLabel =
        count > 0 ? '${folder.name}, $count' : folder.name;
    final String baseHierarchyHint = hasChildren
        ? 'Level ${depth + 1} folder, ${isExpanded ? 'expanded' : 'collapsed'}'
        : 'Level ${depth + 1} folder';
    final String hierarchyHint =
        isPinned ? '$baseHierarchyHint, pinned' : baseHierarchyHint;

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
            minHeight: NotesWorkspaceNavPanel._minRowHeight,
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
              if (indentWidth > 0)
                SizedBox(
                  width: indentWidth,
                  height: NotesWorkspaceNavPanel._minRowHeight,
                  child: Row(
                    children: [
                      for (var i = 0; i < visibleGuideCount; i++)
                        SizedBox(
                          width: NotesWorkspaceNavPanel._depthIndentStep,
                          height: NotesWorkspaceNavPanel._minRowHeight,
                          child: Center(
                            child: Container(
                              width: 1.0,
                              height: 22.0,
                              color: isSelected
                                  ? colorScheme.primary.withValues(alpha: 0.35)
                                  : semantic.divider,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              if (hasChildren)
                Semantics(
                  container: true,
                  button: true,
                  toggled: isExpanded,
                  label: toggleLabel,
                  onTap: onToggleExpanded,
                  excludeSemantics: true,
                  child: Tooltip(
                    message: toggleLabel,
                    child: InkWell(
                      key: NotesWorkspaceNavPanel.folderToggleKey(folder.id),
                      borderRadius: radius,
                      onTap: onToggleExpanded,
                      child: SizedBox(
                        width: NotesWorkspaceNavPanel._minRowHeight,
                        height: NotesWorkspaceNavPanel._minRowHeight,
                        child: Center(
                          child: AnimatedRotation(
                            turns: isExpanded ? 0.25 : 0.0,
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            child: Icon(
                              Icons.chevron_right_rounded,
                              size: DaywellIconSize.md,
                              color: isSelected
                                  ? colorScheme.primary
                                  : (isExpanded
                                      ? semantic.textPrimary
                                      : semantic.textSecondary),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                SizedBox(
                  key: NotesWorkspaceNavPanel.folderLeafSpacerKey(folder.id),
                  width: NotesWorkspaceNavPanel._leafSpacerWidth,
                  height: NotesWorkspaceNavPanel._minRowHeight,
                ),
              Expanded(
                child: Semantics(
                  container: true,
                  button: true,
                  selected: isSelected,
                  label: selectLabel,
                  hint: hierarchyHint,
                  onTap: onSelect,
                  excludeSemantics: true,
                  child: InkWell(
                    key: NotesWorkspaceNavPanel.folderItemKey(folder.id),
                    borderRadius: radius,
                    onTap: onSelect,
                    onLongPress: _hasQuickActions && useBottomSheetActions
                        ? () => unawaited(_showFolderActionsSheet(context))
                        : null,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: NotesWorkspaceNavPanel._minRowHeight,
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          SharedDesignTokens.spacingXs,
                          SharedDesignTokens.spacingXs,
                          _hasQuickActions ? 0.0 : SharedDesignTokens.spacingSm,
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
                              child: Text(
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
                            ),
                            if (isPinned) ...[
                              const SizedBox(
                                width: SharedDesignTokens.spacingXs,
                              ),
                              Tooltip(
                                message: 'Pinned folder',
                                child: Icon(
                                  Icons.push_pin_rounded,
                                  key: NotesWorkspaceNavPanel
                                      .folderPinnedIndicatorKey(folder.id),
                                  size: 12.0,
                                  color: isSelected
                                      ? colorScheme.primary
                                      : semantic.textMuted,
                                ),
                              ),
                            ],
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
              if (_hasQuickActions) _buildQuickActionTrigger(context),
            ],
          ),
        ),
      ),
    );
  }
}

class _PinnedFolderNavRow extends StatelessWidget {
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

  const _PinnedFolderNavRow({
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
            key: NotesWorkspaceNavPanel.pinnedFolderActionsSheetKey,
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
                _FolderActionSheetTile(
                  itemKey: NotesWorkspaceNavPanel.pinnedFolderActionUnpinKey(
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
        key: NotesWorkspaceNavPanel.pinnedFolderActionsKey(folder.id),
        icon: Icons.more_horiz_rounded,
        iconSize: DaywellIconSize.sm,
        tooltip: actionsLabel,
        semanticLabel: actionsLabel,
        foregroundColor: isSelected ? colorScheme.primary : semantic.textMuted,
        onPressed: () => unawaited(_showPinnedActionsSheet(context)),
      );
    }

    return PopupMenuButton<String>(
      key: NotesWorkspaceNavPanel.pinnedFolderActionsKey(folder.id),
      tooltip: actionsLabel,
      color: semantic.card,
      onSelected: (String value) {
        if (value == 'unpin_folder') {
          onUnpin?.call();
        }
      },
      itemBuilder: (_) => <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          key: NotesWorkspaceNavPanel.pinnedFolderActionUnpinKey(folder.id),
          value: 'unpin_folder',
          height: NotesWorkspaceNavPanel._minRowHeight,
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
        width: NotesWorkspaceNavPanel._minRowHeight,
        height: NotesWorkspaceNavPanel._minRowHeight,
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
    final iconColor =
        isSelected ? colorScheme.primary : semantic.textSecondary;
    final textColor =
        isSelected ? colorScheme.onPrimaryContainer : semantic.textPrimary;
    final String selectLabel = [
      folder.name,
      if (parentPath != null) 'in $parentPath',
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
            minHeight: NotesWorkspaceNavPanel._minRowHeight,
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
                    key: NotesWorkspaceNavPanel.pinnedFolderItemKey(folder.id),
                    borderRadius: radius,
                    onTap: onSelect,
                    onLongPress: onUnpin != null && useBottomSheetActions
                        ? () => unawaited(_showPinnedActionsSheet(context))
                        : null,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: NotesWorkspaceNavPanel._minRowHeight,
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
                                  if (parentPath != null)
                                    Text(
                                      parentPath!,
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

class _FolderActionSheetTile extends StatelessWidget {
  final Key itemKey;
  final IconData icon;
  final Color iconColor;
  final String label;
  final Color textColor;
  final VoidCallback onTap;

  const _FolderActionSheetTile({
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
          minHeight: NotesWorkspaceNavPanel._minRowHeight,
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
