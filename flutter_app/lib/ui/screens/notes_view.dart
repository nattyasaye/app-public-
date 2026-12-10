import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/shared_foundation.dart';
import '../../core/theme/daywell_theme.dart';
import '../../domain/calendar/calendar_models.dart';
import '../../domain/notes/calendar_notes_helpers.dart';
import '../../domain/notes/note_document_codec.dart';
import '../../domain/notes/note_folder_models.dart';
import '../../domain/notes/note_folder_tree.dart';
import '../../domain/notes/note_helpers.dart';
import '../../domain/notes/note_models.dart';
import '../../domain/notes/project_notes_helpers.dart';
import '../../domain/tasks/task_models.dart';
import '../../application/calendar/calendar_controller.dart';
import '../../application/notes/notes_controller.dart';
import '../../application/notes/notes_state.dart';
import '../../application/projects/projects_controller.dart';
import '../../application/tasks/tasks_controller.dart';
import '../../services/export/note_markdown_io_service.dart';
import '../app_state.dart';
import '../widgets/notes/notes_editor_surface.dart';
import '../widgets/notes/notes_folder_delete_modals.dart';
import '../widgets/notes/notes_folder_dialogs.dart';
import '../widgets/notes/notes_note_card.dart';
import '../widgets/notes/notes_note_folder_picker.dart';
import '../widgets/notes/notes_workspace_empty_state.dart';
import '../widgets/notes/notes_workspace_nav_panel.dart';
import '../shell/daywell_shell_routes.dart';
import '../widgets/shared_ui_widgets.dart';

typedef _NarrowEditorRouteEntry = ({
  ModalRoute<void> route,
  GlobalKey<NotesEditorSurfaceState> editorKey,
});

String _formatFolderLabel(String category) {
  return NoteDomainHelpers.formatFolderLabel(category);
}

class NotesView extends StatefulWidget {
  static const Key noteCardMoveToFolderActionKey =
      NotesNoteCardKeys.noteCardMoveToFolderActionKey;
  static const Key noteEditorOverflowMenuKey =
      NotesEditorSurfaceKeys.noteEditorOverflowMenuKey;
  static const Key noteEditorMoveToFolderActionKey =
      NotesEditorSurfaceKeys.noteEditorMoveToFolderActionKey;
  static const Key noteEditorArchiveActionKey =
      NotesEditorSurfaceKeys.noteEditorArchiveActionKey;
  static const Key noteEditorTrashActionKey =
      NotesEditorSurfaceKeys.noteEditorTrashActionKey;
  static const Key noteEditorFolderChipKey =
      NotesEditorSurfaceKeys.noteEditorFolderChipKey;
  static const Key noteMoveDialogKey =
      NotesNoteFolderPickerKeys.noteMoveDialogKey;
  static const Key noteMoveSheetKey =
      NotesNoteFolderPickerKeys.noteMoveSheetKey;
  static const Key noteMoveSubmitKey =
      NotesNoteFolderPickerKeys.noteMoveSubmitKey;
  static const Key noteMoveCancelKey =
      NotesNoteFolderPickerKeys.noteMoveCancelKey;

  static const Key folderBreadcrumbsBarKey =
      NotesNoteFolderPickerKeys.folderBreadcrumbsBarKey;
  static const Key folderBreadcrumbRootKey =
      NotesNoteFolderPickerKeys.folderBreadcrumbRootKey;
  static const Key folderEmptyStateKey =
      NotesWorkspaceEmptyStateKeys.folderEmptyStateKey;
  static const Key filtersButtonKey = ValueKey<String>('notes_filters_btn');
  static const Key filtersActiveCountKey =
      ValueKey<String>('notes_filters_active_count');

  static Key noteCardActionsKey(String noteId) =>
      NotesNoteCardKeys.noteCardActionsKey(noteId);

  static Key noteMoveOptionKey(String folderId) =>
      NotesNoteFolderPickerKeys.noteMoveOptionKey(folderId);

  static Key folderBreadcrumbItemKey(String folderId) =>
      NotesNoteFolderPickerKeys.folderBreadcrumbItemKey(folderId);

