import 'dart:async';
import 'dart:convert';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/date/shared_date.dart';
import '../../core/shared_foundation.dart';
import '../../core/theme/daywell_theme.dart';
import '../../domain/calendar/calendar_models.dart';
import '../../domain/notes/calendar_notes_helpers.dart';
import '../../domain/notes/note_document_codec.dart';
import '../../domain/notes/note_folder_models.dart';
import '../../domain/notes/note_folder_tree.dart';
import '../../domain/notes/note_helpers.dart';
import '../../domain/notes/note_links.dart';
import '../../domain/notes/note_models.dart';
import '../../domain/notes/project_notes_helpers.dart';
import '../../domain/notes/task_notes_helpers.dart';
import '../../domain/tasks/task_models.dart';
import '../../application/calendar/calendar_controller.dart';
import '../../application/notes/notes_controller.dart';
import '../../application/notes/notes_state.dart';
import '../../application/projects/projects_controller.dart';
import '../../application/tasks/tasks_controller.dart';
import '../../services/export/note_markdown_io_service.dart';
import '../app_state.dart';
import '../widgets/notes/appflowy_markdown_codec.dart';
import '../widgets/notes/daywell_appflowy_note_editor.dart';
import '../widgets/notes/daywell_notes_formatting_toolbar.dart';
import '../widgets/notes/notes_workspace_nav_panel.dart';
import '../shell/daywell_shell_routes.dart';
import '../widgets/shared_ui_widgets.dart';

typedef _NoteDraftSnapshot = ({
  int revision,
  String title,
  String content,
  String category,
  String? folderId,
  List<String> tags,
  String? projectId,
  String? linkedModule,
  String? linkedId,
});

typedef _NarrowEditorRouteEntry = ({
  ModalRoute<void> route,
  GlobalKey<_NoteEditorSurfaceState> editorKey,
});

String _formatFolderLabel(String category) {
  return NoteDomainHelpers.formatFolderLabel(category);
}

Future<String?> _showNotesFolderNameDialog(
  BuildContext context,
  NotesController controller, {
  String? oldName,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _NotesFolderNameDialog(
      controller: controller,
      oldName: oldName,
    ),
  );
}

class _NotesFolderNameDialog extends StatefulWidget {
  final NotesController controller;
  final String? oldName;

  const _NotesFolderNameDialog({
    required this.controller,
    this.oldName,
  });

  @override
  State<_NotesFolderNameDialog> createState() => _NotesFolderNameDialogState();
}

class _NotesFolderNameDialogState extends State<_NotesFolderNameDialog> {
  late final TextEditingController _ctrl;
  String? _errorText;

  bool get _isRename => widget.oldName != null;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: _isRename ? _formatFolderLabel(widget.oldName!) : '',
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isRename) {
      final res = await widget.controller.renameFolder(
        widget.oldName!,
        _ctrl.text,
      );
      if (!mounted) return;
      if (!res.ok || res.folder == null) {
        setState(
          () => _errorText = res.errorMessage ?? 'Could not rename folder.',
        );
        return;
      }
      Navigator.pop(context, res.folder);
    } else {
      final res = await widget.controller.createFolder(_ctrl.text);
      if (!mounted) return;
      if (!res.ok || res.folder == null) {
        setState(
          () => _errorText = res.errorMessage ?? 'Could not create folder.',
        );
        return;
      }
      Navigator.pop(context, res.folder);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isRename ? 'Rename Folder' : 'New Folder'),
      content: SingleChildScrollView(
        child: DaywellTextField(
          controller: _ctrl,
          label: 'Folder name',
          hintText: 'e.g. Research',
          errorText: _errorText,
          autofocus: true,
          onChanged: (_) {
            if (_errorText != null) {
              setState(() => _errorText = null);
            }
          },
        ),
      ),
      actions: [
        DaywellButton(
          label: 'Cancel',
          variant: DaywellButtonVariant.text,
          size: DaywellButtonSize.compact,
          onPressed: () => Navigator.pop(context),
        ),
        DaywellButton(
          label: _isRename ? 'Rename' : 'Create',
          variant: DaywellButtonVariant.primary,
          size: DaywellButtonSize.compact,
          onPressed: () => unawaited(_submit()),
        ),
      ],
    );
  }
}

Future<NoteFolderEntity?> _showNestedFolderCreationDialog(
  BuildContext context,
  NotesController controller, {
  NoteFolderEntity? parentFolder,
}) {
  return showDialog<NoteFolderEntity>(
    context: context,
    builder: (_) => _NestedFolderCreationDialog(
      controller: controller,
      parentFolder: parentFolder,
    ),
  );
}

class _NestedFolderCreationDialog extends StatefulWidget {
  final NotesController controller;
  final NoteFolderEntity? parentFolder;

  const _NestedFolderCreationDialog({
    required this.controller,
    this.parentFolder,
  });

  @override
  State<_NestedFolderCreationDialog> createState() =>
      _NestedFolderCreationDialogState();
}

class _NestedFolderCreationDialogState
    extends State<_NestedFolderCreationDialog> {
  final TextEditingController _ctrl = TextEditingController();
  String? _errorText;
  bool _isSubmitting = false;

  bool get _isSubfolder => widget.parentFolder != null;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final trimmed = _ctrl.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = 'Folder name cannot be empty.');
      return;
    }
    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });
    final res = await widget.controller.createNestedFolder(
      name: _ctrl.text,
      parentId: widget.parentFolder?.id,
    );
    if (!mounted) return;
    if (!res.ok || res.folder == null) {
      setState(() {
        _isSubmitting = false;
        _errorText = res.errorMessage ?? 'Could not create folder.';
      });
      return;
    }
    Navigator.of(context).pop(res.folder);
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      key: NotesWorkspaceNavPanel.folderDialogKey,
      title: Text(_isSubfolder ? 'New Subfolder' : 'New Folder'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isSubfolder) ...[
              Row(
                children: [
                  Icon(
                    Icons.subdirectory_arrow_right_rounded,
                    size: DaywellIconSize.sm,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Expanded(
                    child: Text(
                      'Inside ${widget.parentFolder!.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DaywellTypography.caption(
                        color: semantic.textSecondary,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingCompact),
            ],
            DaywellTextField(
              key: NotesWorkspaceNavPanel.folderDialogInputKey,
              controller: _ctrl,
              enabled: !_isSubmitting,
              label: _isSubfolder ? 'Subfolder name' : 'Folder name',
              hintText: _isSubfolder ? 'e.g. Specs' : 'e.g. Work',
              errorText: _errorText,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => unawaited(_submit()),
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() => _errorText = null);
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        DaywellButton(
          key: NotesWorkspaceNavPanel.folderDialogCancelKey,
          label: 'Cancel',
          variant: DaywellButtonVariant.text,
          size: DaywellButtonSize.compact,
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
        ),
        DaywellButton(
          key: NotesWorkspaceNavPanel.folderDialogSubmitKey,
          label: 'Create',
          variant: DaywellButtonVariant.primary,
          size: DaywellButtonSize.compact,
          isLoading: _isSubmitting,
          onPressed: _isSubmitting ? null : () => unawaited(_submit()),
        ),
      ],
    );
  }
}

Future<NoteFolderEntity?> _showNestedFolderRenameDialog(
  BuildContext context,
  NotesController controller,
  NoteFolderEntity folder,
) {
  return showDialog<NoteFolderEntity>(
    context: context,
    builder: (_) => _NestedFolderRenameDialog(
      controller: controller,
      folder: folder,
    ),
  );
}

class _NestedFolderRenameDialog extends StatefulWidget {
  final NotesController controller;
  final NoteFolderEntity folder;

  const _NestedFolderRenameDialog({
    required this.controller,
    required this.folder,
  });

  @override
  State<_NestedFolderRenameDialog> createState() =>
      _NestedFolderRenameDialogState();
}

class _NestedFolderRenameDialogState extends State<_NestedFolderRenameDialog> {
  late final TextEditingController _ctrl;
  String? _errorText;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.folder.name);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (BuiltInNoteFolderIds.isProtectedSystemId(widget.folder.id) ||
        !NoteFolderTree.canRenameFolder(widget.folder)) {
      setState(() {
        _errorText =
            'Built-in system folder "${widget.folder.name}" cannot be renamed.';
      });
      return;
    }
    final trimmed = _ctrl.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = 'Folder name cannot be empty.');
      return;
    }
    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });
    final res = await widget.controller.renameNestedFolder(
      folderId: widget.folder.id,
      newName: trimmed,
    );
    if (!mounted) return;
    if (!res.ok || res.folder == null) {
      setState(() {
        _isSubmitting = false;
        _errorText = res.errorMessage ?? 'Could not rename folder.';
      });
      return;
    }
    Navigator.of(context).pop(res.folder);
  }

  @override
  Widget build(BuildContext context) {
    final bool isProtected =
        BuiltInNoteFolderIds.isProtectedSystemId(widget.folder.id) ||
            !NoteFolderTree.canRenameFolder(widget.folder);
    return AlertDialog(
      key: NotesWorkspaceNavPanel.folderRenameDialogKey,
      title: const Text('Rename Folder'),
      content: SingleChildScrollView(
        child: DaywellTextField(
          key: NotesWorkspaceNavPanel.folderRenameDialogInputKey,
          controller: _ctrl,
          enabled: !_isSubmitting && !isProtected,
          label: 'Folder name',
          hintText: 'e.g. Work',
          errorText: isProtected
              ? 'Built-in system folder "${widget.folder.name}" cannot be renamed.'
              : _errorText,
          autofocus: !isProtected,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => unawaited(_submit()),
          onChanged: (_) {
            if (_errorText != null) {
              setState(() => _errorText = null);
            }
          },
        ),
      ),
      actions: [
        DaywellButton(
          key: NotesWorkspaceNavPanel.folderRenameDialogCancelKey,
          label: 'Cancel',
          variant: DaywellButtonVariant.text,
          size: DaywellButtonSize.compact,
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
        ),
        DaywellButton(
          key: NotesWorkspaceNavPanel.folderRenameDialogSubmitKey,
          label: 'Save',
          variant: DaywellButtonVariant.primary,
          size: DaywellButtonSize.compact,
          isLoading: _isSubmitting,
          onPressed:
              _isSubmitting || isProtected ? null : () => unawaited(_submit()),
        ),
      ],
    );
  }
}

Future<NoteFolderEntity?> _showNestedFolderMoveDialog(
  BuildContext context,
  NotesController controller,
  NoteFolderEntity folder,
) {
  return showDialog<NoteFolderEntity>(
    context: context,
    builder: (_) => _NestedFolderMoveDialog(
      controller: controller,
      folder: folder,
    ),
  );
}

class _NestedFolderMoveDialog extends StatefulWidget {
  final NotesController controller;
  final NoteFolderEntity folder;

  const _NestedFolderMoveDialog({
    required this.controller,
    required this.folder,
  });

  @override
  State<_NestedFolderMoveDialog> createState() =>
      _NestedFolderMoveDialogState();
}

class _NestedFolderMoveDialogState extends State<_NestedFolderMoveDialog> {
  late String? _selectedParentId;
  String? _errorText;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _selectedParentId = widget.folder.parentId;
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (BuiltInNoteFolderIds.isProtectedSystemId(widget.folder.id) ||
        !NoteFolderTree.canMoveFolder(widget.folder)) {
      setState(() {
        _errorText =
            'Built-in system folder "${widget.folder.name}" cannot be moved.';
      });
      return;
    }
    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });
    final res = await widget.controller.moveNestedFolder(
      folderId: widget.folder.id,
      newParentId: _selectedParentId,
    );
    if (!mounted) return;
    if (!res.ok || res.folder == null) {
      setState(() {
        _isSubmitting = false;
        _errorText = res.errorMessage ?? 'Could not move folder.';
      });
      return;
    }
    Navigator.of(context).pop(res.folder);
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final allFolders = widget.controller.state.folders;
    final bool isProtected =
        BuiltInNoteFolderIds.isProtectedSystemId(widget.folder.id) ||
            !NoteFolderTree.canMoveFolder(widget.folder);
    final excludedIds = <String>{
      widget.folder.id,
      ...NoteFolderTree.getDescendantIds(allFolders, widget.folder.id),
    };
    final eligibleEntries = NoteFolderTree.flattenTree(allFolders)
        .where((entry) => !excludedIds.contains(entry.folder.id))
        .toList(growable: false);

    final String currentLocationLabel;
    if (widget.folder.parentId == null) {
      currentLocationLabel = 'Current location: Root level';
    } else {
      final path = NoteFolderTree.getBreadcrumbPath(
        allFolders,
        widget.folder.parentId!,
      );
      currentLocationLabel = path.isNotEmpty
          ? 'Current location: ${path.map((f) => f.name).join(' / ')}'
          : 'Current location: Unassigned';
    }

    return AlertDialog(
      key: NotesWorkspaceNavPanel.folderMoveDialogKey,
      title: const Text('Move Folder'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Choose a destination for "${widget.folder.name}"',
                style: textTheme.bodyMedium?.copyWith(
                  color: semantic.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Text(
                currentLocationLabel,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: DaywellTypography.caption(
                  color: semantic.textSecondary,
                ),
              ),
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    _MoveDestinationOptionTile(
                      itemKey: NotesWorkspaceNavPanel.folderMoveRootOptionKey,
                      label: 'Root level',
                      depth: 0,
                      icon: Icons.workspaces_outlined,
                      isSelected: _selectedParentId == null,
                      isCurrent: widget.folder.parentId == null,
                      enabled: !_isSubmitting && !isProtected,
                      semantic: semantic,
                      colorScheme: colorScheme,
                      textTheme: textTheme,
                      onTap: () {
                        setState(() {
                          _selectedParentId = null;
                          _errorText = null;
                        });
                      },
                    ),
                    for (final entry in eligibleEntries)
                      _MoveDestinationOptionTile(
                        itemKey: NotesWorkspaceNavPanel.folderMoveOptionKey(
                          entry.folder.id,
                        ),
                        label: entry.folder.name,
                        breadcrumbText: entry.depth > 0
                            ? entry.breadcrumbNames.join(' / ')
                            : null,
                        depth: entry.depth,
                        icon: Icons.folder_outlined,
                        isSelected: _selectedParentId == entry.folder.id,
                        isCurrent: widget.folder.parentId == entry.folder.id,
                        enabled: !_isSubmitting && !isProtected,
                        semantic: semantic,
                        colorScheme: colorScheme,
                        textTheme: textTheme,
                        onTap: () {
                          setState(() {
                            _selectedParentId = entry.folder.id;
                            _errorText = null;
                          });
                        },
                      ),
                  ],
                ),
              ),
              if (isProtected) ...[
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                DaywellStatusBanner(
                  tone: DaywellStatusTone.error,
                  title: 'Cannot move folder',
                  message:
                      'Built-in system folder "${widget.folder.name}" cannot be moved.',
                ),
              ] else if (_errorText != null) ...[
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                DaywellStatusBanner(
                  tone: DaywellStatusTone.error,
                  liveRegion: true,
                  title: 'Cannot move folder',
                  message: _errorText!,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        DaywellButton(
          key: NotesWorkspaceNavPanel.folderMoveDialogCancelKey,
          label: 'Cancel',
          variant: DaywellButtonVariant.text,
          size: DaywellButtonSize.compact,
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
        ),
        DaywellButton(
          key: NotesWorkspaceNavPanel.folderMoveDialogSubmitKey,
          label: 'Move',
          variant: DaywellButtonVariant.primary,
          size: DaywellButtonSize.compact,
          isLoading: _isSubmitting,
          onPressed:
              _isSubmitting || isProtected ? null : () => unawaited(_submit()),
        ),
      ],
    );
  }
}

IconData _folderDestinationIcon(NoteFolderEntity folder) {
  switch (folder.id) {
    case BuiltInNoteFolderIds.general:
      return Icons.inbox_outlined;
    case BuiltInNoteFolderIds.reference:
      return Icons.menu_book_outlined;
    case BuiltInNoteFolderIds.reflection:
      return Icons.auto_stories_outlined;
    case BuiltInNoteFolderIds.learning:
      return Icons.school_outlined;
    default:
      return Icons.folder_outlined;
  }
}

