import 'dart:async';
import 'package:flutter/foundation.dart';

import '../../core/date/shared_date.dart';
import '../../domain/notes/note_contracts.dart';
import '../../domain/notes/note_folder_models.dart';
import '../../domain/notes/note_folder_tree.dart';
import '../../domain/notes/note_helpers.dart';
import '../../domain/notes/note_models.dart';
import 'notes_nested_folder_coordinator.dart';
import 'notes_quick_access_coordinator.dart';
import 'notes_state.dart';
import 'notes_workflow_coordinator.dart';

/// Module-scoped application controller for Daywell Notes & Knowledge management.
///
/// Sole runtime owner of Notes module state and sole `ChangeNotifier`. Coordinates
/// serialized SQLite persistence via [INotesRepository] and [INotesFolderRepository],
/// delegating workflow implementation to module-scoped collaborators.
class NotesController extends ChangeNotifier {
  static const String customFoldersSettingKey = 'notes_custom_folders';
  static const String recentOpenedIdsCacheKey = 'local_cache_notes_recent_ids';
  static const String pinnedFolderIdsCacheKey =
      'local_cache_notes_pinned_folder_ids';
  static const String zoomPercentCacheKey = 'local_cache_notes_zoom_percent';
  static const int minZoomPercent = 80;
  static const int maxZoomPercent = 200;
  static const int defaultZoomPercent = 100;
  static const int zoomStepPercent = 10;
  static const int maxRecentOpenedNotes = 20;
  static const int maxPinnedFolders = 5;
  static const Duration recentOpenedThrottleWindow = Duration(seconds: 60);

  /// Clamps and snaps an interactive zoom target to the approved 80–200% range
  /// in 10 percentage point steps.
  static int clampZoomPercent(int rawPercent) {
    final clamped = rawPercent.clamp(minZoomPercent, maxZoomPercent).toInt();
    final stepped = ((clamped / zoomStepPercent).round()) * zoomStepPercent;
    return stepped.clamp(minZoomPercent, maxZoomPercent).toInt();
  }