  static Key folderEmptyChildFolderKey(String folderId) =>
      NotesWorkspaceEmptyStateKeys.folderEmptyChildFolderKey(folderId);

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
  final GlobalKey<NotesEditorSurfaceState> _editorSurfaceKey =
      GlobalKey<NotesEditorSurfaceState>();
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

  GlobalKey<NotesEditorSurfaceState>? get _activeNarrowEditorKey =>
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
    final surfaceKey = GlobalKey<NotesEditorSurfaceState>();
    final route = MaterialPageRoute<void>(
      builder: (_) => NoteEditorScreen(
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
      final created = await showNestedFolderCreationDialog(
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
      final created = await showNestedFolderCreationDialog(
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
    unawaited(showNestedFolderRenameDialog(context, controller, target));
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
    unawaited(showNestedFolderMoveDialog(context, controller, target));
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
        final childToMove = await showNestedFolderDeleteBlockedModal(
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

      final result = await showNestedFolderDeleteConfirmationModal(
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
      showNotesFolderNameDialog(context, controller, oldName: oldName);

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
      final moved = await showNoteMoveToFolderPicker(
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
    showLegacyNoteMoveFolderDialog(
      context,
      controller: controller,
      note: note,
      onFlushIfSelected: () async {
        if (_isWideLayout && _selectedNoteId == note.id) {
          return await _editorSurfaceKey.currentState?.flushPendingSaves() ??
              true;
        }
        return true;
      },
      onCreateFolder: () => _showFolderNameDialog(controller),
      isContextMounted: () => mounted,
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
                NotesFolderBreadcrumbBar(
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
            masterList = NotesWorkspaceEmptyState(
              moduleState: moduleState,
              onClearFilters: () {
                _searchController.clear();
                controller.clearFilters(resetNavigation: false);
              },
              onBrowseAllNotes: controller.selectAllNotes,
              onCreateNote: ([String? folderId]) =>
                  _openNoteEditor(null, folderId),
              onOpenFolder: (String folderId) => _navigateWorkspaceDestination(
                () => controller.selectFolderDestination(folderId),
              ),
            );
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
                    itemBuilder: (_, i) {
                      final note = notes[i];
                      return NotesNoteCard(
                        key: ValueKey('note-card-${note.id}'),
                        note: note,
                        controller: controller,
                        tasksController: widget.effectiveTasksController,
                        projectsController: widget.effectiveProjectsController,
                        calendarController: widget.effectiveCalendarController,
                        isGridView: true,
                        isSelected: isWide &&
                            !_isNewDraftSelected &&
                            _selectedNoteId == note.id,
                        onTap: note.isTrashed
                            ? () => _promptRestoreTrashedNote(note)
                            : () => _openNoteEditor(note),
                        onMenuAction: (action) => unawaited(
                          _handleCardMenuAction(controller, note, action),
                        ),
                        onOpenTask: widget.onOpenTask,
                        onOpenCalendarEvent: widget.onOpenCalendarEvent,
                      );
                    },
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
                  itemBuilder: (_, i) {
                    final note = notes[i];
                    return Center(
                      key: ValueKey('note-card-${note.id}'),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth:
                              SharedDesignTokens.breakpointMaxContentWidth,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.only(
                            bottom: SharedDesignTokens.spacingSm,
                          ),
                          child: NotesNoteCard(
                            note: note,
                            controller: controller,
                            tasksController: widget.effectiveTasksController,
                            projectsController:
                                widget.effectiveProjectsController,
                            calendarController:
                                widget.effectiveCalendarController,
                            isGridView: false,
                            isSelected: isWide &&
                                !_isNewDraftSelected &&
                                _selectedNoteId == note.id,
                            onTap: note.isTrashed
                                ? () => _promptRestoreTrashedNote(note)
                                : () => _openNoteEditor(note),
                            onMenuAction: (action) => unawaited(
                              _handleCardMenuAction(controller, note, action),
                            ),
                            onOpenTask: widget.onOpenTask,
                            onOpenCalendarEvent: widget.onOpenCalendarEvent,
                          ),
                        ),
                      ),
                    );
                  },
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

    return NotesEditorSurface(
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
}
