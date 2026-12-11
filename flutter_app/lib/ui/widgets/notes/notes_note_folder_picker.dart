import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/notes/notes_controller.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_folder_models.dart';
import '../../../domain/notes/note_folder_tree.dart';
import '../../../domain/notes/note_helpers.dart';
import '../../../domain/notes/note_models.dart';
import '../shared_ui_widgets.dart';
import 'notes_folder_dialogs.dart';

abstract final class NotesNoteFolderPickerKeys {
  static const Key folderBreadcrumbsBarKey =
      ValueKey<String>('notes_folder_breadcrumbs_bar');
  static const Key folderBreadcrumbRootKey =
      ValueKey<String>('notes_folder_breadcrumb_all');
  static const Key noteMoveDialogKey =
      ValueKey<String>('notes_move_note_dialog');
  static const Key noteMoveSheetKey = ValueKey<String>('notes_move_note_sheet');
  static const Key noteMoveSubmitKey =
      ValueKey<String>('notes_move_note_submit');
  static const Key noteMoveCancelKey =
      ValueKey<String>('notes_move_note_cancel');

  static Key noteMoveOptionKey(String folderId) =>
      ValueKey<String>('notes_move_note_opt_$folderId');

  static Key folderBreadcrumbItemKey(String folderId) =>
      ValueKey<String>('notes_folder_breadcrumb_$folderId');
}

class NotesFolderBreadcrumbBar extends StatefulWidget {
  final List<NoteFolderEntity> breadcrumbs;
  final bool isCompact;
  final VoidCallback onSelectAllNotes;
  final ValueChanged<String> onSelectFolder;

  const NotesFolderBreadcrumbBar({
    super.key,
    required this.breadcrumbs,
    required this.isCompact,
    required this.onSelectAllNotes,
    required this.onSelectFolder,
  });

  @override
  State<NotesFolderBreadcrumbBar> createState() =>
      _NotesFolderBreadcrumbBarState();
}

class _NotesFolderBreadcrumbBarState extends State<NotesFolderBreadcrumbBar> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scheduleScrollToCurrent();
  }

  @override
  void didUpdateWidget(covariant NotesFolderBreadcrumbBar oldWidget) {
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

    return Semantics(
      key: NotesNoteFolderPickerKeys.folderBreadcrumbsBarKey,
      container: true,
      explicitChildNodes: true,
      label: 'Folder path: $fullPathText',
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          SharedDesignTokens.spacingMd,
          widget.isCompact ? SharedDesignTokens.spacingXs : 2.0,
          SharedDesignTokens.spacingMd,
          0,
        ),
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
                    key: NotesNoteFolderPickerKeys.folderBreadcrumbRootKey,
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
            key: NotesNoteFolderPickerKeys.folderBreadcrumbItemKey(folder.id),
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
          key: NotesNoteFolderPickerKeys.folderBreadcrumbItemKey(folder.id),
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

Future<NoteEntity?> showNoteMoveToFolderPicker(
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
      builder: (_) => NoteMoveToFolderPicker<NoteEntity>(
        controller: controller,
        note: note,
        isBottomSheet: true,
      ),
    );
  }
  return showDialog<NoteEntity>(
    context: context,
    builder: (_) => NoteMoveToFolderPicker<NoteEntity>(
      controller: controller,
      note: note,
      isBottomSheet: false,
    ),
  );
}

Future<String?> showNoteDraftFolderPicker(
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
      builder: (_) => NoteMoveToFolderPicker<String>(
        controller: controller,
        initialFolderId: initialFolderId,
        draftTitle: draftTitle,
        isBottomSheet: true,
      ),
    );
  }
  return showDialog<String>(
    context: context,
    builder: (_) => NoteMoveToFolderPicker<String>(
      controller: controller,
      initialFolderId: initialFolderId,
      draftTitle: draftTitle,
      isBottomSheet: false,
    ),
  );
}

class NoteMoveToFolderPicker<T> extends StatefulWidget {
  final NotesController controller;
  final NoteEntity? note;
  final String? initialFolderId;
  final String? draftTitle;
  final bool isBottomSheet;

  const NoteMoveToFolderPicker({
    super.key,
    required this.controller,
    this.note,
    this.initialFolderId,
    this.draftTitle,
    required this.isBottomSheet,
  });

  bool get isDraft => note == null;

  @override
  State<NoteMoveToFolderPicker<T>> createState() =>
      _NoteMoveToFolderPickerState<T>();
}

class _NoteMoveToFolderPickerState<T> extends State<NoteMoveToFolderPicker<T>> {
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
      notesFolderDestinationIcon(folder);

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
                  return NotesMoveDestinationOptionTile(
                    itemKey: NotesNoteFolderPickerKeys.noteMoveOptionKey(
                        entry.folder.id),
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
              key: NotesNoteFolderPickerKeys.noteMoveSheetKey,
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
                            key: NotesNoteFolderPickerKeys.noteMoveCancelKey,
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
                            key: NotesNoteFolderPickerKeys.noteMoveSubmitKey,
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
          key: NotesNoteFolderPickerKeys.noteMoveDialogKey,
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
              key: NotesNoteFolderPickerKeys.noteMoveCancelKey,
              label: 'Cancel',
              variant: DaywellButtonVariant.text,
              size: DaywellButtonSize.compact,
              onPressed:
                  _isSubmitting ? null : () => Navigator.of(context).pop(),
            ),
            DaywellButton(
              key: NotesNoteFolderPickerKeys.noteMoveSubmitKey,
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

void showLegacyNoteMoveFolderDialog(
  BuildContext context, {
  required NotesController controller,
  required NoteEntity note,
  required Future<bool> Function() onFlushIfSelected,
  required Future<String?> Function() onCreateFolder,
  required bool Function() isContextMounted,
}) {
  const defaultOrder = ['reflection', 'reference', 'learning', 'general'];
  final extra = controller.state.availableCategories
      .where((c) => !defaultOrder.contains(c))
      .toList()
    ..sort();
  final folders = <String>[
    ...defaultOrder,
    ...extra,
    if (!defaultOrder.contains(note.category) && !extra.contains(note.category))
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
                        NoteDomainHelpers.formatFolderLabel(folder),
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
                        final messenger = ScaffoldMessenger.of(context);
                        Navigator.pop(ctx);
                        unawaited(() async {
                          final ok = await onFlushIfSelected();
                          if (!ok || !isContextMounted()) return;
                          final res = await controller.moveNoteToFolder(
                            note.id,
                            folder,
                          );
                          if (!isContextMounted()) return;
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                res.saved
                                    ? 'Moved to "${NoteDomainHelpers.formatFolderLabel(folder)}"'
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
                      final messenger = ScaffoldMessenger.of(context);
                      Navigator.pop(ctx);
                      unawaited(() async {
                        final ok = await onFlushIfSelected();
                        if (!ok || !isContextMounted()) return;
                        final created = await onCreateFolder();
                        if (created == null || !isContextMounted()) return;
                        final res = await controller.moveNoteToFolder(
                          note.id,
                          created,
                        );
                        if (!isContextMounted()) return;
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              res.saved
                                  ? 'Moved to "${NoteDomainHelpers.formatFolderLabel(created)}"'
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