  /// Parses a persisted zoom value, returning `null` if missing, malformed,
  /// non-finite, or outside the approved 80–200% range.
  static int? tryParseStoredZoomPercent(Object? raw) {
    if (raw == null) return null;
    final num? parsed;
    if (raw is num) {
      parsed = raw;
    } else if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return null;
      parsed = num.tryParse(trimmed);
    } else {
      return null;
    }
    if (parsed == null || !parsed.isFinite) return null;
    if (parsed < minZoomPercent || parsed > maxZoomPercent) return null;
    final stepped = ((parsed / zoomStepPercent).round()) * zoomStepPercent;
    return stepped.clamp(minZoomPercent, maxZoomPercent).toInt();
  }

  /// Normalizes a persisted zoom value, falling back to [defaultZoomPercent]
  /// (100%) when missing, malformed, or out of range.
  static int normalizeStoredZoomPercent(Object? raw) =>
      tryParseStoredZoomPercent(raw) ?? defaultZoomPercent;

  final INotesRepository _repository;
  final INotesFolderRepository? _folderRepository;
  final NotesWorkflowCoordinator _workflowCoordinator;
  final DateTime Function() _nowUtcProvider;
  final Future<int?> Function()? _loadZoomPercent;
  final Future<void> Function(int zoomPercent)? _saveZoomPercent;
  late final NotesQuickAccessCoordinator _quickAccessCoordinator;
  late final NotesNestedFolderCoordinator _nestedFolderCoordinator;

  NotesModuleState _state;
  Future<void>? _mutationQueue;
  bool _isDisposed = false;
  int _reloadEpoch = 0;
  int? _lastPersistedZoomPercent;
  int? _pinchBaseZoomPercent;

  NotesController({
    required INotesRepository repository,
    INotesFolderRepository? folderRepository,
    NotesModuleState? initialState,
    Future<List<String>> Function()? loadCustomFolders,
    Future<void> Function(List<String> folders)? saveCustomFolders,
    Future<List<String>> Function()? loadRecentOpenedIds,
    Future<void> Function(List<String> noteIds)? saveRecentOpenedIds,
    Future<List<String>> Function()? loadPinnedFolderIds,
    Future<void> Function(List<String> folderIds)? savePinnedFolderIds,
    Future<int?> Function()? loadZoomPercent,
    Future<void> Function(int zoomPercent)? saveZoomPercent,
    DateTime Function()? nowUtcProvider,
  })  : _repository = repository,
        _folderRepository = _resolveFolderRepo(repository, folderRepository),
        _workflowCoordinator = NotesWorkflowCoordinator(repository: repository),
        _nowUtcProvider = nowUtcProvider ?? EthiopiaClock.nowUtc,
        _loadZoomPercent = loadZoomPercent,
        _saveZoomPercent = saveZoomPercent,
        _state = (initialState ?? const NotesModuleState()).copyWith(
          zoomPercent: normalizeStoredZoomPercent(
            (initialState ?? const NotesModuleState()).zoomPercent,
          ),
        ) {
    _quickAccessCoordinator = NotesQuickAccessCoordinator(
      repository: _repository,
      folderRepository: _folderRepository,
      loadCustomFolders: loadCustomFolders,
      saveCustomFolders: saveCustomFolders,
      loadRecentOpenedIds: loadRecentOpenedIds,
      saveRecentOpenedIds: saveRecentOpenedIds,
      loadPinnedFolderIds: loadPinnedFolderIds,
      savePinnedFolderIds: savePinnedFolderIds,
      nowUtcProvider: _nowUtcProvider,
      safeFetchFolders: (folderRepo) =>
          _nestedFolderCoordinator.safeFetchFolders(folderRepo),
      maxRecentOpenedNotes: maxRecentOpenedNotes,
      maxPinnedFolders: maxPinnedFolders,
      recentOpenedThrottleWindow: recentOpenedThrottleWindow,
    );
    _nestedFolderCoordinator = NotesNestedFolderCoordinator(
      repository: _repository,
      folderRepository: _folderRepository,
      normalizePinnedFolderIds:
          _quickAccessCoordinator.normalizePinnedFolderIds,
      upsertInState: _workflowCoordinator.upsertInState,
    );
  }

  static INotesFolderRepository? _resolveFolderRepo(
    INotesRepository repository,
    INotesFolderRepository? folderRepository,
  ) {
    if (folderRepository != null) return folderRepository;
    final Object candidate = repository;
    return candidate is INotesFolderRepository ? candidate : null;
  }

  NotesModuleState get state => _state;
  int get reloadEpoch => _reloadEpoch;
  DateTime get nowUtc => _nowUtcProvider().toUtc();
  bool get hasFolderRepository => _folderRepository != null;
  List<NoteEntity> get recentlyOpenedNotes => _state.recentlyOpenedNotes;
  List<NoteFolderEntity> get pinnedFolders => _state.pinnedFolders;
  int get zoomPercent => _state.zoomPercent;
  bool get canZoomOut => _state.zoomPercent > minZoomPercent;
  bool get canZoomIn => _state.zoomPercent < maxZoomPercent;

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final previous = _mutationQueue;
    final turnCompleted = Completer<void>();
    final turnFuture = turnCompleted.future;
    _mutationQueue = turnFuture;

    Future<T> runAction() {
      return Future<T>.sync(action).whenComplete(() {
        if (!turnCompleted.isCompleted) turnCompleted.complete();
        if (identical(_mutationQueue, turnFuture)) _mutationQueue = null;
      });
    }

    if (previous == null) return runAction();
    return previous.then(
      (_) => runAction(),
      onError: (Object _) => runAction(),
    );
  }

  void _commit(NotesModuleState nextState, {bool notify = true}) {
    _state = nextState;
    if (notify) notifyListeners();
  }

  // --- Presentation / Filter Controls ---

  void setSearchQuery(String query) =>
      _commit(_state.copyWith(searchQuery: query));

  void setCategoryFilter(String category) {
    final normalized = category == 'all'
        ? 'all'
        : NoteDomainHelpers.normalizeFlutterCategory(category);
    _commit(_state.copyWith(categoryFilter: normalized));
  }

  void setTagFilter(String tag) {
    final trimmed = tag.trim();
    final normalized =
        (trimmed.isEmpty || trimmed.toLowerCase() == 'all') ? 'all' : trimmed;
    _commit(_state.copyWith(tagFilter: normalized));
  }

  void setDateFilter(String dateFilter) {
    final parsed = NoteDomainHelpers.parseDateFilterMode(dateFilter);
    _commit(_state.copyWith(
      dateFilter: NoteDomainHelpers.dateFilterKey(parsed),
    ));
  }

  void setSectionFilter(String section) {
    switch (section) {
      case 'archive':
        selectArchive();
        return;
      case 'trash':
        selectTrash();
        return;
      case 'favorites':
        selectFavorites();
        return;
      case 'recent':
        selectRecentlyOpened();
        return;
      case 'pinned':
        _commit(_state.copyWith(
          sectionFilter: 'pinned',
          clearSelectedFolder: true,
          includeSubfolderNotes: false,
        ));
        return;
      default:
        _commit(_state.copyWith(sectionFilter: section));
        return;
    }
  }

  void setSortBy(String sortBy) => _commit(_state.copyWith(sortBy: sortBy));

  void toggleGridView() =>
      _commit(_state.copyWith(isGridView: !_state.isGridView));

  Future<void> _persistZoomPercentSafely(int zoomPercent) async {
    final saver = _saveZoomPercent;
    if (saver == null) return;
    try {
      await saver(zoomPercent);
    } catch (_) {
      // Device-local zoom preference failures must never block note workflows.
    }
  }

  /// Updates the note content zoom percentage within [minZoomPercent]..[maxZoomPercent]
  /// (stepped by [zoomStepPercent]) without modifying note entities or autosave state.
  void setZoomPercent(int nextZoomPercent) {
    final normalized = clampZoomPercent(nextZoomPercent);
    _pinchBaseZoomPercent = null;
    if (normalized == _state.zoomPercent) return;
    _commit(_state.copyWith(zoomPercent: normalized));
    _lastPersistedZoomPercent = normalized;
    unawaited(_persistZoomPercentSafely(normalized));
  }

  /// Anchors a pinch-to-zoom gesture to the current zoom percentage without
  /// resetting to 100% or writing to persistent storage.
  void beginPinchZoom() {
    _pinchBaseZoomPercent = _state.zoomPercent;
    _lastPersistedZoomPercent ??= _state.zoomPercent;
  }

  /// Responsively updates zoom state during an active pinch gesture using the
  /// existing 80%–200% bounds and 10-percentage-point steps without writing to
  /// AppSettings on every pointer update.
  void updatePinchZoom(double scale) {
    if (!scale.isFinite || scale <= 0) return;
    final base = _pinchBaseZoomPercent ?? _state.zoomPercent;
    final target = clampZoomPercent((base * scale).round());
    if (target == _state.zoomPercent) return;
    _commit(_state.copyWith(zoomPercent: target));
  }

  /// Completes a pinch-to-zoom gesture, persisting the final zoom percentage
  /// once if it changed since the last persisted value.
  void endPinchZoom() {
    final current = _state.zoomPercent;
    final shouldPersist =
        _pinchBaseZoomPercent != null && current != _lastPersistedZoomPercent;
    _pinchBaseZoomPercent = null;
    if (!shouldPersist) return;
    _lastPersistedZoomPercent = current;
    unawaited(_persistZoomPercentSafely(current));
  }

  void zoomOut() => setZoomPercent(_state.zoomPercent - zoomStepPercent);

  void zoomIn() => setZoomPercent(_state.zoomPercent + zoomStepPercent);

  void resetZoom() => setZoomPercent(defaultZoomPercent);

  /// Toggles expansion for [folderId] only, leaving all other expanded folders
  /// and active selection/filters untouched.
  void toggleFolderExpanded(String folderId) {
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) return;
    final next = Set<String>.from(_state.expandedFolderIds);
    if (!next.remove(cleanId)) next.add(cleanId);
    _commit(_state.copyWith(expandedFolderIds: Set<String>.unmodifiable(next)));
  }

  /// Explicitly expands or collapses [folderId] without affecting siblings or
  /// unrelated branches.
  void setFolderExpanded(String folderId, bool expanded) {
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) return;
    if (_state.expandedFolderIds.contains(cleanId) == expanded) return;
    final next = Set<String>.from(_state.expandedFolderIds);
    if (expanded) {
      next.add(cleanId);
    } else {
      next.remove(cleanId);
    }
    _commit(_state.copyWith(expandedFolderIds: Set<String>.unmodifiable(next)));
  }

  void expandFolder(String folderId) => setFolderExpanded(folderId, true);

  void collapseFolder(String folderId) => setFolderExpanded(folderId, false);

  /// Expands all ancestors of [folderId] so nested destinations are visible.
  void expandFolderAncestors(String folderId) {
    final next = _nestedFolderCoordinator.withAncestorsExpanded(
      _state.expandedFolderIds,
      folderId,
      _state.folders,
    );
    if (identical(next, _state.expandedFolderIds)) return;
    _commit(_state.copyWith(expandedFolderIds: next));
  }

  void setSelectedFolder(String? folderId, {bool? includeSubfolders}) {
    final trimmed = folderId?.trim();
    final normalized = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    final nextExpanded = _nestedFolderCoordinator.withAncestorsExpanded(
      _state.expandedFolderIds,
      normalized,
      _state.folders,
    );
    _commit(_state.copyWith(
      selectedFolderId: normalized,
      clearSelectedFolder: normalized == null,
      includeSubfolderNotes: includeSubfolders ?? _state.includeSubfolderNotes,
      expandedFolderIds: nextExpanded,
    ));
  }

  void setIncludeSubfolderNotes(bool includeSubfolders) =>
      _commit(_state.copyWith(includeSubfolderNotes: includeSubfolders));

  void _selectWorkspaceSection(String section, {String? sortBy}) {
    _commit(_state.copyWith(
      sectionFilter: section,
      categoryFilter: 'all',
      clearSelectedFolder: true,
      includeSubfolderNotes: false,
      sortBy: sortBy,
    ));
  }

  void selectAllNotes() => _selectWorkspaceSection('active');

  void selectFavorites() => _selectWorkspaceSection('favorites');

  void selectRecentlyOpened() =>
      _selectWorkspaceSection('recent', sortBy: 'recent');

  void selectArchive() => _selectWorkspaceSection('archive');

  void selectTrash() => _selectWorkspaceSection('trash');

  void selectFolderDestination(
    String folderId, {
    bool includeSubfolders = false,
  }) {
    final trimmed = folderId.trim();
    if (trimmed.isEmpty) {
      selectAllNotes();
      return;
    }
    final nextExpanded = _nestedFolderCoordinator.withAncestorsExpanded(
      _state.expandedFolderIds,
      trimmed,
      _state.folders,
    );
    _commit(_state.copyWith(
      sectionFilter: 'active',
      categoryFilter: 'all',
      selectedFolderId: trimmed,
      includeSubfolderNotes: includeSubfolders,
      expandedFolderIds: nextExpanded,
    ));
  }

  void clearFilters({bool resetNavigation = true}) {
    _commit(_state.copyWith(
      searchQuery: '',
      categoryFilter: 'all',
      clearSelectedFolder: resetNavigation,
      includeSubfolderNotes: resetNavigation ? false : null,
      tagFilter: 'all',
      dateFilter: 'all',
      sectionFilter: resetNavigation ? 'active' : null,
      sortBy: 'recent',
    ));
  }

  // --- Nested Folder Hierarchy Read Helpers (Stage 3C.1) ---

  NoteFolderEntity? getFolderById(String folderId) =>
      _state.findFolderById(folderId);

  List<NoteFolderTreeNode> getFolderTree() => _state.folderTree;

  List<FlattenedNoteFolder> getFlattenedFolders() => _state.flattenedFolders;

  List<NoteFolderEntity> getChildFolders(String? parentId) =>
      _state.childFoldersOf(parentId);

  List<NoteFolderEntity> getFolderBreadcrumbs(String folderId) =>
      _state.folderBreadcrumbs(folderId);

  List<NoteEntity> getNotesInFolder(
    String folderId, {
    bool includeSubfolders = false,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) =>
      _state.notesInFolder(
        folderId,
        includeSubfolders: includeSubfolders,
        includeArchived: includeArchived,
        includeTrashed: includeTrashed,
      );

  // --- Quick Access Caches (Pinned Folders & Recently Opened History) ---

  Future<({bool ok, String? errorMessage})> _runPinFolder(
    String folderId,
  ) async {
    final outcome = await _quickAccessCoordinator.pinFolder(_state, folderId);
    _commit(outcome.state, notify: outcome.notify);
    if (outcome.idsToPersist != null) {
      await _quickAccessCoordinator.persistPinnedFolderIdsSafely(
        outcome.idsToPersist!,
      );
    }
    return (ok: outcome.ok, errorMessage: outcome.errorMessage);
  }

  Future<({bool ok, String? errorMessage})> _runUnpinFolder(
    String folderId,
  ) async {
    final outcome = _quickAccessCoordinator.unpinFolder(_state, folderId);
    _commit(outcome.state, notify: outcome.notify);
    if (outcome.idsToPersist != null) {
      await _quickAccessCoordinator.persistPinnedFolderIdsSafely(
        outcome.idsToPersist!,
      );
    }
    return (ok: outcome.ok, errorMessage: outcome.errorMessage);
  }

  Future<({bool ok, String? errorMessage})> pinFolder(String folderId) =>
      _enqueue(() => _runPinFolder(folderId));

  Future<({bool ok, String? errorMessage})> unpinFolder(String folderId) =>
      _enqueue(() => _runUnpinFolder(folderId));

  Future<({bool ok, bool isPinned, String? errorMessage})> togglePinFolder(
    String folderId,
  ) {
    return _enqueue(() async {
      final cleanId = folderId.trim();
      final res = _state.isFolderPinned(cleanId)
          ? await _runUnpinFolder(cleanId)
          : await _runPinFolder(cleanId);
      return (
        ok: res.ok,
        isPinned: _state.isFolderPinned(cleanId),
        errorMessage: res.errorMessage,
      );
    });
  }

  Future<void> _pruneRecentOpenedIds(Set<String> removedIds) async {
    final pruned = _quickAccessCoordinator.pruneRecentOpenedIdsInState(
      _state,
      removedIds,
    );
    _state = pruned.state;
    if (pruned.idsToPersist != null) {
      await _quickAccessCoordinator.persistRecentOpenedIdsSafely(
        pruned.idsToPersist!,
      );
    }
  }

  Future<bool> recordNoteOpened(String noteId) async {
    final outcome =
        _quickAccessCoordinator.prepareRecordNoteOpened(_state, noteId);
    _state = outcome.state;
    if (outcome.persistBeforeNotify && outcome.idsToPersist != null) {
      await _quickAccessCoordinator.persistRecentOpenedIdsSafely(
        outcome.idsToPersist!,
      );
    }
    if (outcome.notify) notifyListeners();
    if (!outcome.persistBeforeNotify && outcome.idsToPersist != null) {
      await _quickAccessCoordinator.persistRecentOpenedIdsSafely(
        outcome.idsToPersist!,
      );
    }
    return outcome.recorded;
  }

  Future<void> removeFromRecentlyOpened(String noteId) async {
    final outcome =
        _quickAccessCoordinator.prepareRemoveFromRecentlyOpened(_state, noteId);
    _state = outcome.state;
    if (outcome.idsToPersist != null) {
      await _quickAccessCoordinator.persistRecentOpenedIdsSafely(
        outcome.idsToPersist!,
      );
    }
    if (outcome.notify) notifyListeners();
  }

  Future<void> reconcileRecentlyOpenedNotes() async {
    final outcome =
        _quickAccessCoordinator.prepareReconcileRecentlyOpenedNotes(_state);
    if (!outcome.notify) return;
    _commit(outcome.state);
    if (outcome.idsToPersist != null) {
      await _quickAccessCoordinator.persistRecentOpenedIdsSafely(
        outcome.idsToPersist!,
      );
    }
  }

  Future<int> _loadStoredZoomPercentSafely() async {
    final loader = _loadZoomPercent;
    if (loader == null) return normalizeStoredZoomPercent(_state.zoomPercent);
    try {
      return normalizeStoredZoomPercent(await loader());
    } catch (_) {
      return defaultZoomPercent;
    }
  }

  // --- Loading, Initialization & Restore Sync ---

  Future<void> loadNotes({bool fromRestore = false}) {
    return _enqueue(() async {
      _commit(_state.copyWith(isLoading: true, clearError: true));
      try {
        final persisted = await _repository.getNotes(
          includeArchived: true,
          includeTrashed: true,
        );
        final loadedFolders = _folderRepository != null
            ? _nestedFolderCoordinator
                .sortFolders(await _folderRepository.getFolders())
            : _state.folders;
        final loadedCustomFolders = await _quickAccessCoordinator
            .loadCustomFoldersOrKeep(_state.customFolders);
        final recentResult =
            await _quickAccessCoordinator.loadAndReconcileRecentOpenedIds(
          currentIds: _state.recentlyOpenedNoteIds,
          persistedNotes: persisted,
        );
        final pinnedResult =
            await _quickAccessCoordinator.loadAndReconcilePinnedFolderIds(
          currentIds: _state.pinnedFolderIds,
          loadedFolders: _folderRepository != null ? loadedFolders : null,
        );
        final clearSelection = _folderRepository != null &&
            _nestedFolderCoordinator.shouldClearSelectedFolder(
              _state.selectedFolderId,
              loadedFolders,
            );
        final nextExpanded =
            _nestedFolderCoordinator.reconcileExpandedFolderIds(
          current: _state.expandedFolderIds,
          folders: loadedFolders,
          selectedFolderId: clearSelection ? null : _state.selectedFolderId,
          pruneMissing: _folderRepository != null,
        );
        final loadedZoomPercent = await _loadStoredZoomPercentSafely();
        _lastPersistedZoomPercent = loadedZoomPercent;
        _pinchBaseZoomPercent = null;
        _state = _state.copyWith(
          notes: List<NoteEntity>.unmodifiable(persisted),
          folders: loadedFolders,
          clearSelectedFolder: clearSelection,
          expandedFolderIds: nextExpanded,
          customFolders: loadedCustomFolders,
          recentlyOpenedNoteIds: recentResult.ids,
          pinnedFolderIds: pinnedResult.ids,
          zoomPercent: loadedZoomPercent,
          isLoading: false,
          clearError: true,
        );
        if (recentResult.idsToPersist != null) {
          await _quickAccessCoordinator.persistRecentOpenedIdsSafely(
            recentResult.idsToPersist!,
          );
        }
        if (pinnedResult.idsToPersist != null) {
          await _quickAccessCoordinator.persistPinnedFolderIdsSafely(
            pinnedResult.idsToPersist!,
          );
        }
        if (fromRestore) _reloadEpoch++;
      } catch (e) {
        _state = _state.copyWith(isLoading: false, errorMessage: e.toString());
      }
      notifyListeners();
    });
  }

  Future<List<NoteFolderEntity>> loadFolders() {
    return _enqueue(() async {
      final outcome = await _nestedFolderCoordinator.loadFolders(_state);
      _state = outcome.state;
      if (outcome.pinnedIdsToPersist != null) {
        await _quickAccessCoordinator.persistPinnedFolderIdsSafely(
          outcome.pinnedIdsToPersist!,
        );
      }
      if (outcome.notify) notifyListeners();
      return outcome.folders;
    });
  }

  Future<List<NoteEntity>> fetchNotesInFolder(
    String folderId, {
    bool includeSubfolders = false,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) {
    return _enqueue(() => _nestedFolderCoordinator.fetchNotesInFolder(
          _state,
          folderId,
          includeSubfolders: includeSubfolders,
          includeArchived: includeArchived,
          includeTrashed: includeTrashed,
        ));
  }

  void replaceNotes(List<NoteEntity> notes) {
    _state = _state.copyWith(
      notes: List<NoteEntity>.unmodifiable(notes),
      clearError: true,
    );
    _reloadEpoch++;
    notifyListeners();
  }

  // --- Note Workflow Orchestration ---

  Future<NoteEntity> createNote({
    String? id,
    required String title,
    required String content,
    String category = 'general',
    String? folderId,
    String? projectId,
    String? goalId,
    String? linkedModule,
    String? linkedId,
    List<String> tags = const [],
    bool isPinned = false,
    bool isFavorite = false,
  }) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.createNote(
        _state,
        id: id,
        title: title,
        content: content,
        category: category,
        folderId: folderId,
        projectId: projectId,
        goalId: goalId,
        linkedModule: linkedModule,
        linkedId: linkedId,
        tags: tags,
        isPinned: isPinned,
        isFavorite: isFavorite,
      );
      _commit(outcome.state);
      return outcome.note;
    });
  }

  Future<({bool saved, String? errorMessage})> updateNote({
    required String id,
    required String title,
    required String content,
    String? category,
    List<String>? tags,
    String? projectId,
    bool clearProjectId = false,
    String? linkedModule,
    String? linkedId,
    bool clearLink = false,
  }) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.updateNote(
        _state,
        id: id,
        title: title,
        content: content,
        category: category,
        tags: tags,
        projectId: projectId,
        clearProjectId: clearProjectId,
        linkedModule: linkedModule,
        linkedId: linkedId,
        clearLink: clearLink,
      );
      _commit(outcome.state);
      return (saved: outcome.saved, errorMessage: outcome.errorMessage);
    });
  }

  Future<({bool saved, String? errorMessage})> setNoteProject({
    required String noteId,
    String? projectId,
  }) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.setNoteProject(
        _state,
        noteId: noteId,
        projectId: projectId,
      );
      _commit(outcome.state, notify: outcome.notify);
      return (saved: outcome.saved, errorMessage: outcome.errorMessage);
    });
  }

  Future<NoteEntity?> duplicateNote(String id) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.duplicateNote(_state, id);
      _commit(outcome.state, notify: outcome.notify);
      return outcome.note;
    });
  }

  Future<void> updateTags(String id, List<String> tags) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.updateTags(_state, id, tags);
      _commit(outcome.state, notify: outcome.notify);
    });
  }

  Future<({bool saved, String? errorMessage})> moveNoteToFolder(
    String id,
    String targetFolder,
  ) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.moveNoteToFolder(
        _state,
        id,
        targetFolder,
      );
      _commit(outcome.state, notify: outcome.notify);
      return (saved: outcome.saved, errorMessage: outcome.errorMessage);
    });
  }

  // --- Legacy Custom Category Folders ---

  Future<({bool ok, String? folder, String? errorMessage})> createFolder(
    String rawName,
  ) {
    return _enqueue(() async {
      final outcome =
          await _quickAccessCoordinator.createFolder(_state, rawName);
      _commit(outcome.state, notify: outcome.notify);
      return (
        ok: outcome.ok,
        folder: outcome.folder,
        errorMessage: outcome.errorMessage,
      );
    });
  }

  Future<({bool ok, String? folder, int affectedCount, String? errorMessage})>
      renameFolder(String oldName, String newName) {
    return _enqueue(() async {
      final outcome =
          await _quickAccessCoordinator.renameFolder(_state, oldName, newName);
      _commit(outcome.state, notify: outcome.notify);
      return (
        ok: outcome.ok,
        folder: outcome.folder,
        affectedCount: outcome.affectedCount,
        errorMessage: outcome.errorMessage,
      );
    });
  }

  Future<
      ({
        bool ok,
        int movedCount,
        String destinationFolder,
        String? errorMessage,
      })> deleteFolder(
    String folderName, {
    String destinationFolder = 'general',
  }) {
    return _enqueue(() async {
      final outcome = await _quickAccessCoordinator.deleteFolder(
        _state,
        folderName,
        destinationFolder: destinationFolder,
      );
      _commit(outcome.state, notify: outcome.notify);
      return (
        ok: outcome.ok,
        movedCount: outcome.movedCount,
        destinationFolder: outcome.destinationFolder,
        errorMessage: outcome.errorMessage,
      );
    });
  }

  // --- Authoritative Nested-Folder Operations (Stage 3C.1 / Schema v17) ---

  Future<({bool ok, NoteFolderEntity? folder, String? errorMessage})>
      createNestedFolder({
    String? id,
    required String name,
    String? parentId,
    int? sortOrder,
  }) {
    return _enqueue(() async {
      final outcome = await _nestedFolderCoordinator.createNestedFolder(
        _state,
        id: id,
        name: name,
        parentId: parentId,
        sortOrder: sortOrder,
      );
      _commit(outcome.state, notify: outcome.notify);
      return (
        ok: outcome.ok,
        folder: outcome.folder,
        errorMessage: outcome.errorMessage,
      );
    });
  }

  Future<({bool ok, NoteFolderEntity? folder, String? errorMessage})>
      renameNestedFolder({
    required String folderId,
    required String newName,
  }) {
    return _enqueue(() async {
      final outcome = await _nestedFolderCoordinator.renameNestedFolder(
        _state,
        folderId: folderId,
        newName: newName,
      );
      _commit(outcome.state, notify: outcome.notify);
      return (
        ok: outcome.ok,
        folder: outcome.folder,
        errorMessage: outcome.errorMessage,
      );
    });
  }

  Future<({bool ok, NoteFolderEntity? folder, String? errorMessage})>
      moveNestedFolder({
    required String folderId,
    required String? newParentId,
  }) {
    return _enqueue(() async {
      final outcome = await _nestedFolderCoordinator.moveNestedFolder(
        _state,
        folderId: folderId,
        newParentId: newParentId,
      );
      _commit(outcome.state, notify: outcome.notify);
      return (
        ok: outcome.ok,
        folder: outcome.folder,
        errorMessage: outcome.errorMessage,
      );
    });
  }

  Future<({bool ok, String? errorMessage})> deleteNestedFolder(
    String folderId, {
    String? reassignNotesToFolderId,
    bool? selectDestinationOnDelete,
  }) {
    return _enqueue(() async {
      final outcome = await _nestedFolderCoordinator.deleteNestedFolder(
        _state,
        folderId,
        reassignNotesToFolderId: reassignNotesToFolderId,
        selectDestinationOnDelete: selectDestinationOnDelete,
      );
      _state = outcome.state;
      if (outcome.pinnedIdsToPersist != null) {
        await _quickAccessCoordinator.persistPinnedFolderIdsSafely(
          outcome.pinnedIdsToPersist!,
        );
      }
      if (outcome.notify) notifyListeners();
      return (ok: outcome.ok, errorMessage: outcome.errorMessage);
    });
  }

  Future<({bool saved, NoteEntity? note, String? errorMessage})>
      assignNoteToFolder({
    required String noteId,
    required String folderId,
  }) {
    return _enqueue(() async {
      final outcome = await _nestedFolderCoordinator.assignNoteToFolder(
        _state,
        noteId: noteId,
        folderId: folderId,
        activeOnly: false,
      );
      _commit(outcome.state, notify: outcome.notify);
      return (
        saved: outcome.saved,
        note: outcome.note,
        errorMessage: outcome.errorMessage,
      );
    });
  }

  Future<({bool saved, NoteEntity? note, String? errorMessage})>
      moveNoteBetweenFolders({
    required String noteId,
    required String targetFolderId,
  }) {
    return _enqueue(() async {
      final outcome = await _nestedFolderCoordinator.assignNoteToFolder(
        _state,
        noteId: noteId,
        folderId: targetFolderId,
        activeOnly: true,
      );
      _commit(outcome.state, notify: outcome.notify);
      return (
        saved: outcome.saved,
        note: outcome.note,
        errorMessage: outcome.errorMessage,
      );
    });
  }

  // --- Cross-Module Linking & Lifecycle Flags ---

  Future<NoteEntity?> linkNoteToEntity(
    String id, {
    required String module,
    required String entityId,
    bool? allowReassign,
  }) {
    return _enqueue(() async {
      final existing = _state.findById(id);
      if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
        return null;
      }
      final pair = NoteEntity.normalizeLinkPair(module, entityId);
      if (pair.$1 == null || pair.$2 == null) return existing;
      if (existing.linkedModule == pair.$1 && existing.linkedId == pair.$2) {
        return existing;
      }

      final hasConflictingPrimaryLink = existing.linkedModule != null &&
          existing.linkedId != null &&
          !(existing.linkedModule == pair.$1 && existing.linkedId == pair.$2);
      if (hasConflictingPrimaryLink) {
        if (allowReassign == false) return null;
        if (allowReassign == null &&
            (existing.linkedModule != pair.$1 ||
                existing.linkedModule == NoteEntity.calendarLinkModule)) {
          return null;
        }
      }

      final outcome = await _workflowCoordinator.persistNoteLink(
        _state,
        existing: existing,
        linkedModule: pair.$1!,
        linkedId: pair.$2!,
      );
      _commit(outcome.state);
      return outcome.note;
    });
  }

  Future<NoteEntity?> unlinkNote(String id) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.unlinkNote(_state, id);
      _commit(outcome.state, notify: outcome.notify);
      return outcome.note;
    });
  }

  Future<void> clearLinksForTarget({
    required String module,
    required String targetId,
  }) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.clearLinksForTarget(
        _state,
        module: module,
        targetId: targetId,
      );
      _commit(outcome.state, notify: outcome.notify);
    });
  }

  Future<void> togglePin(String id) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.togglePin(_state, id);
      _commit(outcome.state, notify: outcome.notify);
    });
  }

  Future<void> toggleFavorite(String id) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.toggleFavorite(_state, id);
      _commit(outcome.state, notify: outcome.notify);
    });
  }

  Future<void> toggleArchive(String id) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.toggleArchive(_state, id);
      _state = outcome.state;
      if (outcome.archivedNoteId != null) {
        await _pruneRecentOpenedIds(<String>{outcome.archivedNoteId!});
      }
      if (outcome.notify) notifyListeners();
    });
  }

  Future<void> deleteNote(String id) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.deleteNote(_state, id);
      _state = outcome.state;
      if (outcome.trashedNoteId != null) {
        await _pruneRecentOpenedIds(<String>{outcome.trashedNoteId!});
      }
      if (outcome.notify) notifyListeners();
    });
  }

  Future<void> permanentlyDeleteNote(String id) {
    return _enqueue(() async {
      final outcome =
          await _workflowCoordinator.permanentlyDeleteNote(_state, id);
      _state = outcome.state;
      if (outcome.deletedNoteId != null) {
        await _pruneRecentOpenedIds(<String>{outcome.deletedNoteId!});
      }
      notifyListeners();
    });
  }

  Future<void> restoreFromTrash(String id) {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.restoreFromTrash(_state, id);
      _commit(outcome.state, notify: outcome.notify);
    });
  }

  Future<void> emptyTrash() {
    return _enqueue(() async {
      final outcome = await _workflowCoordinator.emptyTrash(_state);
      _state = outcome.state;
      if (outcome.purgedIds.isNotEmpty) {
        await _pruneRecentOpenedIds(outcome.purgedIds);
      }
      if (outcome.notify) notifyListeners();
    });
  }

  @override
  void notifyListeners() {
    if (_isDisposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    super.dispose();
  }
}
