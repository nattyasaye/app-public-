import 'package:flutter/material.dart';

import '../../../application/notes/notes_state.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_folder_models.dart';
import '../../../domain/notes/note_helpers.dart';
import '../shared_ui_widgets.dart';

abstract final class NotesWorkspaceEmptyStateKeys {
  static const Key folderEmptyStateKey =
      ValueKey<String>('notes_folder_empty_state');

  static Key folderEmptyChildFolderKey(String folderId) =>
      ValueKey<String>('notes_folder_empty_child_$folderId');
}

class NotesWorkspaceEmptyState extends StatelessWidget {
  final NotesModuleState moduleState;
  final VoidCallback onClearFilters;
  final VoidCallback onBrowseAllNotes;
  final void Function([String? initialFolderId]) onCreateNote;
  final ValueChanged<String> onOpenFolder;

  const NotesWorkspaceEmptyState({
    super.key,
    required this.moduleState,
    required this.onClearFilters,
    required this.onBrowseAllNotes,
    required this.onCreateNote,
    required this.onOpenFolder,
  });

  @override
  Widget build(BuildContext context) {
    final String query = moduleState.searchQuery;
    final String section = moduleState.sectionFilter;
    final String category = moduleState.categoryFilter;
    final String tagFilter = moduleState.tagFilter;
    final String dateFilter = moduleState.dateFilter;

    if (query.isNotEmpty ||
        tagFilter != 'all' ||
        dateFilter != 'all' ||
        (category != 'all' && section != 'active')) {
      final selectedFolder = moduleState.selectedFolder;
      final String searchSubtitle = selectedFolder != null
          ? 'No matching notes in "${selectedFolder.name}". Try another keyword or clear filters.'
          : 'Try another keyword or clear your active filters.';
      return DaywellEmptyState(
        icon: Icons.search_off_rounded,
        message: query.isNotEmpty
            ? 'No notes match "$query"'
            : 'No notes match your active filters',
        subtitle: searchSubtitle,
        actionLabel: 'Clear filters',
        onActionPressed: onClearFilters,
      );
    }

    if (section == 'trash') {
      return const DaywellEmptyState(
        icon: Icons.delete_outline,
        message: 'Trash is empty',
        subtitle: 'Deleted notes appear here until permanently removed.',
      );
    }

    if (section == 'archive') {
      return const DaywellEmptyState(
        icon: Icons.archive_outlined,
        message: 'No archived notes yet',
        subtitle:
            'Archive notes you want to keep for reference without cluttering your active list.',
      );
    }

    if (section == 'pinned') {
      return DaywellEmptyState(
        icon: Icons.push_pin_outlined,
        message: 'No pinned notes yet',
        subtitle: 'Pin important notes to keep them at the top of your list.',
        actionLabel: 'Create First Note',
        onActionPressed: () => onCreateNote(),
      );
    }

    if (section == 'recent') {
      return DaywellEmptyState(
        icon: Icons.history_rounded,
        message: 'No recently opened notes yet',
        subtitle:
            'Notes you open will appear here in the order you viewed them.',
        actionLabel: 'Browse All Notes',
        onActionPressed: onBrowseAllNotes,
      );
    }

    if (section == 'favorites') {
      return DaywellEmptyState(
        icon: Icons.star_outline_rounded,
        message: 'No favorite notes yet',
        subtitle: 'Star notes you revisit often for quick access.',
        actionLabel: 'Create First Note',
        onActionPressed: () => onCreateNote(),
      );
    }

    if (moduleState.selectedFolder != null) {
      final selectedFolder = moduleState.selectedFolder!;
      final childFolders = moduleState.childFoldersOf(selectedFolder.id);
      final breadcrumbs = moduleState.folderBreadcrumbs(selectedFolder.id);
      final String? parentPath = breadcrumbs.length > 1
          ? breadcrumbs
              .take(breadcrumbs.length - 1)
              .map((f) => f.name)
              .join(' / ')
          : null;
      final String baseSubtitle = parentPath != null
          ? 'In $parentPath. This folder currently contains no notes.'
          : 'This folder currently contains no notes.';
      final String subtitle = childFolders.isNotEmpty
          ? '$baseSubtitle Open a subfolder below or create a note here.'
          : '$baseSubtitle Create a note directly inside this folder.';
      final semantic = context.daywellColors;
      final colorScheme = Theme.of(context).colorScheme;
      final textTheme = Theme.of(context).textTheme;

      if (childFolders.isEmpty) {
        return KeyedSubtree(
          key: NotesWorkspaceEmptyStateKeys.folderEmptyStateKey,
          child: DaywellEmptyState(
            icon: Icons.folder_open_outlined,
            message: 'No notes in ${selectedFolder.name}',
            subtitle: subtitle,
            actionLabel: 'Create First Note',
            onActionPressed: () => onCreateNote(selectedFolder.id),
          ),
        );
      }

      return Center(
        key: NotesWorkspaceEmptyStateKeys.folderEmptyStateKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingLg,
            vertical: SharedDesignTokens.spacingXl,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.folder_open_outlined,
                    size: DaywellIconSize.hero,
                    color: semantic.textMuted,
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                Text(
                  'No notes in ${selectedFolder.name}',
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium?.copyWith(
                    color: semantic.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textMuted,
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingMd),
                DaywellButton(
                  label: 'Create First Note',
                  leadingIcon: Icons.add,
                  variant: DaywellButtonVariant.primary,
                  onPressed: () => onCreateNote(selectedFolder.id),
                ),
                const SizedBox(height: SharedDesignTokens.spacingLg),
                DaywellCard(
                  padding: const EdgeInsets.all(
                    SharedDesignTokens.spacingCompact,
                  ),
                  color: semantic.surfaceSubtle,
                  borderColor: semantic.divider,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.account_tree_outlined,
                            size: DaywellIconSize.sm,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(
                            width: SharedDesignTokens.spacingSm,
                          ),
                          Expanded(
                            child: Text(
                              'Subfolders in ${selectedFolder.name} (${childFolders.length})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DaywellTypography.label(
                                color: semantic.textSecondary,
                              ).copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      for (var i = 0; i < childFolders.length; i++) ...[
                        if (i > 0)
                          const SizedBox(height: SharedDesignTokens.spacingXs),
                        _NotesEmptyStateSubfolderTile(
                          moduleState: moduleState,
                          child: childFolders[i],
                          semantic: semantic,
                          colorScheme: colorScheme,
                          textTheme: textTheme,
                          onTap: () => onOpenFolder(childFolders[i].id),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (category != 'all') {
      return DaywellEmptyState(
        icon: Icons.folder_open_outlined,
        message: 'No notes in ${NoteDomainHelpers.formatFolderLabel(category)}',
        subtitle: 'Create a note in this folder or switch folders above.',
        actionLabel: 'Create First Note',
        onActionPressed: () => onCreateNote(),
      );
    }

    return DaywellEmptyState(
      icon: Icons.note_alt_outlined,
      message: 'No notes in this view yet',
      subtitle: 'Capture reflections, checklists, and linked references.',
      actionLabel: 'Create First Note',
      onActionPressed: () => onCreateNote(),
    );
  }
}

class _NotesEmptyStateSubfolderTile extends StatelessWidget {
  final NotesModuleState moduleState;
  final NoteFolderEntity child;
  final DaywellSemanticColors semantic;
  final ColorScheme colorScheme;
  final TextTheme textTheme;
  final VoidCallback onTap;

  const _NotesEmptyStateSubfolderTile({
    required this.moduleState,
    required this.child,
    required this.semantic,
    required this.colorScheme,
    required this.textTheme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final int directCount = moduleState.noteCountInFolder(child.id);
    final int childSubfolderCount = moduleState.childFoldersOf(child.id).length;
    final String countLabel = directCount > 0
        ? '$directCount ${directCount == 1 ? 'note' : 'notes'}'
        : (childSubfolderCount > 0
            ? '$childSubfolderCount ${childSubfolderCount == 1 ? 'subfolder' : 'subfolders'}'
            : 'Empty');
    final BorderRadius radius =
        BorderRadius.circular(SharedDesignTokens.radiusSm);

    return Semantics(
      container: true,
      button: true,
      label: 'Open subfolder ${child.name}, $countLabel',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: semantic.card,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: semantic.divider),
        ),
        child: InkWell(
          key: NotesWorkspaceEmptyStateKeys.folderEmptyChildFolderKey(child.id),
          borderRadius: radius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48.0),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SharedDesignTokens.spacingCompact,
                vertical: SharedDesignTokens.spacingSm,
              ),
              child: Row(
                children: [
                  Icon(
                    childSubfolderCount > 0
                        ? Icons.folder_copy_outlined
                        : Icons.folder_outlined,
                    size: DaywellIconSize.sm,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  Expanded(
                    child: Text(
                      child.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        color: semantic.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  Text(
                    countLabel,
                    style: DaywellTypography.caption(
                      color: semantic.textMuted,
                    ),
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: DaywellIconSize.sm,
                    color: semantic.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
