import 'dart:async';
import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../application/calendar/calendar_controller.dart';
import '../../../application/notes/notes_controller.dart';
import '../../../application/projects/projects_controller.dart';
import '../../../application/tasks/tasks_controller.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/notes/note_document_codec.dart';
import '../../../domain/notes/note_folder_models.dart';
import '../../../domain/notes/note_helpers.dart';
import '../../../domain/notes/note_links.dart';
import '../../../domain/notes/note_models.dart';
import '../../../domain/notes/project_notes_helpers.dart';
import '../../../domain/tasks/task_models.dart';
import '../../../services/export/note_markdown_io_service.dart';
import '../shared_ui_widgets.dart';
import 'appflowy_markdown_codec.dart';
import 'daywell_appflowy_note_editor.dart';
import 'daywell_notes_formatting_toolbar.dart';
import 'notes_editor_modals.dart';
import 'notes_folder_dialogs.dart';
import 'notes_note_folder_picker.dart';

abstract final class NotesEditorSurfaceKeys {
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
  static const Key noteEditorZoomControlsKey =
      ValueKey<String>('notes_editor_zoom_controls');
  static const Key noteEditorZoomOutButtonKey =
      ValueKey<String>('notes_editor_zoom_out');
  static const Key noteEditorZoomResetButtonKey =
      ValueKey<String>('notes_editor_zoom_reset');
  static const Key noteEditorZoomInButtonKey =
      ValueKey<String>('notes_editor_zoom_in');
}

/// Composed [TextScaler] that multiplies an ambient system [TextScaler] by a
/// bounded Notes zoom percentage while preserving non-linear accessibility
/// scaling curves.
class DaywellNotesZoomTextScaler extends TextScaler {
  final TextScaler base;
  final int zoomPercent;

  const DaywellNotesZoomTextScaler({
    required this.base,
    required this.zoomPercent,
  });

  double get _factor => zoomPercent / 100.0;

  @override
  double scale(double fontSize) => base.scale(fontSize) * _factor;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => base.scale(1.0) * _factor;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DaywellNotesZoomTextScaler &&
        other.base == base &&
        other.zoomPercent == zoomPercent;
  }

  @override
  int get hashCode => Object.hash(base, zoomPercent);
}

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

class NoteEditorScreen extends StatelessWidget {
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

  const NoteEditorScreen({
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
    this.editorSurfaceKey,
    this.onSelectInternalNote,
  });

