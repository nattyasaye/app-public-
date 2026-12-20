import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/calendar/calendar_controller.dart';
import '../../../application/notes/notes_controller.dart';
import '../../../application/tasks/tasks_controller.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/notes/calendar_notes_helpers.dart';
import '../../../domain/notes/note_helpers.dart';
import '../../../domain/notes/note_models.dart';
import '../shared_ui_widgets.dart';
import 'calendar_style_helpers.dart';

/// Linked Notes management section rendered inside the Calendar Edit Event
/// sheet, preserving create, link existing, open (with unsaved-changes guard),
/// and unlink + Undo behavior.
class CalendarEventLinkedNotesSection extends StatelessWidget {
  final BuildContext hostContext;
  final BuildContext sheetNavigatorContext;
  final CalendarEventEntity event;
  final CalendarController calendarController;
  final NotesController notesController;
  final TasksController? tasksController;
  final void Function(String noteId)? onOpenNote;
  final Future<bool> Function() onConfirmBeforeNavigate;

  const CalendarEventLinkedNotesSection({
    super.key,
    required this.hostContext,
    required this.sheetNavigatorContext,
    required this.event,
    required this.calendarController,
    required this.notesController,
    this.tasksController,
    this.onOpenNote,
    required this.onConfirmBeforeNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: notesController,
      builder: (listenableContext, _) {
        final linkedNotes = CalendarNotesHelper.getNotesForEvent(
          notesController.state.notes,
          event.id,
          includeArchived: true,
          includeTrashed: false,
        );

        Future<void> handleOpenLinkedNote(String noteId) async {
          if (onOpenNote == null) return;
          final approved = await onConfirmBeforeNavigate();
          if (!approved || !sheetNavigatorContext.mounted) return;
          Navigator.pop(sheetNavigatorContext);
          onOpenNote!(noteId);
        }

        Future<void> handleCreateNote() async {
          if (onOpenNote != null) {
            final approved = await onConfirmBeforeNavigate();
            if (!approved || !sheetNavigatorContext.mounted) return;
          }
          final created = await notesController.createNote(
            title: CalendarNotesHelper.buildDefaultEventNoteTitle(event),
            content: '',
            linkedModule: NoteEntity.calendarLinkModule,
            linkedId: event.id,
          );
          if (!sheetNavigatorContext.mounted) return;
          if (onOpenNote != null) {
            Navigator.pop(sheetNavigatorContext);
            onOpenNote!(created.id);
          } else {
            ScaffoldMessenger.of(sheetNavigatorContext).clearSnackBars();
            ScaffoldMessenger.of(sheetNavigatorContext).showSnackBar(
              SnackBar(
                content: Text('Created linked note "${created.displayTitle}"'),
              ),
            );
          }
        }

        void handleOpenLinkPicker() {
          unawaited(
            showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(SharedDesignTokens.radiusSheet),
                ),
              ),
              builder: (_) => LinkExistingEventNoteSheet(
                notesController: notesController,
                calendarController: calendarController,
                tasksController: tasksController,
                event: event,
              ),
            ),
          );
        }

