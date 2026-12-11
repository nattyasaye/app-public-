import 'package:flutter/material.dart';

import '../../../application/notes/notes_state.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_folder_models.dart';
import '../shared_ui_widgets.dart';
import 'notes_folder_nav_row.dart';
import 'notes_pinned_folder_nav_row.dart';
import 'notes_workspace_nav_primitives.dart';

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

  static const Key panelKey = NotesWorkspaceNavKeys.panelKey;
  static const Key allNotesKey = NotesWorkspaceNavKeys.allNotesKey;
  static const Key favoritesKey = NotesWorkspaceNavKeys.favoritesKey;
  static const Key recentKey = NotesWorkspaceNavKeys.recentKey;
  static const Key archiveSectionKey = NotesWorkspaceNavKeys.archiveSectionKey;
  static const Key archiveKey = NotesWorkspaceNavKeys.archiveKey;
  static const Key trashKey = NotesWorkspaceNavKeys.trashKey;
  static const Key closeButtonKey = NotesWorkspaceNavKeys.closeButtonKey;
  static const Key newFolderButtonKey =
      NotesWorkspaceNavKeys.newFolderButtonKey;
  static const Key pinnedFoldersSectionKey =
      NotesWorkspaceNavKeys.pinnedFoldersSectionKey;
  static const Key pinnedFolderActionsSheetKey =
      NotesWorkspaceNavKeys.pinnedFolderActionsSheetKey;
  static const Key folderActionsSheetKey =
      NotesWorkspaceNavKeys.folderActionsSheetKey;
  static const Key folderActionNewNoteKey =
      NotesWorkspaceNavKeys.folderActionNewNoteKey;
  static const Key folderActionNewSubfolderKey =
      NotesWorkspaceNavKeys.folderActionNewSubfolderKey;
  static const Key folderActionRenameKey =
      NotesWorkspaceNavKeys.folderActionRenameKey;
  static const Key folderActionMoveKey =
      NotesWorkspaceNavKeys.folderActionMoveKey;
  static const Key folderActionDeleteKey =
      NotesWorkspaceNavKeys.folderActionDeleteKey;
  static const Key folderDialogKey = NotesWorkspaceNavKeys.folderDialogKey;
  static const Key folderDialogInputKey =
      NotesWorkspaceNavKeys.folderDialogInputKey;
  static const Key folderDialogSubmitKey =
      NotesWorkspaceNavKeys.folderDialogSubmitKey;
  static const Key folderDialogCancelKey =
      NotesWorkspaceNavKeys.folderDialogCancelKey;
  static const Key folderRenameDialogKey =
      NotesWorkspaceNavKeys.folderRenameDialogKey;
  static const Key folderRenameDialogInputKey =
      NotesWorkspaceNavKeys.folderRenameDialogInputKey;
  static const Key folderRenameDialogSubmitKey =
      NotesWorkspaceNavKeys.folderRenameDialogSubmitKey;
  static const Key folderRenameDialogCancelKey =
      NotesWorkspaceNavKeys.folderRenameDialogCancelKey;
  static const Key folderMoveDialogKey =
      NotesWorkspaceNavKeys.folderMoveDialogKey;
  static const Key folderMoveRootOptionKey =
      NotesWorkspaceNavKeys.folderMoveRootOptionKey;
  static const Key folderMoveDialogSubmitKey =
      NotesWorkspaceNavKeys.folderMoveDialogSubmitKey;
  static const Key folderMoveDialogCancelKey =
      NotesWorkspaceNavKeys.folderMoveDialogCancelKey;
  static const Key folderDeleteBlockedDialogKey =
      NotesWorkspaceNavKeys.folderDeleteBlockedDialogKey;
  static const Key folderDeleteBlockedSheetKey =
      NotesWorkspaceNavKeys.folderDeleteBlockedSheetKey;
  static const Key folderDeleteBlockedMoveChildKey =
      NotesWorkspaceNavKeys.folderDeleteBlockedMoveChildKey;
  static const Key folderDeleteBlockedBackKey =
      NotesWorkspaceNavKeys.folderDeleteBlockedBackKey;
  static const Key folderDeleteDialogKey =
      NotesWorkspaceNavKeys.folderDeleteDialogKey;
  static const Key folderDeleteSheetKey =
      NotesWorkspaceNavKeys.folderDeleteSheetKey;
  static const Key folderDeleteConfirmKey =
      NotesWorkspaceNavKeys.folderDeleteConfirmKey;
  static const Key folderDeleteCancelKey =
      NotesWorkspaceNavKeys.folderDeleteCancelKey;

  static Key pinnedFolderItemKey(String folderId) =>
      NotesWorkspaceNavKeys.pinnedFolderItemKey(folderId);

  static Key pinnedFolderActionsKey(String folderId) =>
      NotesWorkspaceNavKeys.pinnedFolderActionsKey(folderId);

  static Key pinnedFolderActionUnpinKey(String folderId) =>
      NotesWorkspaceNavKeys.pinnedFolderActionUnpinKey(folderId);

  static Key folderActionPinKey(String folderId) =>
      NotesWorkspaceNavKeys.folderActionPinKey(folderId);

  static Key folderPinnedIndicatorKey(String folderId) =>
      NotesWorkspaceNavKeys.folderPinnedIndicatorKey(folderId);

  static Key folderItemKey(String folderId) =>
      NotesWorkspaceNavKeys.folderItemKey(folderId);

  static Key folderToggleKey(String folderId) =>
      NotesWorkspaceNavKeys.folderToggleKey(folderId);

  static Key folderLeafSpacerKey(String folderId) =>
      NotesWorkspaceNavKeys.folderLeafSpacerKey(folderId);

  static Key folderActionsKey(String folderId) =>
      NotesWorkspaceNavKeys.folderActionsKey(folderId);

  static Key folderMoveOptionKey(String folderId) =>
      NotesWorkspaceNavKeys.folderMoveOptionKey(folderId);

  static Key folderDeleteOptionKey(String folderId) =>
      NotesWorkspaceNavKeys.folderDeleteOptionKey(folderId);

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
        return isSelected ? Icons.menu_book_rounded : Icons.menu_book_outlined;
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

  Widget _buildScrollBody({
    required EdgeInsetsGeometry padding,
    required List<Widget> children,
  }) {
    return SingleChildScrollView(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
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
              child: _buildScrollBody(
                padding: const EdgeInsets.fromLTRB(
                  SharedDesignTokens.spacingSm,
                  SharedDesignTokens.spacingXs,
                  SharedDesignTokens.spacingSm,
                  SharedDesignTokens.spacingLg,
                ),
                children: [
                  DaywellWorkspaceNavSectionHeader(
                    label: 'QUICK ACCESS',
                    color: semantic.textMuted,
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  DaywellWorkspaceNavRow(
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
                  DaywellWorkspaceNavRow(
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
                  DaywellWorkspaceNavRow(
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
                        DaywellWorkspaceNavSectionHeader(
                          label: 'PINNED FOLDERS',
                          color: semantic.textMuted,
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        for (final folder in pinnedFolders) ...[
                          Builder(
                            builder: (_) {
                              final breadcrumbs =
                                  moduleState.folderBreadcrumbs(folder.id);
                              final String? parentPath = breadcrumbs.length > 1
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
                              return NotesPinnedFolderNavRow(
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
                  DaywellWorkspaceNavSectionHeader(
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
                      NotesFolderNavRow(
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
                        onToggleExpanded:
                            entry.hasChildren && onToggleFolderExpanded != null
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
                        DaywellWorkspaceNavSectionHeader(
                          label: 'ARCHIVE & TRASH',
                          color: semantic.textMuted,
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        if (onSelectArchive != null)
                          DaywellWorkspaceNavRow(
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
                          DaywellWorkspaceNavRow(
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