  @override
  Widget build(BuildContext context) {
    return NotesEditorSurface(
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

class NotesEditorSurface extends StatefulWidget {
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

  const NotesEditorSurface({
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
  State<NotesEditorSurface> createState() => NotesEditorSurfaceState();
}

class NotesEditorSurfaceState extends State<NotesEditorSurface>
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
  int _bodyFocusDismissNonce = 0;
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
  bool _showOrganizePanel = false;
  final FocusNode _titleFocusNode = FocusNode(debugLabel: 'daywell_note_title');
  final ScrollController _editorScrollController = ScrollController();
  int _lastControllerReloadEpoch = 0;
  String? _lastPersistedSignature;

  String? get noteId => _noteId;

  String? get folderId => _folderId;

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

  void _dismissBodyFocusAndKeyboard() {
    if (!mounted || _isDisposed) return;
    final double? savedOffset = _editorScrollController.hasClients
        ? _editorScrollController.offset
        : null;
    if (!_editorState.isDisposed) {
      final keyboardService = _editorState.service.keyboardService;
      if (keyboardService != null) {
        try {
          keyboardService.closeKeyboard();
        } on UnimplementedError catch (_) {
          // Ignore on desktop platforms where mobile IME close is stubbed.
        }
        keyboardService.disable();
      }
    }
    unawaited(
      SystemChannels.textInput
          .invokeMethod<void>('TextInput.hide')
          .catchError((Object _) {}),
    );
    final FocusScopeNode surfaceScope = FocusScope.of(context);
    final FocusNode? currentFocus = FocusManager.instance.primaryFocus;
    var shouldDismissEditorFocus =
        !_editorState.isDisposed && _editorState.selection != null;
    if (currentFocus != null &&
        currentFocus != surfaceScope &&
        currentFocus.ancestors.contains(surfaceScope)) {
      FocusScopeNode? outerScope;
      for (final FocusNode ancestor in currentFocus.ancestors) {
        if (ancestor == surfaceScope) {
          break;
        }
        if (ancestor is FocusScopeNode) {
          outerScope = ancestor;
        }
      }
      if (outerScope != null && !identical(currentFocus, outerScope)) {
        currentFocus.unfocus();
      }
      if (outerScope != null) {
        shouldDismissEditorFocus = true;
        outerScope.descendantsAreFocusable = false;
        outerScope.canRequestFocus = false;
        outerScope.unfocus();
      } else {
        if (!identical(currentFocus, _titleFocusNode)) {
          shouldDismissEditorFocus = true;
        }
        currentFocus.unfocus();
      }
    } else if (_titleFocusNode.hasFocus) {
      _titleFocusNode.unfocus();
    }
    if (!_editorState.isDisposed && _editorState.selection != null) {
      _editorState.updateSelectionWithReason(
        null,
        reason: SelectionUpdateReason.uiEvent,
      );
    }
    if ((_requestBodyAutoFocus || shouldDismissEditorFocus) &&
        mounted &&
        !_isDisposed) {
      setState(() {
        _requestBodyAutoFocus = false;
        if (shouldDismissEditorFocus) {
          _bodyFocusDismissNonce++;
        }
      });
    }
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
    if (!mounted || _isDisposed) {
      return false;
    }
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      return false;
    }
    final hasActiveInputFocus = _titleFocusNode.hasFocus ||
        (!_editorState.isDisposed && _editorState.selection != null) ||
        FocusManager.instance.primaryFocus != null;
    if (!hasActiveInputFocus) {
      return false;
    }
    _dismissBodyFocusAndKeyboard();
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
    _bodyFocusDismissNonce = 0;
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
  void didUpdateWidget(covariant NotesEditorSurface oldWidget) {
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
        builder: (_) => NoteTaskPickerSheet(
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
        builder: (_) => NoteCalendarEventPickerSheet(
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
        builder: (_) => NoteProjectPickerSheet(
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
      preserveSelection:
          !_editorState.isDisposed && _editorState.selection != null,
    );
    if (!toggled || !mounted || _isDisposed) return;
    final nextSnapshot =
        DaywellAppFlowyEditorCommands.inspectSelection(_editorState);
    if (!_toolbarSnapshot.sameUiState(nextSnapshot)) {
      setState(() => _toolbarSnapshot = nextSnapshot);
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
    if (!mounted || _isDisposed) return;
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
        builder: (_) => NoteInternalLinkPickerSheet(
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
        builder: (_) => NoteExternalLinkDialog(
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
    final created = await showNotesFolderNameDialog(
      context,
      widget.controller,
    );
    if (created == null || !mounted || _isDisposed) return;
    setState(() => _category = created);
    _markDirty();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Moved to new folder "${NoteDomainHelpers.formatFolderLabel(created)}"',
        ),
      ),
    );
  }

  Future<void> _handleMoveToFolderFromEditor() async {
    if (!widget.controller.hasFolderRepository) return;
    final activeNoteId = _noteId;
    if (activeNoteId == null) {
      final chosenFolderId = await showNoteDraftFolderPicker(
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

    final moved = await showNoteMoveToFolderPicker(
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
        builder: (_) => NoteAddTagDialog(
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
        builder: (_) => NoteEditorScreen(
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

    showAmbiguousInternalLinkChooserDialog(
      context,
      targetTitle: targetTitle,
      activeMatches: activeMatches,
      onSelectNote: (NoteEntity match) => unawaited(_openInternalNote(match)),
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
                key: NotesEditorSurfaceKeys.noteEditorFolderChipKey,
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
                        NoteDomainHelpers.formatFolderLabel(cat),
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
              key: NotesEditorSurfaceKeys.noteEditorOverflowMenuKey,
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
                    key: NotesEditorSurfaceKeys.noteEditorMoveToFolderActionKey,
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
                    key: NotesEditorSurfaceKeys.noteEditorArchiveActionKey,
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
                    key: NotesEditorSurfaceKeys.noteEditorTrashActionKey,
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
                if (!widget.isEmbedded && isArchivedNote)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(
                      editorHorizGutter,
                      SharedDesignTokens.spacingSm,
                      editorHorizGutter,
                      SharedDesignTokens.spacingXs,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: DaywellStatusBadge(
                        label: 'Archived',
                        tone: DaywellStatusTone.warning,
                        showIcon: false,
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
                                bottom: SharedDesignTokens.spacingXs,
                              ),
                              child: Divider(
                                height: 1,
                                indent: editorHorizGutter,
                                endIndent: editorHorizGutter,
                                color: semantic.divider,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: editorHorizGutter,
                              ),
                              child: _buildZoomControls(
                                zoomPercent: widget.controller.zoomPercent,
                                semantic: semantic,
                                colorScheme: colorScheme,
                              ),
                            ),
                            Builder(
                              builder: (BuildContext shortcutContext) {
                                final isApple =
                                    Theme.of(shortcutContext).platform ==
                                            TargetPlatform.macOS ||
                                        Theme.of(shortcutContext).platform ==
                                            TargetPlatform.iOS;
                                final baseMediaQuery =
                                    MediaQuery.of(shortcutContext);
                                final zoomPercent =
                                    widget.controller.zoomPercent;
                                final effectiveTextScaler = zoomPercent ==
                                        NotesController.defaultZoomPercent
                                    ? baseMediaQuery.textScaler
                                    : DaywellNotesZoomTextScaler(
                                        base: baseMediaQuery.textScaler,
                                        zoomPercent: zoomPercent,
                                      );
                                final editorSurface = MediaQuery(
                                  data: baseMediaQuery.copyWith(
                                    textScaler: effectiveTextScaler,
                                  ),
                                  child: DaywellAppFlowyNoteEditor(
                                    key: ValueKey<EditorState>(_editorState),
                                    editorState: _editorState,
                                    editable: true,
                                    placeholderText:
                                        'Start writing (English & Amharic / ፊደል)...',
                                    autoFocus: _requestBodyAutoFocus,
                                    focusRequestToken: _bodyFocusRequestNonce,
                                    focusDismissToken: _bodyFocusDismissNonce,
                                    notes: liveNotesForInternalLinks,
                                    onToggleTodoNode: _handleToggleTodoNode,
                                    onOpenInternalNote: (note) =>
                                        unawaited(_openInternalNote(note)),
                                    onOpenAmbiguousInternalLink:
                                        _openAmbiguousInternalLinkChooser,
                                    onMissingInternalLink:
                                        _handleMissingInternalLink,
                                    onOpenExternalUrl: _handleOpenExternalUrl,
                                    onTapBodyToEdit: null,
                                    onEditableSurfaceTapped:
                                        _handleBodySurfaceTapped,
                                    onPinchStart:
                                        widget.controller.beginPinchZoom,
                                    onPinchUpdate:
                                        widget.controller.updatePinchZoom,
                                    onPinchEnd: widget.controller.endPinchZoom,
                                    viewportHeight: editorViewportHeight,
                                  ),
                                );
                                return CallbackShortcuts(
                                  bindings: <ShortcutActivator, VoidCallback>{
                                    const SingleActivator(
                                      LogicalKeyboardKey.escape,
                                    ): _dismissBodyFocusAndKeyboard,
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
                  onToggleUnderline: () => unawaited(_handleToggleUnderline()),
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
                  onOpenActiveExternalLink: _handleOpenExternalUrl,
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

  Widget _buildZoomControls({
    required int zoomPercent,
    required DaywellSemanticColors semantic,
    required ColorScheme colorScheme,
  }) {
    final bool canZoomOut = zoomPercent > NotesController.minZoomPercent;
    final bool canZoomIn = zoomPercent < NotesController.maxZoomPercent;
    final bool isDefault = zoomPercent == NotesController.defaultZoomPercent;

    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Wrap(
        key: NotesEditorSurfaceKeys.noteEditorZoomControlsKey,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: SharedDesignTokens.spacingXs,
        children: [
          DaywellIconButton(
            key: NotesEditorSurfaceKeys.noteEditorZoomOutButtonKey,
            icon: Icons.remove_rounded,
            iconSize: DaywellIconSize.sm,
            tooltip: 'Zoom out note content',
            semanticLabel: 'Zoom out note content',
            onPressed: canZoomOut ? widget.controller.zoomOut : null,
          ),
          Semantics(
            button: true,
            label: isDefault
                ? 'Note zoom 100 percent'
                : 'Reset note zoom to 100 percent. Currently $zoomPercent percent.',
            child: Tooltip(
              message: isDefault
                  ? 'Note zoom is 100%'
                  : 'Reset note zoom to 100%',
              child: TextButton(
                key: NotesEditorSurfaceKeys.noteEditorZoomResetButtonKey,
                onPressed: widget.controller.resetZoom,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48.0, 48.0),
                  padding: const EdgeInsets.symmetric(
                    horizontal: SharedDesignTokens.spacingSm,
                  ),
                  foregroundColor:
                      isDefault ? semantic.textSecondary : colorScheme.primary,
                ),
                child: ExcludeSemantics(
                  child: Text(
                    '$zoomPercent%',
                    style: DaywellTypography.label(
                      color: isDefault
                          ? semantic.textSecondary
                          : colorScheme.primary,
                    ).copyWith(
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          DaywellIconButton(
            key: NotesEditorSurfaceKeys.noteEditorZoomInButtonKey,
            icon: Icons.add_rounded,
            iconSize: DaywellIconSize.sm,
            tooltip: 'Zoom in note content',
            semanticLabel: 'Zoom in note content',
            onPressed: canZoomIn ? widget.controller.zoomIn : null,
          ),
        ],
      ),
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
