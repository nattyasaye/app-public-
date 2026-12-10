import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/notes/notes_controller.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_folder_models.dart';
import '../../../domain/notes/note_folder_tree.dart';
import '../shared_ui_widgets.dart';
import 'notes_folder_dialogs.dart';
import 'notes_workspace_nav_panel.dart';

Future<NoteFolderEntity?> showNestedFolderDeleteBlockedModal(
  BuildContext context,
  NoteFolderEntity folder,
  List<NoteFolderEntity> childFolders,
) {
  final useBottomSheet =
      MediaQuery.sizeOf(context).width < SharedDesignTokens.breakpointMedium;
  if (useBottomSheet) {
    return showModalBottomSheet<NoteFolderEntity>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SharedDesignTokens.radiusSheet),
        ),
      ),
      builder: (_) => _NestedFolderDeleteBlockedModal(
        folder: folder,
        childFolders: childFolders,
        isBottomSheet: true,
      ),
    );
  }
  return showDialog<NoteFolderEntity>(
    context: context,
    builder: (_) => _NestedFolderDeleteBlockedModal(
      folder: folder,
      childFolders: childFolders,
      isBottomSheet: false,
    ),
  );
}

class _NestedFolderDeleteBlockedModal extends StatelessWidget {
  final NoteFolderEntity folder;
  final List<NoteFolderEntity> childFolders;
  final bool isBottomSheet;

  const _NestedFolderDeleteBlockedModal({
    required this.folder,
    required this.childFolders,
    required this.isBottomSheet,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final int childCount = childFolders.length;
    final previewNames =
        childFolders.take(3).map((f) => f.name).toList(growable: false);
    final int remainingCount = childCount - previewNames.length;
    final NoteFolderEntity? singleChild =
        childCount == 1 ? childFolders.first : null;

    final bodyContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '"${folder.name}" contains $childCount child '
          '${childCount == 1 ? 'folder' : 'folders'}. Move '
          '${childCount == 1 ? 'that child folder' : 'those child folders'} '
          'elsewhere before deleting "${folder.name}".',
          style: textTheme.bodyMedium?.copyWith(
            color: semantic.textPrimary,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        const DaywellStatusBanner(
          tone: DaywellStatusTone.warning,
          title: 'Child folders must be moved first',
          message:
              'Notes will not automatically delete, merge, or move child folders.',
        ),
        if (previewNames.isNotEmpty) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          Text(
            'Child folders ($childCount): '
            '${previewNames.join(', ')}'
            '${remainingCount > 0 ? ' (+$remainingCount more)' : ''}',
            style: DaywellTypography.caption(
              color: semantic.textSecondary,
            ),
          ),
        ],
      ],
    );

