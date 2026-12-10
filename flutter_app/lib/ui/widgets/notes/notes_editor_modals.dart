import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/calendar/calendar_controller.dart';
import '../../../application/projects/projects_controller.dart';
import '../../../application/tasks/tasks_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/notes/note_document_codec.dart';
import '../../../domain/notes/note_helpers.dart';
import '../../../domain/notes/note_models.dart';
import '../../../domain/tasks/task_models.dart';
import '../shared_ui_widgets.dart';

void showAmbiguousInternalLinkChooserDialog(
  BuildContext context, {
  required String targetTitle,
  required List<NoteEntity> activeMatches,
  required ValueChanged<NoteEntity> onSelectNote,
}) {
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
                            ? '${NoteDomainHelpers.formatFolderLabel(match.category)} · $dateLabel · $snippet'
                            : '${NoteDomainHelpers.formatFolderLabel(match.category)} · $dateLabel',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DaywellTypography.caption(
                          color: semantic.textSecondary,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        onSelectNote(match);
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

class NoteTaskPickerSheet extends StatefulWidget {
  final TasksController tasksController;
  final String? currentTaskId;
  final void Function(TaskEntity task) onSelectTask;

  const NoteTaskPickerSheet({
    super.key,
    required this.tasksController,
    required this.currentTaskId,
    required this.onSelectTask,
  });

  @override
  State<NoteTaskPickerSheet> createState() => _NoteTaskPickerSheetState();
}

class _NoteTaskPickerSheetState extends State<NoteTaskPickerSheet> {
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

class NoteProjectPickerSheet extends StatefulWidget {
  final ProjectsController projectsController;
  final String? currentProjectId;
  final void Function(ProjectEntity project) onSelectProject;
  final VoidCallback? onClearProject;

  const NoteProjectPickerSheet({
    super.key,
    required this.projectsController,
    required this.currentProjectId,
    required this.onSelectProject,
    this.onClearProject,
  });

  @override
  State<NoteProjectPickerSheet> createState() => _NoteProjectPickerSheetState();
}

class _NoteProjectPickerSheetState extends State<NoteProjectPickerSheet> {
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

class NoteCalendarEventPickerSheet extends StatefulWidget {
  final CalendarController calendarController;
  final String? currentEventId;
  final void Function(CalendarEventEntity event) onSelectEvent;

  const NoteCalendarEventPickerSheet({
    super.key,
    required this.calendarController,
    required this.currentEventId,
    required this.onSelectEvent,
  });

  @override
  State<NoteCalendarEventPickerSheet> createState() =>
      _NoteCalendarEventPickerSheetState();
}

class _NoteCalendarEventPickerSheetState
    extends State<NoteCalendarEventPickerSheet> {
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

class NoteAddTagDialog extends StatefulWidget {
  final List<String> existingSuggestions;
  final ValueChanged<String> onSubmit;

  const NoteAddTagDialog({
    super.key,
    required this.existingSuggestions,
    required this.onSubmit,
  });

  @override
  State<NoteAddTagDialog> createState() => _NoteAddTagDialogState();
}

class _NoteAddTagDialogState extends State<NoteAddTagDialog> {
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

class NoteInternalLinkPickerSheet extends StatefulWidget {
  final List<NoteEntity> notes;
  final void Function(NoteEntity note) onSelectNote;

  const NoteInternalLinkPickerSheet({
    super.key,
    required this.notes,
    required this.onSelectNote,
  });

  @override
  State<NoteInternalLinkPickerSheet> createState() =>
      _NoteInternalLinkPickerSheetState();
}

class _NoteInternalLinkPickerSheetState
    extends State<NoteInternalLinkPickerSheet> {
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
                                    ? '${NoteDomainHelpers.formatFolderLabel(note.category)} · $snippet'
                                    : NoteDomainHelpers.formatFolderLabel(
                                        note.category,
                                      ),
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

class NoteExternalLinkDialog extends StatefulWidget {
  final String? initialUrl;
  final String? initialLabel;
  final void Function(String url, String label) onSubmit;
  final VoidCallback? onRemove;

  const NoteExternalLinkDialog({
    super.key,
    this.initialUrl,
    this.initialLabel,
    required this.onSubmit,
    this.onRemove,
  });

  @override
  State<NoteExternalLinkDialog> createState() => _NoteExternalLinkDialogState();
}

class _NoteExternalLinkDialogState extends State<NoteExternalLinkDialog> {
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
