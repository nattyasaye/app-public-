import 'package:flutter/material.dart';

import '../../../application/notes/notes_state.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_folder_models.dart';
import '../shared_ui_widgets.dart';

/// Dedicated Notion-inspired Notes workspace navigation panel (Stage 3E.1).
///
/// Renders Quick Access (`All Notes`, `Favorites`, `Recently Opened`) and the
/// `Folders` section connected to [NotesModuleState.flattenedFolders].
/// Full expand/collapse and folder CRUD/context menus belong to Stages 3E.2+.
class NotesWorkspaceNavPanel extends StatelessWidget {
  static const double sidebarWidth = 248.0;
  static const double _minRowHeight = 48.0;
  static const double _depthIndentStep = 14.0;
  static const double _maxDepthIndent = 56.0;

  static const Key panelKey = ValueKey<String>('notes_nav_panel');
  static const Key allNotesKey = ValueKey<String>('notes_nav_all');
  static const Key favoritesKey = ValueKey<String>('notes_nav_favorites');
  static const Key recentKey = ValueKey<String>('notes_nav_recent');
  static const Key closeButtonKey = ValueKey<String>('notes_nav_close_btn');

  static Key folderItemKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_$folderId');

  final NotesModuleState moduleState;
  final VoidCallback onSelectAllNotes;
  final VoidCallback onSelectFavorites;
  final VoidCallback onSelectRecentlyOpened;
  final ValueChanged<String> onSelectFolder;
  final bool showCloseButton;
  final VoidCallback? onClose;

  const NotesWorkspaceNavPanel({
    super.key,
    required this.moduleState,
    required this.onSelectAllNotes,
    required this.onSelectFavorites,
    required this.onSelectRecentlyOpened,
    required this.onSelectFolder,
    this.showCloseButton = false,
    this.onClose,
  });

  IconData _folderIcon(NoteFolderEntity folder, {required bool isSelected}) {
    switch (folder.id) {
      case BuiltInNoteFolderIds.general:
        return isSelected
            ? Icons.inbox_rounded
            : Icons.inbox_outlined;
      case BuiltInNoteFolderIds.reference:
        return isSelected
            ? Icons.menu_book_rounded
            : Icons.menu_book_outlined;
      case BuiltInNoteFolderIds.reflection:
        return isSelected
            ? Icons.auto_stories_rounded
            : Icons.auto_stories_outlined;
      case BuiltInNoteFolderIds.learning:
        return isSelected
            ? Icons.school_rounded
            : Icons.school_outlined;
      default:
        return isSelected
            ? Icons.folder_rounded
            : Icons.folder_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final semantic = context.daywellColors;

    final selectedFolderId = moduleState.selectedFolderId;
    final isAllActive = selectedFolderId == null &&
        moduleState.sectionFilter == 'active' &&
        moduleState.categoryFilter == 'all';
    final isFavoritesActive = selectedFolderId == null &&
        moduleState.sectionFilter == 'favorites';
    final isRecentActive =
        selectedFolderId == null && moduleState.sectionFilter == 'recent';
    final flattened = moduleState.flattenedFolders;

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
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  if (flattened.isEmpty)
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
                    for (final entry in flattened)
                      _NavRow(
                        itemKey: folderItemKey(entry.folder.id),
                        label: entry.folder.name,
                        icon: _folderIcon(
                          entry.folder,
                          isSelected: selectedFolderId == entry.folder.id,
                        ),
                        count: moduleState.noteCountInFolder(entry.folder.id),
                        isSelected: selectedFolderId == entry.folder.id,
                        leadingIndent: (entry.depth * _depthIndentStep)
                            .clamp(0.0, _maxDepthIndent)
                            .toDouble(),
                        colorScheme: colorScheme,
                        semantic: semantic,
                        textTheme: textTheme,
                        onTap: () => onSelectFolder(entry.folder.id),
                      ),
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

  const _SectionHeader({
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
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
}

class _NavRow extends StatelessWidget {
  final Key itemKey;
  final String label;
  final IconData icon;
  final int count;
  final bool isSelected;
  final double leadingIndent;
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
    this.leadingIndent = 0.0,
    required this.colorScheme,
    required this.semantic,
    required this.textTheme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(SharedDesignTokens.radiusSm);
    final bgColor = isSelected
        ? colorScheme.primaryContainer.withValues(alpha: 0.72)
        : null;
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
          color: bgColor ?? semantic.surfaceSubtle,
          borderRadius: radius,
          child: InkWell(
            key: itemKey,
            borderRadius: radius,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: NotesWorkspaceNavPanel._minRowHeight,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  SharedDesignTokens.spacingXs + leadingIndent,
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
                              isSelected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (count > 0) ...[
                      const SizedBox(width: SharedDesignTokens.spacingXs),
                      Text(
                        '$count',
                        style: DaywellTypography.caption(
                          color: isSelected
                              ? colorScheme.onPrimaryContainer
                              : semantic.textMuted,
                        ).copyWith(
                          fontWeight:
                              isSelected ? FontWeight.w600 : FontWeight.w500,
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