    if (isBottomSheet) {
      return SafeArea(
        child: Padding(
          key: NotesWorkspaceNavPanel.folderDeleteBlockedSheetKey,
          padding: EdgeInsets.fromLTRB(
            SharedDesignTokens.spacingMd,
            SharedDesignTokens.spacingMd,
            SharedDesignTokens.spacingMd,
            MediaQuery.of(context).viewInsets.bottom +
                SharedDesignTokens.spacingMd,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.folder_copy_outlined,
                    size: DaywellIconSize.md,
                    color: colorScheme.error,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  Expanded(
                    child: Text(
                      'Cannot Delete Folder',
                      style: DaywellTypography.fromToken(
                        SharedDesignTokens.typeTitle,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ),
                  DaywellIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              bodyContent,
              const SizedBox(height: SharedDesignTokens.spacingMd),
              Row(
                children: [
                  Expanded(
                    child: DaywellButton(
                      key: NotesWorkspaceNavPanel.folderDeleteBlockedBackKey,
                      label: 'Back to Folders',
                      variant: singleChild != null
                          ? DaywellButtonVariant.outlined
                          : DaywellButtonVariant.primary,
                      size: DaywellButtonSize.regular,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  if (singleChild != null) ...[
                    const SizedBox(width: SharedDesignTokens.spacingSm),
                    Expanded(
                      child: DaywellButton(
                        key: NotesWorkspaceNavPanel
                            .folderDeleteBlockedMoveChildKey,
                        label: 'Move Child Folder',
                        variant: DaywellButtonVariant.primary,
                        size: DaywellButtonSize.regular,
                        onPressed: () => Navigator.of(context).pop(singleChild),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      );
    }

    return AlertDialog(
      key: NotesWorkspaceNavPanel.folderDeleteBlockedDialogKey,
      title: const Text('Cannot Delete Folder'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SizedBox(
          width: double.maxFinite,
          child: bodyContent,
        ),
      ),
      actions: [
        DaywellButton(
          key: NotesWorkspaceNavPanel.folderDeleteBlockedBackKey,
          label: 'Back to Folders',
          variant: singleChild != null
              ? DaywellButtonVariant.text
              : DaywellButtonVariant.primary,
          size: DaywellButtonSize.compact,
          onPressed: () => Navigator.of(context).pop(),
        ),
        if (singleChild != null)
          DaywellButton(
            key: NotesWorkspaceNavPanel.folderDeleteBlockedMoveChildKey,
            label: 'Move Child Folder',
            variant: DaywellButtonVariant.primary,
            size: DaywellButtonSize.compact,
            onPressed: () => Navigator.of(context).pop(singleChild),
          ),
      ],
    );
  }
}

Future<({bool deleted, String folderName, String destinationId})?>
    showNestedFolderDeleteConfirmationModal(
  BuildContext context,
  NotesController controller,
  NoteFolderEntity folder,
) {
  final useBottomSheet =
      MediaQuery.sizeOf(context).width < SharedDesignTokens.breakpointMedium;
  if (useBottomSheet) {
    return showModalBottomSheet<
        ({bool deleted, String folderName, String destinationId})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SharedDesignTokens.radiusSheet),
        ),
      ),
      builder: (_) => _NestedFolderDeleteModal(
        controller: controller,
        folder: folder,
        isBottomSheet: true,
      ),
    );
  }
  return showDialog<({bool deleted, String folderName, String destinationId})>(
    context: context,
    builder: (_) => _NestedFolderDeleteModal(
      controller: controller,
      folder: folder,
      isBottomSheet: false,
    ),
  );
}

class _NestedFolderDeleteModal extends StatefulWidget {
  final NotesController controller;
  final NoteFolderEntity folder;
  final bool isBottomSheet;

  const _NestedFolderDeleteModal({
    required this.controller,
    required this.folder,
    required this.isBottomSheet,
  });

  @override
  State<_NestedFolderDeleteModal> createState() =>
      _NestedFolderDeleteModalState();
}

class _NestedFolderDeleteModalState extends State<_NestedFolderDeleteModal> {
  String? _selectedDestinationId;
  String? _errorText;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    final folders = widget.controller.state.folders;
    final parentId = widget.folder.parentId?.trim();
    final hasValidParent = parentId != null &&
        parentId.isNotEmpty &&
        parentId != widget.folder.id &&
        folders.any((f) => f.id == parentId);
    if (hasValidParent) {
      _selectedDestinationId = parentId;
    } else if (widget.folder.id != BuiltInNoteFolderIds.general &&
        folders.any((f) => f.id == BuiltInNoteFolderIds.general)) {
      _selectedDestinationId = BuiltInNoteFolderIds.general;
    } else {
      final firstEligible = NoteFolderTree.flattenTree(folders)
          .where((e) => e.folder.id != widget.folder.id)
          .firstOrNull;
      _selectedDestinationId = firstEligible?.folder.id;
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final liveFolder =
        widget.controller.getFolderById(widget.folder.id) ?? widget.folder;
    if (BuiltInNoteFolderIds.isProtectedSystemId(widget.folder.id) ||
        !NoteFolderTree.canDeleteFolder(liveFolder)) {
      setState(() {
        _errorText =
            'Built-in system folder "${liveFolder.name}" cannot be deleted.';
      });
      return;
    }
    final childCount = widget.controller.state.folders
        .where((f) => f.parentId == widget.folder.id)
        .length;
    if (childCount > 0) {
      setState(() {
        _errorText = 'Cannot delete "${liveFolder.name}" while it contains '
            '$childCount child ${childCount == 1 ? 'folder' : 'folders'}. '
            'Move child folders elsewhere first.';
      });
      return;
    }
    final destId = _selectedDestinationId?.trim();
    if (destId == null || destId.isEmpty) {
      setState(() {
        _errorText = 'Choose a destination folder for this folder\'s notes.';
      });
      return;
    }
    if (destId == widget.folder.id) {
      setState(() {
        _errorText = 'Cannot move notes to the folder being deleted.';
      });
      return;
    }
    if (widget.controller.getFolderById(destId) == null) {
      setState(() {
        _errorText =
            'Destination folder no longer exists. Choose another folder.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    final res = await widget.controller.deleteNestedFolder(
      widget.folder.id,
      reassignNotesToFolderId: destId,
      selectDestinationOnDelete: true,
    );
    if (!mounted) return;
    if (!res.ok) {
      setState(() {
        _isSubmitting = false;
        _errorText = res.errorMessage ?? 'Could not delete folder.';
      });
      return;
    }
    Navigator.of(context).pop((
      deleted: true,
      folderName: liveFolder.name,
      destinationId: destId,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final semantic = context.daywellColors;
        final colorScheme = Theme.of(context).colorScheme;
        final textTheme = Theme.of(context).textTheme;
        final allFolders = widget.controller.state.folders;
        final liveFolder =
            widget.controller.getFolderById(widget.folder.id) ?? widget.folder;
        final bool isProtected =
            BuiltInNoteFolderIds.isProtectedSystemId(widget.folder.id) ||
                !NoteFolderTree.canDeleteFolder(liveFolder);
        final int childCount =
            allFolders.where((f) => f.parentId == widget.folder.id).length;
        final eligibleEntries = NoteFolderTree.flattenTree(allFolders)
            .where((entry) => entry.folder.id != widget.folder.id)
            .toList(growable: false);
        final int directNoteCount = widget.controller.state.notes
            .where((n) => n.folderId == widget.folder.id)
            .length;
        final NoteFolderEntity? selectedDestFolder =
            _selectedDestinationId != null
                ? allFolders
                    .where((f) => f.id == _selectedDestinationId)
                    .firstOrNull
                : null;

        final Widget? errorBanner;
        if (isProtected) {
          errorBanner = DaywellStatusBanner(
            tone: DaywellStatusTone.error,
            title: 'Cannot delete folder',
            message:
                'Built-in system folder "${liveFolder.name}" cannot be deleted.',
          );
        } else if (childCount > 0) {
          errorBanner = DaywellStatusBanner(
            tone: DaywellStatusTone.error,
            title: 'Child folders present',
            message: 'Cannot delete "${liveFolder.name}" while it contains '
                '$childCount child ${childCount == 1 ? 'folder' : 'folders'}. '
                'Move child folders elsewhere first.',
          );
        } else if (_errorText != null) {
          errorBanner = DaywellStatusBanner(
            tone: DaywellStatusTone.error,
            liveRegion: true,
            title: 'Cannot delete folder',
            message: _errorText!,
          );
        } else {
          errorBanner = null;
        }

        final Widget destinationList = eligibleEntries.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(
                  vertical: SharedDesignTokens.spacingMd,
                ),
                child: DaywellEmptyState(
                  icon: Icons.folder_off_outlined,
                  message: 'No destination folders available.',
                ),
              )
            : ListView.builder(
                shrinkWrap: !widget.isBottomSheet,
                itemCount: eligibleEntries.length,
                itemBuilder: (_, index) {
                  final entry = eligibleEntries[index];
                  final bool isParent = entry.folder.id == liveFolder.parentId;
                  final String? breadcrumbText;
                  if (isParent) {
                    breadcrumbText = entry.depth > 0
                        ? '${entry.breadcrumbNames.join(' / ')} · Parent folder'
                        : 'Parent folder';
                  } else if (entry.depth > 0) {
                    breadcrumbText = entry.breadcrumbNames.join(' / ');
                  } else {
                    breadcrumbText = null;
                  }
                  return NotesMoveDestinationOptionTile(
                    itemKey: NotesWorkspaceNavPanel.folderDeleteOptionKey(
                      entry.folder.id,
                    ),
                    label: entry.folder.name,
                    breadcrumbText: breadcrumbText,
                    depth: entry.depth,
                    icon: notesFolderDestinationIcon(entry.folder),
                    isSelected: _selectedDestinationId == entry.folder.id,
                    isCurrent: false,
                    enabled: !_isSubmitting && !isProtected && childCount == 0,
                    semantic: semantic,
                    colorScheme: colorScheme,
                    textTheme: textTheme,
                    onTap: () {
                      setState(() {
                        _selectedDestinationId = entry.folder.id;
                        _errorText = null;
                      });
                    },
                  );
                },
              );

        final Widget introSection = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Delete "${liveFolder.name}"?',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodyMedium?.copyWith(
                color: semantic.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(
              'Deleting this folder will not delete its notes. '
              '${directNoteCount > 0 ? '$directNoteCount direct ${directNoteCount == 1 ? 'note' : 'notes'} (including archived and trashed notes) will move safely to ' : 'Choose where any notes in this folder should go — currently moving to '}'
              '${selectedDestFolder != null ? '"${selectedDestFolder.name}".' : 'the selected destination.'}',
              style: DaywellTypography.caption(
                color: semantic.textSecondary,
              ),
            ),
            const SizedBox(height: SharedDesignTokens.spacingCompact),
            Text(
              'Move notes to:',
              style: DaywellTypography.caption(
                color: semantic.textMuted,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
          ],
        );

        final bool canConfirm = !_isSubmitting &&
            !isProtected &&
            childCount == 0 &&
            eligibleEntries.isNotEmpty &&
            _selectedDestinationId != null;

        if (widget.isBottomSheet) {
          final double maxSheetHeight =
              (MediaQuery.sizeOf(context).height * 0.80)
                  .clamp(340.0, 640.0)
                  .toDouble();
          return SafeArea(
            child: ConstrainedBox(
              key: NotesWorkspaceNavPanel.folderDeleteSheetKey,
              constraints: BoxConstraints(maxHeight: maxSheetHeight),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  SharedDesignTokens.spacingMd,
                  SharedDesignTokens.spacingMd,
                  SharedDesignTokens.spacingMd,
                  MediaQuery.of(context).viewInsets.bottom +
                      SharedDesignTokens.spacingMd,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.folder_delete_outlined,
                          size: DaywellIconSize.md,
                          color: colorScheme.error,
                        ),
                        const SizedBox(width: SharedDesignTokens.spacingSm),
                        Expanded(
                          child: Text(
                            'Delete Folder',
                            style: DaywellTypography.fromToken(
                              SharedDesignTokens.typeTitle,
                              color: semantic.textPrimary,
                            ),
                          ),
                        ),
                        DaywellIconButton(
                          icon: Icons.close_rounded,
                          tooltip: 'Close',
                          onPressed: _isSubmitting
                              ? null
                              : () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    introSection,
                    Flexible(child: destinationList),
                    if (errorBanner != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      errorBanner,
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Row(
                      children: [
                        Expanded(
                          child: DaywellButton(
                            key: NotesWorkspaceNavPanel.folderDeleteCancelKey,
                            label: 'Cancel',
                            variant: DaywellButtonVariant.outlined,
                            size: DaywellButtonSize.regular,
                            onPressed: _isSubmitting
                                ? null
                                : () => Navigator.of(context).pop(),
                          ),
                        ),
                        const SizedBox(width: SharedDesignTokens.spacingSm),
                        Expanded(
                          child: DaywellButton(
                            key: NotesWorkspaceNavPanel.folderDeleteConfirmKey,
                            label: 'Delete Folder',
                            variant: DaywellButtonVariant.destructive,
                            size: DaywellButtonSize.regular,
                            isLoading: _isSubmitting,
                            onPressed:
                                canConfirm ? () => unawaited(_submit()) : null,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return AlertDialog(
          key: NotesWorkspaceNavPanel.folderDeleteDialogKey,
          title: const Text('Delete Folder'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  introSection,
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: destinationList,
                  ),
                  if (errorBanner != null) ...[
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    errorBanner,
                  ],
                ],
              ),
            ),
          ),
          actions: [
            DaywellButton(
              key: NotesWorkspaceNavPanel.folderDeleteCancelKey,
              label: 'Cancel',
              variant: DaywellButtonVariant.text,
              size: DaywellButtonSize.compact,
              onPressed:
                  _isSubmitting ? null : () => Navigator.of(context).pop(),
            ),
            DaywellButton(
              key: NotesWorkspaceNavPanel.folderDeleteConfirmKey,
              label: 'Delete Folder',
              variant: DaywellButtonVariant.destructive,
              size: DaywellButtonSize.compact,
              isLoading: _isSubmitting,
              onPressed: canConfirm ? () => unawaited(_submit()) : null,
            ),
          ],
        );
      },
    );
  }
}