        Future<void> handleUnlinkNote(NoteEntity note) async {
          final res = await notesController.unlinkNote(note.id);
          if (!hostContext.mounted || res == null) return;
          ScaffoldMessenger.of(hostContext).clearSnackBars();
          ScaffoldMessenger.of(hostContext).showSnackBar(
            SnackBar(
              content: Text('Unlinked "${note.displayTitle}" from event'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () {
                  unawaited(() async {
                    final targetExists = calendarController.state.events
                        .any((e) => e.id == event.id);
                    if (!targetExists) {
                      if (hostContext.mounted) {
                        ScaffoldMessenger.of(hostContext).clearSnackBars();
                        ScaffoldMessenger.of(hostContext).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Could not undo: event is no longer available.',
                            ),
                          ),
                        );
                      }
                      return;
                    }
                    final restored = await notesController.linkNoteToEntity(
                      note.id,
                      module: NoteEntity.calendarLinkModule,
                      entityId: event.id,
                      allowReassign: false,
                    );
                    if (restored == null && hostContext.mounted) {
                      ScaffoldMessenger.of(hostContext).clearSnackBars();
                      ScaffoldMessenger.of(hostContext).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Could not undo: note relationship changed.',
                          ),
                        ),
                      );
                    }
                  }());
                },
              ),
              duration: const Duration(seconds: 4),
            ),
          );
        }

        return DaywellCard(
          color: semantic.surfaceSubtle,
          padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.note_alt_outlined,
                    size: DaywellIconSize.sm,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Expanded(
                    child: Text(
                      'LINKED NOTES (${linkedNotes.length})',
                      style: DaywellTypography.caption(
                        color: semantic.textMuted,
                      ).copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Wrap(
                spacing: SharedDesignTokens.spacingSm,
                runSpacing: SharedDesignTokens.spacingXs,
                children: [
                  DaywellButton(
                    label: 'Link Existing',
                    variant: DaywellButtonVariant.outlined,
                    size: DaywellButtonSize.compact,
                    leadingIcon: Icons.add_link,
                    onPressed: handleOpenLinkPicker,
                  ),
                  DaywellButton(
                    label: 'New Note',
                    variant: DaywellButtonVariant.secondary,
                    size: DaywellButtonSize.compact,
                    leadingIcon: Icons.note_add_outlined,
                    onPressed: () => unawaited(handleCreateNote()),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              if (linkedNotes.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
                  decoration: BoxDecoration(
                    color: semantic.card,
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                    border: Border.all(color: semantic.border),
                  ),
                  child: Text(
                    'No notes linked to this event yet. Create a new note or link an existing note for prep and follow-ups.',
                    style: textTheme.bodySmall?.copyWith(
                      color: semantic.textSecondary,
                    ),
                  ),
                )
              else
                Column(
                  children: [
                    for (var i = 0; i < linkedNotes.length; i++) ...[
                      if (i > 0)
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                      Builder(
                        builder: (_) {
                          final note = linkedNotes[i];
                          final preview =
                              CalendarNotesHelper.buildContentPreview(
                            note.content,
                          );
                          return DaywellCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: SharedDesignTokens.spacingSm,
                              vertical: SharedDesignTokens.spacingXs,
                            ),
                            onTap: onOpenNote != null
                                ? () => unawaited(handleOpenLinkedNote(note.id))
                                : null,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: SharedDesignTokens.spacingXs,
                                        runSpacing: 2,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            note.displayTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style:
                                                textTheme.bodyMedium?.copyWith(
                                              color: semantic.textPrimary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          DaywellStatusBadge(
                                            label: NoteDomainHelpers
                                                .formatFolderLabel(
                                              note.category,
                                            ),
                                            tone: DaywellStatusTone.info,
                                            showIcon: false,
                                          ),
                                          if (note.isArchived)
                                            const DaywellStatusBadge(
                                              label: 'Archived',
                                              tone: DaywellStatusTone.warning,
                                              showIcon: false,
                                            ),
                                        ],
                                      ),
                                      if (preview.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          preview,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.bodySmall?.copyWith(
                                            color: semantic.textSecondary,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 2),
                                      Text(
                                        'Updated ${formatCalendarNoteDate(note.updatedAt)}',
                                        style: textTheme.labelSmall?.copyWith(
                                          color: semantic.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (onOpenNote != null)
                                  DaywellIconButton(
                                    icon: Icons.open_in_new,
                                    iconSize: DaywellIconSize.sm,
                                    tooltip: 'Open ${note.displayTitle}',
                                    onPressed: () => unawaited(
                                      handleOpenLinkedNote(note.id),
                                    ),
                                  ),
                                DaywellIconButton(
                                  icon: Icons.link_off_outlined,
                                  iconSize: DaywellIconSize.sm,
                                  tooltip: 'Unlink ${note.displayTitle}',
                                  onPressed: () =>
                                      unawaited(handleUnlinkNote(note)),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Modal bottom sheet allowing the user to search and link an existing Note to
/// a Calendar event, confirming before replacing an existing primary link.
class LinkExistingEventNoteSheet extends StatefulWidget {
  final NotesController notesController;
  final CalendarController? calendarController;
  final TasksController? tasksController;
  final CalendarEventEntity event;

  const LinkExistingEventNoteSheet({
    super.key,
    required this.notesController,
    this.calendarController,
    this.tasksController,
    required this.event,
  });

  @override
  State<LinkExistingEventNoteSheet> createState() =>
      _LinkExistingEventNoteSheetState();
}

class _LinkExistingEventNoteSheetState
    extends State<LinkExistingEventNoteSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _describeExistingTarget(CalendarNoteLinkCandidate candidate) {
    if (candidate.linkedTaskId != null) {
      final linkedTask = widget.tasksController?.state.findTaskById(
        candidate.linkedTaskId!,
      );
      final taskTitle = linkedTask?.title.trim();
      if (taskTitle != null && taskTitle.isNotEmpty) {
        return 'task "$taskTitle"';
      }
      return 'an unavailable task';
    }
    if (candidate.linkedEventId != null) {
      final events = widget.calendarController?.state.events ??
          const <CalendarEventEntity>[];
      for (final ev in events) {
        if (ev.id == candidate.linkedEventId && ev.title.trim().isNotEmpty) {
          return 'Calendar event "${ev.title.trim()}"';
        }
      }
      return 'an unavailable Calendar event';
    }
    return candidate.note.linkedModule ?? 'another item';
  }

  Future<void> _handleSelectCandidate(
    BuildContext context,
    CalendarNoteLinkCandidate candidate,
  ) async {
    if (candidate.hasExistingPrimaryLink) {
      final existingTarget = _describeExistingTarget(candidate);
      final confirmed = await DaywellConfirmationDialog.show(
        context,
        title: 'Replace existing link?',
        message:
            '"${candidate.note.displayTitle}" is currently linked to $existingTarget. Replace that link with "${widget.event.title}"?',
        confirmLabel: 'Replace link',
        cancelLabel: 'Cancel',
        icon: Icons.swap_horiz,
      );
      if (!confirmed || !context.mounted) return;
    }

    await widget.notesController.linkNoteToEntity(
      candidate.note.id,
      module: NoteEntity.calendarLinkModule,
      entityId: widget.event.id,
      allowReassign: candidate.hasExistingPrimaryLink,
    );
    if (!context.mounted) return;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final candidates = CalendarNotesHelper.getAvailableNotesForEventLink(
      widget.notesController.state.notes,
      widget.event.id,
      query: _query,
    );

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
                hintText: 'Search notes to link...',
                onChanged: (val) => setState(() => _query = val),
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Expanded(
                child: candidates.isEmpty
                    ? DaywellEmptyState(
                        icon: Icons.note_alt_outlined,
                        message: _query.trim().isNotEmpty
                            ? 'No matching notes available to link.'
                            : 'No other notes available to link.',
                      )
                    : ListView.separated(
                        itemCount: candidates.length,
                        separatorBuilder: (_, __) => const SizedBox(
                          height: SharedDesignTokens.spacingXs,
                        ),
                        itemBuilder: (_, index) {
                          final candidate = candidates[index];
                          final note = candidate.note;
                          final preview =
                              CalendarNotesHelper.buildContentPreview(
                            note.content,
                            maxLength: 90,
                          );
                          final linkWarning = candidate.hasExistingPrimaryLink
                              ? 'Currently linked to ${_describeExistingTarget(candidate)}'
                              : null;

                          return DaywellCard(
                            padding: EdgeInsets.zero,
                            child: ListTile(
                              onTap: () => unawaited(
                                _handleSelectCandidate(context, candidate),
                              ),
                              leading: Icon(
                                Icons.description_outlined,
                                color: candidate.hasExistingPrimaryLink
                                    ? semantic.warning
                                    : colorScheme.primary,
                              ),
                              title: Wrap(
                                spacing: SharedDesignTokens.spacingXs,
                                runSpacing: 2,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    note.displayTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  DaywellStatusBadge(
                                    label: NoteDomainHelpers.formatFolderLabel(
                                      note.category,
                                    ),
                                    tone: DaywellStatusTone.info,
                                    showIcon: false,
                                  ),
                                  if (note.isArchived)
                                    const DaywellStatusBadge(
                                      label: 'Archived',
                                      tone: DaywellStatusTone.warning,
                                      showIcon: false,
                                    ),
                                ],
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (preview.isNotEmpty)
                                    Text(
                                      preview,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: semantic.textSecondary,
                                          ),
                                    ),
                                  if (linkWarning != null)
                                    Text(
                                      linkWarning,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(color: semantic.warning),
                                    ),
                                ],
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