Future<NoteFolderEntity?> _showNestedFolderDeleteBlockedModal(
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
    _showNestedFolderDeleteConfirmationModal(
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
                  return _MoveDestinationOptionTile(
                    itemKey: NotesWorkspaceNavPanel.folderDeleteOptionKey(
                      entry.folder.id,
                    ),
                    label: entry.folder.name,
                    breadcrumbText: breadcrumbText,
                    depth: entry.depth,
                    icon: _folderDestinationIcon(entry.folder),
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

class _MoveDestinationOptionTile extends StatelessWidget {
  final Key itemKey;
  final String label;
  final String? breadcrumbText;
  final int depth;
  final IconData icon;
  final bool isSelected;
  final bool isCurrent;
  final bool enabled;
  final DaywellSemanticColors semantic;
  final ColorScheme colorScheme;
  final TextTheme textTheme;
  final VoidCallback onTap;

  const _MoveDestinationOptionTile({
    required this.itemKey,
    required this.label,
    this.breadcrumbText,
    required this.depth,
    required this.icon,
    required this.isSelected,
    required this.isCurrent,
    required this.enabled,
    required this.semantic,
    required this.colorScheme,
    required this.textTheme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(SharedDesignTokens.radiusSm);
    final double indentWidth = (depth * 14.0).clamp(0.0, 56.0).toDouble();
    final Color bgColor = isSelected
        ? colorScheme.primaryContainer.withValues(alpha: 0.65)
        : semantic.canvas;
    final Color fgColor =
        isSelected ? colorScheme.onPrimaryContainer : semantic.textPrimary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 2.0),
      child: Semantics(
        container: true,
        button: true,
        selected: isSelected,
        label: isCurrent ? '$label (Current)' : label,
        onTap: enabled ? onTap : null,
        excludeSemantics: true,
        child: Material(
          color: bgColor,
          borderRadius: radius,
          child: InkWell(
            key: itemKey,
            borderRadius: radius,
            onTap: enabled ? onTap : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48.0),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  SharedDesignTokens.spacingSm + indentWidth,
                  SharedDesignTokens.spacingXs,
                  SharedDesignTokens.spacingSm,
                  SharedDesignTokens.spacingXs,
                ),
                child: Row(
                  children: [
                    Icon(
                      icon,
                      size: DaywellIconSize.sm,
                      color: isSelected
                          ? colorScheme.primary
                          : semantic.textSecondary,
                    ),
                    const SizedBox(width: SharedDesignTokens.spacingSm),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyMedium?.copyWith(
                              color: fgColor,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                          if (breadcrumbText != null)
                            Text(
                              breadcrumbText!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DaywellTypography.caption(
                                color: semantic.textMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (isCurrent) ...[
                      const SizedBox(width: SharedDesignTokens.spacingXs),
                      Text(
                        'Current',
                        style: DaywellTypography.caption(
                          color: semantic.textMuted,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(width: SharedDesignTokens.spacingSm),
                    Icon(
                      isSelected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: DaywellIconSize.sm,
                      color:
                          isSelected ? colorScheme.primary : semantic.textMuted,
                    ),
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

class _FolderBreadcrumbBar extends StatefulWidget {
  final List<NoteFolderEntity> breadcrumbs;
  final bool isCompact;
  final VoidCallback onSelectAllNotes;
  final ValueChanged<String> onSelectFolder;

  const _FolderBreadcrumbBar({
    required this.breadcrumbs,
    required this.isCompact,
    required this.onSelectAllNotes,
    required this.onSelectFolder,
  });

  @override
  State<_FolderBreadcrumbBar> createState() => _FolderBreadcrumbBarState();
}

class _FolderBreadcrumbBarState extends State<_FolderBreadcrumbBar> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scheduleScrollToCurrent();
  }

  @override
  void didUpdateWidget(covariant _FolderBreadcrumbBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final prevId =
        oldWidget.breadcrumbs.isNotEmpty ? oldWidget.breadcrumbs.last.id : null;
    final nextId =
        widget.breadcrumbs.isNotEmpty ? widget.breadcrumbs.last.id : null;
    if (prevId != nextId ||
        oldWidget.breadcrumbs.length != widget.breadcrumbs.length) {
      _scheduleScrollToCurrent();
    }
  }

  void _scheduleScrollToCurrent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent > 0) {
        _scrollController.jumpTo(maxExtent);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(SharedDesignTokens.radiusSm);
    final fullPathText =
        'All Notes / ${widget.breadcrumbs.map((f) => f.name).join(' / ')}';
    final double maxAncestorWidth = widget.isCompact ? 132.0 : 180.0;
    final double maxCurrentWidth = widget.isCompact ? 164.0 : 216.0;

    return Padding(
      key: NotesView.folderBreadcrumbsBarKey,
      padding: EdgeInsets.fromLTRB(
        SharedDesignTokens.spacingMd,
        widget.isCompact ? SharedDesignTokens.spacingXs : 2.0,
        SharedDesignTokens.spacingMd,
        0,
      ),
      child: Semantics(
        container: true,
        label: 'Folder path: $fullPathText',
        child: SingleChildScrollView(
          controller: _scrollController,
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                container: true,
                button: true,
                selected: false,
                label: 'All Notes, return to root notes view',
                onTap: widget.onSelectAllNotes,
                excludeSemantics: true,
                child: Tooltip(
                  message: 'All Notes',
                  child: InkWell(
                    key: NotesView.folderBreadcrumbRootKey,
                    borderRadius: radius,
                    onTap: widget.onSelectAllNotes,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48.0),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: SharedDesignTokens.spacingSm,
                          vertical: SharedDesignTokens.spacingXs,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.notes_rounded,
                              size: DaywellIconSize.xs,
                              color: semantic.textSecondary,
                            ),
                            const SizedBox(
                              width: SharedDesignTokens.spacingXs,
                            ),
                            Text(
                              'All Notes',
                              style: DaywellTypography.caption(
                                color: semantic.textSecondary,
                              ).copyWith(fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              for (var i = 0; i < widget.breadcrumbs.length; i++) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2.0),
                  child: ExcludeSemantics(
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: DaywellIconSize.xs,
                      color: semantic.textMuted,
                    ),
                  ),
                ),
                _buildBreadcrumbSegment(
                  folder: widget.breadcrumbs[i],
                  isCurrent: i == widget.breadcrumbs.length - 1,
                  radius: radius,
                  maxAncestorWidth: maxAncestorWidth,
                  maxCurrentWidth: maxCurrentWidth,
                  semantic: semantic,
                  colorScheme: colorScheme,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBreadcrumbSegment({
    required NoteFolderEntity folder,
    required bool isCurrent,
    required BorderRadius radius,
    required double maxAncestorWidth,
    required double maxCurrentWidth,
    required DaywellSemanticColors semantic,
    required ColorScheme colorScheme,
  }) {
    if (!isCurrent) {
      return Semantics(
        container: true,
        button: true,
        selected: false,
        label: 'Open folder ${folder.name}',
        onTap: () => widget.onSelectFolder(folder.id),
        excludeSemantics: true,
        child: Tooltip(
          message: folder.name,
          child: InkWell(
            key: NotesView.folderBreadcrumbItemKey(folder.id),
            borderRadius: radius,
            onTap: () => widget.onSelectFolder(folder.id),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: 48.0,
                maxWidth: maxAncestorWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: SharedDesignTokens.spacingSm,
                  vertical: SharedDesignTokens.spacingXs,
                ),
                child: Center(
                  widthFactor: 1.0,
                  child: Text(
                    folder.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.caption(
                      color: semantic.textSecondary,
                    ).copyWith(fontWeight: FontWeight.w500),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      selected: true,
      label: 'Current folder: ${folder.name}',
      excludeSemantics: true,
      child: Tooltip(
        message: folder.name,
        child: ConstrainedBox(
          key: NotesView.folderBreadcrumbItemKey(folder.id),
          constraints: BoxConstraints(
            minHeight: 48.0,
            maxWidth: maxCurrentWidth,
          ),
          child: Center(
            widthFactor: 1.0,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: SharedDesignTokens.spacingCompact,
                vertical: 5.0,
              ),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha: 0.78),
                borderRadius: radius,
                border: Border.all(
                  color: colorScheme.primary.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.folder_rounded,
                    size: DaywellIconSize.xs,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Flexible(
                    child: Text(
                      folder.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DaywellTypography.caption(
                        color: colorScheme.onPrimaryContainer,
                      ).copyWith(fontWeight: FontWeight.w700),
                    ),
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

Future<NoteEntity?> _showNoteMoveToFolderPicker(
  BuildContext context,
  NotesController controller,
  NoteEntity note,
) {
  final useBottomSheet =
      MediaQuery.sizeOf(context).width < SharedDesignTokens.breakpointMedium;
  if (useBottomSheet) {
    return showModalBottomSheet<NoteEntity>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SharedDesignTokens.radiusSheet),
        ),
      ),
      builder: (_) => _NoteMoveToFolderPicker<NoteEntity>(
        controller: controller,
        note: note,
        isBottomSheet: true,
      ),
    );
  }
  return showDialog<NoteEntity>(
    context: context,
    builder: (_) => _NoteMoveToFolderPicker<NoteEntity>(
      controller: controller,
      note: note,
      isBottomSheet: false,
    ),
  );
}

Future<String?> _showNoteDraftFolderPicker(
  BuildContext context,
  NotesController controller, {
  String? initialFolderId,
  required String draftTitle,
}) {
  final useBottomSheet =
      MediaQuery.sizeOf(context).width < SharedDesignTokens.breakpointMedium;
  if (useBottomSheet) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SharedDesignTokens.radiusSheet),
        ),
      ),
      builder: (_) => _NoteMoveToFolderPicker<String>(
        controller: controller,
        initialFolderId: initialFolderId,
        draftTitle: draftTitle,
        isBottomSheet: true,
      ),
    );
  }
  return showDialog<String>(
    context: context,
    builder: (_) => _NoteMoveToFolderPicker<String>(
      controller: controller,
      initialFolderId: initialFolderId,
      draftTitle: draftTitle,
      isBottomSheet: false,
    ),
  );
}

class _NoteMoveToFolderPicker<T> extends StatefulWidget {
  final NotesController controller;
  final NoteEntity? note;
  final String? initialFolderId;
  final String? draftTitle;
  final bool isBottomSheet;

  const _NoteMoveToFolderPicker({
    required this.controller,
    this.note,
    this.initialFolderId,
    this.draftTitle,
    required this.isBottomSheet,
  });

  bool get isDraft => note == null;

  @override
  State<_NoteMoveToFolderPicker<T>> createState() =>
      _NoteMoveToFolderPickerState<T>();
}

class _NoteMoveToFolderPickerState<T>
    extends State<_NoteMoveToFolderPicker<T>> {
  String? _selectedFolderId;
  String? _errorText;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    final rawFolderId = widget.note?.folderId ?? widget.initialFolderId;
    final trimmed = rawFolderId?.trim();
    _selectedFolderId = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  IconData _destinationIcon(NoteFolderEntity folder) =>
      _folderDestinationIcon(folder);

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final targetFolderId = _selectedFolderId?.trim();
    if (targetFolderId == null || targetFolderId.isEmpty) {
      setState(() {
        _errorText = 'Choose a destination folder.';
      });
      return;
    }

    if (widget.isDraft) {
      if (widget.controller.getFolderById(targetFolderId) == null) {
        setState(() {
          _errorText = 'Selected folder is no longer available.';
        });
        return;
      }
      Navigator.of(context).pop(targetFolderId);
      return;
    }

    final targetNote = widget.note!;
    final liveNote = widget.controller.state.findById(targetNote.id);
    if (liveNote != null) {
      if (liveNote.isTrashed) {
        setState(() {
          _errorText = 'Restore note from Trash before moving folders.';
        });
        return;
      }
      if (liveNote.isArchived) {
        setState(() {
          _errorText = 'Unarchive note before moving folders.';
        });
        return;
      }
    }

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    final res = await widget.controller.moveNoteBetweenFolders(
      noteId: targetNote.id,
      targetFolderId: targetFolderId,
    );
    if (!mounted) return;
    if (!res.saved || res.note == null) {
      setState(() {
        _isSubmitting = false;
        _errorText = res.errorMessage ?? 'Could not move note.';
      });
      return;
    }
    Navigator.of(context).pop(res.note);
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
        final flattenedEntries = NoteFolderTree.flattenTree(allFolders);
        final NoteEntity? currentNote = widget.note == null
            ? null
            : (widget.controller.state.findById(widget.note!.id) ??
                widget.note);
        final rawCurrentFolderId =
            currentNote?.folderId ?? widget.initialFolderId;
        final String? currentFolderId =
            (rawCurrentFolderId?.trim().isEmpty ?? true)
                ? null
                : rawCurrentFolderId!.trim();
        final bool isBlockedLifecycle =
            currentNote != null && !NoteDomainHelpers.isActive(currentNote);

        final String currentLocationLabel;
        if (currentFolderId == null) {
          currentLocationLabel = 'Current location: Unassigned';
        } else {
          final path =
              NoteFolderTree.getBreadcrumbPath(allFolders, currentFolderId);
          currentLocationLabel = path.isNotEmpty
              ? 'Current location: ${path.map((f) => f.name).join(' / ')}'
              : 'Current location: Unassigned';
        }

        final String displayNoteTitle;
        if (currentNote != null) {
          displayNoteTitle = currentNote.displayTitle;
        } else {
          final trimmedDraft = widget.draftTitle?.trim() ?? '';
          displayNoteTitle =
              trimmedDraft.isEmpty ? 'Untitled draft' : trimmedDraft;
        }
        final String pickerHeading = widget.isDraft
            ? 'Choose a folder for "$displayNoteTitle"'
            : 'Choose a destination for "$displayNoteTitle"';
        final String submitLabel = widget.isDraft ? 'Select' : 'Move';

        final Widget folderList = flattenedEntries.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(
                  vertical: SharedDesignTokens.spacingMd,
                ),
                child: DaywellEmptyState(
                  icon: Icons.folder_off_outlined,
                  message: 'No folders available.',
                ),
              )
            : ListView.builder(
                shrinkWrap: !widget.isBottomSheet,
                itemCount: flattenedEntries.length,
                itemBuilder: (_, index) {
                  final entry = flattenedEntries[index];
                  return _MoveDestinationOptionTile(
                    itemKey: NotesView.noteMoveOptionKey(entry.folder.id),
                    label: entry.folder.name,
                    breadcrumbText: entry.depth > 0
                        ? entry.breadcrumbNames.join(' / ')
                        : null,
                    depth: entry.depth,
                    icon: _destinationIcon(entry.folder),
                    isSelected: _selectedFolderId == entry.folder.id,
                    isCurrent: currentFolderId == entry.folder.id,
                    enabled: !_isSubmitting && !isBlockedLifecycle,
                    semantic: semantic,
                    colorScheme: colorScheme,
                    textTheme: textTheme,
                    onTap: () {
                      setState(() {
                        _selectedFolderId = entry.folder.id;
                        _errorText = null;
                      });
                    },
                  );
                },
              );

        final Widget? errorBanner;
        if (isBlockedLifecycle) {
          errorBanner = DaywellStatusBanner(
            tone: DaywellStatusTone.error,
            title: 'Cannot move note',
            message: currentNote.isTrashed
                ? 'Restore note from Trash before moving folders.'
                : 'Unarchive note before moving folders.',
          );
        } else if (_errorText != null) {
          errorBanner = DaywellStatusBanner(
            tone: DaywellStatusTone.error,
            liveRegion: true,
            title: 'Cannot move note',
            message: _errorText!,
          );
        } else {
          errorBanner = null;
        }

        if (widget.isBottomSheet) {
          final double maxSheetHeight =
              (MediaQuery.sizeOf(context).height * 0.78)
                  .clamp(320.0, 620.0)
                  .toDouble();
          return SafeArea(
            child: ConstrainedBox(
              key: NotesView.noteMoveSheetKey,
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
                        Expanded(
                          child: Text(
                            'Move to Folder',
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
                    Text(
                      pickerHeading,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        color: semantic.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    Text(
                      currentLocationLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DaywellTypography.caption(
                        color: semantic.textSecondary,
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Flexible(child: folderList),
                    if (errorBanner != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      errorBanner,
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Row(
                      children: [
                        Expanded(
                          child: DaywellButton(
                            key: NotesView.noteMoveCancelKey,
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
                            key: NotesView.noteMoveSubmitKey,
                            label: submitLabel,
                            variant: DaywellButtonVariant.primary,
                            size: DaywellButtonSize.regular,
                            isLoading: _isSubmitting,
                            onPressed: _isSubmitting ||
                                    isBlockedLifecycle ||
                                    _selectedFolderId == null
                                ? null
                                : () => unawaited(_submit()),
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
          key: NotesView.noteMoveDialogKey,
          title: Text(widget.isDraft ? 'Select Folder' : 'Move to Folder'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    pickerHeading,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      color: semantic.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Text(
                    currentLocationLabel,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.caption(
                      color: semantic.textSecondary,
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: folderList,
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
              key: NotesView.noteMoveCancelKey,
              label: 'Cancel',
              variant: DaywellButtonVariant.text,
              size: DaywellButtonSize.compact,
              onPressed:
                  _isSubmitting ? null : () => Navigator.of(context).pop(),
            ),
            DaywellButton(
              key: NotesView.noteMoveSubmitKey,
              label: submitLabel,
              variant: DaywellButtonVariant.primary,
              size: DaywellButtonSize.compact,
              isLoading: _isSubmitting,
              onPressed: _isSubmitting ||
                      isBlockedLifecycle ||
                      _selectedFolderId == null
                  ? null
                  : () => unawaited(_submit()),
            ),
          ],
        );
      },
    );
  }
}

class NotesView extends StatefulWidget {
  static const Key noteCardMoveToFolderActionKey =
      ValueKey<String>('notes_card_action_move_folder');
  static const Key noteEditorOverflowMenuKey =
      ValueKey<String>('notes_editor_overflow_menu');
  static const Key noteEditorMoveToFolderActionKey =
      ValueKey<String>('notes_editor_action_move_folder');
  static const Key noteEditorArchiveActionKey =
      ValueKey<String>('notes_editor_action_archive');
  static const Key noteEditorTrashActionKey =
      ValueKey<String>('notes_editor_action_trash');
  static const Key noteEditorFolderChipKey =
      ValueKey<String>('notes_editor_folder_chip');
  static const Key noteMoveDialogKey =
      ValueKey<String>('notes_move_note_dialog');
  static const Key noteMoveSheetKey = ValueKey<String>('notes_move_note_sheet');
  static const Key noteMoveSubmitKey =
      ValueKey<String>('notes_move_note_submit');
  static const Key noteMoveCancelKey =
      ValueKey<String>('notes_move_note_cancel');

  static const Key folderBreadcrumbsBarKey =
      ValueKey<String>('notes_folder_breadcrumbs_bar');
  static const Key folderBreadcrumbRootKey =
      ValueKey<String>('notes_folder_breadcrumb_all');
  static const Key folderEmptyStateKey =
      ValueKey<String>('notes_folder_empty_state');
  static const Key filtersButtonKey = ValueKey<String>('notes_filters_btn');
  static const Key filtersActiveCountKey =
      ValueKey<String>('notes_filters_active_count');

  static Key noteCardActionsKey(String noteId) =>
      ValueKey<String>('notes_card_actions_$noteId');

  static Key noteMoveOptionKey(String folderId) =>
      ValueKey<String>('notes_move_note_opt_$folderId');

  static Key folderBreadcrumbItemKey(String folderId) =>
      ValueKey<String>('notes_folder_breadcrumb_$folderId');

  static Key folderEmptyChildFolderKey(String folderId) =>
      ValueKey<String>('notes_folder_empty_child_$folderId');

  final AppStateManager? state;
  final NotesController? controller;
  final TasksController? tasksController;
  final ProjectsController? projectsController;
  final CalendarController? calendarController;
  final ({String noteId, int nonce})? requestedNoteFocus;
  final void Function(String taskId)? onOpenTask;
  final void Function(CalendarEventEntity event)? onOpenCalendarEvent;
  final void Function(Future<bool> Function()? flushHandler)?
      onRegisterPendingSaveFlush;
  final DaywellShellController? shellController;
  final VoidCallback? onOpenQuickCapture;
  final VoidCallback? onOpenMore;

  const NotesView({
    super.key,
    this.state,
    this.controller,
    this.tasksController,
    this.projectsController,
    this.calendarController,
    this.requestedNoteFocus,
    this.onOpenTask,
    this.onOpenCalendarEvent,
    this.onRegisterPendingSaveFlush,
    this.shellController,
    this.onOpenQuickCapture,
    this.onOpenMore,
  }) : assert(state != null || controller != null,
            'Either state or controller must be provided to NotesView');

  NotesController get effectiveController =>
      controller ?? state!.notesController;

  TasksController? get effectiveTasksController =>
      tasksController ?? state?.tasksController;

  ProjectsController? get effectiveProjectsController =>
      projectsController ?? state?.projectsController;

  CalendarController? get effectiveCalendarController =>
      calendarController ?? state?.calendarController;

  @override
  State<NotesView> createState() => _NotesViewState();
}

class _NotesViewState extends State<NotesView> {
  late TextEditingController _searchController;
  int? _lastHandledNoteFocusNonce;
  String? _selectedNoteId;
  bool _isNewDraftSelected = false;
  String _newDraftInitialCategory = 'reflection';
  String? _newDraftInitialFolderId;
  bool _showSecondaryFilters = false;
  int _editorSessionToken = 0;
  int _selectionSwitchSeq = 0;
  Future<void> _selectionOperationQueue = Future<void>.value();
  bool _isWideLayout = false;
  bool? _userSidebarCollapsedOverride;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<_NoteEditorSurfaceState> _editorSurfaceKey =
      GlobalKey<_NoteEditorSurfaceState>();
  final List<_NarrowEditorRouteEntry> _narrowEditorStack =
      <_NarrowEditorRouteEntry>[];
  int _narrowSwitchSeq = 0;
  Future<void> _narrowOperationQueue = Future<void>.value();
  bool _isNarrowOperationRunning = false;

  _NarrowEditorRouteEntry? get _topActiveNarrowEntry {
    for (var i = _narrowEditorStack.length - 1; i >= 0; i--) {
      final entry = _narrowEditorStack[i];
      if (entry.route.isActive && entry.route.isCurrent) {
        return entry;
      }
    }
    for (var i = _narrowEditorStack.length - 1; i >= 0; i--) {
      final entry = _narrowEditorStack[i];
      if (entry.route.isActive) {
        return entry;
      }
    }
    return null;
  }

  GlobalKey<_NoteEditorSurfaceState>? get _activeNarrowEditorKey =>
      _topActiveNarrowEntry?.editorKey;

  ModalRoute<void>? get _activeNarrowRoute => _topActiveNarrowEntry?.route;

  final List<String> _sectionHistory = <String>['active'];
  bool _isPoppingSection = false;
  NotesController? _listeningNotesController;
  int _lastDatabaseEpoch = 0;
  int _lastControllerReloadEpoch = 0;

  @override
  void initState() {
    super.initState();
    _listeningNotesController = widget.effectiveController;
    _lastDatabaseEpoch = widget.state?.databaseEpoch ?? 0;
    _lastControllerReloadEpoch = _listeningNotesController!.reloadEpoch;
    _syncSectionHistory(_listeningNotesController!.state.sectionFilter);
    _listeningNotesController!.addListener(_onNotesControllerChanged);
    _searchController = TextEditingController(
      text: widget.effectiveController.state.searchQuery,
    );
    widget.state?.registerPendingNotesFlushHandler(_flushActiveEditorEdits);
    widget.onRegisterPendingSaveFlush?.call(_flushActiveEditorEdits);
    widget.shellController?.registerTabBackHandler(
      DaywellTabId.notes,
      _handleModuleBack,
    );
    _scheduleNoteFocusIfNeeded();
  }

  @override
  void didUpdateWidget(covariant NotesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.state, oldWidget.state)) {
      oldWidget.state?.registerPendingNotesFlushHandler(
        null,
        expectedCurrentHandler: _flushActiveEditorEdits,
      );
      widget.state?.registerPendingNotesFlushHandler(_flushActiveEditorEdits);
    }
    final nextNotesController = widget.effectiveController;
    final nextDbEpoch = widget.state?.databaseEpoch ?? _lastDatabaseEpoch;
    final controllerChanged =
        !identical(_listeningNotesController, nextNotesController);
    final dbEpochChanged = nextDbEpoch != _lastDatabaseEpoch;
    if (controllerChanged) {
      _listeningNotesController?.removeListener(_onNotesControllerChanged);
      _listeningNotesController = nextNotesController;
      _sectionHistory
        ..clear()
        ..add('active');
      _syncSectionHistory(nextNotesController.state.sectionFilter);
      nextNotesController.addListener(_onNotesControllerChanged);
    }
    if (controllerChanged || dbEpochChanged) {
      _lastDatabaseEpoch = nextDbEpoch;
      _lastControllerReloadEpoch = nextNotesController.reloadEpoch;
      _resetEditorAfterExternalRestore(
        nextNotesController,
        closeActiveNarrowRoute: controllerChanged,
      );
    }
    if (!identical(widget.shellController, oldWidget.shellController)) {
      oldWidget.shellController?.unregisterTabBackHandler(
        DaywellTabId.notes,
        _handleModuleBack,
      );
      widget.shellController?.registerTabBackHandler(
        DaywellTabId.notes,
        _handleModuleBack,
      );
    }
    if (widget.onRegisterPendingSaveFlush !=
        oldWidget.onRegisterPendingSaveFlush) {
      oldWidget.onRegisterPendingSaveFlush?.call(null);
      widget.onRegisterPendingSaveFlush?.call(_flushActiveEditorEdits);
    }
    _scheduleNoteFocusIfNeeded();
  }

  void _resetEditorAfterExternalRestore(
    NotesController ctrl, {
    bool closeActiveNarrowRoute = false,
  }) {
    _editorSurfaceKey.currentState?.discardPendingEditsForWideClose();
    if (closeActiveNarrowRoute && _narrowEditorStack.isNotEmpty) {
      final staleEntries = List<_NarrowEditorRouteEntry>.from(
        _narrowEditorStack,
      );
      _narrowEditorStack.clear();
      for (final entry in staleEntries) {
        entry.editorKey.currentState?.discardPendingEditsForWideClose();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final navigator = Navigator.of(context);
        for (final entry in staleEntries.reversed) {
          try {
            if (entry.route.isActive) {
              navigator.removeRoute(entry.route);
            }
          } catch (_) {}
        }
      });
    }
    if (_searchController.text != ctrl.state.searchQuery) {
      _searchController.text = ctrl.state.searchQuery;
    }
    _isNewDraftSelected = false;
    if (_selectedNoteId != null) {
      final restored = ctrl.state.findById(_selectedNoteId!);
      if (restored == null || restored.isTrashed) {
        _selectedNoteId = null;
      }
    }
    _editorSessionToken++;
  }

  void _onNotesControllerChanged() {
    final ctrl = _listeningNotesController;
    if (ctrl == null) return;
    if (!_isPoppingSection) {
      _syncSectionHistory(ctrl.state.sectionFilter);
    }
    if (ctrl.reloadEpoch != _lastControllerReloadEpoch) {
      _lastControllerReloadEpoch = ctrl.reloadEpoch;
      if (mounted) {
        setState(() {
          _resetEditorAfterExternalRestore(ctrl);
        });
      } else {
        _resetEditorAfterExternalRestore(ctrl);
      }
    }
  }

  void _syncSectionHistory(String section) {
    if (section == 'active') {
      _sectionHistory
        ..clear()
        ..add('active');
      return;
    }
    if (_sectionHistory.isEmpty) {
      _sectionHistory.add('active');
    }
    if (_sectionHistory.last != section) {
      _sectionHistory.remove(section);
      _sectionHistory.add(section);
    }
  }

  Future<bool> _handleModuleBack() async {
    if (!mounted) return false;
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      Navigator.of(context).pop();
      return true;
    }
    if (_isWideLayout && (_selectedNoteId != null || _isNewDraftSelected)) {
      final surface = _editorSurfaceKey.currentState;
      if (surface != null && surface.hasPendingChanges) {
        final flushed = await surface.flushPendingSaves();
        if (!mounted) return true;
        if (!flushed || surface.hasPendingChanges) {
          final action = await DaywellUnsavedChangesDialog.show(
            context,
            title: 'Unsaved Note Changes',
            message:
                'Your latest edits could not be saved yet. Retry saving or discard changes?',
            saveLabel: 'Retry Save',
            discardLabel: 'Discard',
            cancelLabel: 'Cancel',
          );
          if (!mounted) return true;
          switch (action) {
            case DaywellUnsavedChangesAction.cancel:
              return true;
            case DaywellUnsavedChangesAction.save:
              final retryOk = await surface.flushPendingSaves();
              if (!mounted) return true;
              if (!retryOk || surface.hasPendingChanges) {
                return true;
              }
              await _selectWideDetailTarget(clearSelection: true);
              return true;
            case DaywellUnsavedChangesAction.discard:
              surface.discardPendingEditsForWideClose();
              setState(() {
                _selectedNoteId = null;
                _isNewDraftSelected = false;
                _editorSessionToken++;
              });
              return true;
          }
        }
      }
      await _selectWideDetailTarget(clearSelection: true);
      return true;
    }

    if (_sectionHistory.length > 1) {
      _sectionHistory.removeLast();
      final previousSection = _sectionHistory.last;
      _isPoppingSection = true;
      try {
        final ctrl = widget.effectiveController;
        switch (previousSection) {
          case 'active':
            ctrl.selectAllNotes();
            break;
          case 'favorites':
            ctrl.selectFavorites();
            break;
          case 'recent':
            ctrl.selectRecentlyOpened();
            break;
          case 'archive':
            ctrl.selectArchive();
            break;
          case 'trash':
            ctrl.selectTrash();
            break;
          default:
            ctrl.setSectionFilter(previousSection);
            break;
        }
      } finally {
        _isPoppingSection = false;
      }
      return true;
    }

    return false;
  }

  Future<bool> _flushActiveEditorEdits() async {
    var wideOk = true;
    final wideSurface = _editorSurfaceKey.currentState;
    if (wideSurface != null) {
      wideOk = await wideSurface.flushPendingSaves();
    }
    var narrowOk = true;
    for (final entry in List<_NarrowEditorRouteEntry>.from(
      _narrowEditorStack.reversed,
    )) {
      if (!entry.route.isActive) continue;
      final narrowSurface = entry.editorKey.currentState;
      if (narrowSurface != null && !identical(narrowSurface, wideSurface)) {
        final ok = await narrowSurface.flushPendingSaves();
        if (!ok) {
          narrowOk = false;
        }
      }
    }
    return wideOk && narrowOk;
  }

  void _alignFiltersForNote(NoteEntity note) {
    final controller = widget.effectiveController;
    final state = controller.state;
    if (note.isArchived) {
      if (state.sectionFilter != 'archive') {
        controller.setSectionFilter('archive');
      }
    } else {
      final excludedBySection = state.sectionFilter == 'archive' ||
          state.sectionFilter == 'trash' ||
          (state.sectionFilter == 'pinned' && !note.isPinned) ||
          (state.sectionFilter == 'favorites' && !note.isFavorite);
      if (excludedBySection) {
        controller.setSectionFilter('active');
      }
    }

    if (state.categoryFilter != 'all' &&
        note.category !=
            NoteDomainHelpers.normalizeFlutterCategory(state.categoryFilter)) {
      controller.setCategoryFilter('all');
    }

    if (!NoteDomainHelpers.matchesTagFilter(note.tags, state.tagFilter)) {
      controller.setTagFilter('all');
    }

    if (!NoteDomainHelpers.matchesDateFilter(
      note,
      NoteDomainHelpers.parseDateFilterMode(state.dateFilter),
    )) {
      controller.setDateFilter('all');
    }

    final projectTitle = note.projectId != null
        ? ProjectNotesHelper.findLinkedProject(
            note,
            widget.effectiveProjectsController?.state.projects ??
                const <ProjectEntity>[],
          )?.title
        : null;
    final linkedEventTitle = note.isLinkedToCalendarEvent
        ? CalendarNotesHelper.findLinkedEvent(
            note,
            widget.effectiveCalendarController?.state.events ??
                const <CalendarEventEntity>[],
          )?.title
        : null;
    if (state.searchQuery.trim().isNotEmpty &&
        !NoteDomainHelpers.matchesNoteSearchQuery(
          title: note.title,
          content: note.content,
          category: note.category,
          tags: note.tags,
          rawQuery: state.searchQuery,
          projectTitle: projectTitle,
          linkedEventTitle: linkedEventTitle,
        )) {
      _searchController.clear();
      controller.setSearchQuery('');
    }
  }

  Future<void> _handleRequestedNoteFocus(String noteId) async {
    if (!mounted) return;
    final note = widget.effectiveController.state.findById(noteId);
    if (note == null) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This note is no longer available.'),
        ),
      );
      return;
    }
    if (note.isTrashed) {
      _promptRestoreTrashedNote(note);
      return;
    }

    if (_isWideLayout) {
      if (!_isNewDraftSelected && _selectedNoteId == note.id) {
        _alignFiltersForNote(note);
        return;
      }
      final wideSurface = _editorSurfaceKey.currentState;
      if (wideSurface != null) {
        final flushed = await wideSurface.flushPendingSaves();
        if (!mounted) return;
        if (!flushed) {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Could not save current note changes. Retry before switching notes.',
              ),
            ),
          );
          return;
        }
      }
      final latest = widget.effectiveController.state.findById(note.id);
      if (latest == null) {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This note is no longer available.'),
          ),
        );
        return;
      }
      if (latest.isTrashed) {
        _promptRestoreTrashedNote(latest);
        return;
      }
      _alignFiltersForNote(latest);
      await _selectWideDetailTarget(existingNote: latest);
      return;
    }

    final narrowRoute = _activeNarrowRoute;
    final narrowSurface = _activeNarrowEditorKey?.currentState;
    if (narrowRoute != null && narrowRoute.isActive && narrowSurface != null) {
      if (narrowSurface.noteId == note.id) {
        _alignFiltersForNote(note);
        return;
      }
      final flushed = await narrowSurface.flushPendingSaves();
      if (!mounted) return;
      if (!flushed) {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save current note changes. Retry before switching notes.',
            ),
          ),
        );
        return;
      }
    }

    final latest = widget.effectiveController.state.findById(note.id);
    if (latest == null) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This note is no longer available.'),
        ),
      );
      return;
    }
    if (latest.isTrashed) {
      _promptRestoreTrashedNote(latest);
      return;
    }
    _alignFiltersForNote(latest);
    await _openNarrowNoteEditor(latest, replaceActiveRoute: true);
  }

  void _scheduleNoteFocusIfNeeded() {
    final focus = widget.requestedNoteFocus;
    if (focus == null || focus.nonce == _lastHandledNoteFocusNonce) return;
    _lastHandledNoteFocusNonce = focus.nonce;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_handleRequestedNoteFocus(focus.noteId));
    });
  }

  @override
  void dispose() {
    widget.shellController?.unregisterTabBackHandler(
      DaywellTabId.notes,
      _handleModuleBack,
    );
    _listeningNotesController?.removeListener(_onNotesControllerChanged);
    widget.state?.registerPendingNotesFlushHandler(
      null,
      expectedCurrentHandler: _flushActiveEditorEdits,
    );
    widget.onRegisterPendingSaveFlush?.call(null);
    _searchController.dispose();
    super.dispose();
  }

  String? _normalizeOptionalFolderId(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  String _resolveDefaultCategoryForTargetFolder(
    String? targetFolderId,
    String activeCategoryFilter,
  ) {
    final normalizedId = _normalizeOptionalFolderId(targetFolderId);
    if (normalizedId != null) {
      for (final spec in BuiltInNoteFolderIds.definitions) {
        if (spec.id == normalizedId) {
          return spec.legacyCategory;
        }
      }
      return 'general';
    }
    return activeCategoryFilter != 'all' ? activeCategoryFilter : 'reflection';
  }

  Future<void> _selectWideDetailTarget({
    NoteEntity? existingNote,
    bool createNew = false,
    bool clearSelection = false,
    String? targetFolderId,
    VoidCallback? beforeCommit,
  }) {
    final seq = ++_selectionSwitchSeq;
    final completer = Completer<void>();
    final previousOp = _selectionOperationQueue;
    _selectionOperationQueue = completer.future;

    () async {
      try {
        await previousOp.catchError((Object _) {});
        if (!mounted || seq != _selectionSwitchSeq) return;

        if (existingNote != null && existingNote.isTrashed) {
          _promptRestoreTrashedNote(existingNote);
          return;
        }

        if (!clearSelection &&
            !createNew &&
            existingNote != null &&
            !_isNewDraftSelected &&
            _selectedNoteId == existingNote.id) {
          return;
        }

        final String? resolvedTargetFolderId = createNew
            ? _normalizeOptionalFolderId(
                targetFolderId ??
                    widget.effectiveController.state.selectedFolderId,
              )
            : null;
        final currentSurface = _editorSurfaceKey.currentState;
        if (currentSurface != null) {
          if (createNew &&
              _isNewDraftSelected &&
              currentSurface.noteId == null &&
              currentSurface.isNewBlankDraft &&
              _normalizeOptionalFolderId(currentSurface.folderId) ==
                  resolvedTargetFolderId) {
            beforeCommit?.call();
            return;
          }

          final flushed = await currentSurface.flushPendingSaves();
          if (!mounted || seq != _selectionSwitchSeq) return;
          if (!flushed) {
            ScaffoldMessenger.of(context).clearSnackBars();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Could not save current note changes. Retry before switching notes.',
                ),
              ),
            );
            return;
          }
        }

        if (!mounted || seq != _selectionSwitchSeq) return;

        if (clearSelection) {
          setState(() {
            _selectedNoteId = null;
            _isNewDraftSelected = false;
            _newDraftInitialFolderId = null;
            _editorSessionToken++;
          });
          return;
        }

        if (createNew) {
          beforeCommit?.call();
          final finalTargetFolderId = _normalizeOptionalFolderId(
            targetFolderId ?? widget.effectiveController.state.selectedFolderId,
          );
          final defaultNewCategory = _resolveDefaultCategoryForTargetFolder(
            finalTargetFolderId,
            widget.effectiveController.state.categoryFilter,
          );
          setState(() {
            _selectedNoteId = null;
            _isNewDraftSelected = true;
            _newDraftInitialFolderId = finalTargetFolderId;
            _newDraftInitialCategory = defaultNewCategory;
            _editorSessionToken++;
          });
          return;
        }

        if (existingNote == null) {
          setState(() {
            _selectedNoteId = null;
            _isNewDraftSelected = false;
            _newDraftInitialFolderId = null;
            _editorSessionToken++;
          });
          return;
        }

        final fresh =
            widget.effectiveController.state.findById(existingNote.id) ??
                existingNote;
        if (fresh.isTrashed) {
          _promptRestoreTrashedNote(fresh);
          return;
        }

        setState(() {
          _selectedNoteId = fresh.id;
          _isNewDraftSelected = false;
          _newDraftInitialFolderId = null;
          _editorSessionToken++;
        });
        if (!fresh.isArchived && !fresh.isTrashed) {
          unawaited(widget.effectiveController.recordNoteOpened(fresh.id));
        }
      } finally {
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    }();

    return completer.future;
  }

  void _pushNarrowRouteImmediate(
    NoteEntity? existingNote, {
    required bool replaceActiveRoute,
    String? targetFolderId,
  }) {
    if (!mounted) return;
    if (existingNote != null &&
        !existingNote.isArchived &&
        !existingNote.isTrashed) {
      unawaited(widget.effectiveController.recordNoteOpened(existingNote.id));
    }
    final resolvedTargetFolderId = existingNote == null
        ? _normalizeOptionalFolderId(
            targetFolderId ?? widget.effectiveController.state.selectedFolderId,
          )
        : null;
    final defaultNewCategory = _resolveDefaultCategoryForTargetFolder(
      resolvedTargetFolderId,
      widget.effectiveController.state.categoryFilter,
    );
    final surfaceKey = GlobalKey<_NoteEditorSurfaceState>();
    final route = MaterialPageRoute<void>(
      builder: (_) => _NoteEditorScreen(
        controller: widget.effectiveController,
        tasksController: widget.effectiveTasksController,
        projectsController: widget.effectiveProjectsController,
        calendarController: widget.effectiveCalendarController,
        onOpenTask: widget.onOpenTask,
        onOpenCalendarEvent: widget.onOpenCalendarEvent,
        existingNote: existingNote,
        initialCategory: defaultNewCategory,
        initialFolderId: resolvedTargetFolderId,
        editorSurfaceKey: surfaceKey,
        onSelectInternalNote: (NoteEntity targetNote) =>
            _openNarrowNoteEditor(targetNote),
      ),
    );
    final previousEntry = _topActiveNarrowEntry;
    final shouldReplace = replaceActiveRoute &&
        previousEntry != null &&
        previousEntry.route.isCurrent;
    final newEntry = (route: route, editorKey: surfaceKey);

    if (shouldReplace) {
      final prevIdx = _narrowEditorStack.indexWhere(
        (entry) => identical(entry.route, previousEntry.route),
      );
      if (prevIdx >= 0) {
        _narrowEditorStack[prevIdx] = newEntry;
      } else {
        _narrowEditorStack.add(newEntry);
      }
    } else {
      _narrowEditorStack.add(newEntry);
    }

    final navigator = Navigator.of(context);
    final Future<void> routeFuture = shouldReplace
        ? navigator.pushReplacement<void, void>(route)
        : navigator.push<void>(route);

    unawaited(
      routeFuture.whenComplete(() {
        _narrowEditorStack.removeWhere(
          (entry) => identical(entry.route, route),
        );
      }),
    );
  }

  Future<void> _openNarrowNoteEditor(
    NoteEntity? existingNote, {
    bool replaceActiveRoute = false,
    String? targetFolderId,
  }) {
    final resolvedTargetFolderId = existingNote == null
        ? _normalizeOptionalFolderId(
            targetFolderId ?? widget.effectiveController.state.selectedFolderId,
          )
        : null;
    final currentTop = _topActiveNarrowEntry;
    if (!_isNarrowOperationRunning && currentTop == null) {
      if (existingNote != null && existingNote.isTrashed) {
        _promptRestoreTrashedNote(existingNote);
        return Future<void>.value();
      }
      _pushNarrowRouteImmediate(
        existingNote,
        replaceActiveRoute: replaceActiveRoute,
        targetFolderId: resolvedTargetFolderId,
      );
      return Future<void>.value();
    }

    final seq = ++_narrowSwitchSeq;
    final completer = Completer<void>();
    final previousOp = _narrowOperationQueue;
    _narrowOperationQueue = completer.future;

    () async {
      _isNarrowOperationRunning = true;
      try {
        await previousOp.catchError((Object _) {});
        if (!mounted || seq != _narrowSwitchSeq) return;

        if (existingNote != null && existingNote.isTrashed) {
          _promptRestoreTrashedNote(existingNote);
          return;
        }

        final activeEntry = _topActiveNarrowEntry;
        final currentSurface = activeEntry?.editorKey.currentState;
        if (activeEntry != null &&
            activeEntry.route.isActive &&
            currentSurface != null) {
          if (existingNote == null &&
              currentSurface.noteId == null &&
              currentSurface.isNewBlankDraft &&
              _normalizeOptionalFolderId(currentSurface.folderId) ==
                  resolvedTargetFolderId) {
            return;
          }
          if (existingNote != null &&
              currentSurface.noteId == existingNote.id) {
            return;
          }
          final flushed = await currentSurface.flushPendingSaves();
          if (!mounted || seq != _narrowSwitchSeq) return;
          if (!flushed) {
            ScaffoldMessenger.of(context).clearSnackBars();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Could not save current note changes. Retry before switching notes.',
                ),
              ),
            );
            return;
          }
        }

        final NoteEntity? resolvedNote;
        if (existingNote == null) {
          resolvedNote = null;
        } else {
          final fresh =
              widget.effectiveController.state.findById(existingNote.id) ??
                  existingNote;
          if (fresh.isTrashed) {
            _promptRestoreTrashedNote(fresh);
            return;
          }
          resolvedNote = fresh;
        }

        _pushNarrowRouteImmediate(
          resolvedNote,
          replaceActiveRoute: replaceActiveRoute,
          targetFolderId: resolvedTargetFolderId,
        );
      } finally {
        _isNarrowOperationRunning = false;
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    }();

    return completer.future;
  }

  void _navigateWorkspaceDestination(
    VoidCallback applyDestination, {
    bool closeDrawer = false,
    bool isAlreadyActive = false,
  }) {
    if (closeDrawer && (_scaffoldKey.currentState?.isDrawerOpen ?? false)) {
      Navigator.of(context).pop();
    }
    if (isAlreadyActive) {
      return;
    }
    final wideSurface = _editorSurfaceKey.currentState;
    if (_isWideLayout &&
        wideSurface != null &&
        wideSurface.hasPendingChanges &&
        !wideSurface.isNewBlankDraft) {
      unawaited(() async {
        await wideSurface.flushPendingSaves();
        if (!mounted) return;
        applyDestination();
      }());
      return;
    }
    applyDestination();
  }

  void _openNoteEditor([
    NoteEntity? existingNote,
    String? targetFolderId,
  ]) {
    if (existingNote != null && existingNote.isTrashed) {
      return;
    }
    final resolvedTargetFolderId = existingNote == null
        ? _normalizeOptionalFolderId(
            targetFolderId ?? widget.effectiveController.state.selectedFolderId,
          )
        : null;
    if (_isWideLayout) {
      unawaited(
        _selectWideDetailTarget(
          existingNote: existingNote,
          createNew: existingNote == null,
          targetFolderId: resolvedTargetFolderId,
        ),
      );
      return;
    }
    unawaited(
      _openNarrowNoteEditor(
        existingNote,
        targetFolderId: resolvedTargetFolderId,
      ),
    );
  }

  void _handleCreateRootFolderFromNav(NotesController controller) {
    unawaited(() async {
      final created = await _showNestedFolderCreationDialog(
        context,
        controller,
      );
      if (created == null || !mounted) return;
      _navigateWorkspaceDestination(
        () => controller.selectFolderDestination(created.id),
      );
    }());
  }

  void _handleCreateSubfolderFromNav(
    NotesController controller,
    String parentFolderId,
  ) {
    final parent = controller.getFolderById(parentFolderId);
    if (parent == null) {
      unawaited(controller.loadFolders());
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Parent folder is no longer available.'),
        ),
      );
      return;
    }
    unawaited(() async {
      final created = await _showNestedFolderCreationDialog(
        context,
        controller,
        parentFolder: parent,
      );
      if (created == null || !mounted) return;
      _navigateWorkspaceDestination(
        () => controller.selectFolderDestination(created.id),
      );
    }());
  }

  void _handleRenameFolderFromNav(
    NotesController controller,
    String folderId,
  ) {
    final target = controller.getFolderById(folderId);
    if (target == null) {
      unawaited(controller.loadFolders());
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Folder is no longer available.'),
        ),
      );
      return;
    }
    if (BuiltInNoteFolderIds.isProtectedSystemId(folderId) ||
        !NoteFolderTree.canRenameFolder(target)) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Built-in system folder "${target.name}" cannot be renamed.',
          ),
        ),
      );
      return;
    }
    unawaited(_showNestedFolderRenameDialog(context, controller, target));
  }

  void _handleMoveFolderFromNav(
    NotesController controller,
    String folderId,
  ) {
    final target = controller.getFolderById(folderId);
    if (target == null) {
      unawaited(controller.loadFolders());
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Folder is no longer available.'),
        ),
      );
      return;
    }
    if (BuiltInNoteFolderIds.isProtectedSystemId(folderId) ||
        !NoteFolderTree.canMoveFolder(target)) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Built-in system folder "${target.name}" cannot be moved.',
          ),
        ),
      );
      return;
    }
    unawaited(_showNestedFolderMoveDialog(context, controller, target));
  }

  void _handleDeleteFolderFromNav(
    NotesController controller,
    String folderId,
  ) {
    final target = controller.getFolderById(folderId);
    if (target == null) {
      unawaited(controller.loadFolders());
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Folder is no longer available.'),
        ),
      );
      return;
    }
    if (BuiltInNoteFolderIds.isProtectedSystemId(folderId) ||
        !NoteFolderTree.canDeleteFolder(target)) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Built-in system folder "${target.name}" cannot be deleted.',
          ),
        ),
      );
      return;
    }

    unawaited(() async {
      final childFolders = controller.state.folders
          .where((f) => f.parentId == target.id)
          .toList(growable: false);
      if (childFolders.isNotEmpty) {
        final childToMove = await _showNestedFolderDeleteBlockedModal(
          context,
          target,
          childFolders,
        );
        if (!mounted) return;
        controller.expandFolder(target.id);
        if (childToMove != null) {
          _handleMoveFolderFromNav(controller, childToMove.id);
        }
        return;
      }

      final result = await _showNestedFolderDeleteConfirmationModal(
        context,
        controller,
        target,
      );
      if (result == null || !result.deleted || !mounted) return;
      final destName =
          controller.getFolderById(result.destinationId)?.name ?? 'destination';
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Deleted "${result.folderName}" — notes moved safely to "$destName".',
          ),
        ),
      );
    }());
  }

  void _handleTogglePinFolderFromNav(
    NotesController controller,
    String folderId,
  ) {
    unawaited(() async {
      final result = await controller.togglePinFolder(folderId);
      if (!mounted) return;
      if (!result.ok) {
        final message = result.errorMessage;
        if (message != null && message.trim().isNotEmpty) {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
      }
    }());
  }

  void _handleUnpinFolderFromNav(
    NotesController controller,
    String folderId,
  ) {
    unawaited(() async {
      final result = await controller.unpinFolder(folderId);
      if (!mounted) return;
      if (!result.ok) {
        final message = result.errorMessage;
        if (message != null && message.trim().isNotEmpty) {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
      }
    }());
  }

  void _handleNewNoteInFolder(
    NotesController controller,
    String folderId, {
    required bool closeDrawer,
  }) {
    final folder = controller.getFolderById(folderId);
    if (folder == null) {
      unawaited(controller.loadFolders());
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Target folder is no longer available.'),
        ),
      );
      return;
    }
    if (closeDrawer && (_scaffoldKey.currentState?.isDrawerOpen ?? false)) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    if (_isWideLayout) {
      unawaited(
        _selectWideDetailTarget(
          createNew: true,
          targetFolderId: folderId,
          beforeCommit: () {
            if (controller.getFolderById(folderId) != null) {
              controller.selectFolderDestination(folderId);
            }
          },
        ),
      );
      return;
    }
    controller.selectFolderDestination(folderId);
    unawaited(
      _openNarrowNoteEditor(
        null,
        targetFolderId: folderId,
      ),
    );
  }

  void _promptRestoreTrashedNote(NoteEntity note) {
    final controller = widget.effectiveController;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Restore note from Trash before editing'),
        action: SnackBarAction(
          label: 'Restore',
          onPressed: () => unawaited(controller.restoreFromTrash(note.id)),
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  void _confirmPermanentDelete(NoteEntity note) {
    unawaited(
      DaywellConfirmationDialog.show(
        context,
        title: 'Delete Permanently?',
        message:
            'Delete "${note.displayTitle}" permanently? This cannot be undone.',
        cancelLabel: 'Cancel',
        confirmLabel: 'Delete',
        isDestructive: true,
        icon: Icons.delete_forever_outlined,
      ).then((confirmed) {
        if (!confirmed || !mounted) return;
        if (_selectedNoteId == note.id) {
          _editorSurfaceKey.currentState?.discardPendingEditsForWideClose();
          setState(() {
            _selectedNoteId = null;
            _isNewDraftSelected = false;
            _editorSessionToken++;
          });
        }
        unawaited(widget.effectiveController.permanentlyDeleteNote(note.id));
      }),
    );
  }

  void _confirmEmptyTrash(NotesController controller, int count) {
    unawaited(
      DaywellConfirmationDialog.show(
        context,
        title: 'Empty Trash?',
        message:
            'Permanently delete $count trashed ${count == 1 ? 'note' : 'notes'}? This cannot be undone.',
        cancelLabel: 'Cancel',
        confirmLabel: 'Empty Trash',
        isDestructive: true,
        icon: Icons.delete_sweep_outlined,
      ).then((confirmed) {
        if (!confirmed || !mounted) return;
        if (_selectedNoteId != null) {
          final current = controller.state.findById(_selectedNoteId!);
          if (current == null || current.isTrashed) {
            _editorSurfaceKey.currentState?.discardPendingEditsForWideClose();
            setState(() {
              _selectedNoteId = null;
              _isNewDraftSelected = false;
              _editorSessionToken++;
            });
          }
        }
        unawaited(controller.emptyTrash());
      }),
    );
  }

  Future<String?> _showFolderNameDialog(
    NotesController controller, {
    String? oldName,
  }) =>
      _showNotesFolderNameDialog(context, controller, oldName: oldName);

  void _handleCreateFolderFromList(NotesController controller) {
    unawaited(() async {
      final created = await _showFolderNameDialog(controller);
      if (created == null || !mounted) return;
      controller.setCategoryFilter(created);
      if (controller.state.sectionFilter == 'trash' ||
          controller.state.sectionFilter == 'archive') {
        controller.setSectionFilter('active');
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Created folder "${_formatFolderLabel(created)}"'),
        ),
      );
    }());
  }

  void _handleRenameFolderFromList(
    NotesController controller,
    String folderName,
  ) {
    unawaited(() async {
      final renamed = await _showFolderNameDialog(
        controller,
        oldName: folderName,
      );
      if (renamed == null || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Renamed folder to "${_formatFolderLabel(renamed)}"'),
        ),
      );
    }());
  }

  void _confirmDeleteFolder(
    NotesController controller,
    String folderName,
    NotesModuleState moduleState,
  ) {
    final normalized = NoteDomainHelpers.normalizeFlutterCategory(folderName);
    final affectedCount = moduleState.notes
        .where((n) => !n.isTrashed && n.category == normalized)
        .length;
    final label = _formatFolderLabel(normalized);
    unawaited(
      DaywellConfirmationDialog.show(
        context,
        title: 'Delete Folder?',
        message: affectedCount > 0
            ? 'Delete "$label"? No notes will be deleted — $affectedCount ${affectedCount == 1 ? 'note' : 'notes'} will move safely to "General".'
            : 'Delete empty folder "$label"?',
        cancelLabel: 'Cancel',
        confirmLabel: 'Delete Folder',
        isDestructive: true,
        icon: Icons.folder_delete_outlined,
      ).then((confirmed) async {
        if (!confirmed || !mounted) return;
        final res = await controller.deleteFolder(
          normalized,
          destinationFolder: 'general',
        );
        if (!mounted) return;
        if (!res.ok) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(res.errorMessage ?? 'Could not delete folder.'),
            ),
          );
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res.movedCount > 0
                  ? 'Deleted "$label" — moved ${res.movedCount} ${res.movedCount == 1 ? 'note' : 'notes'} to General'
                  : 'Deleted folder "$label"',
            ),
          ),
        );
      }),
    );
  }

  void _showMoveNoteFolderDialog(NotesController controller, NoteEntity note) {
    if (!controller.hasFolderRepository) {
      _showLegacyMoveNoteFolderDialog(controller, note);
      return;
    }

    final latestNote = controller.state.findById(note.id);
    if (latestNote == null) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Note no longer exists.')),
      );
      return;
    }
    if (!NoteDomainHelpers.isActive(latestNote)) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            latestNote.isTrashed
                ? 'Restore note from Trash before moving folders.'
                : 'Unarchive note before moving folders.',
          ),
        ),
      );
      return;
    }

    unawaited(() async {
      final moved = await _showNoteMoveToFolderPicker(
        context,
        controller,
        latestNote,
      );
      if (moved == null || !mounted) return;
      final destName = moved.folderId != null
          ? controller.getFolderById(moved.folderId!)?.name
          : null;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            destName != null ? 'Moved to "$destName"' : 'Moved note to folder',
          ),
        ),
      );
    }());
  }

  void _showLegacyMoveNoteFolderDialog(
    NotesController controller,
    NoteEntity note,
  ) {
    const defaultOrder = ['reflection', 'reference', 'learning', 'general'];
    final extra = controller.state.availableCategories
        .where((c) => !defaultOrder.contains(c))
        .toList()
      ..sort();
    final folders = <String>[
      ...defaultOrder,
      ...extra,
      if (!defaultOrder.contains(note.category) &&
          !extra.contains(note.category))
        note.category,
    ];

    unawaited(
      showDialog<void>(
        context: context,
        builder: (ctx) {
          final semantic = ctx.daywellColors;
          final colorScheme = Theme.of(ctx).colorScheme;
          return AlertDialog(
            title: const Text('Move to Folder'),
            content: SizedBox(
              width: double.maxFinite,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final folder in folders)
                      ListTile(
                        leading: Icon(
                          folder == note.category
                              ? Icons.folder_rounded
                              : Icons.folder_outlined,
                          color: folder == note.category
                              ? colorScheme.primary
                              : semantic.textSecondary,
                        ),
                        title: Text(
                          _formatFolderLabel(folder),
                          style: DaywellTypography.fromToken(
                            SharedDesignTokens.typeBody,
                            color: semantic.textPrimary,
                          ).copyWith(
                            fontWeight: folder == note.category
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                        trailing: folder == note.category
                            ? Icon(
                                Icons.check_rounded,
                                color: colorScheme.primary,
                              )
                            : null,
                        onTap: () {
                          Navigator.pop(ctx);
                          unawaited(() async {
                            if (_isWideLayout && _selectedNoteId == note.id) {
                              final ok = await _editorSurfaceKey.currentState
                                      ?.flushPendingSaves() ??
                                  true;
                              if (!ok || !mounted) return;
                            }
                            final res = await controller.moveNoteToFolder(
                              note.id,
                              folder,
                            );
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  res.saved
                                      ? 'Moved to "${_formatFolderLabel(folder)}"'
                                      : (res.errorMessage ??
                                          'Could not move note.'),
                                ),
                              ),
                            );
                          }());
                        },
                      ),
                    const Divider(),
                    ListTile(
                      leading: Icon(
                        Icons.create_new_folder_outlined,
                        color: colorScheme.primary,
                      ),
                      title: Text(
                        'New Folder...',
                        style: DaywellTypography.fromToken(
                          SharedDesignTokens.typeBody,
                          color: colorScheme.primary,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(() async {
                          if (_isWideLayout && _selectedNoteId == note.id) {
                            final ok = await _editorSurfaceKey.currentState
                                    ?.flushPendingSaves() ??
                                true;
                            if (!ok || !mounted) return;
                          }
                          final created =
                              await _showFolderNameDialog(controller);
                          if (created == null || !mounted) return;
                          final res = await controller.moveNoteToFolder(
                            note.id,
                            created,
                          );
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                res.saved
                                    ? 'Moved to "${_formatFolderLabel(created)}"'
                                    : (res.errorMessage ??
                                        'Could not move note.'),
                              ),
                            ),
                          );
                        }());
                      },
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              DaywellButton(
                label: 'Cancel',
                variant: DaywellButtonVariant.text,
                size: DaywellButtonSize.compact,
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmptyStateSubfolderTile({
    required NotesController controller,
    required NotesModuleState moduleState,
    required NoteFolderEntity child,
    required DaywellSemanticColors semantic,
    required ColorScheme colorScheme,
    required TextTheme textTheme,
  }) {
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
      onTap: () => _navigateWorkspaceDestination(
        () => controller.selectFolderDestination(child.id),
      ),
      excludeSemantics: true,
      child: Material(
        color: semantic.card,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: semantic.divider),
        ),
        child: InkWell(
          key: NotesView.folderEmptyChildFolderKey(child.id),
          borderRadius: radius,
          onTap: () => _navigateWorkspaceDestination(
            () => controller.selectFolderDestination(child.id),
          ),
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

  Widget _buildEmptyState(
    BuildContext context,
    NotesController controller,
    NotesModuleState moduleState,
  ) {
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
        onActionPressed: () {
          _searchController.clear();
          controller.clearFilters(resetNavigation: false);
        },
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
        onActionPressed: () => _openNoteEditor(),
      );
    }

    if (section == 'recent') {
      return DaywellEmptyState(
        icon: Icons.history_rounded,
        message: 'No recently opened notes yet',
        subtitle:
            'Notes you open will appear here in the order you viewed them.',
        actionLabel: 'Browse All Notes',
        onActionPressed: controller.selectAllNotes,
      );
    }

    if (section == 'favorites') {
      return DaywellEmptyState(
        icon: Icons.star_outline_rounded,
        message: 'No favorite notes yet',
        subtitle: 'Star notes you revisit often for quick access.',
        actionLabel: 'Create First Note',
        onActionPressed: () => _openNoteEditor(),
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
          key: NotesView.folderEmptyStateKey,
          child: DaywellEmptyState(
            icon: Icons.folder_open_outlined,
            message: 'No notes in ${selectedFolder.name}',
            subtitle: subtitle,
            actionLabel: 'Create First Note',
            onActionPressed: () => _openNoteEditor(null, selectedFolder.id),
          ),
        );
      }

      return Center(
        key: NotesView.folderEmptyStateKey,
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
                  onPressed: () => _openNoteEditor(null, selectedFolder.id),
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
                        _buildEmptyStateSubfolderTile(
                          controller: controller,
                          moduleState: moduleState,
                          child: childFolders[i],
                          semantic: semantic,
                          colorScheme: colorScheme,
                          textTheme: textTheme,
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
        message: 'No notes in ${_formatFolderLabel(category)}',
        subtitle: 'Create a note in this folder or switch folders above.',
        actionLabel: 'Create First Note',
        onActionPressed: () => _openNoteEditor(),
      );
    }

    return DaywellEmptyState(
      icon: Icons.note_alt_outlined,
      message: 'No notes in this view yet',
      subtitle: 'Capture reflections, checklists, and linked references.',
      actionLabel: 'Create First Note',
      onActionPressed: () => _openNoteEditor(),
    );
  }

  String _sectionDisplayLabel(String section) {
    switch (section) {
      case 'recent':
        return 'Recently Opened';
      case 'pinned':
        return 'Pinned Notes';
      case 'favorites':
        return 'Favorites';
      case 'archive':
        return 'Archive';
      case 'trash':
        return 'Trash';
      case 'active':
      default:
        return 'All Notes';
    }
  }

  String _dateFilterDisplayLabel(String dateFilter) {
    switch (dateFilter) {
      case 'updated_7d':
        return 'Updated 7d';
      case 'updated_30d':
        return 'Updated 30d';
      case 'created_7d':
        return 'Created 7d';
      case 'created_30d':
        return 'Created 30d';
      default:
        return 'Any Date';
    }
  }

  String _sortDisplayLabel(String sortBy) {
    switch (sortBy) {
      case 'created':
        return 'Recently Created';
      case 'alpha':
        return 'A–Z';
      case 'oldest':
        return 'Oldest First';
      default:
        return 'Recently Modified';
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.effectiveController;
    final tasksController = widget.effectiveTasksController;
    final projectsController = widget.effectiveProjectsController;
    final calendarController = widget.effectiveCalendarController;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final semantic = context.daywellColors;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final double? adaptiveToolbarHeight = textScale > 1.3
        ? (kToolbarHeight * textScale.clamp(1.0, 2.1)).ceilToDouble()
        : null;

    return AnimatedBuilder(
      animation: Listenable.merge([
        controller,
        if (tasksController != null) tasksController,
        if (projectsController != null) projectsController,
        if (calendarController != null) calendarController,
      ]),
      builder: (context, _) {
        final moduleState = controller.state;
        final projectTitlesById = projectsController != null
            ? ProjectNotesHelper.buildProjectTitlesById(
                projectsController.state.projects,
              )
            : const <String, String>{};
        final eventTitlesById = calendarController != null
            ? CalendarNotesHelper.buildEventTitlesById(
                calendarController.state.events,
              )
            : const <String, String>{};
        final notes = moduleState.filterNotes(
          projectTitlesById: projectTitlesById,
          eventTitlesById: eventTitlesById,
        );
        const defaultOrder = ['reflection', 'reference', 'learning', 'general'];
        final knownCategories = moduleState.sectionFilter == 'trash'
            ? moduleState.availableAllCategories
            : moduleState.availableCategories;
        final extraCategories = knownCategories
            .where((c) => !defaultOrder.contains(c))
            .toList()
          ..sort();
        if (moduleState.categoryFilter != 'all' &&
            !defaultOrder.contains(moduleState.categoryFilter) &&
            !extraCategories.contains(moduleState.categoryFilter)) {
          extraCategories.add(moduleState.categoryFilter);
          extraCategories.sort();
        }
        final categoryChips = <String>[
          'all',
          ...defaultOrder,
          ...extraCategories,
        ];
        final availableTags = <String>[...moduleState.availableTags];
        if (moduleState.tagFilter != 'all' &&
            !availableTags.any(
              (t) => t.toLowerCase() == moduleState.tagFilter.toLowerCase(),
            )) {
          availableTags.add(moduleState.tagFilter);
        }
        final hasError = moduleState.errorMessage != null &&
            moduleState.errorMessage!.trim().isNotEmpty;
        final hasActiveFilters = moduleState.searchQuery.isNotEmpty ||
            moduleState.categoryFilter != 'all' ||
            moduleState.tagFilter != 'all' ||
            moduleState.dateFilter != 'all' ||
            moduleState.sortBy != 'recent';
        final List<NoteFolderEntity> selectedBreadcrumbs =
            moduleState.selectedFolder != null
                ? moduleState.folderBreadcrumbs(moduleState.selectedFolder!.id)
                : const <NoteFolderEntity>[];
        final String destinationLabel = selectedBreadcrumbs.isNotEmpty
            ? selectedBreadcrumbs.map((f) => f.name).join(' / ')
            : (moduleState.selectedFolder != null
                ? moduleState.selectedFolder!.name
                : _sectionDisplayLabel(moduleState.sectionFilter));
        final String trimmedQuery = moduleState.searchQuery.trim();
        final String? querySummary = trimmedQuery.isEmpty
            ? null
            : (trimmedQuery.length > 24
                ? '${trimmedQuery.substring(0, 24)}…'
                : trimmedQuery);
        final bool includeSectionScopeInSummary =
            moduleState.selectedFolder == null &&
                moduleState.sectionFilter != 'active';
        final String? activeSummary = hasActiveFilters
            ? '${notes.length} ${notes.length == 1 ? 'note' : 'notes'}'
                '${includeSectionScopeInSummary ? ' · ${_sectionDisplayLabel(moduleState.sectionFilter)}' : ''}'
                '${querySummary != null ? ' · "$querySummary"' : ''}'
                '${moduleState.categoryFilter != 'all' ? ' · ${_formatFolderLabel(moduleState.categoryFilter)}' : ''}'
                '${moduleState.tagFilter != 'all' ? ' · #${moduleState.tagFilter}' : ''}'
                '${moduleState.dateFilter != 'all' ? ' · ${_dateFilterDisplayLabel(moduleState.dateFilter)}' : ''}'
                '${moduleState.sortBy != 'recent' ? ' · ${_sortDisplayLabel(moduleState.sortBy)}' : ''}'
            : null;
        final bool canManageSelectedFolder = !controller.hasFolderRepository &&
            moduleState.categoryFilter != 'all' &&
            !NoteEntity.defaultCategories.contains(moduleState.categoryFilter);
        final NoteEntity? selectedWideNote = _selectedNoteId != null
            ? moduleState.findById(_selectedNoteId!)
            : null;
        if (_selectedNoteId != null &&
            (selectedWideNote == null || selectedWideNote.isTrashed)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _selectedNoteId == null) return;
            final latest = controller.state.findById(_selectedNoteId!);
            if (latest == null || latest.isTrashed) {
              _editorSurfaceKey.currentState?.discardPendingEditsForWideClose();
              setState(() {
                _selectedNoteId = null;
                _isNewDraftSelected = false;
                _editorSessionToken++;
              });
            }
          });
        }

        Widget buildMasterColumn({
          required bool isWide,
          required bool inlineSidebarVisible,
        }) {
          final Widget masterHeader = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isWide)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SharedDesignTokens.spacingMd,
                    SharedDesignTokens.spacingCompact,
                    SharedDesignTokens.spacingMd,
                    0,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: SharedDesignTokens.spacingSm,
                      runSpacing: SharedDesignTokens.spacingXs,
                      children: [
                        Text(
                          '${notes.length} ${notes.length == 1 ? 'note' : 'notes'} · $destinationLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.label(
                            color: semantic.textSecondary,
                          ),
                        ),
                        DaywellButton(
                          label: 'New Note',
                          leadingIcon: Icons.add,
                          variant: DaywellButtonVariant.primary,
                          size: DaywellButtonSize.compact,
                          onPressed: () => _openNoteEditor(),
                        ),
                      ],
                    ),
                  ),
                ),
              if (moduleState.sectionFilter == 'active' &&
                  selectedBreadcrumbs.isNotEmpty)
                _FolderBreadcrumbBar(
                  breadcrumbs: selectedBreadcrumbs,
                  isCompact: !isWide,
                  onSelectAllNotes: () => _navigateWorkspaceDestination(
                    controller.selectAllNotes,
                    isAlreadyActive: moduleState.selectedFolderId == null &&
                        moduleState.sectionFilter == 'active' &&
                        moduleState.categoryFilter == 'all',
                  ),
                  onSelectFolder: (folderId) => _navigateWorkspaceDestination(
                    () => controller.selectFolderDestination(folderId),
                    isAlreadyActive: moduleState.selectedFolderId == folderId &&
                        moduleState.sectionFilter == 'active' &&
                        moduleState.categoryFilter == 'all',
                  ),
                ),
              Builder(
                builder: (_) {
                  final int activeSecondaryFilterCount =
                      (moduleState.tagFilter != 'all' ? 1 : 0) +
                          (moduleState.dateFilter != 'all' ? 1 : 0);
                  final bool isFiltersSelected =
                      _showSecondaryFilters || activeSecondaryFilterCount > 0;
                  final Widget filtersChip = FilterChip(
                    key: NotesView.filtersButtonKey,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    showCheckmark: false,
                    tooltip: activeSecondaryFilterCount > 0
                        ? 'Filters ($activeSecondaryFilterCount active)'
                        : 'Filters',
                    avatar: Icon(
                      Icons.tune_rounded,
                      size: DaywellIconSize.xs,
                      color: isFiltersSelected
                          ? colorScheme.onPrimaryContainer
                          : semantic.textSecondary,
                    ),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'Filters',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DaywellTypography.caption(
                              color: isFiltersSelected
                                  ? colorScheme.onPrimaryContainer
                                  : semantic.textSecondary,
                            ).copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (activeSecondaryFilterCount > 0) ...[
                          const SizedBox(width: SharedDesignTokens.spacingXs),
                          Container(
                            key: NotesView.filtersActiveCountKey,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5.0,
                              vertical: 1.0,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  colorScheme.primary.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(
                                SharedDesignTokens.radiusFull,
                              ),
                            ),
                            child: Text(
                              '$activeSecondaryFilterCount',
                              style: DaywellTypography.caption(
                                color: colorScheme.onPrimaryContainer,
                              ).copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ],
                    ),
                    selected: isFiltersSelected,
                    onSelected: (selected) => setState(
                      () => _showSecondaryFilters = selected,
                    ),
                  );
                  final List<(String, String)> sectionChips =
                      controller.hasFolderRepository
                          ? const <(String, String)>[
                              ('pinned', 'Pinned Notes'),
                              ('archive', 'Archive'),
                              ('trash', 'Trash'),
                            ]
                          : (inlineSidebarVisible
                              ? const <(String, String)>[
                                  ('pinned', 'Pinned Notes'),
                                  ('archive', 'Archive'),
                                  ('trash', 'Trash'),
                                ]
                              : const <(String, String)>[
                                  ('active', 'All Notes'),
                                  ('pinned', 'Pinned Notes'),
                                  ('favorites', 'Favorites'),
                                  ('archive', 'Archive'),
                                  ('trash', 'Trash'),
                                ]);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DaywellSearchFilterBar(
                        searchController: _searchController,
                        searchHintText: 'Search notes, tags, or folders...',
                        searchSemanticLabel: 'Search notes, tags, or folders',
                        onSearchChanged: (value) {
                          final wideSurface = _editorSurfaceKey.currentState;
                          if (_isWideLayout &&
                              wideSurface != null &&
                              wideSurface.hasPendingChanges &&
                              !wideSurface.isNewBlankDraft) {
                            unawaited(wideSurface.flushPendingSaves());
                          }
                          controller.setSearchQuery(value);
                        },
                        onSearchCleared: () {
                          _searchController.clear();
                          controller.setSearchQuery('');
                        },
                        trailingAction: filtersChip,
                        hasActiveFilters: hasActiveFilters,
                        activeSummary: activeSummary,
                        onClearFilters: () {
                          _searchController.clear();
                          controller.clearFilters(resetNavigation: false);
                        },
                        showBottomDivider: false,
                        padding: const EdgeInsets.fromLTRB(
                          SharedDesignTokens.spacingMd,
                          SharedDesignTokens.spacingSm,
                          SharedDesignTokens.spacingMd,
                          SharedDesignTokens.spacingXs,
                        ),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.fromLTRB(
                          SharedDesignTokens.spacingMd,
                          SharedDesignTokens.spacingXs,
                          SharedDesignTokens.spacingMd,
                          controller.hasFolderRepository
                              ? SharedDesignTokens.spacingSm
                              : SharedDesignTokens.spacingXs,
                        ),
                        child: Row(
                          children: [
                            for (int i = 0; i < sectionChips.length; i++) ...[
                              if (i > 0)
                                const SizedBox(
                                  width: SharedDesignTokens.spacingSm,
                                ),
                              Builder(
                                builder: (_) {
                                  final sec = sectionChips[i];
                                  final bool isSelected =
                                      moduleState.sectionFilter == sec.$1;
                                  return ChoiceChip(
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.padded,
                                    visualDensity: VisualDensity.compact,
                                    showCheckmark: sec.$1 != 'pinned',
                                    avatar: sec.$1 == 'pinned'
                                        ? Icon(
                                            isSelected
                                                ? Icons.push_pin_rounded
                                                : Icons.push_pin_outlined,
                                            size: DaywellIconSize.xs,
                                            color: isSelected
                                                ? colorScheme.onPrimaryContainer
                                                : semantic.textSecondary,
                                          )
                                        : null,
                                    label: Text(
                                      sec.$2,
                                      style: DaywellTypography.label(
                                        color: isSelected
                                            ? colorScheme.onPrimaryContainer
                                            : semantic.textSecondary,
                                      ),
                                    ),
                                    selected: isSelected,
                                    onSelected: (_) {
                                      _navigateWorkspaceDestination(() {
                                        if (sec.$1 == 'active') {
                                          controller.selectAllNotes();
                                        } else if (sec.$1 == 'favorites') {
                                          controller.selectFavorites();
                                        } else if (sec.$1 == 'archive') {
                                          controller.selectArchive();
                                        } else if (sec.$1 == 'trash') {
                                          controller.selectTrash();
                                        } else {
                                          controller.setSectionFilter(sec.$1);
                                        }
                                      });
                                    },
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!controller.hasFolderRepository)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(
                            SharedDesignTokens.spacingMd,
                            0,
                            SharedDesignTokens.spacingMd,
                            SharedDesignTokens.spacingSm,
                          ),
                          child: Row(
                            children: [
                              for (final cat in categoryChips) ...[
                                FilterChip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(
                                    _formatFolderLabel(cat),
                                    style: DaywellTypography.caption(
                                      color: moduleState.categoryFilter == cat
                                          ? colorScheme.onPrimaryContainer
                                          : semantic.textSecondary,
                                    ),
                                  ),
                                  selected: moduleState.categoryFilter == cat,
                                  onSelected: (_) =>
                                      controller.setCategoryFilter(
                                    moduleState.categoryFilter == cat &&
                                            cat != 'all'
                                        ? 'all'
                                        : cat,
                                  ),
                                ),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingSm,
                                ),
                              ],
                              ActionChip(
                                visualDensity: VisualDensity.compact,
                                avatar: Icon(
                                  Icons.create_new_folder_outlined,
                                  size: DaywellIconSize.xs,
                                  color: colorScheme.primary,
                                ),
                                label: Text(
                                  'New Folder',
                                  style: DaywellTypography.caption(
                                    color: colorScheme.primary,
                                  ).copyWith(fontWeight: FontWeight.w600),
                                ),
                                onPressed: () =>
                                    _handleCreateFolderFromList(controller),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (canManageSelectedFolder)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SharedDesignTokens.spacingMd,
                    0,
                    SharedDesignTokens.spacingMd,
                    SharedDesignTokens.spacingSm,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SharedDesignTokens.spacingCompact,
                      vertical: SharedDesignTokens.spacingXs,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.surfaceSubtle,
                      borderRadius: BorderRadius.circular(
                        SharedDesignTokens.radiusMd,
                      ),
                    ),
                    child: Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      runSpacing: SharedDesignTokens.spacingXs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.folder_outlined,
                              size: DaywellIconSize.xs,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(
                              width: SharedDesignTokens.spacingXs,
                            ),
                            Text(
                              'Folder: ${_formatFolderLabel(moduleState.categoryFilter)}',
                              style: DaywellTypography.label(
                                color: semantic.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        DaywellButton(
                          label: 'Rename',
                          variant: DaywellButtonVariant.outlined,
                          size: DaywellButtonSize.compact,
                          onPressed: () => _handleRenameFolderFromList(
                            controller,
                            moduleState.categoryFilter,
                          ),
                        ),
                        DaywellButton(
                          label: 'Delete Folder',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: () => _confirmDeleteFolder(
                            controller,
                            moduleState.categoryFilter,
                            moduleState,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_showSecondaryFilters ||
                  moduleState.tagFilter != 'all' ||
                  moduleState.dateFilter != 'all') ...[
                if (availableTags.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(
                      SharedDesignTokens.spacingMd,
                      0,
                      SharedDesignTokens.spacingMd,
                      SharedDesignTokens.spacingXs,
                    ),
                    child: Row(
                      children: [
                        FilterChip(
                          label: Text(
                            'All Tags',
                            style: DaywellTypography.caption(
                              color: moduleState.tagFilter == 'all'
                                  ? colorScheme.onPrimaryContainer
                                  : semantic.textSecondary,
                            ),
                          ),
                          selected: moduleState.tagFilter == 'all',
                          onSelected: (_) => controller.setTagFilter('all'),
                        ),
                        const SizedBox(width: SharedDesignTokens.spacingSm),
                        for (final tag in availableTags) ...[
                          FilterChip(
                            label: Text(
                              '#$tag',
                              style: DaywellTypography.caption(
                                color: moduleState.tagFilter.toLowerCase() ==
                                        tag.toLowerCase()
                                    ? colorScheme.onPrimaryContainer
                                    : semantic.textSecondary,
                              ),
                            ),
                            selected: moduleState.tagFilter.toLowerCase() ==
                                tag.toLowerCase(),
                            onSelected: (_) => controller.setTagFilter(
                              moduleState.tagFilter.toLowerCase() ==
                                      tag.toLowerCase()
                                  ? 'all'
                                  : tag,
                            ),
                          ),
                          const SizedBox(
                            width: SharedDesignTokens.spacingSm,
                          ),
                        ],
                      ],
                    ),
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(
                    SharedDesignTokens.spacingMd,
                    0,
                    SharedDesignTokens.spacingMd,
                    SharedDesignTokens.spacingSm,
                  ),
                  child: Row(
                    children: [
                      for (final opt in const [
                        ('all', 'Any Date'),
                        ('updated_7d', 'Updated 7d'),
                        ('updated_30d', 'Updated 30d'),
                        ('created_7d', 'Created 7d'),
                        ('created_30d', 'Created 30d'),
                      ]) ...[
                        ChoiceChip(
                          label: Text(
                            opt.$2,
                            style: DaywellTypography.caption(
                              color: moduleState.dateFilter == opt.$1
                                  ? colorScheme.onPrimaryContainer
                                  : semantic.textSecondary,
                            ),
                          ),
                          selected: moduleState.dateFilter == opt.$1,
                          onSelected: (_) => controller.setDateFilter(opt.$1),
                        ),
                        const SizedBox(width: SharedDesignTokens.spacingSm),
                      ],
                    ],
                  ),
                ),
              ],
              if (hasError)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SharedDesignTokens.spacingMd,
                    SharedDesignTokens.spacingXs,
                    SharedDesignTokens.spacingMd,
                    SharedDesignTokens.spacingSm,
                  ),
                  child: DaywellStatusBanner(
                    tone: DaywellStatusTone.error,
                    title: 'Notes persistence error',
                    message: moduleState.errorMessage!,
                    actionLabel: 'Retry',
                    onActionPressed: () => unawaited(controller.loadNotes()),
                  ),
                ),
              if (moduleState.sectionFilter == 'trash' && notes.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(
                    SharedDesignTokens.spacingMd,
                    0,
                    SharedDesignTokens.spacingMd,
                    SharedDesignTokens.spacingSm,
                  ),
                  child: DaywellStatusBanner(
                    tone: DaywellStatusTone.warning,
                    title: 'Trash',
                    message:
                        'Tap a trashed note to restore it before editing, or use the menu to delete permanently.',
                  ),
                ),
              const Divider(height: 1),
            ],
          );

          final Widget masterList;
          if (moduleState.isLoading && notes.isEmpty) {
            masterList = const DaywellLoadingIndicator(
              label: 'Loading notes...',
            );
          } else if (notes.isEmpty) {
            masterList = _buildEmptyState(context, controller, moduleState);
          } else {
            masterList = LayoutBuilder(
              builder: (context, listConstraints) {
                final bottomPad = isWide ? SharedDesignTokens.spacingMd : 88.0;
                int? findNoteCardChildIndex(Key key) {
                  if (key is ValueKey<String> &&
                      key.value.startsWith('note-card-')) {
                    final id = key.value.substring('note-card-'.length);
                    final idx = notes.indexWhere((NoteEntity n) => n.id == id);
                    return idx >= 0 ? idx : null;
                  }
                  return null;
                }

                if (moduleState.isGridView) {
                  final double availableWidth = listConstraints.maxWidth;
                  final int crossAxisCount;
                  if (availableWidth >= SharedDesignTokens.breakpointExpanded) {
                    crossAxisCount = 3;
                  } else if (availableWidth < 400) {
                    crossAxisCount = 1;
                  } else {
                    crossAxisCount = 2;
                  }
                  final num clampedScale = textScale.clamp(1.0, 2.0);
                  final double cardExtent =
                      (256.0 * clampedScale).ceilToDouble();
                  return GridView.builder(
                    padding: EdgeInsets.fromLTRB(
                      SharedDesignTokens.spacingMd,
                      SharedDesignTokens.spacingCompact,
                      SharedDesignTokens.spacingMd,
                      bottomPad,
                    ),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      crossAxisSpacing: SharedDesignTokens.spacingCompact,
                      mainAxisSpacing: SharedDesignTokens.spacingCompact,
                      mainAxisExtent: cardExtent,
                    ),
                    itemCount: notes.length,
                    findChildIndexCallback: findNoteCardChildIndex,
                    itemBuilder: (_, i) => _buildNoteCard(
                      notes[i],
                      true,
                      key: ValueKey('note-card-${notes[i].id}'),
                      isSelected: isWide &&
                          !_isNewDraftSelected &&
                          _selectedNoteId == notes[i].id,
                    ),
                  );
                }

                return ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    SharedDesignTokens.spacingMd,
                    SharedDesignTokens.spacingCompact,
                    SharedDesignTokens.spacingMd,
                    bottomPad,
                  ),
                  itemCount: notes.length,
                  findChildIndexCallback: findNoteCardChildIndex,
                  itemBuilder: (_, i) => Center(
                    key: ValueKey('note-card-${notes[i].id}'),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: SharedDesignTokens.breakpointMaxContentWidth,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(
                          bottom: SharedDesignTokens.spacingSm,
                        ),
                        child: _buildNoteCard(
                          notes[i],
                          false,
                          isSelected: isWide &&
                              !_isNewDraftSelected &&
                              _selectedNoteId == notes[i].id,
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          }

          return LayoutBuilder(
            builder: (context, masterConstraints) {
              final double availableHeight = masterConstraints.maxHeight;
              final double maxHeaderHeight;
              if (!availableHeight.isFinite) {
                maxHeaderHeight = double.infinity;
              } else if (availableHeight > 120.0) {
                maxHeaderHeight = availableHeight - 80.0;
              } else {
                maxHeaderHeight = availableHeight * 0.5;
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxHeaderHeight),
                    child: SingleChildScrollView(child: masterHeader),
                  ),
                  Expanded(child: masterList),
                ],
              );
            },
          );
        }

        return LayoutBuilder(
          builder: (context, viewportConstraints) {
            final double viewportWidth = viewportConstraints.maxWidth;
            final bool supportsInlineSidebar =
                viewportWidth >= SharedDesignTokens.breakpointMedium;
            final bool defaultSidebarCollapsed = supportsInlineSidebar &&
                viewportWidth < SharedDesignTokens.breakpointExpanded;
            final bool isSidebarCollapsed =
                _userSidebarCollapsedOverride ?? defaultSidebarCollapsed;
            final bool showInlineSidebar =
                supportsInlineSidebar && !isSidebarCollapsed;
            final bool isWide =
                viewportWidth >= SharedDesignTokens.breakpointExpanded;
            _isWideLayout = isWide;

            Widget buildNavPanel({required bool isDrawer}) {
              final bool hasFolders = controller.hasFolderRepository;
              return NotesWorkspaceNavPanel(
                moduleState: moduleState,
                isDrawer: isDrawer,
                showCloseButton: isDrawer,
                onClose: isDrawer ? () => Navigator.of(context).pop() : null,
                onSelectAllNotes: () => _navigateWorkspaceDestination(
                  controller.selectAllNotes,
                  closeDrawer: isDrawer,
                  isAlreadyActive: moduleState.selectedFolderId == null &&
                      moduleState.sectionFilter == 'active' &&
                      moduleState.categoryFilter == 'all',
                ),
                onSelectFavorites: () => _navigateWorkspaceDestination(
                  controller.selectFavorites,
                  closeDrawer: isDrawer,
                  isAlreadyActive: moduleState.selectedFolderId == null &&
                      moduleState.sectionFilter == 'favorites' &&
                      moduleState.categoryFilter == 'all',
                ),
                onSelectRecentlyOpened: () => _navigateWorkspaceDestination(
                  controller.selectRecentlyOpened,
                  closeDrawer: isDrawer,
                  isAlreadyActive: moduleState.selectedFolderId == null &&
                      moduleState.sectionFilter == 'recent' &&
                      moduleState.categoryFilter == 'all',
                ),
                onSelectArchive: () => _navigateWorkspaceDestination(
                  controller.selectArchive,
                  closeDrawer: isDrawer,
                  isAlreadyActive: moduleState.selectedFolderId == null &&
                      moduleState.sectionFilter == 'archive' &&
                      moduleState.categoryFilter == 'all',
                ),
                onSelectTrash: () => _navigateWorkspaceDestination(
                  controller.selectTrash,
                  closeDrawer: isDrawer,
                  isAlreadyActive: moduleState.selectedFolderId == null &&
                      moduleState.sectionFilter == 'trash' &&
                      moduleState.categoryFilter == 'all',
                ),
                onSelectFolder: (folderId) => _navigateWorkspaceDestination(
                  () => controller.selectFolderDestination(folderId),
                  closeDrawer: isDrawer,
                  isAlreadyActive: moduleState.selectedFolderId == folderId &&
                      moduleState.sectionFilter == 'active' &&
                      moduleState.categoryFilter == 'all',
                ),
                onToggleFolderExpanded: controller.toggleFolderExpanded,
                onTogglePinFolder: hasFolders
                    ? (folderId) =>
                        _handleTogglePinFolderFromNav(controller, folderId)
                    : null,
                onUnpinFolder: hasFolders
                    ? (folderId) =>
                        _handleUnpinFolderFromNav(controller, folderId)
                    : null,
                onCreateRootFolder: hasFolders
                    ? () => _handleCreateRootFolderFromNav(controller)
                    : null,
                onCreateSubfolder: hasFolders
                    ? (folderId) =>
                        _handleCreateSubfolderFromNav(controller, folderId)
                    : null,
                onCreateNoteInFolder: hasFolders
                    ? (folderId) => _handleNewNoteInFolder(
                          controller,
                          folderId,
                          closeDrawer: isDrawer,
                        )
                    : null,
                onRenameFolder: hasFolders
                    ? (folderId) =>
                        _handleRenameFolderFromNav(controller, folderId)
                    : null,
                onMoveFolder: hasFolders
                    ? (folderId) =>
                        _handleMoveFolderFromNav(controller, folderId)
                    : null,
                onDeleteFolder: hasFolders
                    ? (folderId) =>
                        _handleDeleteFolderFromNav(controller, folderId)
                    : null,
              );
            }

            final double effectiveMasterHostWidth = showInlineSidebar
                ? viewportWidth
                : viewportWidth
                    .clamp(0.0, SharedDesignTokens.breakpointMaxWideWidth)
                    .toDouble();
            final double wideMasterWidth = showInlineSidebar
                ? ((effectiveMasterHostWidth -
                            NotesWorkspaceNavPanel.sidebarWidth -
                            1.0) *
                        0.36)
                    .clamp(240.0, 340.0)
                    .toDouble()
                : (effectiveMasterHostWidth * 0.34)
                    .clamp(280.0, 360.0)
                    .toDouble();

            final Widget notesContent = isWide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: wideMasterWidth,
                        child: buildMasterColumn(
                          isWide: true,
                          inlineSidebarVisible: showInlineSidebar,
                        ),
                      ),
                      VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: semantic.divider,
                      ),
                      Expanded(
                        child: _buildWideDetailPane(
                          context,
                          controller,
                          tasksController,
                          selectedWideNote,
                          notes.isEmpty,
                        ),
                      ),
                    ],
                  )
                : buildMasterColumn(
                    isWide: false,
                    inlineSidebarVisible: showInlineSidebar,
                  );

            return Scaffold(
              key: _scaffoldKey,
              drawer: supportsInlineSidebar
                  ? null
                  : Drawer(
                      width:
                          (viewportWidth * 0.82).clamp(248.0, 304.0).toDouble(),
                      child: buildNavPanel(isDrawer: true),
                    ),
              appBar: AppBar(
                toolbarHeight: adaptiveToolbarHeight,
                leading: DaywellIconButton(
                  key: const ValueKey<String>('notes_nav_toggle_btn'),
                  icon: showInlineSidebar
                      ? Icons.menu_open_rounded
                      : Icons.menu_rounded,
                  tooltip: supportsInlineSidebar
                      ? (showInlineSidebar
                          ? 'Collapse sidebar'
                          : 'Expand sidebar')
                      : 'Open workspace navigation',
                  semanticLabel: supportsInlineSidebar
                      ? (showInlineSidebar
                          ? 'Collapse workspace sidebar'
                          : 'Expand workspace sidebar')
                      : 'Open workspace navigation',
                  onPressed: () {
                    if (supportsInlineSidebar) {
                      setState(() {
                        _userSidebarCollapsedOverride = !isSidebarCollapsed;
                      });
                    } else {
                      _scaffoldKey.currentState?.openDrawer();
                    }
                  },
                ),
                title: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'DAYWELL / NOTES',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DaywellTypography.caption(
                        color: semantic.textMuted,
                      ).copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                      ),
                    ),
                    Text(
                      'Notes & Knowledge',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                actions: [
                  if (moduleState.sectionFilter == 'trash' &&
                      moduleState.trashedNotesCount > 0)
                    TextButton(
                      onPressed: () => _confirmEmptyTrash(
                        controller,
                        moduleState.trashedNotesCount,
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: colorScheme.error,
                        minimumSize: const Size(48, 48),
                      ),
                      child: const Text('Empty Trash'),
                    ),
                  DaywellIconButton(
                    icon: moduleState.isGridView
                        ? Icons.view_list_rounded
                        : Icons.grid_view_rounded,
                    tooltip: moduleState.isGridView ? 'List View' : 'Grid View',
                    onPressed: controller.toggleGridView,
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.sort_rounded),
                    tooltip: 'Sort notes',
                    onSelected: controller.setSortBy,
                    itemBuilder: (_) => [
                      for (final option in const [
                        ('recent', 'Recently Modified'),
                        ('created', 'Recently Created'),
                        ('alpha', 'Alphabetical (A–Z)'),
                        ('oldest', 'Oldest First'),
                      ])
                        PopupMenuItem<String>(
                          value: option.$1,
                          child: Row(
                            children: [
                              Icon(
                                moduleState.sortBy == option.$1
                                    ? Icons.check_rounded
                                    : Icons.sort_rounded,
                                size: DaywellIconSize.sm,
                                color: moduleState.sortBy == option.$1
                                    ? colorScheme.primary
                                    : semantic.textMuted,
                              ),
                              const SizedBox(
                                  width: SharedDesignTokens.spacingSm),
                              Text(
                                option.$2,
                                style: textTheme.bodyMedium?.copyWith(
                                  fontWeight: moduleState.sortBy == option.$1
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: moduleState.sortBy == option.$1
                                      ? colorScheme.primary
                                      : semantic.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  if (widget.onOpenQuickCapture != null)
                    DaywellIconButton(
                      icon: Icons.flash_on_rounded,
                      tooltip: 'Quick Capture',
                      semanticLabel: 'Open Quick Capture',
                      foregroundColor: colorScheme.primary,
                      onPressed: widget.onOpenQuickCapture,
                    ),
                  if (widget.onOpenMore != null)
                    DaywellIconButton(
                      icon: Icons.tune_rounded,
                      tooltip: 'More & Settings',
                      semanticLabel: 'Open More and Settings',
                      onPressed: widget.onOpenMore,
                    ),
                ],
              ),
              floatingActionButton: isWide
                  ? null
                  : FloatingActionButton.extended(
                      onPressed: () => _openNoteEditor(),
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                      icon: const Icon(Icons.add),
                      label: const Text('New Note'),
                    ),
              body: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: showInlineSidebar && isWide
                        ? SharedDesignTokens.breakpointMaxWideWidth +
                            NotesWorkspaceNavPanel.sidebarWidth +
                            1.0
                        : SharedDesignTokens.breakpointMaxWideWidth,
                  ),
                  child: showInlineSidebar
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: NotesWorkspaceNavPanel.sidebarWidth,
                              child: buildNavPanel(isDrawer: false),
                            ),
                            VerticalDivider(
                              width: 1,
                              thickness: 1,
                              color: semantic.divider,
                            ),
                            Expanded(child: notesContent),
                          ],
                        )
                      : notesContent,
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildWideDetailPane(
    BuildContext context,
    NotesController controller,
    TasksController? tasksController,
    NoteEntity? selectedNote,
    bool isFilteredListEmpty,
  ) {
    final activeSelected =
        selectedNote != null && !selectedNote.isTrashed ? selectedNote : null;
    if (activeSelected == null && !_isNewDraftSelected) {
      final selectedFolder = controller.state.selectedFolder;
      final String wideEmptySubtitle;
      if (isFilteredListEmpty &&
          selectedFolder != null &&
          controller.state.searchQuery.isEmpty) {
        wideEmptySubtitle =
            'Create a note in "${selectedFolder.name}" or choose another folder.';
      } else if (isFilteredListEmpty) {
        wideEmptySubtitle = 'Create a new note or adjust filters on the left.';
      } else {
        wideEmptySubtitle =
            'Choose a note from the list on the left, or start a new note.';
      }
      return DaywellEmptyState(
        icon: Icons.note_alt_outlined,
        message: 'Select a note to read or edit',
        subtitle: wideEmptySubtitle,
        actionLabel: 'Create Note',
        onActionPressed: () => _openNoteEditor(),
      );
    }

    return _NoteEditorSurface(
      key: _editorSurfaceKey,
      controller: controller,
      tasksController: tasksController,
      projectsController: widget.effectiveProjectsController,
      calendarController: widget.effectiveCalendarController,
      onOpenTask: widget.onOpenTask,
      onOpenCalendarEvent: widget.onOpenCalendarEvent,
      existingNote: activeSelected,
      initialCategory: _newDraftInitialCategory,
      initialFolderId: _newDraftInitialFolderId,
      isEmbedded: true,
      editorSessionToken: _editorSessionToken,
      onNoteCreated: (NoteEntity created) {
        if (!mounted) return;
        setState(() {
          _selectedNoteId = created.id;
          _isNewDraftSelected = false;
          _newDraftInitialFolderId = null;
        });
      },
      onSelectInternalNote: (NoteEntity targetNote) => _selectWideDetailTarget(
        existingNote: targetNote,
      ),
      onCloseEmbedded: () {
        unawaited(_selectWideDetailTarget(clearSelection: true));
      },
      onNoteArchivedToggled: (String noteId) {
        if (!mounted) return;
        final updated = controller.state.findById(noteId);
        final section = controller.state.sectionFilter;
        final leftSection = updated == null ||
            (section == 'archive' ? !updated.isArchived : updated.isArchived);
        if (leftSection && _selectedNoteId == noteId) {
          setState(() {
            _selectedNoteId = null;
            _isNewDraftSelected = false;
            _editorSessionToken++;
          });
        }
        if (updated != null) {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                updated.isArchived
                    ? 'Note moved to archive'
                    : 'Note restored from archive',
              ),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => unawaited(controller.toggleArchive(noteId)),
              ),
              duration: const Duration(seconds: 4),
            ),
          );
        }
      },
      onNoteMovedToTrash: (String noteId) {
        if (!mounted) return;
        if (_selectedNoteId == noteId || _isNewDraftSelected) {
          setState(() {
            _selectedNoteId = null;
            _isNewDraftSelected = false;
            _editorSessionToken++;
          });
        }
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Moved note to Trash'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () => unawaited(controller.restoreFromTrash(noteId)),
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      },
    );
  }

  Future<void> _handleCardMenuAction(
    NotesController controller,
    NoteEntity note,
    String action,
  ) async {
    if (_isWideLayout && _selectedNoteId == note.id) {
      if (action == 'pin' ||
          action == 'fav' ||
          action == 'duplicate' ||
          action == 'export_md' ||
          action == 'copy' ||
          action == 'archive' ||
          action == 'trash') {
        final flushed =
            await _editorSurfaceKey.currentState?.flushPendingSaves() ?? true;
        if (!flushed || !mounted) return;
      }
    }

    if (action == 'pin') {
      await controller.togglePin(note.id);
    } else if (action == 'fav') {
      await controller.toggleFavorite(note.id);
    } else if (action == 'move_folder') {
      _showMoveNoteFolderDialog(controller, note);
    } else if (action == 'duplicate') {
      await controller.duplicateNote(note.id);
    } else if (action == 'export_md') {
      final latestNote = controller.state.findById(note.id) ?? note;
      if (latestNote.isTrashed) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cannot export a note in Trash. Restore it from Trash first.',
            ),
          ),
        );
        return;
      }
      final outcome =
          await NoteMarkdownIoService.exportAndShareNote(latestNote);
      if (!mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            outcome.ok
                ? (outcome.usedTextFallback
                    ? 'Shared "${outcome.filename}" Markdown content'
                    : 'Prepared "${outcome.filename}" for export/share')
                : (outcome.error ?? 'Unable to export note.'),
          ),
        ),
      );
    } else if (action == 'copy') {
      final latestNote = controller.state.findById(note.id) ?? note;
      final markdownBody = NoteDocumentCodec.toMarkdown(latestNote.content);
      await Clipboard.setData(
        ClipboardData(
          text: '${latestNote.title}\n\n$markdownBody',
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Note copied to clipboard'),
        ),
      );
    } else if (action == 'archive') {
      await controller.toggleArchive(note.id);
      if (!mounted) return;
      if (_selectedNoteId == note.id) {
        final updated = controller.state.findById(note.id);
        final section = controller.state.sectionFilter;
        final leftSection = updated == null ||
            (section == 'archive' ? !updated.isArchived : updated.isArchived);
        if (leftSection) {
          setState(() {
            _selectedNoteId = null;
            _isNewDraftSelected = false;
            _editorSessionToken++;
          });
        }
      }
    } else if (action == 'trash') {
      if (note.isTrashed) {
        await controller.restoreFromTrash(note.id);
      } else {
        if (_selectedNoteId == note.id) {
          setState(() {
            _selectedNoteId = null;
            _isNewDraftSelected = false;
            _editorSessionToken++;
          });
        }
        await controller.deleteNote(note.id);
      }
    } else if (action == 'delete') {
      _confirmPermanentDelete(note);
    }
  }

  Widget _buildNoteCard(
    NoteEntity note,
    bool isGridView, {
    Key? key,
    bool isSelected = false,
  }) {
    final controller = widget.effectiveController;
    final tasksCtrl = widget.effectiveTasksController;
    final projectsCtrl = widget.effectiveProjectsController;
    final calendarCtrl = widget.effectiveCalendarController;
    final linkedTask = tasksCtrl != null
        ? TaskNotesHelper.findLinkedTask(note, tasksCtrl.state.tasks)
        : null;
    final linkedEvent = calendarCtrl != null
        ? CalendarNotesHelper.findLinkedEvent(note, calendarCtrl.state.events)
        : null;
    final hasProjectRef =
        ProjectNotesHelper.normalizeProjectId(note.projectId) != null;
    final linkedProject = hasProjectRef && projectsCtrl != null
        ? ProjectNotesHelper.findLinkedProject(
            note,
            projectsCtrl.state.projects,
          )
        : null;
    final theme = Theme.of(context);
    final semantic = context.daywellColors;
    final colorScheme = theme.colorScheme;
    final ethDate =
        CalendarDate.fromUtcInstantInEthiopia(note.updatedAt).toEthiopian();
    final isPinnedActive = note.isPinned && !note.isTrashed && !note.isArchived;

    final snippetText = NoteDomainHelpers.buildContentPreview(note.content);
    final Widget snippetWidget = Text(
      snippetText,
      maxLines: isGridView ? 4 : 2,
      overflow: TextOverflow.ellipsis,
      style: DaywellTypography.fromToken(
        SharedDesignTokens.typeBodyCompact,
        color: semantic.textSecondary,
      ).copyWith(height: 1.45),
    );
    final hasAnyLinkedEntity =
        note.isLinkedToTask || note.isLinkedToCalendarEvent || hasProjectRef;

    return DaywellCard(
      key: key,
      padding: EdgeInsets.zero,
      borderRadius: SharedDesignTokens.radiusLg,
      color: isSelected
          ? colorScheme.primaryContainer.withValues(alpha: 0.35)
          : semantic.card,
      borderColor: isSelected
          ? colorScheme.primary
          : isPinnedActive
              ? colorScheme.primary.withValues(alpha: 0.35)
              : semantic.divider,
      onTap: note.isTrashed
          ? () => _promptRestoreTrashedNote(note)
          : () => _openNoteEditor(note),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          isGridView
              ? SharedDesignTokens.spacingCompact
              : SharedDesignTokens.spacingMd,
          SharedDesignTokens.spacingCompact,
          isGridView
              ? SharedDesignTokens.spacingSm
              : SharedDesignTokens.spacingCompact,
          SharedDesignTokens.spacingCompact,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (isSelected) ...[
                  Icon(
                    Icons.arrow_right_rounded,
                    size: DaywellIconSize.sm,
                    color: colorScheme.primary,
                    semanticLabel: 'Selected note',
                  ),
                  const SizedBox(width: 2),
                ],
                Expanded(
                  child: Text(
                    note.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.fromToken(
                      SharedDesignTokens.typeTitle,
                      color: isSelected
                          ? colorScheme.primary
                          : semantic.textPrimary,
                    ).copyWith(fontSize: 16.0),
                  ),
                ),
                if (isPinnedActive) ...[
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Icon(
                    Icons.push_pin_rounded,
                    size: DaywellIconSize.xs,
                    color: colorScheme.primary,
                    semanticLabel: 'Pinned',
                  ),
                ],
                if (note.isFavorite && !note.isTrashed && !note.isArchived) ...[
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Icon(
                    Icons.star_rounded,
                    size: DaywellIconSize.xs,
                    color: semantic.warning,
                    semanticLabel: 'Favorite',
                  ),
                ],
                PopupMenuButton<String>(
                  key: NotesView.noteCardActionsKey(note.id),
                  tooltip: 'Note actions',
                  onSelected: (action) => unawaited(
                      _handleCardMenuAction(controller, note, action)),
                  itemBuilder: (_) => [
                    if (!note.isTrashed && !note.isArchived) ...[
                      PopupMenuItem(
                        value: 'pin',
                        child: Text(note.isPinned ? 'Unpin' : 'Pin'),
                      ),
                      PopupMenuItem(
                        value: 'fav',
                        child: Text(
                          note.isFavorite ? 'Remove Favorite' : 'Favorite',
                        ),
                      ),
                    ],
                    if (NoteDomainHelpers.isActive(note))
                      const PopupMenuItem(
                        key: NotesView.noteCardMoveToFolderActionKey,
                        value: 'move_folder',
                        height: 48.0,
                        child: Text('Move to Folder'),
                      ),
                    if (!note.isTrashed)
                      const PopupMenuItem(
                        value: 'duplicate',
                        child: Text('Duplicate'),
                      ),
                    if (!note.isTrashed)
                      const PopupMenuItem(
                        value: 'export_md',
                        child: Text('Export / Share (.md)'),
                      ),
                    const PopupMenuItem(
                      value: 'copy',
                      child: Text('Copy Content'),
                    ),
                    if (!note.isTrashed)
                      PopupMenuItem(
                        value: 'archive',
                        child: Text(note.isArchived ? 'Unarchive' : 'Archive'),
                      ),
                    PopupMenuItem(
                      value: 'trash',
                      child: Text(
                        note.isTrashed ? 'Restore from Trash' : 'Move to Trash',
                      ),
                    ),
                    if (note.isTrashed)
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          'Delete Permanently',
                          style: TextStyle(
                            color: colorScheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                  child: SizedBox(
                    width: 48.0,
                    height: 48.0,
                    child: Center(
                      child: Icon(
                        Icons.more_vert_rounded,
                        size: DaywellIconSize.md,
                        color: semantic.textMuted,
                        semanticLabel: 'Note actions',
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            if (isGridView) Expanded(child: snippetWidget) else snippetWidget,
            const SizedBox(height: SharedDesignTokens.spacingCompact),
            Wrap(
              spacing: SharedDesignTokens.spacingSm,
              runSpacing: SharedDesignTokens.spacingXs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  SharedDateFormatter.formatEthiopian(
                    ethDate,
                    useAmharic: false,
                    includeEra: false,
                  ),
                  style: DaywellTypography.caption(color: semantic.textMuted),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SharedDesignTokens.spacingSm,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: semantic.surfaceSubtle,
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                  ),
                  child: Text(
                    () {
                      if (controller.hasFolderRepository &&
                          note.folderId != null) {
                        final assignedFolder =
                            controller.state.findFolderById(note.folderId!);
                        if (assignedFolder != null) {
                          return assignedFolder.name;
                        }
                      }
                      return _formatFolderLabel(note.category);
                    }(),
                    style: DaywellTypography.caption(
                      color: semantic.textSecondary,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (note.isTrashed)
                  const DaywellStatusBadge(
                    label: 'Trash',
                    tone: DaywellStatusTone.error,
                    showIcon: false,
                  )
                else if (note.isArchived)
                  const DaywellStatusBadge(
                    label: 'Archived',
                    tone: DaywellStatusTone.warning,
                    showIcon: false,
                  ),
                for (final t in note.tags.take(2))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SharedDesignTokens.spacingSm,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.transferContainer.withValues(alpha: 0.75),
                      borderRadius:
                          BorderRadius.circular(SharedDesignTokens.radiusSm),
                    ),
                    child: Text(
                      '#$t',
                      style: DaywellTypography.caption(
                        color: semantic.onTransferContainer,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                if (note.tags.length > 2)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SharedDesignTokens.spacingXs,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.surfaceSubtle,
                      borderRadius:
                          BorderRadius.circular(SharedDesignTokens.radiusSm),
                    ),
                    child: Text(
                      '+${note.tags.length - 2}',
                      style: DaywellTypography.caption(
                        color: semantic.textSecondary,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
            if (hasAnyLinkedEntity) ...[
              const SizedBox(height: SharedDesignTokens.spacingSm),
              LayoutBuilder(
                builder: (
                  BuildContext context,
                  BoxConstraints pillConstraints,
                ) {
                  final maxPillWidth = pillConstraints.hasBoundedWidth
                      ? pillConstraints.maxWidth
                      : 260.0;
                  return Wrap(
                    spacing: SharedDesignTokens.spacingXs,
                    runSpacing: SharedDesignTokens.spacingXs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (note.isLinkedToTask)
                        InkWell(
                          borderRadius: BorderRadius.circular(
                            SharedDesignTokens.radiusSm,
                          ),
                          onTap: linkedTask != null && widget.onOpenTask != null
                              ? () => widget.onOpenTask!(linkedTask.id)
                              : null,
                          child: Container(
                            constraints: BoxConstraints(maxWidth: maxPillWidth),
                            padding: const EdgeInsets.symmetric(
                              horizontal: SharedDesignTokens.spacingSm,
                              vertical: SharedDesignTokens.spacingXs,
                            ),
                            decoration: BoxDecoration(
                              color: linkedTask != null
                                  ? colorScheme.primaryContainer
                                      .withValues(alpha: 0.6)
                                  : semantic.surfaceSubtle,
                              borderRadius: BorderRadius.circular(
                                SharedDesignTokens.radiusSm,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.check_circle_outline,
                                  size: DaywellIconSize.xs,
                                  color: linkedTask != null
                                      ? colorScheme.primary
                                      : semantic.textMuted,
                                ),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingXs,
                                ),
                                Flexible(
                                  child: Text(
                                    linkedTask != null
                                        ? 'Task: ${linkedTask.title}'
                                        : 'Linked task unavailable',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: DaywellTypography.caption(
                                      color: linkedTask != null
                                          ? colorScheme.onPrimaryContainer
                                          : semantic.textMuted,
                                    ).copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (note.isLinkedToCalendarEvent)
                        InkWell(
                          borderRadius: BorderRadius.circular(
                            SharedDesignTokens.radiusSm,
                          ),
                          onTap: linkedEvent != null &&
                                  widget.onOpenCalendarEvent != null
                              ? () => widget.onOpenCalendarEvent!(linkedEvent)
                              : null,
                          child: Container(
                            constraints: BoxConstraints(maxWidth: maxPillWidth),
                            padding: const EdgeInsets.symmetric(
                              horizontal: SharedDesignTokens.spacingSm,
                              vertical: SharedDesignTokens.spacingXs,
                            ),
                            decoration: BoxDecoration(
                              color: linkedEvent != null
                                  ? semantic.transferContainer
                                      .withValues(alpha: 0.7)
                                  : semantic.surfaceSubtle,
                              borderRadius: BorderRadius.circular(
                                SharedDesignTokens.radiusSm,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.event_note_outlined,
                                  size: DaywellIconSize.xs,
                                  color: linkedEvent != null
                                      ? semantic.transfer
                                      : semantic.textMuted,
                                ),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingXs,
                                ),
                                Flexible(
                                  child: Text(
                                    linkedEvent != null
                                        ? 'Event: ${linkedEvent.title}'
                                        : 'Linked event unavailable',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: DaywellTypography.caption(
                                      color: linkedEvent != null
                                          ? semantic.onTransferContainer
                                          : semantic.textMuted,
                                    ).copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (hasProjectRef) ...[
                        Container(
                          constraints: BoxConstraints(maxWidth: maxPillWidth),
                          padding: const EdgeInsets.symmetric(
                            horizontal: SharedDesignTokens.spacingSm,
                            vertical: SharedDesignTokens.spacingXs,
                          ),
                          decoration: BoxDecoration(
                            color: semantic.surfaceSubtle,
                            borderRadius: BorderRadius.circular(
                              SharedDesignTokens.radiusSm,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.layers_outlined,
                                size: DaywellIconSize.xs,
                                color: linkedProject != null
                                    ? colorScheme.primary
                                    : semantic.textMuted,
                              ),
                              const SizedBox(
                                  width: SharedDesignTokens.spacingXs),
                              Flexible(
                                child: Text(
                                  linkedProject != null
                                      ? 'Project: ${linkedProject.title}'
                                      : 'Project unavailable',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: DaywellTypography.caption(
                                    color: linkedProject != null
                                        ? semantic.textSecondary
                                        : semantic.textMuted,
                                  ).copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (linkedProject?.isArchived == true)
                          const DaywellStatusBadge(
                            label: 'Archived',
                            tone: DaywellStatusTone.warning,
                            showIcon: false,
                          ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NoteEditorScreen extends StatelessWidget {
  final NotesController controller;
  final TasksController? tasksController;
  final ProjectsController? projectsController;
  final CalendarController? calendarController;
  final void Function(String taskId)? onOpenTask;
  final void Function(CalendarEventEntity event)? onOpenCalendarEvent;
  final NoteEntity? existingNote;
  final String initialCategory;
  final String? initialFolderId;
  final Key? editorSurfaceKey;
  final Future<void> Function(NoteEntity targetNote)? onSelectInternalNote;

  const _NoteEditorScreen({
    required this.controller,
    this.tasksController,
    this.projectsController,
    this.calendarController,
    this.onOpenTask,
    this.onOpenCalendarEvent,
    required this.existingNote,
    this.initialCategory = 'reflection',
    this.initialFolderId,
    this.editorSurfaceKey,
    this.onSelectInternalNote,
  });

  @override
  Widget build(BuildContext context) {
    return _NoteEditorSurface(
      key: editorSurfaceKey,
      controller: controller,
      tasksController: tasksController,
      projectsController: projectsController,
      calendarController: calendarController,
      onOpenTask: onOpenTask,
      onOpenCalendarEvent: onOpenCalendarEvent,
      existingNote: existingNote,
      initialCategory: initialCategory,
      initialFolderId: initialFolderId,
      isEmbedded: false,
      onSelectInternalNote: onSelectInternalNote,
    );
  }
}

class _NoteEditorSurface extends StatefulWidget {
  final NotesController controller;
  final TasksController? tasksController;
  final ProjectsController? projectsController;
  final CalendarController? calendarController;
  final void Function(String taskId)? onOpenTask;
  final void Function(CalendarEventEntity event)? onOpenCalendarEvent;
  final NoteEntity? existingNote;
  final String initialCategory;
  final String? initialFolderId;
  final bool isEmbedded;
  final int editorSessionToken;
  final void Function(NoteEntity createdNote)? onNoteCreated;
  final Future<void> Function(NoteEntity targetNote)? onSelectInternalNote;
  final VoidCallback? onCloseEmbedded;
  final void Function(String noteId)? onNoteArchivedToggled;
  final void Function(String noteId)? onNoteMovedToTrash;

  const _NoteEditorSurface({
    super.key,
    required this.controller,
    this.tasksController,
    this.projectsController,
    this.calendarController,
    this.onOpenTask,
    this.onOpenCalendarEvent,
    required this.existingNote,
    this.initialCategory = 'reflection',
    this.initialFolderId,
    this.isEmbedded = false,
    this.editorSessionToken = 0,
    this.onNoteCreated,
    this.onSelectInternalNote,
    this.onCloseEmbedded,
    this.onNoteArchivedToggled,
    this.onNoteMovedToTrash,
  });

  @override
  State<_NoteEditorSurface> createState() => _NoteEditorSurfaceState();
}

class _NoteEditorSurfaceState extends State<_NoteEditorSurface>
    with WidgetsBindingObserver {
  late TextEditingController _titleController;
  late EditorState _editorState;
  final List<EditorState> _pendingDisposedEditorStates = <EditorState>[];
  StreamSubscription<EditorTransactionValue>? _editorTransactionSub;
  String _currentBodyDocumentJson = NoteDocumentCodec.blankDocumentJson();
  String _lastNormalizedEditorDocumentJson =
      NoteDocumentCodec.blankDocumentJson();
  NoteDocumentInspection _contentInspection =
      NoteDocumentInspection(format: NoteDocumentFormatKind.blank);
  String get _currentBodyMarkdown =>
      NoteDocumentCodec.toMarkdown(_currentBodyDocumentJson);
  DaywellAppFlowyToolbarSnapshot _toolbarSnapshot =
      const DaywellAppFlowyToolbarSnapshot();
  bool _isApplyingProgrammaticContentEdit = false;
  bool _requestBodyAutoFocus = false;
  int _bodyFocusRequestNonce = 0;
  late String _category;
  String? _folderId;
  late List<String> _tags;
  String? _noteId;
  String? _projectId;
  String? _linkedModule;
  String? _linkedId;
  Timer? _autosaveTimer;
  String _saveStatus = 'Saved';
  String? _saveErrorMessage;
  int _editRevision = 0;
  int _savedRevision = 0;
  Future<void>? _savePipeline;
  Future<bool>? _disposeSaveFuture;
  bool _isDisposed = false;
  bool _allowDiscardOnNextPop = false;
  bool _isHandlingPop = false;
  bool _hasPopped = false;
  bool _isEditingBody = true;
  bool _showOrganizePanel = false;
  final FocusNode _titleFocusNode = FocusNode(debugLabel: 'daywell_note_title');
  final ScrollController _editorScrollController = ScrollController();
  int _lastControllerReloadEpoch = 0;
  String? _lastPersistedSignature;

  String? get noteId => _noteId;

  String? get folderId => _folderId;

  bool get isEditingBody => _isEditingBody;

  NoteChecklistLineStatus? get _activeWriteChecklist =>
      _toolbarSnapshot.activeChecklist;

  bool get isNewBlankDraft =>
      _noteId == null &&
      _titleController.text.trim().isEmpty &&
      NoteDocumentCodec.isEffectivelyEmpty(_currentBodyDocumentJson) &&
      _tags.isEmpty;

  bool get hasPendingChanges => _hasPendingChanges;

  bool get _hasPendingChanges =>
      _editRevision > _savedRevision || _saveErrorMessage != null;

  Future<bool> flushPendingSaves() => _flushPendingSaves();

  void discardPendingEditsForWideClose() {
    _autosaveTimer?.cancel();
    _allowDiscardOnNextPop = true;
  }

  String? _normalizeOptionalFolderId(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  String _resolveInitialCategoryForDraft(
    String? folderId,
    String fallbackCategory,
  ) {
    final normalizedId = _normalizeOptionalFolderId(folderId);
    if (normalizedId != null) {
      for (final spec in BuiltInNoteFolderIds.definitions) {
        if (spec.id == normalizedId) {
          return spec.legacyCategory;
        }
      }
      return 'general';
    }
    return NoteDomainHelpers.normalizeFlutterCategory(fallbackCategory);
  }

  String _buildSnapshotContentSignature({
    required String title,
    required String content,
    required String category,
    String? folderId,
    required List<String> tags,
    required String? projectId,
    required String? linkedModule,
    required String? linkedId,
  }) {
    final normTitle = NoteDomainHelpers.normalizeTitle(title);
    final normCategory = NoteDomainHelpers.normalizeFlutterCategory(category);
    final normFolderId = _normalizeOptionalFolderId(folderId);
    final normTags = NoteDomainHelpers.normalizeTags(tags);
    final normProjectId = ProjectNotesHelper.normalizeProjectId(projectId);
    final linkPair = NoteEntity.normalizeLinkPair(linkedModule, linkedId);
    return jsonEncode(<Object?>[
      normTitle,
      content,
      normCategory,
      normFolderId,
      normTags,
      normProjectId,
      linkPair.$1,
      linkPair.$2,
    ]);
  }

  void _initializeEditorState(
    String rawContent, {
    bool isFirstInit = false,
  }) {
    if (!isFirstInit) {
      final previousEditorState = _editorState;
      unawaited(_editorTransactionSub?.cancel());
      previousEditorState.selectionNotifier
          .removeListener(_handleEditorSelectionChanged);
      // Defer disposal until after the rebuild unmounts the outgoing
      // DaywellAppFlowyNoteEditor so its dispose() can cleanly disable and
      // detach the AppFlowy keyboard service on a live EditorState.
      if (!previousEditorState.isDisposed) {
        _pendingDisposedEditorStates.add(previousEditorState);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _pendingDisposedEditorStates.remove(previousEditorState);
          if (!previousEditorState.isDisposed) {
            previousEditorState.dispose();
          }
        });
      }
    }
    _contentInspection = NoteDocumentCodec.inspectContent(rawContent);
    _currentBodyDocumentJson = NoteDocumentCodec.ensureDocumentJson(rawContent);
    final document =
        DaywellAppFlowyDocumentAdapter.decodeDocument(_currentBodyDocumentJson);
    _lastNormalizedEditorDocumentJson =
        DaywellAppFlowyDocumentAdapter.encodeDocumentJson(document);
    _editorState = EditorState(document: document);
    _toolbarSnapshot =
        DaywellAppFlowyEditorCommands.inspectSelection(_editorState);
    _editorState.selectionNotifier.addListener(_handleEditorSelectionChanged);
    _editorTransactionSub = _editorState.transactionStream.listen(
      _handleEditorTransaction,
    );
  }

  void _handleBodySurfaceTapped() {
    // Runs after the editor requests focus directly; only unfocus the title if
    // it somehow retained primary focus (avoids dropping through null focus).
    if (_titleFocusNode.hasFocus) {
      _titleFocusNode.unfocus();
    }
  }

  void _enterBodyEditing() {
    if (_isEditingBody) {
      setState(() {
        _requestBodyAutoFocus = true;
        _bodyFocusRequestNonce++;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _isDisposed) return;
        _requestBodyAutoFocus = false;
      });
      return;
    }
    final double? savedOffset = _editorScrollController.hasClients
        ? _editorScrollController.offset
        : null;
    // Do not pre-set _editorState.selection while editable is false and
    // AppFlowy's keyboard/selection services are disabled. Instead, let
    // DaywellAppFlowyNoteEditor resolve the tapped position (or end of the
    // last editable node) once editable: true mounts on the next frame.
    setState(() {
      _isEditingBody = true;
      _requestBodyAutoFocus = true;
      _bodyFocusRequestNonce++;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isDisposed) return;
      if (_requestBodyAutoFocus) {
        _requestBodyAutoFocus = false;
      }
      if (savedOffset != null && _editorScrollController.hasClients) {
        final maxExtent = _editorScrollController.position.maxScrollExtent;
        _editorScrollController.jumpTo(savedOffset.clamp(0.0, maxExtent));
      }
    });
  }

  void _exitBodyEditing() {
    if (!_isEditingBody) return;
    final double? savedOffset = _editorScrollController.hasClients
        ? _editorScrollController.offset
        : null;
    FocusManager.instance.primaryFocus?.unfocus();
    _editorState.updateSelectionWithReason(
      null,
      reason: SelectionUpdateReason.uiEvent,
    );
    setState(() {
      _isEditingBody = false;
      _requestBodyAutoFocus = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isDisposed) return;
      if (savedOffset != null && _editorScrollController.hasClients) {
        final maxExtent = _editorScrollController.position.maxScrollExtent;
        _editorScrollController.jumpTo(savedOffset.clamp(0.0, maxExtent));
      }
    });
  }

  bool _handleHardwareKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return false;
    }
    if (!mounted || _isDisposed || !_isEditingBody) {
      return false;
    }
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      return false;
    }
    _exitBodyEditing();
    return true;
  }

  void _loadFromEntity(
    NoteEntity? entity, {
    bool isFirstInit = false,
  }) {
    _autosaveTimer?.cancel();
    _showOrganizePanel = false;
    _requestBodyAutoFocus = false;
    _bodyFocusRequestNonce = 0;
    if (!isFirstInit) {
      _titleFocusNode.unfocus();
      if (!_editorState.isDisposed) {
        try {
          _editorState.service.keyboardService?.closeKeyboard();
        } on UnimplementedError catch (_) {
          // Ignore on desktop platforms where mobile IME close is stubbed.
        }
      }
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _noteId = entity?.id;
    final nextTitle = entity?.title ?? '';
    final nextContent = entity?.content ?? '';
    _isEditingBody =
        entity == null || NoteDocumentCodec.isEffectivelyEmpty(nextContent);
    _isApplyingProgrammaticContentEdit = true;
    try {
      if (isFirstInit) {
        _titleController = TextEditingController(text: nextTitle);
      } else {
        _titleController.value = TextEditingValue(
          text: nextTitle,
          selection: TextSelection.collapsed(offset: nextTitle.length),
        );
      }
      _initializeEditorState(nextContent, isFirstInit: isFirstInit);
    } finally {
      _isApplyingProgrammaticContentEdit = false;
    }

    _folderId = entity != null
        ? _normalizeOptionalFolderId(entity.folderId)
        : _normalizeOptionalFolderId(widget.initialFolderId);
    _category = entity != null
        ? NoteDomainHelpers.normalizeFlutterCategory(entity.category)
        : _resolveInitialCategoryForDraft(_folderId, widget.initialCategory);
    _tags = NoteDomainHelpers.normalizeTags(entity?.tags ?? const []).toList();
    _projectId = ProjectNotesHelper.normalizeProjectId(entity?.projectId);
    _linkedModule = entity?.linkedModule;
    _linkedId = entity?.linkedId;
    _saveStatus = 'Saved';
    _saveErrorMessage = null;
    _editRevision = 0;
    _savedRevision = 0;
    _allowDiscardOnNextPop = false;
    _lastPersistedSignature = entity == null
        ? null
        : _buildSnapshotContentSignature(
            title: nextTitle,
            content: _currentBodyDocumentJson,
            category: _category,
            folderId: _folderId,
            tags: _tags,
            projectId: _projectId,
            linkedModule: _linkedModule,
            linkedId: _linkedId,
          );
  }

  void _loadFromWidget() {
    _loadFromEntity(widget.existingNote);
  }

  void _handleControllerChanged() {
    if (_isDisposed || !mounted) return;
    final nextEpoch = widget.controller.reloadEpoch;
    if (nextEpoch == _lastControllerReloadEpoch) {
      if (_noteId != null) {
        final live = widget.controller.state.findById(_noteId!);
        if (live != null) {
          final nextFolderId = _normalizeOptionalFolderId(live.folderId);
          if (nextFolderId != _folderId) {
            setState(() {
              _folderId = nextFolderId;
              if (!_hasPendingChanges && _lastPersistedSignature != null) {
                _lastPersistedSignature = _buildSnapshotContentSignature(
                  title: _titleController.text,
                  content: _currentBodyDocumentJson,
                  category: _category,
                  folderId: _folderId,
                  tags: _tags,
                  projectId: _projectId,
                  linkedModule: _linkedModule,
                  linkedId: _linkedId,
                );
              }
            });
          }
        }
      } else if (_folderId != null &&
          widget.controller.getFolderById(_folderId!) == null) {
        final fallback = _normalizeOptionalFolderId(
              widget.controller.state.selectedFolderId,
            ) ??
            BuiltInNoteFolderIds.general;
        if (fallback != _folderId) {
          setState(() {
            _folderId = fallback;
          });
        }
      }
      return;
    }
    _lastControllerReloadEpoch = nextEpoch;
    _autosaveTimer?.cancel();
    _allowDiscardOnNextPop = true;

    if (widget.isEmbedded) {
      // Embedded wide surface reload/clearing is orchestrated by _NotesViewState
      // incrementing editorSessionToken or unmounting deleted notes.
      return;
    }

    if (_noteId == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _isDisposed || _hasPopped) return;
        final route = ModalRoute.of(context);
        if (route != null && route.isCurrent) {
          _hasPopped = true;
          Navigator.of(context).pop();
        }
      });
      return;
    }

    final restored = widget.controller.state.findById(_noteId!);
    if (restored == null || restored.isTrashed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _isDisposed || _hasPopped) return;
        final route = ModalRoute.of(context);
        if (route != null && route.isCurrent) {
          _hasPopped = true;
          Navigator.of(context).pop();
        }
      });
      return;
    }

    setState(() {
      _loadFromEntity(restored);
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleHardwareKeyEvent);
    _lastControllerReloadEpoch = widget.controller.reloadEpoch;
    widget.controller.addListener(_handleControllerChanged);
    _loadFromEntity(widget.existingNote, isFirstInit: true);
  }

  @override
  void didUpdateWidget(covariant _NoteEditorSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.controller, oldWidget.controller)) {
      oldWidget.controller.removeListener(_handleControllerChanged);
      widget.controller.addListener(_handleControllerChanged);
      _lastControllerReloadEpoch = widget.controller.reloadEpoch;
    }
    if (widget.editorSessionToken != oldWidget.editorSessionToken ||
        (widget.isEmbedded &&
            widget.existingNote?.id != oldWidget.existingNote?.id &&
            widget.existingNote?.id != _noteId)) {
      _loadFromWidget();
      return;
    }

    if (widget.existingNote != null &&
        oldWidget.existingNote != null &&
        widget.existingNote!.id == _noteId) {
      var metadataUpdated = false;
      if (widget.existingNote!.folderId != oldWidget.existingNote!.folderId) {
        _folderId = _normalizeOptionalFolderId(widget.existingNote!.folderId);
        metadataUpdated = true;
      }
      if (!_hasPendingChanges) {
        if (widget.existingNote!.category != oldWidget.existingNote!.category) {
          _category = NoteDomainHelpers.normalizeFlutterCategory(
            widget.existingNote!.category,
          );
          metadataUpdated = true;
        }
        if (widget.existingNote!.projectId !=
            oldWidget.existingNote!.projectId) {
          _projectId = ProjectNotesHelper.normalizeProjectId(
            widget.existingNote!.projectId,
          );
          metadataUpdated = true;
        }
        if (widget.existingNote!.linkedModule !=
                oldWidget.existingNote!.linkedModule ||
            widget.existingNote!.linkedId != oldWidget.existingNote!.linkedId) {
          _linkedModule = widget.existingNote!.linkedModule;
          _linkedId = widget.existingNote!.linkedId;
          metadataUpdated = true;
        }
      }
      if (!_hasPendingChanges &&
          metadataUpdated &&
          _lastPersistedSignature != null) {
        _lastPersistedSignature = _buildSnapshotContentSignature(
          title: _titleController.text,
          content: _currentBodyDocumentJson,
          category: _category,
          folderId: _folderId,
          tags: _tags,
          projectId: _projectId,
          linkedModule: _linkedModule,
          linkedId: _linkedId,
        );
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.inactive ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) &&
        mounted &&
        !_isDisposed &&
        _hasPendingChanges &&
        !_allowDiscardOnNextPop) {
      unawaited(_flushPendingSaves());
    } else if (state == AppLifecycleState.resumed && mounted && !_isDisposed) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_handleHardwareKeyEvent);
    widget.controller.removeListener(_handleControllerChanged);
    _autosaveTimer?.cancel();
    unawaited(_editorTransactionSub?.cancel());
    _editorState.selectionNotifier
        .removeListener(_handleEditorSelectionChanged);
    if (_hasPendingChanges && !_allowDiscardOnNextPop) {
      final finalSnapshot = _captureSnapshot();
      final future = _enqueueSaveSnapshot(finalSnapshot, fromDispose: true);
      _disposeSaveFuture = future;
      unawaited(future);
    }
    if (!_editorState.isDisposed) {
      try {
        _editorState.service.keyboardService?.closeKeyboard();
      } on UnimplementedError catch (_) {
        // Ignore on desktop platforms where mobile IME close is stubbed.
      }
    }
    _titleFocusNode.dispose();
    _titleController.dispose();
    for (final staleState in _pendingDisposedEditorStates) {
      if (!staleState.isDisposed) {
        staleState.dispose();
      }
    }
    _pendingDisposedEditorStates.clear();
    if (!_editorState.isDisposed) {
      _editorState.dispose();
    }
    _editorScrollController.dispose();
    super.dispose();
  }

  _NoteDraftSnapshot _captureSnapshot({
    bool overrideProject = false,
    String? projectIdOverride,
    bool overrideLink = false,
    String? linkedModuleOverride,
    String? linkedIdOverride,
  }) {
    return (
      revision: _editRevision,
      title: _titleController.text,
      content: _currentBodyDocumentJson,
      category: _category,
      folderId: _folderId,
      tags: List<String>.unmodifiable(_tags),
      projectId: overrideProject ? projectIdOverride : _projectId,
      linkedModule: overrideLink ? linkedModuleOverride : _linkedModule,
      linkedId: overrideLink ? linkedIdOverride : _linkedId,
    );
  }

  void _markDirty({bool scheduleTimer = true}) {
    _editRevision++;
    _allowDiscardOnNextPop = false;
    _saveErrorMessage = null;
    setState(() => _saveStatus = 'Saving...');
    _autosaveTimer?.cancel();
    if (scheduleTimer) {
      _autosaveTimer = Timer(
        const Duration(milliseconds: 600),
        _runDebouncedAutosave,
      );
    }
  }

  void _runDebouncedAutosave() {
    if (_isDisposed || !_hasPendingChanges) return;
    final snapshot = _captureSnapshot();
    unawaited(_enqueueSaveSnapshot(snapshot, fromDispose: false));
  }

  Future<void> _awaitIdleSavePipeline() async {
    final active = _savePipeline;
    if (active == null) return;
    await active.catchError((Object _) {});
  }

  Future<bool> _flushPendingSaves({bool fromDispose = false}) async {
    _autosaveTimer?.cancel();
    if (fromDispose) {
      if (_allowDiscardOnNextPop) {
        await _awaitIdleSavePipeline();
        return !_hasPendingChanges && _saveErrorMessage == null;
      }
      if (!_hasPendingChanges) {
        await _awaitIdleSavePipeline();
        return _saveErrorMessage == null;
      }
      final snapshot = _captureSnapshot();
      final future = _enqueueSaveSnapshot(snapshot, fromDispose: true);
      _disposeSaveFuture = future;
      return future;
    }

    var lastEnqueueOk = true;
    var iterations = 0;
    while (!_isDisposed && _hasPendingChanges && iterations < 16) {
      iterations++;
      _autosaveTimer?.cancel();
      final snapshot = _captureSnapshot();
      final ok = await _enqueueSaveSnapshot(
        snapshot,
        fromDispose: false,
        allowCoalesce: false,
      );
      lastEnqueueOk = ok;
      if (!ok) {
        if (_isDisposed) {
          break;
        }
        return false;
      }
    }

    if (_isDisposed) {
      final disposeFuture = _disposeSaveFuture;
      if (disposeFuture != null) {
        final disposeOk = await disposeFuture;
        if (!disposeOk) {
          return false;
        }
      } else {
        await _awaitIdleSavePipeline();
        if (!lastEnqueueOk) {
          return false;
        }
      }
      return !_hasPendingChanges && _saveErrorMessage == null;
    }

    await _awaitIdleSavePipeline();
    return !_hasPendingChanges && _saveErrorMessage == null;
  }

  Future<bool> _enqueueSaveSnapshot(
    _NoteDraftSnapshot snapshot, {
    required bool fromDispose,
    bool allowCoalesce = true,
  }) {
    final previous = _savePipeline;
    final turnCompleted = Completer<void>();
    final turnFuture = turnCompleted.future;
    _savePipeline = turnFuture;

    Future<bool> runSnapshot() async {
      try {
        return await _persistSnapshot(
          snapshot,
          fromDispose: fromDispose,
          allowCoalesce: allowCoalesce,
        );
      } catch (_) {
        return false;
      } finally {
        if (!turnCompleted.isCompleted) {
          turnCompleted.complete();
        }
        if (identical(_savePipeline, turnFuture)) {
          _savePipeline = null;
        }
      }
    }

    if (previous == null) {
      return runSnapshot();
    }
    return previous.then(
      (_) => runSnapshot(),
      onError: (Object _) => runSnapshot(),
    );
  }

  Future<bool> _persistSnapshot(
    _NoteDraftSnapshot snapshot, {
    required bool fromDispose,
    bool allowCoalesce = true,
  }) async {
    if (allowCoalesce &&
        ((!fromDispose && !_isDisposed && snapshot.revision < _editRevision) ||
            (_saveErrorMessage == null &&
                snapshot.revision <= _savedRevision))) {
      return true;
    }

    final isNewBlankDraft = _noteId == null &&
        snapshot.title.trim().isEmpty &&
        NoteDocumentCodec.isEffectivelyEmpty(snapshot.content);
    if (isNewBlankDraft) {
      if (snapshot.revision > _savedRevision) {
        _savedRevision = snapshot.revision;
      }
      _saveErrorMessage = null;
      _saveStatus = _editRevision == _savedRevision ? 'Saved' : 'Saving...';
      if (!fromDispose && mounted && _editRevision == _savedRevision) {
        setState(() {});
      }
      return true;
    }

    final persistTitle = NoteDomainHelpers.normalizeTitle(snapshot.title);
    final snapshotSignature = _buildSnapshotContentSignature(
      title: persistTitle,
      content: snapshot.content,
      category: snapshot.category,
      folderId: snapshot.folderId,
      tags: snapshot.tags,
      projectId: snapshot.projectId,
      linkedModule: snapshot.linkedModule,
      linkedId: snapshot.linkedId,
    );

    if (_noteId != null &&
        _lastPersistedSignature != null &&
        snapshotSignature == _lastPersistedSignature) {
      if (snapshot.revision > _savedRevision) {
        _savedRevision = snapshot.revision;
      }
      _saveErrorMessage = null;
      _saveStatus = _editRevision == _savedRevision ? 'Saved' : 'Saving...';
      if (!fromDispose && mounted) {
        setState(() {});
      }
      return true;
    }

    if (_noteId == null) {
      final created = await widget.controller.createNote(
        title: persistTitle,
        content: snapshot.content,
        category: snapshot.category,
        folderId: snapshot.folderId,
        tags: snapshot.tags,
        projectId: snapshot.projectId,
        linkedModule: snapshot.linkedModule,
        linkedId: snapshot.linkedId,
      );
      final persisted = widget.controller.state.findById(created.id);
      if (persisted == null) {
        final err = widget.controller.state.errorMessage;
        _saveStatus = 'Save failed';
        _saveErrorMessage = err ?? 'Unable to save note.';
        if (!fromDispose && mounted) {
          setState(() {});
        }
        return false;
      }
      _noteId = persisted.id;
      _folderId = _normalizeOptionalFolderId(persisted.folderId);
      _savedRevision = snapshot.revision;
      _lastPersistedSignature = snapshotSignature;
      if (!fromDispose) {
        widget.onNoteCreated?.call(persisted);
      }
    } else {
      final result = await widget.controller.updateNote(
        id: _noteId!,
        title: persistTitle,
        content: snapshot.content,
        category: snapshot.category,
        tags: snapshot.tags,
        projectId: snapshot.projectId,
        clearProjectId: snapshot.projectId == null,
        linkedModule: snapshot.linkedModule,
        linkedId: snapshot.linkedId,
        clearLink: snapshot.linkedModule == null || snapshot.linkedId == null,
      );
      if (!result.saved) {
        _saveStatus = 'Save failed';
        _saveErrorMessage = result.errorMessage ?? 'Unable to save note.';
        if (!fromDispose && mounted) {
          setState(() {});
        }
        return false;
      }
      _savedRevision = snapshot.revision;
      _lastPersistedSignature = snapshotSignature;
    }

    _saveErrorMessage = null;
    _saveStatus = _editRevision == _savedRevision ? 'Saved' : 'Saving...';
    if (!fromDispose && mounted) {
      setState(() {});
    }
    return true;
  }

  Future<void> _handleTogglePin() async {
    final ok = await _flushPendingSaves();
    if (!ok || _noteId == null) return;
    await widget.controller.togglePin(_noteId!);
  }

  Future<void> _handleToggleFavorite() async {
    final ok = await _flushPendingSaves();
    if (!ok || _noteId == null) return;
    await widget.controller.toggleFavorite(_noteId!);
  }

  Future<void> _handleToggleArchiveFromEditor() async {
    final ok = await _flushPendingSaves();
    if (!ok || _noteId == null || !mounted || _isDisposed) return;
    final id = _noteId!;
    await widget.controller.toggleArchive(id);
    if (!mounted || _isDisposed) return;
    if (widget.onNoteArchivedToggled != null) {
      widget.onNoteArchivedToggled!(id);
      return;
    }
    final updated = widget.controller.state.findById(id);
    if (updated != null) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.clearSnackBars();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            updated.isArchived
                ? 'Note moved to archive'
                : 'Note restored from archive',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => unawaited(widget.controller.toggleArchive(id)),
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Future<void> _handleMoveToTrashFromEditor({
    required bool requireConfirmation,
  }) async {
    if (_noteId == null || !mounted || _isDisposed) return;
    if (requireConfirmation) {
      final existingTitle = _titleController.text.trim();
      final fallbackTitle =
          widget.controller.state.findById(_noteId!)?.displayTitle ??
              'Untitled note';
      final displayTitle =
          existingTitle.isEmpty ? fallbackTitle : existingTitle;
      final confirmed = await DaywellConfirmationDialog.show(
        context,
        title: 'Move to Trash?',
        message:
            'Move "$displayTitle" to Trash? You can restore it from Trash later.',
        cancelLabel: 'Cancel',
        confirmLabel: 'Move to Trash',
        isDestructive: true,
        icon: Icons.delete_outline_rounded,
      );
      if (!confirmed || !mounted || _isDisposed) return;
    }
    final ok = await _flushPendingSaves();
    if (!ok || _noteId == null || !mounted || _isDisposed) return;
    final id = _noteId!;
    final messenger = ScaffoldMessenger.maybeOf(context);
    await widget.controller.deleteNote(id);
    if (!mounted || _isDisposed) return;
    if (widget.onNoteMovedToTrash != null) {
      widget.onNoteMovedToTrash!(id);
      return;
    }
    messenger?.clearSnackBars();
    messenger?.showSnackBar(
      SnackBar(
        content: const Text('Moved note to Trash'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => unawaited(widget.controller.restoreFromTrash(id)),
        ),
        duration: const Duration(seconds: 4),
      ),
    );
    final route = ModalRoute.of(context);
    if (route == null || route.isCurrent) {
      _hasPopped = true;
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleExportAndShareMarkdown() async {
    final ok = await _flushPendingSaves();
    if (!ok || !mounted || _isDisposed) return;

    final isBlankDraft = _noteId == null &&
        _titleController.text.trim().isEmpty &&
        NoteDocumentCodec.isEffectivelyEmpty(_currentBodyDocumentJson);
    if (_noteId == null || isBlankDraft) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add a title or content before exporting this draft.'),
        ),
      );
      return;
    }

    final note = widget.controller.state.findById(_noteId!);
    if (note == null || note.isTrashed) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            note?.isTrashed == true
                ? 'Cannot export a note in Trash. Restore it from Trash first.'
                : 'Note is unavailable for export.',
          ),
        ),
      );
      return;
    }

    final outcome = await NoteMarkdownIoService.exportAndShareNote(note);
    if (!mounted || _isDisposed) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          outcome.ok
              ? (outcome.usedTextFallback
                  ? 'Shared "${outcome.filename}" Markdown content'
                  : 'Prepared "${outcome.filename}" for export/share')
              : (outcome.error ?? 'Unable to export note.'),
        ),
      ),
    );
  }

  String _describeCurrentPrimaryLinkTarget(String module, String id) {
    if (module == NoteEntity.calendarLinkModule) {
      final events = widget.calendarController?.state.events ??
          const <CalendarEventEntity>[];
      for (final ev in events) {
        if (ev.id == id && ev.title.trim().isNotEmpty) {
          return 'Calendar event "${ev.title.trim()}"';
        }
      }
      return 'an unavailable Calendar event';
    }
    if (module == NoteEntity.taskLinkModule) {
      final taskTitle =
          widget.tasksController?.state.findTaskById(id)?.title.trim();
      if (taskTitle != null && taskTitle.isNotEmpty) {
        return 'task "$taskTitle"';
      }
      return 'an unavailable task';
    }
    return module;
  }

  (String?, String?) _resolveActivePrimaryLink() {
    final liveNote =
        _noteId != null ? widget.controller.state.findById(_noteId!) : null;
    if (_hasPendingChanges || _noteId == null || liveNote == null) {
      return (_linkedModule, _linkedId);
    }
    return (liveNote.linkedModule, liveNote.linkedId);
  }

  Future<bool> _persistLinkChange({
    required String? linkedModule,
    required String? linkedId,
  }) async {
    if (_noteId == null) {
      setState(() {
        _linkedModule = linkedModule;
        _linkedId = linkedId;
      });
      _markDirty(scheduleTimer: false);
      return true;
    }

    _autosaveTimer?.cancel();
    if (_hasPendingChanges) {
      final flushed = await _flushPendingSaves();
      if (!flushed || !mounted || _isDisposed) {
        return false;
      }
    }

    _markDirty(scheduleTimer: false);
    final snapshot = _captureSnapshot(
      overrideLink: true,
      linkedModuleOverride: linkedModule,
      linkedIdOverride: linkedId,
    );
    final ok = await _enqueueSaveSnapshot(
      snapshot,
      fromDispose: false,
      allowCoalesce: false,
    );
    if (ok && mounted && !_isDisposed) {
      setState(() {
        _linkedModule = linkedModule;
        _linkedId = linkedId;
      });
    }
    return ok;
  }

  Future<bool> _persistProjectChange({
    required String? projectId,
  }) async {
    if (_noteId == null) {
      setState(() {
        _projectId = projectId;
      });
      _markDirty(scheduleTimer: false);
      return true;
    }

    _autosaveTimer?.cancel();
    if (_hasPendingChanges) {
      final flushed = await _flushPendingSaves();
      if (!flushed || !mounted || _isDisposed) {
        return false;
      }
    }

    _markDirty(scheduleTimer: false);
    final snapshot = _captureSnapshot(
      overrideProject: true,
      projectIdOverride: projectId,
    );
    final ok = await _enqueueSaveSnapshot(
      snapshot,
      fromDispose: false,
      allowCoalesce: false,
    );
    if (ok && mounted && !_isDisposed) {
      setState(() {
        _projectId = projectId;
      });
    }
    return ok;
  }

  Future<void> _linkTask(TaskEntity task) async {
    final (activeModule, activeId) = _resolveActivePrimaryLink();
    if (activeModule == NoteEntity.taskLinkModule && activeId == task.id) {
      return;
    }
    if (activeModule != null &&
        activeId != null &&
        activeModule != NoteEntity.taskLinkModule) {
      final noteTitle = NoteDomainHelpers.normalizeTitle(_titleController.text);
      final existingTarget =
          _describeCurrentPrimaryLinkTarget(activeModule, activeId);
      final confirmed = await DaywellConfirmationDialog.show(
        context,
        title: 'Replace existing link?',
        message:
            '"$noteTitle" is currently linked to $existingTarget. Replace that link with "${task.title}"?',
        confirmLabel: 'Replace link',
        cancelLabel: 'Cancel',
        icon: Icons.swap_horiz,
      );
      if (!confirmed || !mounted) return;
    }

    final ok = await _persistLinkChange(
      linkedModule: NoteEntity.taskLinkModule,
      linkedId: task.id,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not link task. Kept previous link state.'),
        ),
      );
    }
  }

  Future<void> _unlinkTask() async {
    final prevModule = _linkedModule;
    final prevId = _linkedId;
    final ok = await _persistLinkChange(
      linkedModule: null,
      linkedId: null,
    );
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not unlink task. Kept existing link.'),
          ),
        );
      }
      return;
    }
    if (!mounted || prevModule == null || prevId == null) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Unlinked task from note'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            if (!mounted) return;
            final liveNote = _noteId != null
                ? widget.controller.state.findById(_noteId!)
                : null;
            final (curModule, curId) = _resolveActivePrimaryLink();
            final targetExists = widget.tasksController == null ||
                widget.tasksController!.state.findTaskById(prevId) != null;
            final hasConflict = curModule != null &&
                curId != null &&
                !(curModule == prevModule && curId == prevId);
            if ((liveNote != null && liveNote.isTrashed) ||
                !targetExists ||
                hasConflict) {
              ScaffoldMessenger.of(context).clearSnackBars();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    !targetExists
                        ? 'Could not undo: linked task is no longer available.'
                        : 'Could not undo: note relationship changed.',
                  ),
                ),
              );
              return;
            }
            unawaited(
              _persistLinkChange(
                linkedModule: prevModule,
                linkedId: prevId,
              ),
            );
          },
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  void _openTaskPicker() {
    final tasksCtrl = widget.tasksController;
    if (tasksCtrl == null) return;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(SharedDesignTokens.radiusSheet),
          ),
        ),
        builder: (_) => _NoteTaskPickerSheet(
          tasksController: tasksCtrl,
          currentTaskId:
              _linkedModule == NoteEntity.taskLinkModule ? _linkedId : null,
          onSelectTask: (task) => unawaited(_linkTask(task)),
        ),
      ),
    );
  }

  Future<void> _linkCalendarEvent(CalendarEventEntity event) async {
    final (activeModule, activeId) = _resolveActivePrimaryLink();
    if (activeModule == NoteEntity.calendarLinkModule && activeId == event.id) {
      return;
    }
    if (activeModule != null && activeId != null) {
      final noteTitle = NoteDomainHelpers.normalizeTitle(_titleController.text);
      final existingTarget =
          _describeCurrentPrimaryLinkTarget(activeModule, activeId);
      final confirmed = await DaywellConfirmationDialog.show(
        context,
        title: 'Replace existing link?',
        message:
            '"$noteTitle" is currently linked to $existingTarget. Replace that link with "${event.title}"?',
        confirmLabel: 'Replace link',
        cancelLabel: 'Cancel',
        icon: Icons.swap_horiz,
      );
      if (!confirmed || !mounted) return;
    }

    final ok = await _persistLinkChange(
      linkedModule: NoteEntity.calendarLinkModule,
      linkedId: event.id,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not link event. Kept previous link state.'),
        ),
      );
    }
  }

  Future<void> _unlinkCalendarEvent() async {
    final prevModule = _linkedModule;
    final prevId = _linkedId;
    final ok = await _persistLinkChange(
      linkedModule: null,
      linkedId: null,
    );
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not unlink event. Kept existing link.'),
          ),
        );
      }
      return;
    }
    if (!mounted || prevModule == null || prevId == null) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Unlinked event from note'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            if (!mounted) return;
            final liveNote = _noteId != null
                ? widget.controller.state.findById(_noteId!)
                : null;
            final (curModule, curId) = _resolveActivePrimaryLink();
            final targetExists = widget.calendarController == null ||
                widget.calendarController!.state.events
                    .any((e) => e.id == prevId);
            final hasConflict = curModule != null &&
                curId != null &&
                !(curModule == prevModule && curId == prevId);
            if ((liveNote != null && liveNote.isTrashed) ||
                !targetExists ||
                hasConflict) {
              ScaffoldMessenger.of(context).clearSnackBars();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    !targetExists
                        ? 'Could not undo: linked event is no longer available.'
                        : 'Could not undo: note relationship changed.',
                  ),
                ),
              );
              return;
            }
            unawaited(
              _persistLinkChange(
                linkedModule: prevModule,
                linkedId: prevId,
              ),
            );
          },
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  void _openCalendarEventPicker() {
    final calendarCtrl = widget.calendarController;
    if (calendarCtrl == null) return;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(SharedDesignTokens.radiusSheet),
          ),
        ),
        builder: (_) => _NoteCalendarEventPickerSheet(
          calendarController: calendarCtrl,
          currentEventId:
              _linkedModule == NoteEntity.calendarLinkModule ? _linkedId : null,
          onSelectEvent: (event) => unawaited(_linkCalendarEvent(event)),
        ),
      ),
    );
  }

  Future<void> _setProject(ProjectEntity project) async {
    final ok = await _persistProjectChange(projectId: project.id);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not associate project. Kept previous state.'),
        ),
      );
    }
  }

  Future<void> _clearProject() async {
    final prevProjectId = _projectId;
    final ok = await _persistProjectChange(projectId: null);
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content:
                Text('Could not remove project. Kept existing association.'),
          ),
        );
      }
      return;
    }
    if (!mounted || prevProjectId == null) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Removed project from note'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            if (!mounted) return;
            unawaited(_persistProjectChange(projectId: prevProjectId));
          },
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  void _openProjectPicker() {
    final projectsCtrl = widget.projectsController;
    if (projectsCtrl == null) return;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(SharedDesignTokens.radiusSheet),
          ),
        ),
        builder: (_) => _NoteProjectPickerSheet(
          projectsController: projectsCtrl,
          currentProjectId: _projectId,
          onSelectProject: (project) => unawaited(_setProject(project)),
          onClearProject:
              _projectId != null ? () => unawaited(_clearProject()) : null,
        ),
      ),
    );
  }

  void _handleEditorSelectionChanged() {
    if (_isDisposed || _isApplyingProgrammaticContentEdit || !mounted) return;
    final nextSnapshot =
        DaywellAppFlowyEditorCommands.inspectSelection(_editorState);
    if (!_toolbarSnapshot.sameUiState(nextSnapshot)) {
      setState(() => _toolbarSnapshot = nextSnapshot);
    }
  }

  bool _isLayoutOnlyTableMeasurementTransaction(Transaction transaction) {
    final ops = transaction.operations;
    if (ops.isEmpty) return false;
    for (final op in ops) {
      if (op is! UpdateOperation || op.attributes.isEmpty) {
        return false;
      }
      final node = _editorState.document.nodeAtPath(op.path);
      if (node == null) {
        return false;
      }
      final String allowedKey;
      if (node.type == TableCellBlockKeys.type) {
        allowedKey = TableCellBlockKeys.height;
      } else if (node.type == TableBlockKeys.type) {
        allowedKey = TableBlockKeys.colsHeight;
      } else {
        return false;
      }
      for (final key in op.attributes.keys) {
        if (key != allowedKey) {
          return false;
        }
      }
    }
    return true;
  }

  void _handleEditorTransaction(EditorTransactionValue event) {
    if (_isDisposed || _isApplyingProgrammaticContentEdit) return;
    if (event.$1 != TransactionTime.after || event.$2.operations.isEmpty) {
      return;
    }
    final encodedJson = DaywellAppFlowyDocumentAdapter.encodeDocumentJson(
        _editorState.document);
    if (_isLayoutOnlyTableMeasurementTransaction(event.$2)) {
      _lastNormalizedEditorDocumentJson = encodedJson;
      return;
    }
    final nextSnapshot =
        DaywellAppFlowyEditorCommands.inspectSelection(_editorState);
    if (encodedJson != _lastNormalizedEditorDocumentJson) {
      _lastNormalizedEditorDocumentJson = encodedJson;
      _currentBodyDocumentJson = encodedJson;
      _toolbarSnapshot = nextSnapshot;
      _markDirty();
    } else if (!_toolbarSnapshot.sameUiState(nextSnapshot) && mounted) {
      setState(() => _toolbarSnapshot = nextSnapshot);
    }
  }

  Future<void> _handleToggleTodoNode(Node node) async {
    final toggled = await DaywellAppFlowyEditorCommands.toggleTodoNode(
      _editorState,
      node,
      preserveSelection: _isEditingBody,
    );
    if (!toggled || !mounted || _isDisposed) return;
    if (_isEditingBody) {
      final nextSnapshot =
          DaywellAppFlowyEditorCommands.inspectSelection(_editorState);
      if (!_toolbarSnapshot.sameUiState(nextSnapshot)) {
        setState(() => _toolbarSnapshot = nextSnapshot);
      }
    }
  }

  String _buildMissingInternalLinkMessage(String targetTitle) {
    final nonActive = NoteLinksDomain.findNonActiveInternalLinkMatches(
      targetTitle,
      _buildLiveNotesForInternalLinks(),
    );
    if (nonActive.hasArchived) {
      return 'Note "$targetTitle" is archived. Open it from Archive or restore it first.';
    }
    if (nonActive.hasTrashed) {
      return 'Note "$targetTitle" is in Trash. Restore it from Trash first.';
    }
    return 'No active note matches "$targetTitle".';
  }

  void _handleMissingInternalLink(String targetTitle) {
    if (!mounted || _isDisposed) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_buildMissingInternalLinkMessage(targetTitle)),
      ),
    );
  }

  void _handleOpenExternalUrl(String safeUrl) {
    if (!mounted || _isDisposed) return;
    final verified = NoteDocumentCodec.sanitizeUrl(safeUrl);
    if (verified == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text('External link: $verified'),
        action: SnackBarAction(
          label: 'Copy URL',
          onPressed: () {
            unawaited(Clipboard.setData(ClipboardData(text: verified)));
          },
        ),
      ),
    );
  }

  String _buildContentInspectionWarningMessage(
    NoteDocumentInspection inspection,
  ) {
    if (inspection.isMalformed || inspection.hasRecoveredMalformedPayload) {
      return 'Original content was preserved safely while recovering this note.';
    }
    if (inspection.unsupportedNodeTypes.isNotEmpty) {
      return 'Preserved unsupported blocks (${inspection.unsupportedNodeTypes.join(', ')}).';
    }
    if (inspection.unsupportedAttributes.isNotEmpty) {
      return 'Preserved unsupported formatting (${inspection.unsupportedAttributes.join(', ')}).';
    }
    if (inspection.unsupportedMarkdownConstructs.isNotEmpty) {
      return 'Preserved unsupported Markdown (${inspection.unsupportedMarkdownConstructs.join(', ')}).';
    }
    return 'Preserved unsupported note content safely.';
  }

  Future<void> _handleToggleActiveEditorChecklist() async {
    final toggled =
        await DaywellAppFlowyEditorCommands.toggleActiveChecklist(_editorState);
    if (!toggled || !mounted || _isDisposed) return;
    _syncToolbarSnapshot();
    _restoreBodyFocusIfEditing();
  }

  Future<void> _applyToolbarFormat(NoteToolbarFormatAction action) async {
    await DaywellAppFlowyEditorCommands.applyAction(_editorState, action);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
    _restoreBodyFocusIfEditing();
  }

  void _handleSmartInternalLinkAction() {
    final selection = _editorState.selection;
    if (selection != null && !selection.isCollapsed) {
      unawaited(_applyToolbarFormat(NoteToolbarFormatAction.internalLink));
      return;
    }
    _openInternalLinkPicker();
  }

  void _syncToolbarSnapshot() {
    final nextSnapshot =
        DaywellAppFlowyEditorCommands.inspectSelection(_editorState);
    if (!_toolbarSnapshot.sameUiState(nextSnapshot)) {
      setState(() => _toolbarSnapshot = nextSnapshot);
    }
  }

  void _restoreBodyFocusIfEditing() {
    if (!mounted || _isDisposed || !_isEditingBody) return;
    setState(() => _bodyFocusRequestNonce++);
  }

  void _handleUndoAction() {
    if (DaywellAppFlowyEditorCommands.undo(_editorState)) {
      if (!mounted || _isDisposed) return;
      _syncToolbarSnapshot();
      _restoreBodyFocusIfEditing();
    }
  }

  void _handleRedoAction() {
    if (DaywellAppFlowyEditorCommands.redo(_editorState)) {
      if (!mounted || _isDisposed) return;
      _syncToolbarSnapshot();
      _restoreBodyFocusIfEditing();
    }
  }

  Future<void> _handleToggleUnderline() async {
    await DaywellAppFlowyEditorCommands.toggleUnderline(_editorState);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
    _restoreBodyFocusIfEditing();
  }

  Future<void> _handleToggleHeadingLevel(int level) async {
    await DaywellAppFlowyEditorCommands.toggleHeadingLevel(_editorState, level);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
    _restoreBodyFocusIfEditing();
  }

  Future<void> _handleConvertToBody() async {
    await DaywellAppFlowyEditorCommands.convertSelectionToParagraph(
      _editorState,
    );
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
    _restoreBodyFocusIfEditing();
  }

  Future<void> _handleInsertDivider() async {
    await DaywellAppFlowyEditorCommands.insertDivider(_editorState);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
    _restoreBodyFocusIfEditing();
  }

  Future<void> _handleIndentList() async {
    await DaywellAppFlowyEditorCommands.indentSelection(_editorState);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
    _restoreBodyFocusIfEditing();
  }

  Future<void> _handleOutdentList() async {
    await DaywellAppFlowyEditorCommands.outdentSelection(_editorState);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
    _restoreBodyFocusIfEditing();
  }

  Future<void> _handleInsertTable() async {
    await DaywellAppFlowyEditorCommands.insertTable(_editorState);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
    _restoreBodyFocusIfEditing();
  }

  Future<void> _handleTableCommand(Future<bool> Function() command) async {
    await command();
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
    _restoreBodyFocusIfEditing();
  }

  Future<void> _runModalLinkAction(
    DaywellEditorSelectionSnapshot snapshot,
    Future<bool> Function(EditorState editorState) action,
  ) async {
    if (!mounted ||
        _isDisposed ||
        !identical(_editorState, snapshot.editorState) ||
        _editorState.isDisposed) {
      return;
    }
    await snapshot.restoreIfCleared(_editorState);
    if (!mounted ||
        _isDisposed ||
        !identical(_editorState, snapshot.editorState) ||
        _editorState.isDisposed) {
      return;
    }
    await action(_editorState);
    if (!mounted ||
        _isDisposed ||
        !identical(_editorState, snapshot.editorState) ||
        _editorState.isDisposed) {
      return;
    }
    _syncToolbarSnapshot();
    _restoreBodyFocusIfEditing();
  }

  Future<void> _restoreSelectionAfterModalDismiss(
    DaywellEditorSelectionSnapshot snapshot,
  ) async {
    if (!mounted ||
        _isDisposed ||
        !_isEditingBody ||
        !identical(_editorState, snapshot.editorState) ||
        _editorState.isDisposed) {
      return;
    }
    await snapshot.restoreIfCleared(_editorState);
    if (!mounted ||
        _isDisposed ||
        !_isEditingBody ||
        !identical(_editorState, snapshot.editorState) ||
        _editorState.isDisposed) {
      return;
    }
    if (_editorState.selection != null) {
      _syncToolbarSnapshot();
      _restoreBodyFocusIfEditing();
    }
  }

  void _openInternalLinkPicker() {
    final DaywellEditorSelectionSnapshot selectionSnapshot =
        DaywellEditorSelectionSnapshot.capture(_editorState);
    var handledModalAction = false;
    final activeNotes = _buildLiveNotesForInternalLinks()
        .where(
            (NoteEntity n) => n.id != _noteId && NoteDomainHelpers.isActive(n))
        .toList();
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(SharedDesignTokens.radiusSheet),
          ),
        ),
        builder: (_) => _NoteInternalLinkPickerSheet(
          notes: activeNotes,
          onSelectNote: (NoteEntity chosen) {
            handledModalAction = true;
            unawaited(
              _runModalLinkAction(
                selectionSnapshot,
                (EditorState targetState) =>
                    DaywellAppFlowyEditorCommands.insertOrUpdateInternalLink(
                  targetState,
                  targetTitle: chosen.displayTitle,
                ),
              ),
            );
          },
        ),
      ).then((_) {
        if (!handledModalAction) {
          unawaited(_restoreSelectionAfterModalDismiss(selectionSnapshot));
        }
      }),
    );
  }

  void _openExternalLinkDialog() {
    final DaywellEditorSelectionSnapshot selectionSnapshot =
        DaywellEditorSelectionSnapshot.capture(_editorState);
    var handledModalAction = false;
    final initialUrl = _toolbarSnapshot.activeExternalLinkUrl;
    var initialLabel = _toolbarSnapshot.activeExternalLinkText;
    if (initialLabel == null && selectionSnapshot.selection != null) {
      final sel = selectionSnapshot.selection!.normalized;
      if (!sel.isCollapsed && sel.isSingle) {
        final node = _editorState.document.nodeAtPath(sel.start.path);
        final delta = node?.delta;
        if (delta != null) {
          final start = sel.start.offset.clamp(0, delta.length);
          final end = sel.end.offset.clamp(0, delta.length);
          if (end > start) {
            initialLabel = delta.slice(start, end).toPlainText();
          }
        }
      }
    }

    unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => _NoteExternalLinkDialog(
          initialUrl: initialUrl,
          initialLabel: initialLabel,
          onSubmit: (String url, String label) {
            handledModalAction = true;
            unawaited(
              _runModalLinkAction(
                selectionSnapshot,
                (EditorState targetState) =>
                    DaywellAppFlowyEditorCommands.setOrUpdateExternalLink(
                  targetState,
                  rawUrl: url,
                  label: label,
                ),
              ),
            );
          },
          onRemove: initialUrl != null
              ? () {
                  handledModalAction = true;
                  unawaited(
                    _runModalLinkAction(
                      selectionSnapshot,
                      DaywellAppFlowyEditorCommands.removeExternalLink,
                    ),
                  );
                }
              : null,
        ),
      ).then((_) {
        if (!handledModalAction) {
          unawaited(_restoreSelectionAfterModalDismiss(selectionSnapshot));
        }
      }),
    );
  }

  List<NoteEntity> _buildLiveNotesForInternalLinks() {
    if (_noteId == null) {
      return widget.controller.state.notes;
    }
    return widget.controller.state.notes
        .map(
          (NoteEntity n) => n.id == _noteId
              ? n.copyWith(
                  title: _titleController.text,
                  content: _currentBodyDocumentJson,
                  category: _category,
                  tags: _tags,
                  updatedAt: n.updatedAt,
                )
              : n,
        )
        .toList();
  }

  Future<void> _handleOpenActiveInternalLinkFromToolbar(
    String targetTitle,
  ) async {
    final resolution = NoteLinksDomain.resolveInternalLink(
      targetTitle,
      _buildLiveNotesForInternalLinks(),
    );
    switch (resolution.status) {
      case NoteInternalLinkResolutionStatus.resolved:
        final target = resolution.note;
        if (target != null) {
          await _openInternalNote(target);
        }
        return;
      case NoteInternalLinkResolutionStatus.ambiguous:
        _openAmbiguousInternalLinkChooser(targetTitle, resolution.matches);
        return;
      case NoteInternalLinkResolutionStatus.missing:
        if (!mounted || _isDisposed) return;
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_buildMissingInternalLinkMessage(targetTitle)),
          ),
        );
        return;
    }
  }

  Future<void> _handleCreateFolderFromEditor() async {
    final created = await _showNotesFolderNameDialog(
      context,
      widget.controller,
    );
    if (created == null || !mounted || _isDisposed) return;
    setState(() => _category = created);
    _markDirty();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Moved to new folder "${_formatFolderLabel(created)}"'),
      ),
    );
  }

  Future<void> _handleMoveToFolderFromEditor() async {
    if (!widget.controller.hasFolderRepository) return;
    final activeNoteId = _noteId;
    if (activeNoteId == null) {
      final chosenFolderId = await _showNoteDraftFolderPicker(
        context,
        widget.controller,
        initialFolderId: _folderId,
        draftTitle: _titleController.text,
      );
      if (chosenFolderId == null || !mounted || _isDisposed) return;
      final normalizedChosen = _normalizeOptionalFolderId(chosenFolderId);
      if (normalizedChosen == null) return;

      // If autosave persisted the draft while the picker was open, move the
      // saved note cleanly instead of mutating draft-only state.
      final liveCreatedId = _noteId;
      if (liveCreatedId != null) {
        final moved = await widget.controller.moveNoteBetweenFolders(
          noteId: liveCreatedId,
          targetFolderId: normalizedChosen,
        );
        if (!mounted || _isDisposed) return;
        if (moved.saved && moved.note != null) {
          setState(() {
            _folderId = _normalizeOptionalFolderId(moved.note!.folderId);
          });
          if (!_hasPendingChanges && _lastPersistedSignature != null) {
            _lastPersistedSignature = _buildSnapshotContentSignature(
              title: _titleController.text,
              content: _currentBodyDocumentJson,
              category: _category,
              folderId: _folderId,
              tags: _tags,
              projectId: _projectId,
              linkedModule: _linkedModule,
              linkedId: _linkedId,
            );
          }
          final destName =
              widget.controller.getFolderById(normalizedChosen)?.name;
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                destName != null
                    ? 'Moved to "$destName"'
                    : 'Moved note to folder',
              ),
            ),
          );
        }
        return;
      }

      setState(() {
        _folderId = normalizedChosen;
        _category = _resolveInitialCategoryForDraft(_folderId, _category);
      });
      if (!isNewBlankDraft) {
        _markDirty();
      }
      final destName = widget.controller.getFolderById(normalizedChosen)?.name;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            destName != null ? 'Folder set to "$destName"' : 'Folder selected',
          ),
        ),
      );
      return;
    }

    final latest = widget.controller.state.findById(activeNoteId);
    if (latest == null) {
      if (!mounted || _isDisposed) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Note no longer exists.')),
      );
      return;
    }
    if (!NoteDomainHelpers.isActive(latest)) {
      if (!mounted || _isDisposed) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            latest.isTrashed
                ? 'Restore note from Trash before moving folders.'
                : 'Unarchive note before moving folders.',
          ),
        ),
      );
      return;
    }

    final moved = await _showNoteMoveToFolderPicker(
      context,
      widget.controller,
      latest,
    );
    if (moved == null || !mounted || _isDisposed) return;

    setState(() {
      _folderId = _normalizeOptionalFolderId(moved.folderId);
    });
    if (!_hasPendingChanges && _lastPersistedSignature != null) {
      _lastPersistedSignature = _buildSnapshotContentSignature(
        title: _titleController.text,
        content: _currentBodyDocumentJson,
        category: _category,
        folderId: _folderId,
        tags: _tags,
        projectId: _projectId,
        linkedModule: _linkedModule,
        linkedId: _linkedId,
      );
    }

    final destName = moved.folderId != null
        ? widget.controller.getFolderById(moved.folderId!)?.name
        : null;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          destName != null ? 'Moved to "$destName"' : 'Moved note to folder',
        ),
      ),
    );
  }

  void _applyTagCandidate(String rawCandidate) {
    final resolved = NoteDomainHelpers.resolveTagForReuse(
      rawCandidate,
      [..._tags, ...widget.controller.state.availableTags],
    );
    if (resolved == null) return;
    final alreadyOnNote = _tags.any(
      (existing) => existing.toLowerCase() == resolved.toLowerCase(),
    );
    if (alreadyOnNote) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Tag "#$resolved" is already on this note'),
        ),
      );
      return;
    }
    final nextTags = NoteDomainHelpers.normalizeTags([..._tags, resolved]);
    if (nextTags.length != _tags.length) {
      setState(() => _tags = nextTags.toList());
      _markDirty(scheduleTimer: false);
      if (_noteId != null) {
        unawaited(_flushPendingSaves());
      }
    }
  }

  void _addTagDialog() {
    final existingSuggestions = widget.controller.state.availableTags
        .where(
          (tag) => !_tags.any(
            (existing) => existing.toLowerCase() == tag.toLowerCase(),
          ),
        )
        .toList();
    unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => _NoteAddTagDialog(
          existingSuggestions: existingSuggestions,
          onSubmit: _applyTagCandidate,
        ),
      ),
    );
  }

  Future<void> _handlePopAttempt() async {
    if (_isHandlingPop || _hasPopped) return;
    _isHandlingPop = true;
    try {
      if (_allowDiscardOnNextPop) {
        final route = ModalRoute.of(context);
        if (route == null || route.isCurrent) {
          _hasPopped = true;
          Navigator.of(context).pop();
        }
        return;
      }
      var ok = true;
      while (mounted && !_isDisposed && _hasPendingChanges) {
        ok = await _flushPendingSaves();
        if (!ok) {
          break;
        }
      }
      if (!mounted || _isDisposed || _hasPopped) return;
      if (ok && !_hasPendingChanges) {
        final route = ModalRoute.of(context);
        if (route == null || route.isCurrent) {
          _hasPopped = true;
          Navigator.of(context).pop();
        }
        return;
      }
      setState(() => _allowDiscardOnNextPop = true);
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not save changes. Tap Back again to discard unsaved edits.',
          ),
        ),
      );
    } finally {
      _isHandlingPop = false;
    }
  }

  Future<void> _openInternalNote(NoteEntity targetNote) async {
    if (targetNote.id == _noteId) return;
    final ok = await _flushPendingSaves();
    if (!ok || !mounted || _isDisposed) return;

    final freshTarget = widget.controller.state.findById(targetNote.id);
    if (freshTarget == null || !NoteDomainHelpers.isActive(freshTarget)) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Referenced note is unavailable.'),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).clearSnackBars();

    if (widget.onSelectInternalNote != null) {
      await widget.onSelectInternalNote!(freshTarget);
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _NoteEditorScreen(
          controller: widget.controller,
          tasksController: widget.tasksController,
          projectsController: widget.projectsController,
          calendarController: widget.calendarController,
          onOpenTask: widget.onOpenTask,
          onOpenCalendarEvent: widget.onOpenCalendarEvent,
          existingNote: freshTarget,
        ),
      ),
    );
  }

  void _openAmbiguousInternalLinkChooser(
    String targetTitle,
    List<NoteEntity> matches,
  ) {
    final activeMatches = matches
        .map((m) => widget.controller.state.findById(m.id) ?? m)
        .where(NoteDomainHelpers.isActive)
        .toList();
    if (activeMatches.isEmpty) return;
    if (activeMatches.length == 1) {
      unawaited(_openInternalNote(activeMatches.first));
      return;
    }

    unawaited(
      showDialog<void>(
        context: context,
        builder: (ctx) {
          final semantic = ctx.daywellColors;
          final colorScheme = Theme.of(ctx).colorScheme;
          return AlertDialog(
            title: Text('Choose note for "$targetTitle"'),
            content: SizedBox(
              width: double.maxFinite,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: activeMatches.length,
                  separatorBuilder: (_, __) => const SizedBox(
                    height: SharedDesignTokens.spacingXs,
                  ),
                  itemBuilder: (_, index) {
                    final match = activeMatches[index];
                    final snippet = NoteDocumentCodec.toPlainText(match.content)
                        .replaceAll(RegExp(r'\s+'), ' ')
                        .trim();
                    final updatedDay = CalendarDate.fromUtcInstantInEthiopia(
                      match.updatedAt,
                    );
                    final ethDate = updatedDay.toEthiopian();
                    final dateLabel = SharedDateFormatter.formatEthiopian(
                      ethDate,
                      useAmharic: false,
                      includeEra: false,
                    );
                    return DaywellCard(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        leading: Icon(
                          Icons.description_outlined,
                          color: colorScheme.primary,
                        ),
                        title: Text(
                          match.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.fromToken(
                            SharedDesignTokens.typeBodyCompact,
                            color: semantic.textPrimary,
                          ).copyWith(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          snippet.isNotEmpty
                              ? '${_formatFolderLabel(match.category)} · $dateLabel · $snippet'
                              : '${_formatFolderLabel(match.category)} · $dateLabel',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.caption(
                            color: semantic.textSecondary,
                          ),
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          unawaited(_openInternalNote(match));
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
            actions: [
              DaywellButton(
                label: 'Cancel',
                variant: DaywellButtonVariant.text,
                size: DaywellButtonSize.compact,
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEditorFolderChip(
    List<String> dropdownCategories,
    DaywellSemanticColors semantic,
    ColorScheme colorScheme, {
    required double maxWidth,
  }) {
    final NoteEntity? liveNote =
        _noteId != null ? widget.controller.state.findById(_noteId!) : null;
    final String? activeFolderId = _noteId != null
        ? (_normalizeOptionalFolderId(liveNote?.folderId) ?? _folderId)
        : _folderId;
    final NoteFolderEntity? nestedFolder = activeFolderId != null
        ? widget.controller.state.findFolderById(activeFolderId)
        : null;
    if (widget.controller.hasFolderRepository) {
      final List<NoteFolderEntity> breadcrumbs = nestedFolder != null
          ? widget.controller.state.folderBreadcrumbs(nestedFolder.id)
          : const <NoteFolderEntity>[];
      final String folderLabel = breadcrumbs.isNotEmpty
          ? breadcrumbs.map((NoteFolderEntity f) => f.name).join(' / ')
          : (nestedFolder?.name ?? 'Choose folder');
      final BorderRadius chipRadius = BorderRadius.circular(
        SharedDesignTokens.radiusSm,
      );
      final String semanticText = 'Folder: $folderLabel. Move to folder';
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Semantics(
          container: true,
          button: true,
          label: semanticText,
          onTap: () => unawaited(_handleMoveToFolderFromEditor()),
          excludeSemantics: true,
          child: Tooltip(
            message: 'Folder: $folderLabel',
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: NotesView.noteEditorFolderChipKey,
                borderRadius: chipRadius,
                onTap: () => unawaited(_handleMoveToFolderFromEditor()),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 48.0,
                    minHeight: 48.0,
                  ),
                  child: Center(
                    widthFactor: 1.0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SharedDesignTokens.spacingCompact,
                        vertical: 6.0,
                      ),
                      decoration: BoxDecoration(
                        color: semantic.surfaceSubtle,
                        borderRadius: chipRadius,
                        border: Border.all(color: semantic.divider),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.folder_outlined,
                            size: DaywellIconSize.xs,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(
                            width: SharedDesignTokens.spacingXs,
                          ),
                          Flexible(
                            child: Text(
                              folderLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DaywellTypography.label(
                                color: semantic.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(
                            width: SharedDesignTokens.spacingXs,
                          ),
                          Icon(
                            Icons.unfold_more_rounded,
                            size: DaywellIconSize.xs,
                            color: semantic.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SharedDesignTokens.spacingCompact,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: semantic.surfaceSubtle,
        borderRadius: BorderRadius.circular(
          SharedDesignTokens.radiusSm,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.folder_outlined,
            size: DaywellIconSize.xs,
            color: colorScheme.primary,
          ),
          const SizedBox(width: SharedDesignTokens.spacingXs),
          Flexible(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _category,
                isDense: true,
                style: DaywellTypography.label(color: semantic.textSecondary),
                items: [
                  for (final cat in dropdownCategories)
                    DropdownMenuItem(
                      value: cat,
                      child: Text(
                        _formatFolderLabel(cat),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (val) {
                  if (val != null && val != _category) {
                    setState(() {
                      _category = val;
                      if (_noteId == null &&
                          widget.controller.hasFolderRepository &&
                          (_folderId == null ||
                              BuiltInNoteFolderIds.isProtectedSystemId(
                                _folderId,
                              ))) {
                        _folderId =
                            BuiltInNoteFolderIds.builtInFolderIdForCategory(
                          val,
                        );
                      }
                    });
                    _markDirty();
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditorTagChip(
    String tag,
    DaywellSemanticColors semantic,
  ) {
    return Chip(
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      backgroundColor: semantic.transferContainer.withValues(alpha: 0.7),
      side: BorderSide.none,
      deleteIconColor: semantic.onTransferContainer,
      label: Text(
        '#$tag',
        style: DaywellTypography.caption(
          color: semantic.onTransferContainer,
        ).copyWith(fontWeight: FontWeight.w600),
      ),
      onDeleted: () {
        setState(() => _tags.remove(tag));
        _markDirty(scheduleTimer: false);
        if (_noteId != null) {
          unawaited(_flushPendingSaves());
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tasksCtrl = widget.tasksController;
    final projectsCtrl = widget.projectsController;
    final calendarCtrl = widget.calendarController;
    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.controller,
        if (tasksCtrl != null) tasksCtrl,
        if (projectsCtrl != null) projectsCtrl,
        if (calendarCtrl != null) calendarCtrl,
      ]),
      builder: (context, _) {
        final currentNote =
            _noteId != null ? widget.controller.state.findById(_noteId!) : null;
        final isPinned = currentNote?.isPinned ?? false;
        final isFavorite = currentNote?.isFavorite ?? false;
        final effectiveLinkedModule = (_hasPendingChanges || _noteId == null)
            ? _linkedModule
            : (currentNote != null ? currentNote.linkedModule : _linkedModule);
        final effectiveLinkedId = (_hasPendingChanges || _noteId == null)
            ? _linkedId
            : (currentNote != null ? currentNote.linkedId : _linkedId);
        final isTaskLinked =
            effectiveLinkedModule == NoteEntity.taskLinkModule &&
                effectiveLinkedId != null;
        final linkedTask = effectiveLinkedModule == NoteEntity.taskLinkModule &&
                effectiveLinkedId != null &&
                tasksCtrl != null
            ? tasksCtrl.state.findTaskById(effectiveLinkedId)
            : null;
        final isEventLinked =
            effectiveLinkedModule == NoteEntity.calendarLinkModule &&
                effectiveLinkedId != null;
        final linkedEvent = isEventLinked && calendarCtrl != null
            ? calendarCtrl.state.events.cast<CalendarEventEntity?>().firstWhere(
                  (e) => e?.id == effectiveLinkedId,
                  orElse: () => null,
                )
            : null;
        final effectiveProjectId = ProjectNotesHelper.normalizeProjectId(
          (_hasPendingChanges || _noteId == null)
              ? _projectId
              : (currentNote != null ? currentNote.projectId : _projectId),
        );
        final hasProject = effectiveProjectId != null;
        final linkedProject = hasProject && projectsCtrl != null
            ? projectsCtrl.state.findProjectById(effectiveProjectId)
            : null;
        final semantic = context.daywellColors;
        final colorScheme = Theme.of(context).colorScheme;
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final double? adaptiveToolbarHeight = textScale > 1.3
            ? (kToolbarHeight * textScale.clamp(1.0, 2.1)).ceilToDouble()
            : null;
        final isNewBlankDraft = _noteId == null &&
            _titleController.text.trim().isEmpty &&
            NoteDocumentCodec.isEffectivelyEmpty(_currentBodyDocumentJson);
        final liveNotesForInternalLinks = _buildLiveNotesForInternalLinks();
        final backlinks = isNewBlankDraft
            ? const <NoteBacklinkEntry>[]
            : NoteLinksDomain.findBacklinks(
                NoteEntity(
                  id: _noteId ?? '__new_draft__',
                  title: _titleController.text,
                  content: _currentBodyDocumentJson,
                  category: _category,
                  isArchived: currentNote?.isArchived ?? false,
                  isTrashed: currentNote?.isTrashed ?? false,
                ),
                liveNotesForInternalLinks,
              );
        const baseDropdownOrder = [
          'reflection',
          'reference',
          'learning',
          'general',
        ];
        final extraDropdownCategories = widget
            .controller.state.availableCategories
            .where((c) => !baseDropdownOrder.contains(c))
            .toList()
          ..sort();
        final dropdownCategories = <String>[
          ...baseDropdownOrder,
          ...extraDropdownCategories,
          if (!baseDropdownOrder.contains(_category) &&
              !extraDropdownCategories.contains(_category))
            _category,
        ];

        final bool isSaveFailed = _saveStatus == 'Save failed';
        final Widget saveStatusBadge = Container(
          padding: isSaveFailed
              ? const EdgeInsets.symmetric(
                  horizontal: SharedDesignTokens.spacingSm,
                  vertical: SharedDesignTokens.spacingXs,
                )
              : EdgeInsets.zero,
          decoration: isSaveFailed
              ? BoxDecoration(
                  color: semantic.errorContainer,
                  borderRadius:
                      BorderRadius.circular(SharedDesignTokens.radiusSm),
                )
              : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isSaveFailed
                    ? Icons.error_outline
                    : _saveStatus == 'Saving...'
                        ? Icons.sync_rounded
                        : Icons.cloud_done_outlined,
                size: DaywellIconSize.xs,
                color: isSaveFailed
                    ? colorScheme.error
                    : _saveStatus == 'Saving...'
                        ? colorScheme.primary
                        : semantic.textMuted,
              ),
              const SizedBox(width: SharedDesignTokens.spacingXs),
              Flexible(
                child: Text(
                  _saveStatus,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DaywellTypography.label(
                    color: isSaveFailed
                        ? colorScheme.error
                        : _saveStatus == 'Saving...'
                            ? colorScheme.primary
                            : semantic.textMuted,
                  ),
                ),
              ),
            ],
          ),
        );

        final bool isArchivedNote = currentNote?.isArchived ?? false;
        final bool isTrashedNote = currentNote?.isTrashed ?? false;
        final bool canMoveFolderInOverflow =
            widget.controller.hasFolderRepository &&
                _noteId != null &&
                currentNote != null &&
                NoteDomainHelpers.isActive(currentNote);
        final bool showNarrowLifecycleInOverflow = !widget.isEmbedded &&
            _noteId != null &&
            currentNote != null &&
            !isTrashedNote;
        final List<Widget> editorActionButtons = [
          if (_noteId != null) ...[
            DaywellIconButton(
              icon: isPinned ? Icons.push_pin : Icons.push_pin_outlined,
              isSelected: isPinned,
              tooltip: isPinned ? 'Unpin note' : 'Pin note',
              onPressed: () => unawaited(_handleTogglePin()),
            ),
            DaywellIconButton(
              icon: isFavorite ? Icons.star : Icons.star_border,
              isSelected: isFavorite,
              foregroundColor:
                  isFavorite ? semantic.warning : semantic.textSecondary,
              tooltip: isFavorite ? 'Remove favorite' : 'Favorite note',
              onPressed: () => unawaited(_handleToggleFavorite()),
            ),
            if (widget.isEmbedded) ...[
              DaywellIconButton(
                icon: isArchivedNote
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
                isSelected: isArchivedNote,
                tooltip: isArchivedNote ? 'Unarchive note' : 'Archive note',
                onPressed: () => unawaited(_handleToggleArchiveFromEditor()),
              ),
              DaywellIconButton(
                icon: Icons.delete_outline_rounded,
                foregroundColor: colorScheme.error,
                tooltip: 'Move to Trash',
                onPressed: () => unawaited(
                  _handleMoveToTrashFromEditor(requireConfirmation: false),
                ),
              ),
            ],
          ],
          if (!isTrashedNote && !isNewBlankDraft)
            DaywellIconButton(
              icon: Icons.share_outlined,
              tooltip: 'Export / Share Markdown (.md)',
              onPressed: () => unawaited(_handleExportAndShareMarkdown()),
            ),
          DaywellIconButton(
            icon: Icons.copy_rounded,
            tooltip: 'Copy note',
            onPressed: () {
              unawaited(
                Clipboard.setData(
                  ClipboardData(
                    text: '${_titleController.text}\n\n$_currentBodyMarkdown',
                  ),
                ),
              );
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Note copied to clipboard')),
              );
            },
          ),
          if (canMoveFolderInOverflow || showNarrowLifecycleInOverflow)
            PopupMenuButton<String>(
              key: NotesView.noteEditorOverflowMenuKey,
              tooltip: 'Note options',
              onSelected: (value) {
                if (value == 'move_folder') {
                  unawaited(_handleMoveToFolderFromEditor());
                } else if (value == 'archive') {
                  unawaited(_handleToggleArchiveFromEditor());
                } else if (value == 'trash') {
                  unawaited(
                    _handleMoveToTrashFromEditor(requireConfirmation: true),
                  );
                }
              },
              itemBuilder: (_) => <PopupMenuEntry<String>>[
                if (canMoveFolderInOverflow)
                  PopupMenuItem<String>(
                    key: NotesView.noteEditorMoveToFolderActionKey,
                    value: 'move_folder',
                    height: 48.0,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.drive_file_move_outlined,
                          size: DaywellIconSize.sm,
                          color: semantic.textSecondary,
                        ),
                        const SizedBox(width: SharedDesignTokens.spacingSm),
                        const Text('Move to Folder'),
                      ],
                    ),
                  ),
                if (showNarrowLifecycleInOverflow) ...[
                  PopupMenuItem<String>(
                    key: NotesView.noteEditorArchiveActionKey,
                    value: 'archive',
                    height: 48.0,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isArchivedNote
                              ? Icons.unarchive_outlined
                              : Icons.archive_outlined,
                          size: DaywellIconSize.sm,
                          color: semantic.textSecondary,
                        ),
                        const SizedBox(width: SharedDesignTokens.spacingSm),
                        Text(
                          isArchivedNote ? 'Unarchive note' : 'Archive note',
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem<String>(
                    key: NotesView.noteEditorTrashActionKey,
                    value: 'trash',
                    height: 48.0,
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
                          'Move to Trash',
                          style: TextStyle(color: colorScheme.error),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
              child: SizedBox(
                width: 48.0,
                height: 48.0,
                child: Center(
                  child: Icon(
                    Icons.more_vert_rounded,
                    size: DaywellIconSize.lg,
                    color: semantic.textSecondary,
                    semanticLabel: 'Note options',
                  ),
                ),
              ),
            ),
          if (widget.isEmbedded && widget.onCloseEmbedded != null)
            DaywellIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Close note',
              onPressed: widget.onCloseEmbedded,
            ),
        ];

        const double editorHorizGutter =
            SharedDesignTokens.spacingMd + SharedDesignTokens.spacingXs;

        final Widget editorBody = Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: SharedDesignTokens.breakpointMaxContentWidth,
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    editorHorizGutter,
                    SharedDesignTokens.spacingSm,
                    editorHorizGutter,
                    SharedDesignTokens.spacingXs,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: SharedDesignTokens.spacingSm,
                      runSpacing: SharedDesignTokens.spacingXs,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                _isEditingBody
                                    ? 'Editing Rich Text'
                                    : 'Tap text to edit',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DaywellTypography.caption(
                                  color: semantic.textMuted,
                                ),
                              ),
                            ),
                            if (!widget.isEmbedded && isArchivedNote) ...[
                              const SizedBox(
                                width: SharedDesignTokens.spacingSm,
                              ),
                              const DaywellStatusBadge(
                                label: 'Archived',
                                tone: DaywellStatusTone.warning,
                                showIcon: false,
                              ),
                            ],
                          ],
                        ),
                        if (_isEditingBody)
                          Tooltip(
                            message: 'Finish editing',
                            child: TextButton.icon(
                              onPressed: _exitBodyEditing,
                              style: TextButton.styleFrom(
                                backgroundColor: colorScheme.primaryContainer,
                                visualDensity: VisualDensity.compact,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: SharedDesignTokens.spacingCompact,
                                  vertical: SharedDesignTokens.spacingXs,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    SharedDesignTokens.radiusFull,
                                  ),
                                ),
                              ),
                              icon: Icon(
                                Icons.check_rounded,
                                size: DaywellIconSize.xs,
                                color: colorScheme.onPrimaryContainer,
                              ),
                              label: Text(
                                'Finish editing',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DaywellTypography.label(
                                  color: colorScheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                          )
                        else
                          Tooltip(
                            message: 'Edit text',
                            child: TextButton.icon(
                              onPressed: _enterBodyEditing,
                              style: TextButton.styleFrom(
                                backgroundColor: semantic.surfaceSubtle,
                                visualDensity: VisualDensity.compact,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: SharedDesignTokens.spacingCompact,
                                  vertical: SharedDesignTokens.spacingXs,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    SharedDesignTokens.radiusFull,
                                  ),
                                ),
                              ),
                              icon: Icon(
                                Icons.edit_outlined,
                                size: DaywellIconSize.xs,
                                color: colorScheme.primary,
                              ),
                              label: Text(
                                'Edit text',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DaywellTypography.label(
                                  color: colorScheme.primary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (
                      BuildContext viewportContext,
                      BoxConstraints viewportConstraints,
                    ) {
                      final double editorViewportHeight =
                          viewportConstraints.hasBoundedHeight
                              ? (viewportConstraints.maxHeight > 240.0
                                  ? viewportConstraints.maxHeight
                                  : 240.0)
                              : 480.0;
                      return SingleChildScrollView(
                        controller: _editorScrollController,
                        padding: const EdgeInsets.only(
                          bottom: SharedDesignTokens.spacingXl,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_saveErrorMessage != null)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  editorHorizGutter,
                                  SharedDesignTokens.spacingXs,
                                  editorHorizGutter,
                                  SharedDesignTokens.spacingXs,
                                ),
                                child: DaywellStatusBanner(
                                  tone: DaywellStatusTone.error,
                                  title: 'Unable to save note',
                                  message: _saveErrorMessage!,
                                  actionLabel: 'Retry',
                                  onActionPressed: () =>
                                      unawaited(_flushPendingSaves()),
                                ),
                              ),
                            if (_contentInspection.isMalformed ||
                                _contentInspection.hasUnsupportedContent)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  editorHorizGutter,
                                  SharedDesignTokens.spacingXs,
                                  editorHorizGutter,
                                  SharedDesignTokens.spacingXs,
                                ),
                                child: DaywellStatusBanner(
                                  tone: DaywellStatusTone.warning,
                                  title: (_contentInspection.isMalformed ||
                                          _contentInspection
                                              .hasRecoveredMalformedPayload)
                                      ? 'Recovered malformed note document'
                                      : 'Unsupported note formatting preserved',
                                  message:
                                      _buildContentInspectionWarningMessage(
                                    _contentInspection,
                                  ),
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                editorHorizGutter,
                                SharedDesignTokens.spacingSm,
                                editorHorizGutter,
                                SharedDesignTokens.spacingXs,
                              ),
                              child: TextField(
                                focusNode: _titleFocusNode,
                                controller: _titleController,
                                maxLines: null,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                textInputAction: TextInputAction.done,
                                style: DaywellTypography.fromToken(
                                  SharedDesignTokens.typeDisplay,
                                  color: semantic.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Note title...',
                                  hintStyle: DaywellTypography.fromToken(
                                    SharedDesignTokens.typeDisplay,
                                    color: semantic.textMuted
                                        .withValues(alpha: 0.7),
                                  ),
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  filled: false,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: SharedDesignTokens.spacingXs,
                                  ),
                                ),
                                onChanged: (_) => _markDirty(),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                editorHorizGutter,
                                SharedDesignTokens.spacingXs,
                                editorHorizGutter,
                                SharedDesignTokens.spacingSm,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: SharedDesignTokens.spacingSm,
                                    runSpacing: SharedDesignTokens.spacingXs,
                                    children: [
                                      Wrap(
                                        spacing: SharedDesignTokens.spacingSm,
                                        runSpacing:
                                            SharedDesignTokens.spacingXs,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          _buildEditorFolderChip(
                                            dropdownCategories,
                                            semantic,
                                            colorScheme,
                                            maxWidth: ((viewportConstraints
                                                            .hasBoundedWidth
                                                        ? viewportConstraints
                                                            .maxWidth
                                                        : MediaQuery.sizeOf(
                                                                context)
                                                            .width) -
                                                    editorHorizGutter * 2)
                                                .clamp(
                                                  140.0,
                                                  SharedDesignTokens
                                                      .breakpointMaxContentWidth,
                                                )
                                                .toDouble(),
                                          ),
                                          for (final t in _tags)
                                            _buildEditorTagChip(t, semantic),
                                        ],
                                      ),
                                      TextButton.icon(
                                        onPressed: () => setState(
                                          () => _showOrganizePanel =
                                              !_showOrganizePanel,
                                        ),
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal:
                                                SharedDesignTokens.spacingSm,
                                            vertical:
                                                SharedDesignTokens.spacingXs,
                                          ),
                                        ),
                                        icon: Icon(
                                          _showOrganizePanel
                                              ? Icons.expand_less
                                              : Icons.expand_more,
                                          size: DaywellIconSize.sm,
                                          color: semantic.textSecondary,
                                        ),
                                        label: Text(
                                          'Organize & link',
                                          style: DaywellTypography.label(
                                            color: semantic.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (_showOrganizePanel) ...[
                                    const SizedBox(
                                        height: SharedDesignTokens.spacingSm),
                                    Container(
                                      padding: const EdgeInsets.all(
                                        SharedDesignTokens.spacingCompact,
                                      ),
                                      decoration: BoxDecoration(
                                        color: semantic.surfaceSubtle,
                                        borderRadius: BorderRadius.circular(
                                          SharedDesignTokens.radiusMd,
                                        ),
                                      ),
                                      child: Wrap(
                                        spacing: SharedDesignTokens.spacingSm,
                                        runSpacing:
                                            SharedDesignTokens.spacingXs,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          ActionChip(
                                            avatar: Icon(
                                              Icons.create_new_folder_outlined,
                                              size: DaywellIconSize.xs,
                                              color: colorScheme.primary,
                                            ),
                                            label: Text(
                                              'New folder',
                                              style: DaywellTypography.label(
                                                color: semantic.textPrimary,
                                              ),
                                            ),
                                            onPressed: () => unawaited(
                                              _handleCreateFolderFromEditor(),
                                            ),
                                          ),
                                          ActionChip(
                                            avatar: Icon(
                                              Icons.tag,
                                              size: DaywellIconSize.xs,
                                              color: semantic.textSecondary,
                                            ),
                                            label: Text(
                                              'Add Tag',
                                              style: DaywellTypography.label(
                                                color: semantic.textPrimary,
                                              ),
                                            ),
                                            onPressed: _addTagDialog,
                                          ),
                                          if (tasksCtrl != null &&
                                              !isTaskLinked &&
                                              !isEventLinked &&
                                              effectiveLinkedModule == null)
                                            ActionChip(
                                              avatar: Icon(
                                                Icons.add_link,
                                                size: DaywellIconSize.xs,
                                                color: colorScheme.primary,
                                              ),
                                              label: Text(
                                                'Link Task',
                                                style: DaywellTypography.label(
                                                  color: semantic.textPrimary,
                                                ),
                                              ),
                                              onPressed: _openTaskPicker,
                                            ),
                                          if (calendarCtrl != null &&
                                              !isTaskLinked &&
                                              !isEventLinked &&
                                              effectiveLinkedModule == null)
                                            ActionChip(
                                              avatar: Icon(
                                                Icons.event_note_outlined,
                                                size: DaywellIconSize.xs,
                                                color: semantic.transfer,
                                              ),
                                              label: Text(
                                                'Link Event',
                                                style: DaywellTypography.label(
                                                  color: semantic.textPrimary,
                                                ),
                                              ),
                                              onPressed:
                                                  _openCalendarEventPicker,
                                            ),
                                          if (projectsCtrl != null &&
                                              !hasProject)
                                            ActionChip(
                                              avatar: Icon(
                                                Icons.layers_outlined,
                                                size: DaywellIconSize.xs,
                                                color: colorScheme.primary,
                                              ),
                                              label: Text(
                                                'Add Project',
                                                style: DaywellTypography.label(
                                                  color: semantic.textPrimary,
                                                ),
                                              ),
                                              onPressed: _openProjectPicker,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (hasProject)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  editorHorizGutter,
                                  0,
                                  editorHorizGutter,
                                  SharedDesignTokens.spacingXs,
                                ),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: semantic.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(
                                      SharedDesignTokens.radiusMd,
                                    ),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal:
                                        SharedDesignTokens.spacingCompact,
                                    vertical: SharedDesignTokens.spacingXs,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.layers_outlined,
                                        size: DaywellIconSize.sm,
                                        color: linkedProject != null
                                            ? colorScheme.primary
                                            : semantic.textMuted,
                                      ),
                                      const SizedBox(
                                        width: SharedDesignTokens.spacingSm,
                                      ),
                                      Expanded(
                                        child: Wrap(
                                          spacing: SharedDesignTokens.spacingXs,
                                          runSpacing:
                                              SharedDesignTokens.spacingXs,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              linkedProject != null
                                                  ? 'Project: ${linkedProject.title}'
                                                  : 'Project unavailable',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  DaywellTypography.fromToken(
                                                SharedDesignTokens
                                                    .typeBodyCompact,
                                                color: linkedProject != null
                                                    ? semantic.textPrimary
                                                    : semantic.textMuted,
                                              ).copyWith(
                                                      fontWeight:
                                                          FontWeight.w600),
                                            ),
                                            if (linkedProject?.isArchived ==
                                                true)
                                              const DaywellStatusBadge(
                                                label: 'Archived',
                                                tone: DaywellStatusTone.warning,
                                                showIcon: false,
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (projectsCtrl != null)
                                        DaywellIconButton(
                                          icon: Icons.swap_horiz,
                                          iconSize: DaywellIconSize.md,
                                          tooltip: 'Change Project',
                                          onPressed: _openProjectPicker,
                                        ),
                                      DaywellIconButton(
                                        icon: Icons.link_off_outlined,
                                        iconSize: DaywellIconSize.md,
                                        tooltip: 'Remove Project',
                                        onPressed: () =>
                                            unawaited(_clearProject()),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            if (isTaskLinked)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  editorHorizGutter,
                                  0,
                                  editorHorizGutter,
                                  SharedDesignTokens.spacingXs,
                                ),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: linkedTask != null
                                        ? colorScheme.primaryContainer
                                            .withValues(alpha: 0.55)
                                        : semantic.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(
                                      SharedDesignTokens.radiusMd,
                                    ),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal:
                                        SharedDesignTokens.spacingCompact,
                                    vertical: SharedDesignTokens.spacingXs,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.check_circle_outline,
                                        size: DaywellIconSize.sm,
                                        color: linkedTask != null
                                            ? colorScheme.primary
                                            : semantic.textMuted,
                                      ),
                                      const SizedBox(
                                        width: SharedDesignTokens.spacingSm,
                                      ),
                                      Expanded(
                                        child: Text(
                                          linkedTask != null
                                              ? 'Linked Task: ${linkedTask.title}'
                                              : 'Linked task unavailable',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: DaywellTypography.fromToken(
                                            SharedDesignTokens.typeBodyCompact,
                                            color: linkedTask != null
                                                ? colorScheme.onPrimaryContainer
                                                : semantic.textMuted,
                                          ).copyWith(
                                              fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      if (linkedTask != null &&
                                          widget.onOpenTask != null)
                                        DaywellButton(
                                          label: 'Open',
                                          variant: DaywellButtonVariant.text,
                                          size: DaywellButtonSize.compact,
                                          onPressed: () async {
                                            final ok =
                                                await _flushPendingSaves();
                                            if (!ok || !context.mounted) return;
                                            if (!widget.isEmbedded) {
                                              Navigator.pop(context);
                                            }
                                            widget.onOpenTask!(linkedTask.id);
                                          },
                                        ),
                                      if (tasksCtrl != null)
                                        DaywellIconButton(
                                          icon: Icons.swap_horiz,
                                          iconSize: DaywellIconSize.md,
                                          tooltip: 'Change Linked Task',
                                          onPressed: _openTaskPicker,
                                        ),
                                      DaywellIconButton(
                                        icon: Icons.link_off_outlined,
                                        iconSize: DaywellIconSize.md,
                                        tooltip: 'Unlink Task',
                                        onPressed: () =>
                                            unawaited(_unlinkTask()),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            if (isEventLinked)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  editorHorizGutter,
                                  0,
                                  editorHorizGutter,
                                  SharedDesignTokens.spacingXs,
                                ),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: linkedEvent != null
                                        ? semantic.transferContainer
                                            .withValues(alpha: 0.65)
                                        : semantic.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(
                                      SharedDesignTokens.radiusMd,
                                    ),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal:
                                        SharedDesignTokens.spacingCompact,
                                    vertical: SharedDesignTokens.spacingXs,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.event_note_outlined,
                                        size: DaywellIconSize.sm,
                                        color: linkedEvent != null
                                            ? semantic.transfer
                                            : semantic.textMuted,
                                      ),
                                      const SizedBox(
                                        width: SharedDesignTokens.spacingSm,
                                      ),
                                      Expanded(
                                        child: Text(
                                          linkedEvent != null
                                              ? 'Linked Event: ${linkedEvent.title}'
                                              : 'Linked event unavailable',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: DaywellTypography.fromToken(
                                            SharedDesignTokens.typeBodyCompact,
                                            color: linkedEvent != null
                                                ? semantic.onTransferContainer
                                                : semantic.textMuted,
                                          ).copyWith(
                                              fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      if (linkedEvent != null &&
                                          widget.onOpenCalendarEvent != null)
                                        DaywellButton(
                                          label: 'Open',
                                          variant: DaywellButtonVariant.text,
                                          size: DaywellButtonSize.compact,
                                          onPressed: () async {
                                            final ok =
                                                await _flushPendingSaves();
                                            if (!ok || !context.mounted) return;
                                            if (!widget.isEmbedded) {
                                              Navigator.pop(context);
                                            }
                                            widget.onOpenCalendarEvent!(
                                                linkedEvent);
                                          },
                                        ),
                                      if (calendarCtrl != null)
                                        DaywellIconButton(
                                          icon: Icons.swap_horiz,
                                          iconSize: DaywellIconSize.md,
                                          tooltip: 'Change Linked Event',
                                          onPressed: _openCalendarEventPicker,
                                        ),
                                      DaywellIconButton(
                                        icon: Icons.link_off_outlined,
                                        iconSize: DaywellIconSize.md,
                                        tooltip: 'Unlink Event',
                                        onPressed: () =>
                                            unawaited(_unlinkCalendarEvent()),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.only(
                                top: SharedDesignTokens.spacingXs,
                                bottom: SharedDesignTokens.spacingSm,
                              ),
                              child: Divider(
                                height: 1,
                                indent: editorHorizGutter,
                                endIndent: editorHorizGutter,
                                color: semantic.divider,
                              ),
                            ),
                            Builder(
                              builder: (BuildContext shortcutContext) {
                                final isApple =
                                    Theme.of(shortcutContext).platform ==
                                            TargetPlatform.macOS ||
                                        Theme.of(shortcutContext).platform ==
                                            TargetPlatform.iOS;
                                final editorSurface = DaywellAppFlowyNoteEditor(
                                  key: ValueKey<EditorState>(_editorState),
                                  editorState: _editorState,
                                  editable: _isEditingBody,
                                  placeholderText:
                                      'Start writing (English & Amharic / ፊደል)...',
                                  autoFocus:
                                      _isEditingBody && _requestBodyAutoFocus,
                                  focusRequestToken: _bodyFocusRequestNonce,
                                  notes: liveNotesForInternalLinks,
                                  onToggleTodoNode: _handleToggleTodoNode,
                                  onOpenInternalNote: (note) =>
                                      unawaited(_openInternalNote(note)),
                                  onOpenAmbiguousInternalLink:
                                      _openAmbiguousInternalLinkChooser,
                                  onMissingInternalLink:
                                      _handleMissingInternalLink,
                                  onOpenExternalUrl: _handleOpenExternalUrl,
                                  onTapBodyToEdit:
                                      _isEditingBody ? null : _enterBodyEditing,
                                  onEditableSurfaceTapped: _isEditingBody
                                      ? _handleBodySurfaceTapped
                                      : null,
                                  viewportHeight: editorViewportHeight,
                                );
                                return CallbackShortcuts(
                                  bindings: _isEditingBody
                                      ? <ShortcutActivator, VoidCallback>{
                                          const SingleActivator(
                                            LogicalKeyboardKey.escape,
                                          ): _exitBodyEditing,
                                          SingleActivator(
                                            LogicalKeyboardKey.keyS,
                                            control: !isApple,
                                            meta: isApple,
                                            shift: true,
                                          ): () => unawaited(
                                                _applyToolbarFormat(
                                                  NoteToolbarFormatAction
                                                      .strikethrough,
                                                ),
                                              ),
                                          SingleActivator(
                                            LogicalKeyboardKey.keyE,
                                            control: !isApple,
                                            meta: isApple,
                                          ): () => unawaited(
                                                _applyToolbarFormat(
                                                  NoteToolbarFormatAction
                                                      .inlineCode,
                                                ),
                                              ),
                                          SingleActivator(
                                            LogicalKeyboardKey.keyL,
                                            control: !isApple,
                                            meta: isApple,
                                            shift: true,
                                          ): _openInternalLinkPicker,
                                          SingleActivator(
                                            LogicalKeyboardKey.keyK,
                                            control: !isApple,
                                            meta: isApple,
                                            shift: true,
                                          ): _openExternalLinkDialog,
                                        }
                                      : const <ShortcutActivator,
                                          VoidCallback>{},
                                  child: editorSurface,
                                );
                              },
                            ),
                            if (!isNewBlankDraft)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  editorHorizGutter,
                                  SharedDesignTokens.spacingLg,
                                  editorHorizGutter,
                                  0,
                                ),
                                child: _buildBacklinksSection(
                                  backlinks: backlinks,
                                  semantic: semantic,
                                  colorScheme: colorScheme,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                if (_isEditingBody)
                  DaywellNotesFormattingToolbar(
                    snapshot: _toolbarSnapshot,
                    activeChecklist: _activeWriteChecklist,
                    showBottomSafeArea: true,
                    onUndo: _handleUndoAction,
                    onRedo: _handleRedoAction,
                    onApplyFormat: (NoteToolbarFormatAction action) =>
                        unawaited(_applyToolbarFormat(action)),
                    onToggleHeadingLevel: (int level) =>
                        unawaited(_handleToggleHeadingLevel(level)),
                    onConvertToBody: () => unawaited(_handleConvertToBody()),
                    onToggleUnderline: () =>
                        unawaited(_handleToggleUnderline()),
                    onInsertDivider: () => unawaited(_handleInsertDivider()),
                    onInsertTable: () => unawaited(_handleInsertTable()),
                    onIndentList: () => unawaited(_handleIndentList()),
                    onOutdentList: () => unawaited(_handleOutdentList()),
                    onPreviousTableCell: () => unawaited(
                      _handleTableCommand(
                        () => DaywellAppFlowyEditorCommands.navigateTableCell(
                          _editorState,
                          forward: false,
                        ),
                      ),
                    ),
                    onNextTableCell: () => unawaited(
                      _handleTableCommand(
                        () => DaywellAppFlowyEditorCommands.navigateTableCell(
                          _editorState,
                          forward: true,
                        ),
                      ),
                    ),
                    onInsertTableRow: () => unawaited(
                      _handleTableCommand(
                        () => DaywellAppFlowyEditorCommands.insertTableRow(
                          _editorState,
                        ),
                      ),
                    ),
                    onRemoveTableRow: () => unawaited(
                      _handleTableCommand(
                        () => DaywellAppFlowyEditorCommands.removeTableRow(
                          _editorState,
                        ),
                      ),
                    ),
                    onInsertTableColumn: () => unawaited(
                      _handleTableCommand(
                        () => DaywellAppFlowyEditorCommands.insertTableColumn(
                          _editorState,
                        ),
                      ),
                    ),
                    onRemoveTableColumn: () => unawaited(
                      _handleTableCommand(
                        () => DaywellAppFlowyEditorCommands.removeTableColumn(
                          _editorState,
                        ),
                      ),
                    ),
                    onDeleteTable: () => unawaited(
                      _handleTableCommand(
                        () => DaywellAppFlowyEditorCommands.deleteTable(
                          _editorState,
                        ),
                      ),
                    ),
                    onOpenInternalLinkPicker: _openInternalLinkPicker,
                    onSmartInternalLink: _handleSmartInternalLinkAction,
                    onOpenActiveInternalLink: (String title) => unawaited(
                      _handleOpenActiveInternalLinkFromToolbar(title),
                    ),
                    onRemoveInternalLink: () => unawaited(
                      DaywellAppFlowyEditorCommands.removeInternalLink(
                        _editorState,
                      ).then((_) {
                        if (mounted && !_isDisposed) {
                          _syncToolbarSnapshot();
                          _restoreBodyFocusIfEditing();
                        }
                      }),
                    ),
                    onOpenExternalLinkDialog: _openExternalLinkDialog,
                    onToggleActiveChecklist: () =>
                        unawaited(_handleToggleActiveEditorChecklist()),
                  ),
              ],
            ),
          ),
        );

        if (widget.isEmbedded) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: SharedDesignTokens.spacingMd,
                  vertical: SharedDesignTokens.spacingSm,
                ),
                decoration: BoxDecoration(
                  color: semantic.card,
                  border: Border(
                    bottom: BorderSide(color: semantic.divider),
                  ),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: SharedDesignTokens.spacingSm,
                    runSpacing: SharedDesignTokens.spacingXs,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          saveStatusBadge,
                          if (isArchivedNote) ...[
                            const SizedBox(width: SharedDesignTokens.spacingSm),
                            const DaywellStatusBadge(
                              label: 'Archived',
                              tone: DaywellStatusTone.warning,
                              showIcon: false,
                            ),
                          ] else if (_noteId == null) ...[
                            const SizedBox(width: SharedDesignTokens.spacingSm),
                            const DaywellStatusBadge(
                              label: 'Draft',
                              tone: DaywellStatusTone.info,
                              showIcon: false,
                            ),
                          ],
                        ],
                      ),
                      Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: editorActionButtons,
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(child: editorBody),
            ],
          );
        }

        return PopScope<Object?>(
          canPop: _allowDiscardOnNextPop || _hasPopped,
          onPopInvokedWithResult: (bool didPop, Object? _) {
            if (!didPop) {
              unawaited(_handlePopAttempt());
            }
          },
          child: Scaffold(
            appBar: AppBar(
              toolbarHeight: adaptiveToolbarHeight,
              title: saveStatusBadge,
              actions: editorActionButtons,
            ),
            body: editorBody,
          ),
        );
      },
    );
  }

  Widget _buildBacklinksSection({
    required List<NoteBacklinkEntry> backlinks,
    required DaywellSemanticColors semantic,
    required ColorScheme colorScheme,
  }) {
    return Container(
      padding: const EdgeInsets.only(top: SharedDesignTokens.spacingMd),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: semantic.divider)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.call_received_rounded,
                size: 14,
                color: backlinks.isNotEmpty
                    ? colorScheme.primary
                    : semantic.textMuted,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'BACKLINKS (${backlinks.length})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DaywellTypography.caption(
                    color: semantic.textMuted,
                  ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
                ),
              ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          _buildBacklinksListBody(
            backlinks: backlinks,
            semantic: semantic,
            colorScheme: colorScheme,
          ),
        ],
      ),
    );
  }

  Widget _buildBacklinksListBody({
    required List<NoteBacklinkEntry> backlinks,
    required DaywellSemanticColors semantic,
    required ColorScheme colorScheme,
  }) {
    if (backlinks.isEmpty) {
      return Text(
        'No active notes link to this note yet.',
        style: DaywellTypography.fromToken(
          SharedDesignTokens.typeBodyCompact,
          color: semantic.textMuted,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < backlinks.length; i++) ...[
          if (i > 0) const SizedBox(height: SharedDesignTokens.spacingXs),
          Builder(
            builder: (_) {
              final entry = backlinks[i];
              return DaywellCard(
                color: semantic.surfaceSubtle,
                borderColor: semantic.divider,
                borderRadius: SharedDesignTokens.radiusMd,
                padding: EdgeInsets.zero,
                child: InkWell(
                  borderRadius:
                      BorderRadius.circular(SharedDesignTokens.radiusMd),
                  onTap: () => unawaited(_openInternalNote(entry.note)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SharedDesignTokens.spacingCompact,
                      vertical: SharedDesignTokens.spacingSm,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.description_outlined,
                          size: 16,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.linkCount > 1
                                    ? '${entry.note.displayTitle} (${entry.linkCount})'
                                    : entry.note.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DaywellTypography.fromToken(
                                  SharedDesignTokens.typeBodyCompact,
                                  color: semantic.textPrimary,
                                ).copyWith(fontWeight: FontWeight.w600),
                              ),
                              if (entry.snippet.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  entry.snippet,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: DaywellTypography.caption(
                                    color: semantic.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.arrow_outward_rounded,
                          size: 15,
                          color: semantic.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

class _NoteTaskPickerSheet extends StatefulWidget {
  final TasksController tasksController;
  final String? currentTaskId;
  final void Function(TaskEntity task) onSelectTask;

  const _NoteTaskPickerSheet({
    required this.tasksController,
    required this.currentTaskId,
    required this.onSelectTask,
  });

  @override
  State<_NoteTaskPickerSheet> createState() => _NoteTaskPickerSheetState();
}

class _NoteTaskPickerSheetState extends State<_NoteTaskPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final q = _query.trim().toLowerCase();
    final tasks = widget.tasksController.state.tasks.where((t) {
      if (t.id == widget.currentTaskId) return false;
      if (q.isEmpty) return true;
      return t.title.toLowerCase().contains(q) ||
          (t.description?.toLowerCase().contains(q) ?? false);
    }).toList();
    tasks.sort((a, b) {
      if (a.isArchived != b.isArchived) {
        return a.isArchived ? 1 : -1;
      }
      if (a.isCompleted != b.isCompleted) {
        return a.isCompleted ? 1 : -1;
      }
      return b.updatedAt.compareTo(a.updatedAt);
    });

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          top: SharedDesignTokens.spacingMd,
          left: SharedDesignTokens.spacingMd,
          right: SharedDesignTokens.spacingMd,
          bottom: MediaQuery.of(context).viewInsets.bottom +
              SharedDesignTokens.spacingMd,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.65,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Link Note to Task',
                      style: DaywellTypography.fromToken(
                        SharedDesignTokens.typeTitle,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ),
                  DaywellIconButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DaywellSearchField(
                controller: _searchCtrl,
                hintText: 'Search tasks...',
                onChanged: (val) => setState(() => _query = val),
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Expanded(
                child: tasks.isEmpty
                    ? DaywellEmptyState(
                        icon: Icons.check_circle_outline,
                        message: q.isNotEmpty
                            ? 'No tasks match "$q"'
                            : 'No tasks available to link.',
                      )
                    : ListView.separated(
                        itemCount: tasks.length,
                        separatorBuilder: (_, __) => const SizedBox(
                          height: SharedDesignTokens.spacingXs,
                        ),
                        itemBuilder: (_, index) {
                          final task = tasks[index];
                          return DaywellCard(
                            padding: EdgeInsets.zero,
                            child: ListTile(
                              onTap: () {
                                Navigator.pop(context);
                                widget.onSelectTask(task);
                              },
                              leading: Icon(
                                task.isCompleted
                                    ? Icons.check_circle
                                    : Icons.radio_button_unchecked,
                                color: colorScheme.primary,
                              ),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      task.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                              fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  if (task.isArchived) ...[
                                    const SizedBox(
                                      width: SharedDesignTokens.spacingXs,
                                    ),
                                    const DaywellStatusBadge(
                                      label: 'Archived',
                                      tone: DaywellStatusTone.warning,
                                    ),
                                  ],
                                ],
                              ),
                              subtitle: Text(
                                task.description?.trim().isNotEmpty == true
                                    ? task.description!.trim()
                                    : task.status.replaceAll('_', ' '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: semantic.textSecondary),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoteProjectPickerSheet extends StatefulWidget {
  final ProjectsController projectsController;
  final String? currentProjectId;
  final void Function(ProjectEntity project) onSelectProject;
  final VoidCallback? onClearProject;

  const _NoteProjectPickerSheet({
    required this.projectsController,
    required this.currentProjectId,
    required this.onSelectProject,
    this.onClearProject,
  });

  @override
  State<_NoteProjectPickerSheet> createState() =>
      _NoteProjectPickerSheetState();
}

class _NoteProjectPickerSheetState extends State<_NoteProjectPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final q = _query.trim().toLowerCase();
    final projects = widget.projectsController.state.projects.where((p) {
      if (p.id == widget.currentProjectId) return false;
      if (q.isEmpty) return true;
      return p.title.toLowerCase().contains(q) ||
          (p.description?.toLowerCase().contains(q) ?? false);
    }).toList();
    projects.sort((a, b) {
      if (a.isArchived != b.isArchived) {
        return a.isArchived ? 1 : -1;
      }
      return b.updatedAt.compareTo(a.updatedAt);
    });

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          top: SharedDesignTokens.spacingMd,
          left: SharedDesignTokens.spacingMd,
          right: SharedDesignTokens.spacingMd,
          bottom: MediaQuery.of(context).viewInsets.bottom +
              SharedDesignTokens.spacingMd,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.65,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Associate Note with Project',
                      style: DaywellTypography.fromToken(
                        SharedDesignTokens.typeTitle,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ),
                  if (widget.onClearProject != null)
                    DaywellButton(
                      label: 'Remove',
                      variant: DaywellButtonVariant.text,
                      size: DaywellButtonSize.compact,
                      onPressed: () {
                        widget.onClearProject!();
                        Navigator.pop(context);
                      },
                    ),
                  DaywellIconButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DaywellSearchField(
                controller: _searchCtrl,
                hintText: 'Search projects...',
                onChanged: (val) => setState(() => _query = val),
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Expanded(
                child: projects.isEmpty
                    ? DaywellEmptyState(
                        icon: Icons.layers_outlined,
                        message: q.isNotEmpty
                            ? 'No projects match "$q"'
                            : 'No other projects available.',
                      )
                    : ListView.separated(
                        itemCount: projects.length,
                        separatorBuilder: (_, __) => const SizedBox(
                          height: SharedDesignTokens.spacingXs,
                        ),
                        itemBuilder: (_, index) {
                          final project = projects[index];
                          return DaywellCard(
                            padding: EdgeInsets.zero,
                            child: ListTile(
                              onTap: () {
                                widget.onSelectProject(project);
                                Navigator.pop(context);
                              },
                              leading: Icon(
                                Icons.layers_outlined,
                                color: colorScheme.primary,
                              ),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      project.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                              fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  if (project.isArchived) ...[
                                    const SizedBox(
                                      width: SharedDesignTokens.spacingXs,
                                    ),
                                    const DaywellStatusBadge(
                                      label: 'Archived',
                                      tone: DaywellStatusTone.warning,
                                    ),
                                  ],
                                ],
                              ),
                              subtitle: Text(
                                project.description?.trim().isNotEmpty == true
                                    ? project.description!.trim()
                                    : project.status.replaceAll('_', ' '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: semantic.textSecondary),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoteCalendarEventPickerSheet extends StatefulWidget {
  final CalendarController calendarController;
  final String? currentEventId;
  final void Function(CalendarEventEntity event) onSelectEvent;

  const _NoteCalendarEventPickerSheet({
    required this.calendarController,
    required this.currentEventId,
    required this.onSelectEvent,
  });

  @override
  State<_NoteCalendarEventPickerSheet> createState() =>
      _NoteCalendarEventPickerSheetState();
}

class _NoteCalendarEventPickerSheetState
    extends State<_NoteCalendarEventPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final q = _query.trim().toLowerCase();
    final events = widget.calendarController.state.events.where((ev) {
      if (ev.id == widget.currentEventId) return false;
      if (q.isEmpty) return true;
      return ev.title.toLowerCase().contains(q) ||
          ev.dateIso.toLowerCase().contains(q) ||
          ev.category.toLowerCase().contains(q) ||
          (ev.notes?.toLowerCase().contains(q) ?? false);
    }).toList();
    events.sort((a, b) {
      final byDate = b.dateIso.compareTo(a.dateIso);
      if (byDate != 0) return byDate;
      return (b.startTime ?? '').compareTo(a.startTime ?? '');
    });

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          top: SharedDesignTokens.spacingMd,
          left: SharedDesignTokens.spacingMd,
          right: SharedDesignTokens.spacingMd,
          bottom: MediaQuery.of(context).viewInsets.bottom +
              SharedDesignTokens.spacingMd,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.65,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Link Note to Calendar Event',
                      style: DaywellTypography.fromToken(
                        SharedDesignTokens.typeTitle,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ),
                  DaywellIconButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DaywellSearchField(
                controller: _searchCtrl,
                hintText: 'Search calendar events...',
                onChanged: (val) => setState(() => _query = val),
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Expanded(
                child: events.isEmpty
                    ? DaywellEmptyState(
                        icon: Icons.event_note_outlined,
                        message: q.isNotEmpty
                            ? 'No calendar events match "$q"'
                            : 'No calendar events available to link.',
                      )
                    : ListView.separated(
                        itemCount: events.length,
                        separatorBuilder: (_, __) => const SizedBox(
                          height: SharedDesignTokens.spacingXs,
                        ),
                        itemBuilder: (_, index) {
                          final ev = events[index];
                          final ethDate = ev.ethiopianStartDate;
                          final ethLabel = SharedDateFormatter.formatEthiopian(
                            ethDate,
                            useAmharic: false,
                            includeEra: false,
                          );
                          final timeLabel =
                              ev.isAllDay ? 'All Day' : (ev.startTime ?? '');
                          final subtitleParts = <String>[
                            '${ev.dateIso} ($ethLabel)',
                            if (timeLabel.isNotEmpty) timeLabel,
                            ev.category,
                          ];
                          return DaywellCard(
                            padding: EdgeInsets.zero,
                            child: ListTile(
                              onTap: () {
                                Navigator.pop(context);
                                widget.onSelectEvent(ev);
                              },
                              leading: Icon(
                                Icons.event_note_outlined,
                                color: semantic.transfer,
                              ),
                              title: Text(
                                ev.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                subtitleParts.join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: semantic.textSecondary),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoteAddTagDialog extends StatefulWidget {
  final List<String> existingSuggestions;
  final ValueChanged<String> onSubmit;

  const _NoteAddTagDialog({
    required this.existingSuggestions,
    required this.onSubmit,
  });

  @override
  State<_NoteAddTagDialog> createState() => _NoteAddTagDialogState();
}

class _NoteAddTagDialogState extends State<_NoteAddTagDialog> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    return AlertDialog(
      title: const Text('Add Tag'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DaywellTextField(
              controller: _ctrl,
              label: 'Tag name',
              hintText: 'e.g. architecture',
              autofocus: true,
            ),
            if (widget.existingSuggestions.isNotEmpty) ...[
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              Text(
                'Existing tags',
                style: DaywellTypography.caption(
                  color: semantic.textMuted,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Wrap(
                spacing: SharedDesignTokens.spacingXs,
                runSpacing: SharedDesignTokens.spacingXs,
                children: [
                  for (final suggestion in widget.existingSuggestions)
                    ActionChip(
                      label: Text(
                        '#$suggestion',
                        style: DaywellTypography.caption(
                          color: semantic.onTransferContainer,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                      backgroundColor: semantic.transferContainer,
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onSubmit(suggestion);
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        DaywellButton(
          label: 'Cancel',
          variant: DaywellButtonVariant.text,
          size: DaywellButtonSize.compact,
          onPressed: () => Navigator.pop(context),
        ),
        DaywellButton(
          label: 'Add',
          variant: DaywellButtonVariant.primary,
          size: DaywellButtonSize.compact,
          onPressed: () {
            final candidate = _ctrl.text;
            Navigator.pop(context);
            widget.onSubmit(candidate);
          },
        ),
      ],
    );
  }
}

class _NoteInternalLinkPickerSheet extends StatefulWidget {
  final List<NoteEntity> notes;
  final void Function(NoteEntity note) onSelectNote;

  const _NoteInternalLinkPickerSheet({
    required this.notes,
    required this.onSelectNote,
  });

  @override
  State<_NoteInternalLinkPickerSheet> createState() =>
      _NoteInternalLinkPickerSheetState();
}

class _NoteInternalLinkPickerSheetState
    extends State<_NoteInternalLinkPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final q = _query.trim().toLowerCase();
    final filtered = widget.notes.where((NoteEntity note) {
      if (q.isEmpty) return true;
      final plain = NoteDocumentCodec.toPlainText(note.content)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .toLowerCase();
      return note.displayTitle.toLowerCase().contains(q) || plain.contains(q);
    }).toList();
    filtered.sort((NoteEntity a, NoteEntity b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      return b.updatedAt.compareTo(a.updatedAt);
    });

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          top: SharedDesignTokens.spacingMd,
          left: SharedDesignTokens.spacingMd,
          right: SharedDesignTokens.spacingMd,
          bottom: MediaQuery.of(context).viewInsets.bottom +
              SharedDesignTokens.spacingMd,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.65,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Link Existing Note',
                      style: DaywellTypography.fromToken(
                        SharedDesignTokens.typeTitle,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ),
                  DaywellIconButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DaywellSearchField(
                controller: _searchCtrl,
                hintText: 'Search active notes...',
                onChanged: (val) => setState(() => _query = val),
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Expanded(
                child: filtered.isEmpty
                    ? DaywellEmptyState(
                        icon: Icons.description_outlined,
                        message: q.isNotEmpty
                            ? 'No active notes match "$q"'
                            : 'No other active notes available to link.',
                      )
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(
                          height: SharedDesignTokens.spacingXs,
                        ),
                        itemBuilder: (_, index) {
                          final note = filtered[index];
                          final snippet = NoteDomainHelpers.buildContentPreview(
                            note.content,
                          );
                          return DaywellCard(
                            padding: EdgeInsets.zero,
                            child: ListTile(
                              onTap: () {
                                Navigator.pop(context);
                                widget.onSelectNote(note);
                              },
                              leading: Icon(
                                Icons.description_outlined,
                                color: colorScheme.primary,
                              ),
                              title: Text(
                                note.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                snippet.isNotEmpty
                                    ? '${_formatFolderLabel(note.category)} · $snippet'
                                    : _formatFolderLabel(note.category),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: semantic.textSecondary),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoteExternalLinkDialog extends StatefulWidget {
  final String? initialUrl;
  final String? initialLabel;
  final void Function(String url, String label) onSubmit;
  final VoidCallback? onRemove;

  const _NoteExternalLinkDialog({
    this.initialUrl,
    this.initialLabel,
    required this.onSubmit,
    this.onRemove,
  });

  @override
  State<_NoteExternalLinkDialog> createState() =>
      _NoteExternalLinkDialogState();
}

class _NoteExternalLinkDialogState extends State<_NoteExternalLinkDialog> {
  late final TextEditingController _urlCtrl;
  late final TextEditingController _labelCtrl;
  String? _urlError;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: widget.initialUrl ?? '');
    _labelCtrl = TextEditingController(text: widget.initialLabel ?? '');
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _labelCtrl.dispose();
    super.dispose();
  }

  void _handleSave() {
    final safeUrl = NoteDocumentCodec.sanitizeUrl(_urlCtrl.text);
    if (safeUrl == null) {
      setState(() {
        _urlError = 'Enter a valid http://, https://, or mailto: URL.';
      });
      return;
    }
    final label = _labelCtrl.text.trim();
    Navigator.pop(context);
    widget.onSubmit(safeUrl, label);
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final isEditing = widget.initialUrl != null;
    return AlertDialog(
      title: Text(isEditing ? 'Edit External Link' : 'Insert External Link'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DaywellTextField(
              controller: _labelCtrl,
              label: 'Link text (optional)',
              hintText: 'e.g. Documentation',
            ),
            const SizedBox(height: SharedDesignTokens.spacingCompact),
            DaywellTextField(
              controller: _urlCtrl,
              label: 'URL',
              hintText: 'https://example.com',
              autofocus: true,
              errorText: _urlError,
              onChanged: (_) {
                if (_urlError != null) {
                  setState(() => _urlError = null);
                }
              },
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(
              'Only http://, https://, and mailto: links are permitted.',
              style: DaywellTypography.caption(color: semantic.textMuted),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.onRemove != null)
          DaywellButton(
            label: 'Remove link',
            variant: DaywellButtonVariant.text,
            size: DaywellButtonSize.compact,
            onPressed: () {
              Navigator.pop(context);
              widget.onRemove!();
            },
          ),
        DaywellButton(
          label: 'Cancel',
          variant: DaywellButtonVariant.text,
          size: DaywellButtonSize.compact,
          onPressed: () => Navigator.pop(context),
        ),
        DaywellButton(
          label: isEditing ? 'Update' : 'Insert',
          variant: DaywellButtonVariant.primary,
          size: DaywellButtonSize.compact,
          onPressed: _handleSave,
        ),
      ],
    );
  }
}
