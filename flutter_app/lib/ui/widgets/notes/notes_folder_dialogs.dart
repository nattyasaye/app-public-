import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/notes/notes_controller.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_folder_models.dart';
import '../../../domain/notes/note_folder_tree.dart';
import '../../../domain/notes/note_helpers.dart';
import '../shared_ui_widgets.dart';
import 'notes_workspace_nav_panel.dart';

Future<String?> showNotesFolderNameDialog(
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
      text: _isRename
          ? NoteDomainHelpers.formatFolderLabel(widget.oldName!)
          : '',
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

Future<NoteFolderEntity?> showNestedFolderCreationDialog(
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

Future<NoteFolderEntity?> showNestedFolderRenameDialog(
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

Future<NoteFolderEntity?> showNestedFolderMoveDialog(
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
                    NotesMoveDestinationOptionTile(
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
                      NotesMoveDestinationOptionTile(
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

IconData notesFolderDestinationIcon(NoteFolderEntity folder) {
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

class NotesMoveDestinationOptionTile extends StatelessWidget {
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

  const NotesMoveDestinationOptionTile({
    super.key,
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
