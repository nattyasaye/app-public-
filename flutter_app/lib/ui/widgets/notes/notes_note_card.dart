import 'package:flutter/material.dart';

import '../../../application/calendar/calendar_controller.dart';
import '../../../application/notes/notes_controller.dart';
import '../../../application/projects/projects_controller.dart';
import '../../../application/tasks/tasks_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/notes/calendar_notes_helpers.dart';
import '../../../domain/notes/note_helpers.dart';
import '../../../domain/notes/note_models.dart';
import '../../../domain/notes/project_notes_helpers.dart';
import '../../../domain/notes/task_notes_helpers.dart';
import '../shared_ui_widgets.dart';

abstract final class NotesNoteCardKeys {
  static const Key noteCardMoveToFolderActionKey =
      ValueKey<String>('notes_card_action_move_folder');

  static Key noteCardActionsKey(String noteId) =>
      ValueKey<String>('notes_card_actions_$noteId');
}

class NotesNoteCard extends StatelessWidget {
  final NoteEntity note;
  final NotesController controller;
  final TasksController? tasksController;
  final ProjectsController? projectsController;
  final CalendarController? calendarController;
  final bool isGridView;
  final bool isSelected;
  final VoidCallback onTap;
  final ValueChanged<String> onMenuAction;
  final void Function(String taskId)? onOpenTask;
  final void Function(CalendarEventEntity event)? onOpenCalendarEvent;

  const NotesNoteCard({
    super.key,
    required this.note,
    required this.controller,
    this.tasksController,
    this.projectsController,
    this.calendarController,
    required this.isGridView,
    this.isSelected = false,
    required this.onTap,
    required this.onMenuAction,
    this.onOpenTask,
    this.onOpenCalendarEvent,
  });

  @override
  Widget build(BuildContext context) {
    final linkedTask = tasksController != null
        ? TaskNotesHelper.findLinkedTask(note, tasksController!.state.tasks)
        : null;
    final linkedEvent = calendarController != null
        ? CalendarNotesHelper.findLinkedEvent(
            note,
            calendarController!.state.events,
          )
        : null;
    final hasProjectRef =
        ProjectNotesHelper.normalizeProjectId(note.projectId) != null;
    final linkedProject = hasProjectRef && projectsController != null
        ? ProjectNotesHelper.findLinkedProject(
            note,
            projectsController!.state.projects,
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
      onTap: onTap,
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
                  key: NotesNoteCardKeys.noteCardActionsKey(note.id),
                  tooltip: 'Note actions',
                  onSelected: onMenuAction,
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
                        key: NotesNoteCardKeys.noteCardMoveToFolderActionKey,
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
                      return NoteDomainHelpers.formatFolderLabel(note.category);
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
                          onTap: linkedTask != null && onOpenTask != null
                              ? () => onOpenTask!(linkedTask.id)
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
                          onTap:
                              linkedEvent != null && onOpenCalendarEvent != null
                                  ? () => onOpenCalendarEvent!(linkedEvent)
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
