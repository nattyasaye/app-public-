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
import '../shell/daywell_shell_routes.dart';
import '../widgets/shared_ui_widgets.dart';

typedef _NoteDraftSnapshot = ({
  int revision,
  String title,
  String content,
  String category,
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

class NotesView extends StatefulWidget {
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
  bool _showSecondaryFilters = false;
  int _editorSessionToken = 0;
  int _selectionSwitchSeq = 0;
  Future<void> _selectionOperationQueue = Future<void>.value();
  bool _isWideLayout = false;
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
        widget.effectiveController.setSectionFilter(previousSection);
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

  Future<void> _selectWideDetailTarget({
    NoteEntity? existingNote,
    bool createNew = false,
    bool clearSelection = false,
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

        final currentSurface = _editorSurfaceKey.currentState;
        if (currentSurface != null) {
          if (createNew &&
              _isNewDraftSelected &&
              currentSurface.noteId == null &&
              currentSurface.isNewBlankDraft) {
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
            _editorSessionToken++;
          });
          return;
        }

        if (createNew) {
          final activeCategoryFilter =
              widget.effectiveController.state.categoryFilter;
          final defaultNewCategory = activeCategoryFilter != 'all'
              ? activeCategoryFilter
              : 'reflection';
          setState(() {
            _selectedNoteId = null;
            _isNewDraftSelected = true;
            _newDraftInitialCategory = defaultNewCategory;
            _editorSessionToken++;
          });
          return;
        }

        if (existingNote == null) {
          setState(() {
            _selectedNoteId = null;
            _isNewDraftSelected = false;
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
          _editorSessionToken++;
        });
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
  }) {
    if (!mounted) return;
    final activeCategoryFilter =
        widget.effectiveController.state.categoryFilter;
    final defaultNewCategory =
        activeCategoryFilter != 'all' ? activeCategoryFilter : 'reflection';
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
  }) {
    final currentTop = _topActiveNarrowEntry;
    if (!_isNarrowOperationRunning && currentTop == null) {
      if (existingNote != null && existingNote.isTrashed) {
        _promptRestoreTrashedNote(existingNote);
        return Future<void>.value();
      }
      _pushNarrowRouteImmediate(
        existingNote,
        replaceActiveRoute: replaceActiveRoute,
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
              currentSurface.isNewBlankDraft) {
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

  void _openNoteEditor([NoteEntity? existingNote]) {
    if (existingNote != null && existingNote.isTrashed) {
      return;
    }
    if (_isWideLayout) {
      unawaited(
        _selectWideDetailTarget(
          existingNote: existingNote,
          createNew: existingNote == null,
        ),
      );
      return;
    }
    unawaited(_openNarrowNoteEditor(existingNote));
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
      return DaywellEmptyState(
        icon: Icons.search_off_rounded,
        message: query.isNotEmpty
            ? 'No notes match "$query"'
            : 'No notes match your active filters',
        subtitle: 'Try another keyword or clear your active filters.',
        actionLabel: 'Clear filters',
        onActionPressed: () {
          _searchController.clear();
          controller.clearFilters();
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

    if (section == 'favorites') {
      return DaywellEmptyState(
        icon: Icons.star_outline_rounded,
        message: 'No favorite notes yet',
        subtitle: 'Star notes you revisit often for quick access.',
        actionLabel: 'Create First Note',
        onActionPressed: () => _openNoteEditor(),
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
      case 'pinned':
        return 'Pinned';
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
            moduleState.sectionFilter != 'active' ||
            moduleState.sortBy != 'recent';
        final String? activeSummary = hasActiveFilters
            ? '${notes.length} ${notes.length == 1 ? 'note' : 'notes'} · ${_sectionDisplayLabel(moduleState.sectionFilter)}'
                '${moduleState.categoryFilter != 'all' ? ' · ${_formatFolderLabel(moduleState.categoryFilter)}' : ''}'
                '${moduleState.tagFilter != 'all' ? ' · #${moduleState.tagFilter}' : ''}'
                '${moduleState.dateFilter != 'all' ? ' · ${_dateFilterDisplayLabel(moduleState.dateFilter)}' : ''}'
                '${moduleState.sortBy != 'recent' ? ' · ${_sortDisplayLabel(moduleState.sortBy)}' : ''}'
            : null;
        final bool canManageSelectedFolder = moduleState.categoryFilter !=
                'all' &&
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

        Widget buildMasterColumn({required bool isWide}) {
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
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${notes.length} ${notes.length == 1 ? 'note' : 'notes'} · ${_sectionDisplayLabel(moduleState.sectionFilter)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.label(
                            color: semantic.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: SharedDesignTokens.spacingSm),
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
                hasActiveFilters: hasActiveFilters,
                activeSummary: activeSummary,
                onClearFilters: () {
                  _searchController.clear();
                  controller.clearFilters();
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
                padding: const EdgeInsets.symmetric(
                  horizontal: SharedDesignTokens.spacingMd,
                  vertical: SharedDesignTokens.spacingXs,
                ),
                child: Row(
                  children: [
                    for (final sec in const [
                      ('active', 'All Notes'),
                      ('pinned', 'Pinned'),
                      ('favorites', 'Favorites'),
                      ('archive', 'Archive'),
                      ('trash', 'Trash'),
                    ]) ...[
                      ChoiceChip(
                        label: Text(
                          sec.$2,
                          style: DaywellTypography.label(
                            color: moduleState.sectionFilter == sec.$1
                                ? colorScheme.onPrimaryContainer
                                : semantic.textSecondary,
                          ),
                        ),
                        selected: moduleState.sectionFilter == sec.$1,
                        onSelected: (_) {
                          final wideSurface = _editorSurfaceKey.currentState;
                          if (_isWideLayout &&
                              wideSurface != null &&
                              wideSurface.hasPendingChanges &&
                              !wideSurface.isNewBlankDraft) {
                            unawaited(wideSurface.flushPendingSaves());
                          }
                          controller.setSectionFilter(sec.$1);
                        },
                      ),
                      const SizedBox(width: SharedDesignTokens.spacingSm),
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
                  SharedDesignTokens.spacingXs,
                ),
                child: Row(
                  children: [
                    for (final cat in categoryChips) ...[
                      FilterChip(
                        label: Text(
                          _formatFolderLabel(cat),
                          style: DaywellTypography.caption(
                            color: moduleState.categoryFilter == cat
                                ? colorScheme.onPrimaryContainer
                                : semantic.textSecondary,
                          ),
                        ),
                        selected: moduleState.categoryFilter == cat,
                        onSelected: (_) => controller.setCategoryFilter(
                          moduleState.categoryFilter == cat && cat != 'all'
                              ? 'all'
                              : cat,
                        ),
                      ),
                      const SizedBox(width: SharedDesignTokens.spacingSm),
                    ],
                    ActionChip(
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
                      onPressed: () => _handleCreateFolderFromList(controller),
                    ),
                    const SizedBox(width: SharedDesignTokens.spacingSm),
                    FilterChip(
                      avatar: Icon(
                        Icons.tune_rounded,
                        size: DaywellIconSize.xs,
                        color: (_showSecondaryFilters ||
                                moduleState.tagFilter != 'all' ||
                                moduleState.dateFilter != 'all')
                            ? colorScheme.onPrimaryContainer
                            : semantic.textSecondary,
                      ),
                      label: Text(
                        'Filters',
                        style: DaywellTypography.caption(
                          color: (_showSecondaryFilters ||
                                  moduleState.tagFilter != 'all' ||
                                  moduleState.dateFilter != 'all')
                              ? colorScheme.onPrimaryContainer
                              : semantic.textSecondary,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                      selected: _showSecondaryFilters ||
                          moduleState.tagFilter != 'all' ||
                          moduleState.dateFilter != 'all',
                      onSelected: (selected) => setState(
                        () => _showSecondaryFilters = selected,
                      ),
                    ),
                  ],
                ),
              ),
              if (canManageSelectedFolder)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SharedDesignTokens.spacingMd,
                    0,
                    SharedDesignTokens.spacingMd,
                    SharedDesignTokens.spacingXs,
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
                      border: Border.all(color: semantic.border),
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
            final bool isWide = viewportConstraints.maxWidth >=
                SharedDesignTokens.breakpointExpanded;
            _isWideLayout = isWide;

            return Scaffold(
              appBar: AppBar(
                toolbarHeight: adaptiveToolbarHeight,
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
                  constraints: const BoxConstraints(
                    maxWidth: SharedDesignTokens.breakpointMaxWideWidth,
                  ),
                  child: isWide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: (viewportConstraints.maxWidth * 0.36)
                                  .clamp(320.0, 380.0)
                                  .toDouble(),
                              child: buildMasterColumn(isWide: true),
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
                      : buildMasterColumn(isWide: false),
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
      return DaywellEmptyState(
        icon: Icons.note_alt_outlined,
        message: 'Select a note to read or edit',
        subtitle: isFilteredListEmpty
            ? 'Create a new note or adjust filters on the left.'
            : 'Choose a note from the list on the left, or start a new note.',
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
      isEmbedded: true,
      editorSessionToken: _editorSessionToken,
      onNoteCreated: (NoteEntity created) {
        if (!mounted) return;
        setState(() {
          _selectedNoteId = created.id;
          _isNewDraftSelected = false;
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
      ),
    );

    return DaywellCard(
      key: key,
      padding: EdgeInsets.zero,
      borderRadius: SharedDesignTokens.radiusLg,
      color: isSelected
          ? colorScheme.primaryContainer.withValues(alpha: 0.45)
          : null,
      borderColor: isSelected
          ? colorScheme.primary
          : isPinnedActive
              ? colorScheme.primary.withValues(alpha: 0.45)
              : semantic.border,
      onTap: note.isTrashed
          ? () => _promptRestoreTrashedNote(note)
          : () => _openNoteEditor(note),
      child: Padding(
        padding: EdgeInsets.all(
          isGridView
              ? SharedDesignTokens.spacingCompact
              : SharedDesignTokens.spacingMd,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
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
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: isSelected
                          ? colorScheme.primary
                          : semantic.textPrimary,
                    ),
                  ),
                ),
                if (isPinnedActive) ...[
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Icon(
                    Icons.push_pin_rounded,
                    size: DaywellIconSize.sm,
                    color: colorScheme.primary,
                    semanticLabel: 'Pinned',
                  ),
                ],
                if (note.isFavorite && !note.isTrashed && !note.isArchived) ...[
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Icon(
                    Icons.star_rounded,
                    size: DaywellIconSize.sm,
                    color: semantic.warning,
                    semanticLabel: 'Favorite',
                  ),
                ],
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  iconSize: DaywellIconSize.md,
                  iconColor: semantic.textSecondary,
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
                    if (!note.isTrashed)
                      const PopupMenuItem(
                        value: 'move_folder',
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
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SharedDesignTokens.spacingSm,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                  ),
                  child: Text(
                    _formatFolderLabel(note.category),
                    style: DaywellTypography.caption(
                      color: colorScheme.onPrimaryContainer,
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
                      color: semantic.transferContainer,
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
                      border: Border.all(color: semantic.border),
                    ),
                    child: Text(
                      '+${note.tags.length - 2}',
                      style: DaywellTypography.caption(
                        color: semantic.textSecondary,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                Text(
                  SharedDateFormatter.formatEthiopian(
                    ethDate,
                    useAmharic: false,
                    includeEra: false,
                  ),
                  style: DaywellTypography.caption(color: semantic.textMuted),
                ),
              ],
            ),
            if (note.isLinkedToTask) ...[
              const SizedBox(height: SharedDesignTokens.spacingSm),
              InkWell(
                borderRadius:
                    BorderRadius.circular(SharedDesignTokens.radiusSm),
                onTap: linkedTask != null && widget.onOpenTask != null
                    ? () => widget.onOpenTask!(linkedTask.id)
                    : null,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SharedDesignTokens.spacingSm,
                    vertical: SharedDesignTokens.spacingXs,
                  ),
                  decoration: BoxDecoration(
                    color: linkedTask != null
                        ? colorScheme.primaryContainer
                        : semantic.surfaceSubtle,
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                    border: linkedTask == null
                        ? Border.all(color: semantic.border)
                        : null,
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
                      const SizedBox(width: SharedDesignTokens.spacingXs),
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
            ],
            if (note.isLinkedToCalendarEvent) ...[
              const SizedBox(height: SharedDesignTokens.spacingSm),
              InkWell(
                borderRadius:
                    BorderRadius.circular(SharedDesignTokens.radiusSm),
                onTap: linkedEvent != null && widget.onOpenCalendarEvent != null
                    ? () => widget.onOpenCalendarEvent!(linkedEvent)
                    : null,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SharedDesignTokens.spacingSm,
                    vertical: SharedDesignTokens.spacingXs,
                  ),
                  decoration: BoxDecoration(
                    color: linkedEvent != null
                        ? semantic.transferContainer
                        : semantic.surfaceSubtle,
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                    border: linkedEvent == null
                        ? Border.all(color: semantic.border)
                        : null,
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
                      const SizedBox(width: SharedDesignTokens.spacingXs),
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
            ],
            if (hasProjectRef) ...[
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Wrap(
                spacing: SharedDesignTokens.spacingXs,
                runSpacing: SharedDesignTokens.spacingXs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SharedDesignTokens.spacingSm,
                      vertical: SharedDesignTokens.spacingXs,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.surfaceSubtle,
                      borderRadius:
                          BorderRadius.circular(SharedDesignTokens.radiusSm),
                      border: Border.all(color: semantic.border),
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
                        const SizedBox(width: SharedDesignTokens.spacingXs),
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
  late String _category;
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
  final ScrollController _editorScrollController = ScrollController();
  int _lastControllerReloadEpoch = 0;
  String? _lastPersistedSignature;

  String? get noteId => _noteId;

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

  String _buildSnapshotContentSignature({
    required String title,
    required String content,
    required String category,
    required List<String> tags,
    required String? projectId,
    required String? linkedModule,
    required String? linkedId,
  }) {
    final normTitle = NoteDomainHelpers.normalizeTitle(title);
    final normCategory = NoteDomainHelpers.normalizeFlutterCategory(category);
    final normTags = NoteDomainHelpers.normalizeTags(tags);
    final normProjectId = ProjectNotesHelper.normalizeProjectId(projectId);
    final linkPair = NoteEntity.normalizeLinkPair(linkedModule, linkedId);
    return jsonEncode(<Object?>[
      normTitle,
      content,
      normCategory,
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
      unawaited(_editorTransactionSub?.cancel());
      _editorState.selectionNotifier
          .removeListener(_handleEditorSelectionChanged);
      _editorState.dispose();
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

  void _enterBodyEditing() {
    if (_isEditingBody) {
      if (_editorState.selection == null) {
        final endSel = DaywellAppFlowyEditorCommands.buildEndSelection(
          _editorState.document,
        );
        if (endSel != null) {
          _editorState.updateSelectionWithReason(
            endSel,
            reason: SelectionUpdateReason.uiEvent,
          );
        }
      }
      return;
    }
    final double? savedOffset = _editorScrollController.hasClients
        ? _editorScrollController.offset
        : null;
    if (_editorState.selection == null) {
      final endSel = DaywellAppFlowyEditorCommands.buildEndSelection(
        _editorState.document,
      );
      if (endSel != null) {
        _editorState.updateSelectionWithReason(
          endSel,
          reason: SelectionUpdateReason.uiEvent,
        );
      }
    }
    setState(() {
      _isEditingBody = true;
      _requestBodyAutoFocus = true;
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

    _category = entity != null
        ? NoteDomainHelpers.normalizeFlutterCategory(entity.category)
        : NoteDomainHelpers.normalizeFlutterCategory(widget.initialCategory);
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
    if (nextEpoch == _lastControllerReloadEpoch) return;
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
        widget.existingNote!.id == _noteId &&
        !_hasPendingChanges) {
      var metadataUpdated = false;
      if (widget.existingNote!.category != oldWidget.existingNote!.category) {
        _category = NoteDomainHelpers.normalizeFlutterCategory(
          widget.existingNote!.category,
        );
        metadataUpdated = true;
      }
      if (widget.existingNote!.projectId != oldWidget.existingNote!.projectId) {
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
      if (metadataUpdated && _lastPersistedSignature != null) {
        _lastPersistedSignature = _buildSnapshotContentSignature(
          title: _titleController.text,
          content: _currentBodyDocumentJson,
          category: _category,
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
    _titleController.dispose();
    _editorState.dispose();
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

  Future<void> _handleEmbeddedToggleArchive() async {
    final ok = await _flushPendingSaves();
    if (!ok || _noteId == null || !mounted || _isDisposed) return;
    final id = _noteId!;
    await widget.controller.toggleArchive(id);
    if (!mounted || _isDisposed) return;
    widget.onNoteArchivedToggled?.call(id);
  }

  Future<void> _handleEmbeddedMoveToTrash() async {
    final ok = await _flushPendingSaves();
    if (!ok || _noteId == null || !mounted || _isDisposed) return;
    final id = _noteId!;
    await widget.controller.deleteNote(id);
    if (!mounted || _isDisposed) return;
    widget.onNoteMovedToTrash?.call(id);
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
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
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
    final nextSnapshot =
        DaywellAppFlowyEditorCommands.inspectSelection(_editorState);
    if (!_toolbarSnapshot.sameUiState(nextSnapshot)) {
      setState(() => _toolbarSnapshot = nextSnapshot);
    }
  }

  Future<void> _applyToolbarFormat(NoteToolbarFormatAction action) async {
    await DaywellAppFlowyEditorCommands.applyAction(_editorState, action);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
  }

  void _syncToolbarSnapshot() {
    final nextSnapshot =
        DaywellAppFlowyEditorCommands.inspectSelection(_editorState);
    if (!_toolbarSnapshot.sameUiState(nextSnapshot)) {
      setState(() => _toolbarSnapshot = nextSnapshot);
    }
  }

  void _handleUndoAction() {
    if (DaywellAppFlowyEditorCommands.undo(_editorState)) {
      if (!mounted || _isDisposed) return;
      _syncToolbarSnapshot();
    }
  }

  void _handleRedoAction() {
    if (DaywellAppFlowyEditorCommands.redo(_editorState)) {
      if (!mounted || _isDisposed) return;
      _syncToolbarSnapshot();
    }
  }

  Future<void> _handleToggleUnderline() async {
    await DaywellAppFlowyEditorCommands.toggleUnderline(_editorState);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
  }

  Future<void> _handleToggleHeadingLevel(int level) async {
    await DaywellAppFlowyEditorCommands.toggleHeadingLevel(_editorState, level);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
  }

  Future<void> _handleInsertDivider() async {
    await DaywellAppFlowyEditorCommands.insertDivider(_editorState);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
  }

  Future<void> _handleIndentList() async {
    await DaywellAppFlowyEditorCommands.indentSelection(_editorState);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
  }

  Future<void> _handleOutdentList() async {
    await DaywellAppFlowyEditorCommands.outdentSelection(_editorState);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
  }

  Future<void> _handleInsertTable() async {
    await DaywellAppFlowyEditorCommands.insertTable(_editorState);
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
  }

  Future<void> _handleTableCommand(Future<bool> Function() command) async {
    await command();
    if (!mounted || _isDisposed) return;
    _syncToolbarSnapshot();
  }

  void _openInternalLinkPicker() {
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
            unawaited(
              DaywellAppFlowyEditorCommands.insertOrUpdateInternalLink(
                _editorState,
                targetTitle: chosen.displayTitle,
              ).then((_) {
                if (mounted && !_isDisposed) {
                  _syncToolbarSnapshot();
                }
              }),
            );
          },
        ),
      ),
    );
  }

  void _openExternalLinkDialog() {
    final initialUrl = _toolbarSnapshot.activeExternalLinkUrl;
    var initialLabel = _toolbarSnapshot.activeExternalLinkText;
    if (initialLabel == null && _editorState.selection != null) {
      final sel = _editorState.selection!.normalized;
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
            unawaited(
              DaywellAppFlowyEditorCommands.setOrUpdateExternalLink(
                _editorState,
                rawUrl: url,
                label: label,
              ).then((_) {
                if (mounted && !_isDisposed) {
                  _syncToolbarSnapshot();
                }
              }),
            );
          },
          onRemove: initialUrl != null
              ? () {
                  unawaited(
                    DaywellAppFlowyEditorCommands.removeExternalLink(
                      _editorState,
                    ).then((_) {
                      if (mounted && !_isDisposed) {
                        _syncToolbarSnapshot();
                      }
                    }),
                  );
                }
              : null,
        ),
      ),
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
    ColorScheme colorScheme,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SharedDesignTokens.spacingSm,
      ),
      decoration: BoxDecoration(
        color: semantic.surfaceSubtle,
        borderRadius: BorderRadius.circular(
          SharedDesignTokens.radiusSm,
        ),
        border: Border.all(color: semantic.border),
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
                style: DaywellTypography.label(color: semantic.textPrimary),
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
                    setState(() => _category = val);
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
      backgroundColor: semantic.transferContainer,
      side: BorderSide(color: semantic.transfer.withValues(alpha: 0.25)),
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

  Widget _buildActiveChecklistToggleChip(
    NoteChecklistLineStatus checklist,
    ColorScheme colorScheme,
  ) {
    final statusLabel =
        checklist.checked ? 'Mark item incomplete' : 'Mark item complete';
    return Tooltip(
      message: statusLabel,
      child: Semantics(
        button: true,
        checked: checklist.checked,
        label: statusLabel,
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          onTap: () => unawaited(_handleToggleActiveEditorChecklist()),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: SharedDesignTokens.spacingCompact,
              vertical: SharedDesignTokens.spacingXs,
            ),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  checklist.checked
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: DaywellIconSize.sm,
                  color: colorScheme.onPrimaryContainer,
                ),
                const SizedBox(width: 6),
                Text(
                  checklist.checked ? 'Checked' : 'Check item',
                  style: DaywellTypography.label(
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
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

        final Widget saveStatusBadge = Container(
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingSm,
            vertical: SharedDesignTokens.spacingXs,
          ),
          decoration: BoxDecoration(
            color: _saveStatus == 'Save failed'
                ? semantic.errorContainer
                : semantic.surfaceSubtle,
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            border: Border.all(
              color: _saveStatus == 'Save failed'
                  ? colorScheme.error.withValues(alpha: 0.4)
                  : semantic.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _saveStatus == 'Save failed'
                    ? Icons.error_outline
                    : _saveStatus == 'Saving...'
                        ? Icons.sync_rounded
                        : Icons.cloud_done_outlined,
                size: DaywellIconSize.xs,
                color: _saveStatus == 'Save failed'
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
                    color: _saveStatus == 'Save failed'
                        ? colorScheme.error
                        : _saveStatus == 'Saving...'
                            ? colorScheme.primary
                            : semantic.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        );

        final bool isArchivedNote = currentNote?.isArchived ?? false;
        final bool isTrashedNote = currentNote?.isTrashed ?? false;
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
                onPressed: () => unawaited(_handleEmbeddedToggleArchive()),
              ),
              DaywellIconButton(
                icon: Icons.delete_outline_rounded,
                foregroundColor: colorScheme.error,
                tooltip: 'Move to Trash',
                onPressed: () => unawaited(_handleEmbeddedMoveToTrash()),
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
          if (widget.isEmbedded && widget.onCloseEmbedded != null)
            DaywellIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Close note',
              onPressed: widget.onCloseEmbedded,
            ),
        ];

        final Widget editorBody = Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: SharedDesignTokens.breakpointMaxContentWidth,
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SharedDesignTokens.spacingMd,
                    2,
                    SharedDesignTokens.spacingMd,
                    2,
                  ),
                  child: Row(
                    children: [
                      Expanded(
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
                      if (_isEditingBody)
                        Tooltip(
                          message: 'Finish editing',
                          child: TextButton.icon(
                            onPressed: _exitBodyEditing,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                horizontal: SharedDesignTokens.spacingSm,
                                vertical: SharedDesignTokens.spacingXs,
                              ),
                            ),
                            icon: Icon(
                              Icons.check_rounded,
                              size: DaywellIconSize.xs,
                              color: colorScheme.primary,
                            ),
                            label: Text(
                              'Finish editing',
                              style: DaywellTypography.label(
                                color: colorScheme.primary,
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
                              visualDensity: VisualDensity.compact,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                horizontal: SharedDesignTokens.spacingSm,
                                vertical: SharedDesignTokens.spacingXs,
                              ),
                            ),
                            icon: Icon(
                              Icons.edit_outlined,
                              size: DaywellIconSize.xs,
                              color: colorScheme.primary,
                            ),
                            label: Text(
                              'Edit text',
                              style: DaywellTypography.label(
                                color: colorScheme.primary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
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
                          bottom: SharedDesignTokens.spacingLg,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_saveErrorMessage != null)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  SharedDesignTokens.spacingMd,
                                  SharedDesignTokens.spacingXs,
                                  SharedDesignTokens.spacingMd,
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
                                  SharedDesignTokens.spacingMd,
                                  SharedDesignTokens.spacingXs,
                                  SharedDesignTokens.spacingMd,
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
                                SharedDesignTokens.spacingMd,
                                SharedDesignTokens.spacingSm,
                                SharedDesignTokens.spacingMd,
                                0,
                              ),
                              child: TextField(
                                controller: _titleController,
                                style: DaywellTypography.fromToken(
                                  SharedDesignTokens.typeHeading,
                                  color: semantic.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Note title...',
                                  hintStyle: DaywellTypography.fromToken(
                                    SharedDesignTokens.typeHeading,
                                    color: semantic.textMuted,
                                  ),
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  filled: false,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: SharedDesignTokens.spacingSm,
                                  ),
                                ),
                                onChanged: (_) => _markDirty(),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: SharedDesignTokens.spacingMd,
                                vertical: SharedDesignTokens.spacingXs,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: SharedDesignTokens.spacingXs,
                                    runSpacing: SharedDesignTokens.spacingXs,
                                    children: [
                                      Wrap(
                                        spacing: SharedDesignTokens.spacingXs,
                                        runSpacing:
                                            SharedDesignTokens.spacingXs,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          _buildEditorFolderChip(
                                            dropdownCategories,
                                            semantic,
                                            colorScheme,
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
                                          color: colorScheme.primary,
                                        ),
                                        label: Text(
                                          'Organize & link',
                                          style: DaywellTypography.label(
                                            color: colorScheme.primary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (_showOrganizePanel) ...[
                                    const SizedBox(
                                        height: SharedDesignTokens.spacingXs),
                                    Container(
                                      padding: const EdgeInsets.all(
                                        SharedDesignTokens.spacingCompact,
                                      ),
                                      decoration: BoxDecoration(
                                        color: semantic.surfaceSubtle,
                                        borderRadius: BorderRadius.circular(
                                          SharedDesignTokens.radiusMd,
                                        ),
                                        border:
                                            Border.all(color: semantic.border),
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
                                  SharedDesignTokens.spacingMd,
                                  SharedDesignTokens.spacingXs,
                                  SharedDesignTokens.spacingMd,
                                  SharedDesignTokens.spacingXs,
                                ),
                                child: DaywellCard(
                                  color: semantic.surfaceSubtle,
                                  borderColor: semantic.border,
                                  borderRadius: SharedDesignTokens.radiusMd,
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
                                  SharedDesignTokens.spacingMd,
                                  SharedDesignTokens.spacingXs,
                                  SharedDesignTokens.spacingMd,
                                  SharedDesignTokens.spacingXs,
                                ),
                                child: DaywellCard(
                                  color: linkedTask != null
                                      ? colorScheme.primaryContainer
                                      : semantic.surfaceSubtle,
                                  borderColor: semantic.border,
                                  borderRadius: SharedDesignTokens.radiusMd,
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
                                  SharedDesignTokens.spacingMd,
                                  SharedDesignTokens.spacingXs,
                                  SharedDesignTokens.spacingMd,
                                  SharedDesignTokens.spacingXs,
                                ),
                                child: DaywellCard(
                                  color: linkedEvent != null
                                      ? semantic.transferContainer
                                      : semantic.surfaceSubtle,
                                  borderColor: semantic.border,
                                  borderRadius: SharedDesignTokens.radiusMd,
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
                            const Divider(height: 1),
                            Builder(
                              builder: (BuildContext shortcutContext) {
                                final editorSurface = DaywellAppFlowyNoteEditor(
                                  key: ValueKey<EditorState>(_editorState),
                                  editorState: _editorState,
                                  editable: _isEditingBody,
                                  placeholderText:
                                      'Start writing (English & Amharic / ፊደል)...',
                                  autoFocus:
                                      _isEditingBody && _requestBodyAutoFocus,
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
                                  viewportHeight: editorViewportHeight,
                                );
                                if (!_isEditingBody) {
                                  return editorSurface;
                                }
                                final isApple =
                                    Theme.of(shortcutContext).platform ==
                                            TargetPlatform.macOS ||
                                        Theme.of(shortcutContext).platform ==
                                            TargetPlatform.iOS;
                                return CallbackShortcuts(
                                  bindings: <ShortcutActivator, VoidCallback>{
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
                                            NoteToolbarFormatAction.inlineCode,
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
                                  },
                                  child: editorSurface,
                                );
                              },
                            ),
                            if (!isNewBlankDraft)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  SharedDesignTokens.spacingMd,
                                  SharedDesignTokens.spacingMd,
                                  SharedDesignTokens.spacingMd,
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
                  Container(
                    decoration: BoxDecoration(
                      color: semantic.surfaceSubtle,
                      border: Border(
                        top: BorderSide(color: semantic.border),
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      bottom: isNewBlankDraft,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_toolbarSnapshot.inTable)
                            Container(
                              decoration: BoxDecoration(
                                color: semantic.card,
                                border: Border(
                                  bottom: BorderSide(color: semantic.divider),
                                ),
                              ),
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: SharedDesignTokens.spacingSm,
                                  vertical: SharedDesignTokens.spacingXs,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal:
                                            SharedDesignTokens.spacingSm,
                                        vertical: SharedDesignTokens.spacingXs,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colorScheme.primaryContainer,
                                        borderRadius: BorderRadius.circular(
                                          SharedDesignTokens.radiusSm,
                                        ),
                                      ),
                                      child: Text(
                                        'Table ${_toolbarSnapshot.tableRowIndex + 1},${_toolbarSnapshot.tableColIndex + 1} (${_toolbarSnapshot.tableRowsLen}×${_toolbarSnapshot.tableColsLen})',
                                        style: DaywellTypography.caption(
                                          color: colorScheme.onPrimaryContainer,
                                        ).copyWith(fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    _buildToolbarActionButton(
                                      icon: Icons.arrow_back_rounded,
                                      tooltip: 'Previous cell',
                                      isSelected: false,
                                      colorScheme: colorScheme,
                                      semantic: semantic,
                                      onPressed: () => unawaited(
                                        _handleTableCommand(
                                          () => DaywellAppFlowyEditorCommands
                                              .navigateTableCell(
                                            _editorState,
                                            forward: false,
                                          ),
                                        ),
                                      ),
                                    ),
                                    _buildToolbarActionButton(
                                      icon: Icons.arrow_forward_rounded,
                                      tooltip: 'Next cell',
                                      isSelected: false,
                                      colorScheme: colorScheme,
                                      semantic: semantic,
                                      onPressed: () => unawaited(
                                        _handleTableCommand(
                                          () => DaywellAppFlowyEditorCommands
                                              .navigateTableCell(
                                            _editorState,
                                            forward: true,
                                          ),
                                        ),
                                      ),
                                    ),
                                    _buildToolbarDivider(semantic),
                                    _DaywellToolbarTextButton(
                                      label: '+Row',
                                      tooltip: 'Add row below',
                                      isSelected: false,
                                      colorScheme: colorScheme,
                                      semantic: semantic,
                                      onPressed: () => unawaited(
                                        _handleTableCommand(
                                          () => DaywellAppFlowyEditorCommands
                                              .insertTableRow(_editorState),
                                        ),
                                      ),
                                    ),
                                    _DaywellToolbarTextButton(
                                      label: '-Row',
                                      tooltip: 'Remove row',
                                      isSelected: false,
                                      colorScheme: colorScheme,
                                      semantic: semantic,
                                      onPressed:
                                          _toolbarSnapshot.tableRowsLen > 1
                                              ? () => unawaited(
                                                    _handleTableCommand(
                                                      () =>
                                                          DaywellAppFlowyEditorCommands
                                                              .removeTableRow(
                                                        _editorState,
                                                      ),
                                                    ),
                                                  )
                                              : null,
                                    ),
                                    _DaywellToolbarTextButton(
                                      label: '+Col',
                                      tooltip: 'Add column right',
                                      isSelected: false,
                                      colorScheme: colorScheme,
                                      semantic: semantic,
                                      onPressed: () => unawaited(
                                        _handleTableCommand(
                                          () => DaywellAppFlowyEditorCommands
                                              .insertTableColumn(_editorState),
                                        ),
                                      ),
                                    ),
                                    _DaywellToolbarTextButton(
                                      label: '-Col',
                                      tooltip: 'Remove column',
                                      isSelected: false,
                                      colorScheme: colorScheme,
                                      semantic: semantic,
                                      onPressed:
                                          _toolbarSnapshot.tableColsLen > 1
                                              ? () => unawaited(
                                                    _handleTableCommand(
                                                      () =>
                                                          DaywellAppFlowyEditorCommands
                                                              .removeTableColumn(
                                                        _editorState,
                                                      ),
                                                    ),
                                                  )
                                              : null,
                                    ),
                                    _buildToolbarDivider(semantic),
                                    _buildToolbarActionButton(
                                      icon: Icons.delete_outline_rounded,
                                      tooltip: 'Delete table',
                                      isSelected: false,
                                      colorScheme: colorScheme,
                                      semantic: semantic,
                                      foregroundColor: colorScheme.error,
                                      onPressed: () => unawaited(
                                        _handleTableCommand(
                                          () => DaywellAppFlowyEditorCommands
                                              .deleteTable(_editorState),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                              horizontal: SharedDesignTokens.spacingSm,
                              vertical: SharedDesignTokens.spacingXs,
                            ),
                            child: Row(
                              children: [
                                _buildToolbarActionButton(
                                  icon: Icons.undo_rounded,
                                  tooltip: 'Undo',
                                  isSelected: false,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: _toolbarSnapshot.canUndo
                                      ? _handleUndoAction
                                      : null,
                                ),
                                _buildToolbarActionButton(
                                  icon: Icons.redo_rounded,
                                  tooltip: 'Redo',
                                  isSelected: false,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: _toolbarSnapshot.canRedo
                                      ? _handleRedoAction
                                      : null,
                                ),
                                _buildToolbarDivider(semantic),
                                _DaywellToolbarTextButton(
                                  label: 'H1',
                                  tooltip: 'Heading 1',
                                  isSelected: _toolbarSnapshot.heading1,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _handleToggleHeadingLevel(1),
                                  ),
                                ),
                                _DaywellToolbarTextButton(
                                  label: 'H2',
                                  tooltip: 'Heading 2',
                                  isSelected: _toolbarSnapshot.heading2,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _applyToolbarFormat(
                                      NoteToolbarFormatAction.heading2,
                                    ),
                                  ),
                                ),
                                _DaywellToolbarTextButton(
                                  label: 'H3',
                                  tooltip: 'Heading 3',
                                  isSelected: _toolbarSnapshot.heading3,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _handleToggleHeadingLevel(3),
                                  ),
                                ),
                                _buildToolbarActionButton(
                                  icon: Icons.format_bold,
                                  tooltip: 'Bold',
                                  isSelected: _toolbarSnapshot.bold,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _applyToolbarFormat(
                                      NoteToolbarFormatAction.bold,
                                    ),
                                  ),
                                ),
                                _buildToolbarActionButton(
                                  icon: Icons.format_italic,
                                  tooltip: 'Italic',
                                  isSelected: _toolbarSnapshot.italic,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _applyToolbarFormat(
                                      NoteToolbarFormatAction.italic,
                                    ),
                                  ),
                                ),
                                _buildToolbarActionButton(
                                  icon: Icons.format_underlined,
                                  tooltip: 'Underline',
                                  isSelected: _toolbarSnapshot.underline,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _handleToggleUnderline(),
                                  ),
                                ),
                                _buildToolbarActionButton(
                                  icon: Icons.strikethrough_s,
                                  tooltip: 'Strikethrough',
                                  isSelected: _toolbarSnapshot.strikethrough,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _applyToolbarFormat(
                                      NoteToolbarFormatAction.strikethrough,
                                    ),
                                  ),
                                ),
                                _buildToolbarDivider(semantic),
                                _buildToolbarActionButton(
                                  icon: Icons.format_list_bulleted,
                                  tooltip: 'Bulleted list',
                                  isSelected: _toolbarSnapshot.bulletList,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _applyToolbarFormat(
                                      NoteToolbarFormatAction.bulletList,
                                    ),
                                  ),
                                ),
                                _buildToolbarActionButton(
                                  icon: Icons.format_list_numbered,
                                  tooltip: 'Numbered list',
                                  isSelected: _toolbarSnapshot.numberedList,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _applyToolbarFormat(
                                      NoteToolbarFormatAction.numberedList,
                                    ),
                                  ),
                                ),
                                _buildToolbarActionButton(
                                  icon: Icons.check_box_outlined,
                                  tooltip: 'Checklist',
                                  isSelected: _toolbarSnapshot.checklist,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _applyToolbarFormat(
                                      NoteToolbarFormatAction.checklist,
                                    ),
                                  ),
                                ),
                                if (_toolbarSnapshot.canOutdent ||
                                    _toolbarSnapshot.canIndent) ...[
                                  _buildToolbarActionButton(
                                    icon: Icons.format_indent_decrease_rounded,
                                    tooltip: 'Outdent list item',
                                    isSelected: false,
                                    colorScheme: colorScheme,
                                    semantic: semantic,
                                    onPressed: _toolbarSnapshot.canOutdent
                                        ? () => unawaited(_handleOutdentList())
                                        : null,
                                  ),
                                  _buildToolbarActionButton(
                                    icon: Icons.format_indent_increase_rounded,
                                    tooltip: 'Indent list item',
                                    isSelected: false,
                                    colorScheme: colorScheme,
                                    semantic: semantic,
                                    onPressed: _toolbarSnapshot.canIndent
                                        ? () => unawaited(_handleIndentList())
                                        : null,
                                  ),
                                ],
                                _buildToolbarActionButton(
                                  icon: Icons.format_quote,
                                  tooltip: 'Blockquote',
                                  isSelected: _toolbarSnapshot.blockquote,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _applyToolbarFormat(
                                      NoteToolbarFormatAction.blockquote,
                                    ),
                                  ),
                                ),
                                _buildToolbarDivider(semantic),
                                _buildToolbarActionButton(
                                  icon: Icons.code,
                                  tooltip: 'Inline code',
                                  isSelected: _toolbarSnapshot.inlineCode,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _applyToolbarFormat(
                                      NoteToolbarFormatAction.inlineCode,
                                    ),
                                  ),
                                ),
                                _buildToolbarActionButton(
                                  icon: Icons.data_object,
                                  tooltip: 'Code block',
                                  isSelected: _toolbarSnapshot.codeBlock,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _applyToolbarFormat(
                                      NoteToolbarFormatAction.codeBlock,
                                    ),
                                  ),
                                ),
                                _buildToolbarActionButton(
                                  icon: Icons.horizontal_rule_rounded,
                                  tooltip: 'Divider',
                                  isSelected: false,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () =>
                                      unawaited(_handleInsertDivider()),
                                ),
                                _buildToolbarActionButton(
                                  icon: Icons.table_chart_outlined,
                                  tooltip: 'Insert table',
                                  isSelected: _toolbarSnapshot.inTable,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () =>
                                      unawaited(_handleInsertTable()),
                                ),
                                _buildToolbarDivider(semantic),
                                _buildToolbarActionButton(
                                  icon: Icons.link,
                                  tooltip: 'Internal note link',
                                  isSelected: _toolbarSnapshot
                                          .activeInternalLinkTarget !=
                                      null,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: () => unawaited(
                                    _applyToolbarFormat(
                                      NoteToolbarFormatAction.internalLink,
                                    ),
                                  ),
                                ),
                                _buildToolbarActionButton(
                                  icon: Icons.find_in_page_outlined,
                                  tooltip: 'Link existing note',
                                  isSelected: _toolbarSnapshot
                                          .activeInternalLinkTarget !=
                                      null,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: _openInternalLinkPicker,
                                ),
                                _buildToolbarActionButton(
                                  icon: Icons.open_in_new_rounded,
                                  tooltip: 'External link',
                                  isSelected:
                                      _toolbarSnapshot.activeExternalLinkUrl !=
                                          null,
                                  colorScheme: colorScheme,
                                  semantic: semantic,
                                  onPressed: _openExternalLinkDialog,
                                ),
                                if (_toolbarSnapshot
                                    .isInsideEmptyWikiBrackets) ...[
                                  const SizedBox(width: 4),
                                  _buildPickNoteSuggestionChip(colorScheme),
                                ],
                                if (_toolbarSnapshot.activeInternalLinkTarget !=
                                    null) ...[
                                  const SizedBox(width: 4),
                                  _buildActiveInternalLinkChip(
                                    _toolbarSnapshot.activeInternalLinkTarget!,
                                    colorScheme,
                                  ),
                                  _buildToolbarActionButton(
                                    icon: Icons.swap_horiz_rounded,
                                    tooltip: 'Change internal link',
                                    isSelected: false,
                                    colorScheme: colorScheme,
                                    semantic: semantic,
                                    onPressed: _openInternalLinkPicker,
                                  ),
                                  _buildToolbarActionButton(
                                    icon: Icons.link_off_rounded,
                                    tooltip: 'Remove internal link',
                                    isSelected: false,
                                    colorScheme: colorScheme,
                                    semantic: semantic,
                                    onPressed: () => unawaited(
                                      DaywellAppFlowyEditorCommands
                                          .removeInternalLink(
                                        _editorState,
                                      ).then((_) {
                                        if (mounted && !_isDisposed) {
                                          _syncToolbarSnapshot();
                                        }
                                      }),
                                    ),
                                  ),
                                ],
                                if (_toolbarSnapshot.activeExternalLinkUrl !=
                                    null) ...[
                                  const SizedBox(width: 4),
                                  _buildActiveExternalLinkChip(colorScheme),
                                ],
                                if (_activeWriteChecklist != null) ...[
                                  _buildToolbarDivider(semantic),
                                  _buildActiveChecklistToggleChip(
                                    _activeWriteChecklist!,
                                    colorScheme,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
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
                      Row(
                        mainAxisSize: MainAxisSize.min,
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

  Widget _buildToolbarDivider(DaywellSemanticColors semantic) {
    return SizedBox(
      height: 20,
      child: VerticalDivider(
        width: SharedDesignTokens.spacingCompact,
        thickness: 1,
        color: semantic.divider,
      ),
    );
  }

  Widget _buildActiveInternalLinkChip(
    String targetTitle,
    ColorScheme colorScheme,
  ) {
    return Tooltip(
      message: 'Open linked note "$targetTitle"',
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        onTap: () => unawaited(
          _handleOpenActiveInternalLinkFromToolbar(targetTitle),
        ),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 180),
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingCompact,
            vertical: SharedDesignTokens.spacingXs,
          ),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.arrow_outward_rounded,
                size: DaywellIconSize.sm,
                color: colorScheme.onPrimaryContainer,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  'Open $targetTitle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DaywellTypography.label(
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPickNoteSuggestionChip(ColorScheme colorScheme) {
    return Tooltip(
      message: 'Choose note to link',
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        onTap: _openInternalLinkPicker,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingCompact,
            vertical: SharedDesignTokens.spacingXs,
          ),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.find_in_page_outlined,
                size: DaywellIconSize.sm,
                color: colorScheme.onPrimaryContainer,
              ),
              const SizedBox(width: 4),
              Text(
                'Pick note',
                style: DaywellTypography.label(
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveExternalLinkChip(ColorScheme colorScheme) {
    return Tooltip(
      message: 'Edit external link',
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        onTap: _openExternalLinkDialog,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 160),
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingCompact,
            vertical: SharedDesignTokens.spacingXs,
          ),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.edit_outlined,
                size: DaywellIconSize.sm,
                color: colorScheme.onPrimaryContainer,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  'Edit link',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DaywellTypography.label(
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolbarActionButton({
    required IconData icon,
    required String tooltip,
    required bool isSelected,
    required ColorScheme colorScheme,
    required DaywellSemanticColors semantic,
    Color? foregroundColor,
    required VoidCallback? onPressed,
  }) {
    return _DaywellToolbarIconButton(
      icon: icon,
      tooltip: tooltip,
      isSelected: isSelected,
      colorScheme: colorScheme,
      semantic: semantic,
      foregroundColor: foregroundColor,
      onPressed: onPressed,
    );
  }

  Widget _buildBacklinksSection({
    required List<NoteBacklinkEntry> backlinks,
    required DaywellSemanticColors semantic,
    required ColorScheme colorScheme,
  }) {
    return Container(
      padding: const EdgeInsets.only(top: SharedDesignTokens.spacingCompact),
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
              Text(
                'BACKLINKS (${backlinks.length})',
                style: DaywellTypography.caption(
                  color: semantic.textMuted,
                ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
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

class _DaywellToolbarIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool isSelected;
  final ColorScheme colorScheme;
  final DaywellSemanticColors semantic;
  final Color? foregroundColor;
  final VoidCallback? onPressed;

  const _DaywellToolbarIconButton({
    required this.icon,
    required this.tooltip,
    required this.isSelected,
    required this.colorScheme,
    required this.semantic,
    this.foregroundColor,
    required this.onPressed,
  });

  @override
  State<_DaywellToolbarIconButton> createState() =>
      _DaywellToolbarIconButtonState();
}

class _DaywellToolbarIconButtonState extends State<_DaywellToolbarIconButton> {
  late final FocusNode _focusNode = FocusNode(canRequestFocus: false);

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final resolvedColor = widget.isSelected
        ? widget.colorScheme.primary
        : enabled
            ? (widget.foregroundColor ?? widget.semantic.textSecondary)
            : widget.semantic.textMuted.withValues(alpha: 0.45);
    return IconButton(
      focusNode: _focusNode,
      icon: Icon(widget.icon, size: DaywellIconSize.md),
      color: resolvedColor,
      tooltip: widget.tooltip,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
      style: IconButton.styleFrom(
        backgroundColor:
            widget.isSelected ? widget.colorScheme.primaryContainer : null,
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        ),
      ),
      onPressed: widget.onPressed,
    );
  }
}

class _DaywellToolbarTextButton extends StatefulWidget {
  final String label;
  final String tooltip;
  final bool isSelected;
  final ColorScheme colorScheme;
  final DaywellSemanticColors semantic;
  final VoidCallback? onPressed;

  const _DaywellToolbarTextButton({
    required this.label,
    required this.tooltip,
    required this.isSelected,
    required this.colorScheme,
    required this.semantic,
    required this.onPressed,
  });

  @override
  State<_DaywellToolbarTextButton> createState() =>
      _DaywellToolbarTextButtonState();
}

class _DaywellToolbarTextButtonState extends State<_DaywellToolbarTextButton> {
  late final FocusNode _focusNode = FocusNode(canRequestFocus: false);

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final fgColor = widget.isSelected
        ? widget.colorScheme.primary
        : enabled
            ? widget.semantic.textSecondary
            : widget.semantic.textMuted.withValues(alpha: 0.45);
    return Tooltip(
      message: widget.tooltip,
      child: TextButton(
        focusNode: _focusNode,
        onPressed: widget.onPressed,
        style: TextButton.styleFrom(
          foregroundColor: fgColor,
          backgroundColor:
              widget.isSelected ? widget.colorScheme.primaryContainer : null,
          minimumSize: const Size(36, 40),
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingSm,
            vertical: SharedDesignTokens.spacingXs,
          ),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          ),
        ),
        child: Text(
          widget.label,
          style: DaywellTypography.label(color: fgColor)
              .copyWith(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
