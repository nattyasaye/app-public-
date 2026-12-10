import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_folder_models.dart';
import '../shared_ui_widgets.dart';
import 'notes_folder_actions_menu.dart';
import 'notes_workspace_nav_primitives.dart';

/// Interactive nested folder row rendered inside the `FOLDERS` tree of
/// [NotesWorkspaceNavPanel].
class NotesFolderNavRow extends StatelessWidget {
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

  const NotesFolderNavRow({
    super.key,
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

  bool get _hasQuickActions => NotesFolderActionsTrigger.hasAnyQuickAction(
        folder: folder,
        onCreateNoteInFolder: onCreateNoteInFolder,
        onCreateSubfolder: onCreateSubfolder,
        onTogglePinFolder: onTogglePinFolder,
        onRenameFolder: onRenameFolder,
        onMoveFolder: onMoveFolder,
        onDeleteFolder: onDeleteFolder,
      );

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(SharedDesignTokens.radiusSm);
    final bgColor = isSelected
        ? colorScheme.primaryContainer.withValues(alpha: 0.78)
        : semantic.surfaceSubtle;
    final iconColor = isSelected ? colorScheme.primary : semantic.textSecondary;
    final textColor =
        isSelected ? colorScheme.onPrimaryContainer : semantic.textPrimary;
    final double indentWidth = (depth * NotesWorkspaceNavKeys.depthIndentStep)
        .clamp(0.0, NotesWorkspaceNavKeys.maxDepthIndent)
        .toDouble();
    final int visibleGuideCount =
        indentWidth ~/ NotesWorkspaceNavKeys.depthIndentStep;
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
              if (indentWidth > 0)
                SizedBox(
                  width: indentWidth,
                  height: NotesWorkspaceNavKeys.minRowHeight,
                  child: Row(
                    children: [
                      for (var i = 0; i < visibleGuideCount; i++)
                        SizedBox(
                          width: NotesWorkspaceNavKeys.depthIndentStep,
                          height: NotesWorkspaceNavKeys.minRowHeight,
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
                      key: NotesWorkspaceNavKeys.folderToggleKey(folder.id),
                      borderRadius: radius,
                      onTap: onToggleExpanded,
                      child: SizedBox(
                        width: NotesWorkspaceNavKeys.minRowHeight,
                        height: NotesWorkspaceNavKeys.minRowHeight,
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
                  key: NotesWorkspaceNavKeys.folderLeafSpacerKey(folder.id),
                  width: NotesWorkspaceNavKeys.leafSpacerWidth,
                  height: NotesWorkspaceNavKeys.minRowHeight,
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
                    key: NotesWorkspaceNavKeys.folderItemKey(folder.id),
                    borderRadius: radius,
                    onTap: onSelect,
                    onLongPress: _hasQuickActions && useBottomSheetActions
                        ? () => unawaited(
                              NotesFolderActionsTrigger.showFolderActionsSheet(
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
                            )
                        : null,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: NotesWorkspaceNavKeys.minRowHeight,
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
                                  key: NotesWorkspaceNavKeys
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
              if (_hasQuickActions)
                NotesFolderActionsTrigger(
                  folder: folder,
                  isSelected: isSelected,
                  isPinned: isPinned,
                  colorScheme: colorScheme,
                  semantic: semantic,
                  textTheme: textTheme,
                  useBottomSheetActions: useBottomSheetActions,
                  onTogglePinFolder: onTogglePinFolder,
                  onCreateNoteInFolder: onCreateNoteInFolder,
                  onCreateSubfolder: onCreateSubfolder,
                  onRenameFolder: onRenameFolder,
                  onMoveFolder: onMoveFolder,
                  onDeleteFolder: onDeleteFolder,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
