import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../core/date/shared_date.dart';
import '../../domain/notes/note_folder_models.dart';
import '../../domain/notes/note_folder_tree.dart';
import '../../domain/notes/note_helpers.dart';
import '../../domain/notes/note_models.dart';
import '../../domain/notes/note_contracts.dart';
import '../../domain/notes/note_document_codec.dart';
import 'notes_state.dart';

/// Module-scoped application controller for Daywell Notes & Knowledge management.
///
/// Sole runtime owner of Notes module state. Coordinates authoritative
/// SQLite persistence via [INotesRepository], including tags, pins,
/// favorites, archive, and soft-trash flags.
class NotesController extends ChangeNotifier {
  static const Uuid _uuid = Uuid();

  static const String customFoldersSettingKey = 'notes_custom_folders';
  static const String recentOpenedIdsCacheKey = 'local_cache_notes_recent_ids';
  static const String pinnedFolderIdsCacheKey =
      'local_cache_notes_pinned_folder_ids';
  static const int maxRecentOpenedNotes = 20;
  static const int maxPinnedFolders = 5;
  static const Duration recentOpenedThrottleWindow = Duration(seconds: 60);

  final INotesRepository _repository;
  final INotesFolderRepository? _folderRepository;
  final Future<List<String>> Function()? _loadCustomFolders;
  final Future<void> Function(List<String> folders)? _saveCustomFolders;
  final Future<List<String>> Function()? _loadRecentOpenedIds;
  final Future<void> Function(List<String> noteIds)? _saveRecentOpenedIds;
  final Future<List<String>> Function()? _loadPinnedFolderIds;
  final Future<void> Function(List<String> folderIds)? _savePinnedFolderIds;
  final DateTime Function() _nowUtcProvider;
  NotesModuleState _state;
  Future<void>? _mutationQueue;
  String? _lastRecordedOpenedNoteId;
  DateTime? _lastRecordedOpenedAtUtc;
  bool _isDisposed = false;
  int _reloadEpoch = 0;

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
    DateTime Function()? nowUtcProvider,
  })  : _repository = repository,
        _folderRepository = _resolveFolderRepo(repository, folderRepository),
        _loadCustomFolders = loadCustomFolders,
        _saveCustomFolders = saveCustomFolders,
        _loadRecentOpenedIds = loadRecentOpenedIds,
        _saveRecentOpenedIds = saveRecentOpenedIds,
        _loadPinnedFolderIds = loadPinnedFolderIds,
        _savePinnedFolderIds = savePinnedFolderIds,
        _nowUtcProvider = nowUtcProvider ?? EthiopiaClock.nowUtc,
        _state = initialState ?? const NotesModuleState();

  static INotesFolderRepository? _resolveFolderRepo(
    INotesRepository repository,
    INotesFolderRepository? folderRepository,
  ) {
    if (folderRepository != null) {
      return folderRepository;
    }
    final Object candidate = repository;
    if (candidate is INotesFolderRepository) {
      return candidate;
    }
    return null;
  }

  NotesModuleState get state => _state;
  int get reloadEpoch => _reloadEpoch;
  bool get hasFolderRepository => _folderRepository != null;
  List<NoteEntity> get recentlyOpenedNotes => _state.recentlyOpenedNotes;
  List<NoteFolderEntity> get pinnedFolders => _state.pinnedFolders;

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final previous = _mutationQueue;
    final turnCompleted = Completer<void>();
    final turnFuture = turnCompleted.future;
    _mutationQueue = turnFuture;

    Future<T> runAction() {
      return Future<T>.sync(action).whenComplete(() {
        if (!turnCompleted.isCompleted) {
          turnCompleted.complete();
        }
        if (identical(_mutationQueue, turnFuture)) {
          _mutationQueue = null;
        }
      });
    }

    if (previous == null) {
      return runAction();
    }
    return previous.then(
      (_) => runAction(),
      onError: (Object _) => runAction(),
    );
  }

  // --- Presentation / Filter Controls ---

  void setSearchQuery(String query) {
    _state = _state.copyWith(searchQuery: query);
    notifyListeners();
  }

  void setCategoryFilter(String category) {
    final normalized = category == 'all'
        ? 'all'
        : NoteDomainHelpers.normalizeFlutterCategory(category);
    _state = _state.copyWith(categoryFilter: normalized);
    notifyListeners();
  }

  void setTagFilter(String tag) {
    final trimmed = tag.trim();
    final normalized =
        (trimmed.isEmpty || trimmed.toLowerCase() == 'all') ? 'all' : trimmed;
    _state = _state.copyWith(tagFilter: normalized);
    notifyListeners();
  }

  void setDateFilter(String dateFilter) {
    final parsed = NoteDomainHelpers.parseDateFilterMode(dateFilter);
    _state = _state.copyWith(
      dateFilter: NoteDomainHelpers.dateFilterKey(parsed),
    );
    notifyListeners();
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
        _state = _state.copyWith(
          sectionFilter: 'pinned',
          clearSelectedFolder: true,
          includeSubfolderNotes: false,
        );
        notifyListeners();
        return;
      default:
        _state = _state.copyWith(sectionFilter: section);
        notifyListeners();
        return;
    }
  }

  void setSortBy(String sortBy) {
    _state = _state.copyWith(sortBy: sortBy);
    notifyListeners();
  }

  void toggleGridView() {
    _state = _state.copyWith(isGridView: !_state.isGridView);
    notifyListeners();
  }

  Set<String> _withAncestorsExpanded(
    Set<String> base,
    String? folderId,
    List<NoteFolderEntity> folders,
  ) {
    final cleanId = folderId?.trim();
    if (cleanId == null || cleanId.isEmpty) return base;
    final ancestors = NoteFolderTree.getAncestors(
      folders,
      cleanId,
      includeSelf: false,
    );
    if (ancestors.isEmpty) return base;
    var changed = false;
    final next = Set<String>.from(base);
    for (final ancestor in ancestors) {
      if (next.add(ancestor.id)) {
        changed = true;
      }
    }
    return changed ? Set<String>.unmodifiable(next) : base;
  }

  Set<String> _reconcileExpandedFolderIds({
    required Set<String> current,
    required List<NoteFolderEntity> folders,
    String? selectedFolderId,
    bool pruneMissing = true,
  }) {
    final validIds = <String>{for (final folder in folders) folder.id};
    final next = <String>{
      for (final id in current)
        if (!pruneMissing || validIds.contains(id)) id,
    };
    final withAncestors = _withAncestorsExpanded(
      next,
      selectedFolderId,
      folders,
    );
    return Set<String>.unmodifiable(withAncestors);
  }

  /// Toggles expansion for [folderId] only, leaving all other expanded folders
  /// and active selection/filters untouched.
  void toggleFolderExpanded(String folderId) {
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) return;
    final next = Set<String>.from(_state.expandedFolderIds);
    if (!next.remove(cleanId)) {
      next.add(cleanId);
    }
    _state = _state.copyWith(
      expandedFolderIds: Set<String>.unmodifiable(next),
    );
    notifyListeners();
  }

  /// Explicitly expands or collapses [folderId] without affecting siblings or
  /// unrelated branches.
  void setFolderExpanded(String folderId, bool expanded) {
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) return;
    final currentlyExpanded = _state.expandedFolderIds.contains(cleanId);
    if (currentlyExpanded == expanded) return;
    final next = Set<String>.from(_state.expandedFolderIds);
    if (expanded) {
      next.add(cleanId);
    } else {
      next.remove(cleanId);
    }
    _state = _state.copyWith(
      expandedFolderIds: Set<String>.unmodifiable(next),
    );
    notifyListeners();
  }

  void expandFolder(String folderId) => setFolderExpanded(folderId, true);

  void collapseFolder(String folderId) => setFolderExpanded(folderId, false);

  /// Expands all ancestors of [folderId] so nested destinations are visible.
  void expandFolderAncestors(String folderId) {
    final next = _withAncestorsExpanded(
      _state.expandedFolderIds,
      folderId,
      _state.folders,
    );
    if (identical(next, _state.expandedFolderIds)) return;
    _state = _state.copyWith(expandedFolderIds: next);
    notifyListeners();
  }

  void setSelectedFolder(
    String? folderId, {
    bool? includeSubfolders,
  }) {
    final trimmed = folderId?.trim();
    final normalized = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    final nextExpanded = _withAncestorsExpanded(
      _state.expandedFolderIds,
      normalized,
      _state.folders,
    );
    _state = _state.copyWith(
      selectedFolderId: normalized,
      clearSelectedFolder: normalized == null,
      includeSubfolderNotes: includeSubfolders ?? _state.includeSubfolderNotes,
      expandedFolderIds: nextExpanded,
    );
    notifyListeners();
  }

  void setIncludeSubfolderNotes(bool includeSubfolders) {
    _state = _state.copyWith(includeSubfolderNotes: includeSubfolders);
    notifyListeners();
  }

  void _selectWorkspaceSection(
    String section, {
    String? sortBy,
  }) {
    _state = _state.copyWith(
      sectionFilter: section,
      categoryFilter: 'all',
      clearSelectedFolder: true,
      includeSubfolderNotes: false,
      sortBy: sortBy,
    );
    notifyListeners();
  }

  /// Selects the Quick Access "All Notes" destination and clears conflicting
  /// folder/category filters without altering search, expansion state, or note data.
  void selectAllNotes() {
    _selectWorkspaceSection('active');
  }

  /// Selects the Quick Access "Favorites" destination and clears conflicting
  /// folder/category filters while preserving folder expansion state.
  void selectFavorites() {
    _selectWorkspaceSection('favorites');
  }

  /// Selects the Quick Access "Recently Opened" destination, clearing
  /// conflicting folder/category filters and restoring stored open ordering
  /// while preserving folder expansion state.
  void selectRecentlyOpened() {
    _selectWorkspaceSection('recent', sortBy: 'recent');
  }

  /// Selects the workspace "Archive" destination and clears conflicting
  /// folder/category filters while preserving folder expansion and pinned-folder state.
  void selectArchive() {
    _selectWorkspaceSection('archive');
  }

  /// Selects the workspace "Trash" destination and clears conflicting
  /// folder/category filters while preserving folder expansion and pinned-folder state.
  void selectTrash() {
    _selectWorkspaceSection('trash');
  }

  /// Selects a nested-folder destination from workspace navigation, resetting
  /// Quick Access section and legacy category filters to avoid conflicts and
  /// expanding any ancestors so nested destinations remain visible.
  void selectFolderDestination(
    String folderId, {
    bool includeSubfolders = false,
  }) {
    final trimmed = folderId.trim();
    if (trimmed.isEmpty) {
      selectAllNotes();
      return;
    }
    final nextExpanded = _withAncestorsExpanded(
      _state.expandedFolderIds,
      trimmed,
      _state.folders,
    );
    _state = _state.copyWith(
      sectionFilter: 'active',
      categoryFilter: 'all',
      selectedFolderId: trimmed,
      includeSubfolderNotes: includeSubfolders,
      expandedFolderIds: nextExpanded,
    );
    notifyListeners();
  }

  void clearFilters({bool resetNavigation = true}) {
    _state = _state.copyWith(
      searchQuery: '',
      categoryFilter: 'all',
      clearSelectedFolder: resetNavigation,
      includeSubfolderNotes: resetNavigation ? false : null,
      tagFilter: 'all',
      dateFilter: 'all',
      sectionFilter: resetNavigation ? 'active' : null,
      sortBy: 'recent',
    );
    notifyListeners();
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
  }) {
    return _state.notesInFolder(
      folderId,
      includeSubfolders: includeSubfolders,
      includeArchived: includeArchived,
      includeTrashed: includeTrashed,
    );
  }

  // --- Loading & Initialization ---

  List<String> _normalizeFolderList(Iterable<String> raw) {
    final seen = <String>{};
    final out = <String>[];
    for (final entry in raw) {
      final trimmed = entry.trim();
      if (trimmed.isEmpty) continue;
      final norm = NoteDomainHelpers.normalizeFlutterCategory(trimmed);
      if (NoteEntity.defaultCategories.contains(norm)) continue;
      if (seen.add(norm)) {
        out.add(norm);
      }
    }
    return List<String>.unmodifiable(out);
  }

  List<NoteFolderEntity> _sortFolders(Iterable<NoteFolderEntity> raw) {
    final sorted = List<NoteFolderEntity>.from(raw)
      ..sort(NoteFolderTree.compareFolders);
    return List<NoteFolderEntity>.unmodifiable(sorted);
  }

  bool _shouldClearSelectedFolder(List<NoteFolderEntity> folders) {
    final selectedId = _state.selectedFolderId;
    if (selectedId == null) return false;
    return !folders.any((f) => f.id == selectedId);
  }

  List<String> _normalizeRecentOpenedIds(
    Iterable<String> raw, {
    Iterable<NoteEntity>? eligibleNotes,
  }) {
    Set<String>? activeIds;
    if (eligibleNotes != null) {
      activeIds = <String>{
        for (final n in eligibleNotes)
          if (NoteDomainHelpers.isActive(n)) n.id,
      };
    }
    final seen = <String>{};
    final out = <String>[];
    for (final entry in raw) {
      final id = entry.trim();
      if (id.isEmpty) continue;
      if (activeIds != null && !activeIds.contains(id)) continue;
      if (seen.add(id)) {
        out.add(id);
        if (out.length >= maxRecentOpenedNotes) break;
      }
    }
    return List<String>.unmodifiable(out);
  }

  static bool _stringListsEqual(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> _persistRecentOpenedIdsSafely(List<String> ids) async {
    final saver = _saveRecentOpenedIds;
    if (saver == null) return;
    try {
      await saver(ids);
    } catch (_) {
      // Device-local history cache failures must never block note workflows.
    }
  }

  List<String> _normalizePinnedFolderIds(
    Iterable<String> raw, {
    Iterable<NoteFolderEntity>? eligibleFolders,
  }) {
    Set<String>? validIds;
    if (eligibleFolders != null) {
      validIds = <String>{
        for (final folder in eligibleFolders)
          if (folder.id.trim().isNotEmpty) folder.id.trim(),
      };
    }
    final seen = <String>{};
    final out = <String>[];
    for (final entry in raw) {
      final id = entry.trim();
      if (id.isEmpty) continue;
      if (validIds != null && !validIds.contains(id)) continue;
      if (seen.add(id)) {
        out.add(id);
        if (out.length >= maxPinnedFolders) break;
      }
    }
    return List<String>.unmodifiable(out);
  }

  Future<void> _persistPinnedFolderIdsSafely(List<String> ids) async {
    final saver = _savePinnedFolderIds;
    if (saver == null) return;
    try {
      await saver(ids);
    } catch (_) {
      // Device-local pinned-folder cache failures must never block note workflows.
    }
  }

  Future<({bool ok, String? errorMessage})> _pinFolderInternal(
    String folderId,
  ) async {
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) {
      return (
        ok: false,
        errorMessage: 'Folder no longer exists. It may have been deleted.',
      );
    }

    final currentNormalized = _normalizePinnedFolderIds(
      _state.pinnedFolderIds,
      eligibleFolders: _folderRepository != null ? _state.folders : null,
    );

    if (currentNormalized.contains(cleanId)) {
      if (!_stringListsEqual(_state.pinnedFolderIds, currentNormalized)) {
        _state = _state.copyWith(pinnedFolderIds: currentNormalized);
        notifyListeners();
        await _persistPinnedFolderIdsSafely(currentNormalized);
      }
      return (ok: true, errorMessage: null);
    }

    var latestFolders = _state.folders;
    final folderRepo = _folderRepository;
    var target = _state.findFolderById(cleanId);
    if (target == null && folderRepo != null) {
      final fetched = await folderRepo.getFolderById(cleanId);
      if (fetched != null) {
        final refreshed = await _safeFetchFolders(folderRepo);
        if (refreshed != null) {
          latestFolders = refreshed;
          target = refreshed.where((f) => f.id == cleanId).firstOrNull;
        } else {
          target = fetched;
        }
      }
    }

    final shouldValidateFolderExistence =
        folderRepo != null || latestFolders.isNotEmpty;
    if (shouldValidateFolderExistence && target == null) {
      return (
        ok: false,
        errorMessage: 'Folder no longer exists. It may have been deleted.',
      );
    }

    final reconciled = _normalizePinnedFolderIds(
      currentNormalized,
      eligibleFolders: folderRepo != null ? latestFolders : null,
    );
    if (reconciled.length >= maxPinnedFolders) {
      return (
        ok: false,
        errorMessage:
            'You can pin up to $maxPinnedFolders folders. Unpin one to add another.',
      );
    }

    final nextIds = List<String>.unmodifiable(<String>[...reconciled, cleanId]);
    _state = _state.copyWith(
      folders: latestFolders,
      pinnedFolderIds: nextIds,
    );
    notifyListeners();
    await _persistPinnedFolderIdsSafely(nextIds);
    return (ok: true, errorMessage: null);
  }

  Future<({bool ok, String? errorMessage})> _unpinFolderInternal(
    String folderId,
  ) async {
    final cleanId = folderId.trim();
    if (cleanId.isEmpty || !_state.pinnedFolderIds.contains(cleanId)) {
      return (ok: true, errorMessage: null);
    }
    final filtered = _state.pinnedFolderIds
        .where((id) => id.trim() != cleanId)
        .toList(growable: false);
    final nextIds = _normalizePinnedFolderIds(
      filtered,
      eligibleFolders: _folderRepository != null ? _state.folders : null,
    );
    if (_stringListsEqual(_state.pinnedFolderIds, nextIds)) {
      return (ok: true, errorMessage: null);
    }
    _state = _state.copyWith(pinnedFolderIds: nextIds);
    notifyListeners();
    await _persistPinnedFolderIdsSafely(nextIds);
    return (ok: true, errorMessage: null);
  }

  /// Pins [folderId] in device-local Quick Access (`local_cache_notes_pinned_folder_ids`).
  ///
  /// Preserves existing pin order, treats duplicate pins as no-ops, enforces
  /// [maxPinnedFolders] (`5`), and never alters folder hierarchy or protection.
  Future<({bool ok, String? errorMessage})> pinFolder(String folderId) {
    return _enqueue(() => _pinFolderInternal(folderId));
  }

  /// Unpins [folderId] from device-local Quick Access. Absent IDs are no-ops.
  Future<({bool ok, String? errorMessage})> unpinFolder(String folderId) {
    return _enqueue(() => _unpinFolderInternal(folderId));
  }

  /// Toggles pinned status for [folderId] inside the serialized mutation queue.
  Future<({bool ok, bool isPinned, String? errorMessage})> togglePinFolder(
    String folderId,
  ) {
    return _enqueue(() async {
      final cleanId = folderId.trim();
      if (_state.isFolderPinned(cleanId)) {
        final res = await _unpinFolderInternal(cleanId);
        return (
          ok: res.ok,
          isPinned: _state.isFolderPinned(cleanId),
          errorMessage: res.errorMessage,
        );
      }
      final res = await _pinFolderInternal(cleanId);
      return (
        ok: res.ok,
        isPinned: _state.isFolderPinned(cleanId),
        errorMessage: res.errorMessage,
      );
    });
  }

  Future<void> _pruneRecentOpenedIds(Set<String> removedIds) async {
    if (removedIds.isEmpty) return;
    if (_lastRecordedOpenedNoteId != null &&
        removedIds.contains(_lastRecordedOpenedNoteId)) {
      _lastRecordedOpenedNoteId = null;
      _lastRecordedOpenedAtUtc = null;
    }
    final current = _state.recentlyOpenedNoteIds;
    final filtered =
        current.where((id) => !removedIds.contains(id)).toList(growable: false);
    if (_stringListsEqual(current, filtered)) return;
    final next = List<String>.unmodifiable(filtered);
    _state = _state.copyWith(recentlyOpenedNoteIds: next);
    await _persistRecentOpenedIdsSafely(next);
  }

  /// Records a genuine user-initiated opening of [noteId] in device-local
  /// history (`local_cache_notes_recent_ids`).
  ///
  /// - Never mutates `updatedAt`, note content, tags, folder, or triggers save.
  /// - Throttles repeated openings of the same note within 60 seconds.
  /// - Opening a different note updates position immediately.
  /// - Storage failures are caught safely and never prevent opening a note.
  Future<bool> recordNoteOpened(String noteId) async {
    final cleanId = noteId.trim();
    if (cleanId.isEmpty) return false;

    final note = _state.findById(cleanId);
    if (note == null || !NoteDomainHelpers.isActive(note)) {
      final hadStale = _state.recentlyOpenedNoteIds.contains(cleanId);
      await _pruneRecentOpenedIds(<String>{cleanId});
      if (hadStale) notifyListeners();
      return false;
    }

    final nowUtc = _nowUtcProvider().toUtc();
    final isSameTopNote = _lastRecordedOpenedNoteId == cleanId &&
        _state.recentlyOpenedNoteIds.isNotEmpty &&
        _state.recentlyOpenedNoteIds.first == cleanId;
    if (isSameTopNote && _lastRecordedOpenedAtUtc != null) {
      final elapsed = nowUtc.difference(_lastRecordedOpenedAtUtc!);
      if (!elapsed.isNegative && elapsed < recentOpenedThrottleWindow) {
        return false;
      }
    }

    final nextIds = _normalizeRecentOpenedIds(
      <String>[cleanId, ..._state.recentlyOpenedNoteIds],
      eligibleNotes: _state.notes,
    );
    _lastRecordedOpenedNoteId = cleanId;
    _lastRecordedOpenedAtUtc = nowUtc;

    _state = _state.copyWith(recentlyOpenedNoteIds: nextIds);
    notifyListeners();
    await _persistRecentOpenedIdsSafely(nextIds);
    return true;
  }

  /// Removes [noteId] from device-local recently opened history.
  Future<void> removeFromRecentlyOpened(String noteId) async {
    final cleanId = noteId.trim();
    if (cleanId.isEmpty) return;
    final hadId = _state.recentlyOpenedNoteIds.contains(cleanId);
    await _pruneRecentOpenedIds(<String>{cleanId});
    if (hadId) {
      notifyListeners();
    }
  }

  /// Removes archived, trashed, or deleted note IDs from local recent history.
  Future<void> reconcileRecentlyOpenedNotes() async {
    final current = _state.recentlyOpenedNoteIds;
    final cleaned = _normalizeRecentOpenedIds(
      current,
      eligibleNotes: _state.notes,
    );
    if (_lastRecordedOpenedNoteId != null &&
        !cleaned.contains(_lastRecordedOpenedNoteId)) {
      _lastRecordedOpenedNoteId = null;
      _lastRecordedOpenedAtUtc = null;
    }
    if (_stringListsEqual(current, cleaned)) return;
    _state = _state.copyWith(recentlyOpenedNoteIds: cleaned);
    notifyListeners();
    await _persistRecentOpenedIdsSafely(cleaned);
  }

  Future<void> loadNotes({bool fromRestore = false}) {
    return _enqueue(() async {
      _state = _state.copyWith(isLoading: true, clearError: true);
      notifyListeners();
      try {
        final persisted = await _repository.getNotes(
          includeArchived: true,
          includeTrashed: true,
        );
        var loadedFolders = _state.folders;
        if (_folderRepository != null) {
          loadedFolders = _sortFolders(await _folderRepository.getFolders());
        }
        var loadedCustomFolders = _state.customFolders;
        if (_loadCustomFolders != null) {
          try {
            loadedCustomFolders = _normalizeFolderList(
              await _loadCustomFolders(),
            );
          } catch (_) {
            // Keep existing folders if optional settings lookup is unavailable.
          }
        }
        var rawRecentIds = _state.recentlyOpenedNoteIds;
        var loadedRecentFromStorage = false;
        if (_loadRecentOpenedIds != null) {
          try {
            rawRecentIds = await _loadRecentOpenedIds();
            loadedRecentFromStorage = true;
          } catch (_) {
            // Keep in-memory recent IDs when local cache read fails.
          }
        }
        final reconciledRecentIds = _normalizeRecentOpenedIds(
          rawRecentIds,
          eligibleNotes: persisted,
        );
        if (_lastRecordedOpenedNoteId != null &&
            !reconciledRecentIds.contains(_lastRecordedOpenedNoteId)) {
          _lastRecordedOpenedNoteId = null;
          _lastRecordedOpenedAtUtc = null;
        }
        var rawPinnedFolderIds = _state.pinnedFolderIds;
        var loadedPinnedFromStorage = false;
        if (_loadPinnedFolderIds != null) {
          try {
            rawPinnedFolderIds = await _loadPinnedFolderIds();
            loadedPinnedFromStorage = true;
          } catch (_) {
            // Keep in-memory pinned folder IDs when local cache read fails.
          }
        }
        final reconciledPinnedFolderIds = _normalizePinnedFolderIds(
          rawPinnedFolderIds,
          eligibleFolders: _folderRepository != null ? loadedFolders : null,
        );
        final clearSelection = _folderRepository != null &&
            _shouldClearSelectedFolder(loadedFolders);
        final nextExpanded = _reconcileExpandedFolderIds(
          current: _state.expandedFolderIds,
          folders: loadedFolders,
          selectedFolderId: clearSelection ? null : _state.selectedFolderId,
          pruneMissing: _folderRepository != null,
        );
        _state = _state.copyWith(
          notes: List<NoteEntity>.unmodifiable(persisted),
          folders: loadedFolders,
          clearSelectedFolder: clearSelection,
          expandedFolderIds: nextExpanded,
          customFolders: loadedCustomFolders,
          recentlyOpenedNoteIds: reconciledRecentIds,
          pinnedFolderIds: reconciledPinnedFolderIds,
          isLoading: false,
          clearError: true,
        );
        if (loadedRecentFromStorage &&
            !_stringListsEqual(
              rawRecentIds.toList(growable: false),
              reconciledRecentIds,
            )) {
          await _persistRecentOpenedIdsSafely(reconciledRecentIds);
        }
        if (loadedPinnedFromStorage &&
            !_stringListsEqual(
              rawPinnedFolderIds.toList(growable: false),
              reconciledPinnedFolderIds,
            )) {
          await _persistPinnedFolderIdsSafely(reconciledPinnedFolderIds);
        }
        if (fromRestore) {
          _reloadEpoch++;
        }
      } catch (e) {
        _state = _state.copyWith(
          isLoading: false,
          errorMessage: e.toString(),
        );
      }
      notifyListeners();
    });
  }

  /// Loads or refreshes the full nested-folder hierarchy from the repository
  /// through the serialized mutation queue.
  Future<List<NoteFolderEntity>> loadFolders() {
    return _enqueue(() async {
      final folderRepo = _folderRepository;
      if (folderRepo == null) {
        return _state.folders;
      }
      try {
        final loaded = _sortFolders(await folderRepo.getFolders());
        final clearSelection = _shouldClearSelectedFolder(loaded);
        final nextExpanded = _reconcileExpandedFolderIds(
          current: _state.expandedFolderIds,
          folders: loaded,
          selectedFolderId: clearSelection ? null : _state.selectedFolderId,
          pruneMissing: true,
        );
        final reconciledPinned = _normalizePinnedFolderIds(
          _state.pinnedFolderIds,
          eligibleFolders: loaded,
        );
        final pinnedChanged =
            !_stringListsEqual(_state.pinnedFolderIds, reconciledPinned);
        _state = _state.copyWith(
          folders: loaded,
          clearSelectedFolder: clearSelection,
          expandedFolderIds: nextExpanded,
          pinnedFolderIds: reconciledPinned,
          clearError: true,
        );
        if (pinnedChanged) {
          await _persistPinnedFolderIdsSafely(reconciledPinned);
        }
        notifyListeners();
        return loaded;
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
        notifyListeners();
        return _state.folders;
      }
    });
  }

  /// Queries notes belonging to [folderId] from the authoritative folder
  /// repository when available, or falls back to in-memory state filtering.
  Future<List<NoteEntity>> fetchNotesInFolder(
    String folderId, {
    bool includeSubfolders = false,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) {
    return _enqueue(() async {
      final folderRepo = _folderRepository;
      if (folderRepo == null) {
        return _state.notesInFolder(
          folderId,
          includeSubfolders: includeSubfolders,
          includeArchived: includeArchived,
          includeTrashed: includeTrashed,
        );
      }
      return folderRepo.getNotesInFolder(
        folderId,
        includeSubfolders: includeSubfolders,
        includeArchived: includeArchived,
        includeTrashed: includeTrashed,
      );
    });
  }

  /// Replaces the controller's in-memory list immediately after database
  /// restore or seed purge if needed by tests.
  void replaceNotes(List<NoteEntity> notes) {
    _state = _state.copyWith(
      notes: List<NoteEntity>.unmodifiable(notes),
      clearError: true,
    );
    _reloadEpoch++;
    notifyListeners();
  }

  void _upsertInState(NoteEntity note) {
    final idx = _state.notes.indexWhere((n) => n.id == note.id);
    final next = List<NoteEntity>.from(_state.notes);
    if (idx == -1) {
      next.insert(0, note);
    } else {
      next[idx] = note;
    }
    _state = _state.copyWith(
        notes: List<NoteEntity>.unmodifiable(next), clearError: true);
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
      final now = EthiopiaClock.nowUtc();
      final safeTitle = NoteEntity.clampTitle(title);
      final linkPair = NoteEntity.normalizeLinkPair(linkedModule, linkedId);
      final normalizedTags = NoteDomainHelpers.normalizeTags(tags);
      final canonicalContent = NoteDocumentCodec.ensureDocumentJson(content);
      final trimmedFolderId = folderId?.trim();
      final effectiveFolderId =
          (trimmedFolderId != null && trimmedFolderId.isNotEmpty)
              ? trimmedFolderId
              : _state.selectedFolderId;
      final note = NoteEntity(
        id: id ?? 'note-${_uuid.v4()}',
        title: safeTitle,
        content: canonicalContent,
        category: category,
        folderId: effectiveFolderId,
        projectId: projectId,
        goalId: goalId,
        linkedModule: linkPair.$1,
        linkedId: linkPair.$2,
        tags: normalizedTags,
        isPinned: isPinned,
        isFavorite: isFavorite,
        isArchived: false,
        isTrashed: false,
        createdAt: now,
        updatedAt: now,
      );

      try {
        final created = await _repository.createNote(note);
        _upsertInState(created);
        notifyListeners();
        return created;
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
        notifyListeners();
        return note;
      }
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
      final existing = _state.findById(id);
      if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
        final reason = existing == null
            ? 'Note no longer exists and could not be updated.'
            : 'Cannot update a trashed note. Restore it from Trash first.';
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (saved: false, errorMessage: reason);
      }

      final safeTitle = NoteEntity.clampTitle(title);
      final normalizedTags =
          tags != null ? NoteDomainHelpers.normalizeTags(tags) : existing.tags;
      final trimmedProjectId = projectId?.trim();
      final effectiveProjectId = clearProjectId
          ? null
          : (trimmedProjectId != null && trimmedProjectId.isNotEmpty
              ? trimmedProjectId
              : existing.projectId);
      final canonicalContent = NoteDocumentCodec.ensureDocumentJson(content);
      final updated = existing.copyWith(
        title: safeTitle,
        content: canonicalContent,
        category: category ?? existing.category,
        tags: normalizedTags,
        projectId: effectiveProjectId,
        clearProjectId: clearProjectId,
        linkedModule: linkedModule,
        linkedId: linkedId,
        clearLink: clearLink,
        updatedAt: EthiopiaClock.nowUtc(),
      );

      try {
        final saved = await _repository.updateNote(updated);
        _upsertInState(saved);
        notifyListeners();
        return (saved: true, errorMessage: null);
      } catch (e) {
        final reason = e.toString();
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (saved: false, errorMessage: reason);
      }
    });
  }

  Future<({bool saved, String? errorMessage})> setNoteProject({
    required String noteId,
    String? projectId,
  }) {
    return _enqueue(() async {
      final existing = _state.findById(noteId);
      if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
        final reason = existing == null
            ? 'Note not found.'
            : 'Restore note from Trash before changing its project.';
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (saved: false, errorMessage: reason);
      }
      final trimmed = projectId?.trim();
      final nextProjectId =
          (trimmed == null || trimmed.isEmpty) ? null : trimmed;
      if (existing.projectId == nextProjectId) {
        return (saved: true, errorMessage: null);
      }
      final updated = existing.copyWith(
        projectId: nextProjectId,
        clearProjectId: nextProjectId == null,
        updatedAt: EthiopiaClock.nowUtc(),
      );
      try {
        final saved = await _repository.updateNote(updated);
        _upsertInState(saved);
        notifyListeners();
        return (saved: true, errorMessage: null);
      } catch (e) {
        final reason = e.toString();
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (saved: false, errorMessage: reason);
      }
    });
  }

  Future<NoteEntity?> duplicateNote(String id) {
    return _enqueue(() async {
      final existing = _state.findById(id);
      if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
        return null;
      }
      final now = EthiopiaClock.nowUtc();
      final safeTitle =
          NoteEntity.clampTitle('${existing.displayTitle} (Copy)');
      final canonicalContent =
          NoteDocumentCodec.ensureDocumentJson(existing.content);
      final note = NoteEntity(
        id: 'note-${_uuid.v4()}',
        title: safeTitle,
        content: canonicalContent,
        category: existing.category,
        folderId: existing.folderId,
        projectId: existing.projectId,
        goalId: existing.goalId,
        tags: NoteDomainHelpers.normalizeTags(existing.tags),
        isPinned: false,
        isFavorite: false,
        isArchived: false,
        isTrashed: false,
        createdAt: now,
        updatedAt: now,
      );
      try {
        final created = await _repository.createNote(note);
        _upsertInState(created);
        notifyListeners();
        return created;
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
        notifyListeners();
        return note;
      }
    });
  }

  Future<void> updateTags(String id, List<String> tags) {
    return _enqueue(() async {
      final existing = _state.findById(id);
      if (existing == null || NoteDomainHelpers.isTrashed(existing)) return;

      final updated = existing.copyWith(
        tags: NoteDomainHelpers.normalizeTags(tags),
        updatedAt: EthiopiaClock.nowUtc(),
      );

      try {
        final saved = await _repository.updateNote(updated);
        _upsertInState(saved);
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
      }
      notifyListeners();
    });
  }

  Future<({bool saved, String? errorMessage})> moveNoteToFolder(
    String id,
    String targetFolder,
  ) {
    return _enqueue(() async {
      final existing = _state.findById(id);
      if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
        final reason = existing == null
            ? 'Note no longer exists.'
            : 'Restore note from Trash before moving folders.';
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (saved: false, errorMessage: reason);
      }
      final normalizedTarget =
          NoteDomainHelpers.normalizeFlutterCategory(targetFolder);
      if (existing.category == normalizedTarget) {
        return (saved: true, errorMessage: null);
      }
      final updated = existing.copyWith(
        category: normalizedTarget,
        updatedAt: EthiopiaClock.nowUtc(),
      );
      try {
        final saved = await _repository.updateNote(updated);
        _upsertInState(saved);
        notifyListeners();
        return (saved: true, errorMessage: null);
      } catch (e) {
        final reason = e.toString();
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (saved: false, errorMessage: reason);
      }
    });
  }

  Future<({bool ok, String? folder, String? errorMessage})> createFolder(
    String rawName,
  ) {
    return _enqueue(() async {
      final trimmed = rawName.trim();
      if (trimmed.isEmpty) {
        return (
          ok: false,
          folder: null,
          errorMessage: 'Folder name cannot be empty.',
        );
      }
      if (NoteDomainHelpers.isReservedFolderName(trimmed)) {
        return (
          ok: false,
          folder: null,
          errorMessage: '"$trimmed" is a reserved view name.',
        );
      }
      final normalized = NoteDomainHelpers.normalizeFlutterCategory(trimmed);
      if (_state.availableAllCategories.contains(normalized)) {
        return (
          ok: false,
          folder: null,
          errorMessage: 'Folder "$trimmed" already exists.',
        );
      }
      final nextCustomFolders =
          _normalizeFolderList([..._state.customFolders, normalized]);
      try {
        if (_saveCustomFolders != null) {
          await _saveCustomFolders(nextCustomFolders);
        }
        _state = _state.copyWith(
          customFolders: nextCustomFolders,
          clearError: true,
        );
        notifyListeners();
        return (ok: true, folder: normalized, errorMessage: null);
      } catch (e) {
        final reason = e.toString();
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (ok: false, folder: null, errorMessage: reason);
      }
    });
  }

  Future<({bool ok, String? folder, int affectedCount, String? errorMessage})>
      renameFolder(String oldName, String newName) {
    return _enqueue(() async {
      final oldNorm = NoteDomainHelpers.normalizeFlutterCategory(oldName);
      if (NoteEntity.defaultCategories.contains(oldNorm)) {
        return (
          ok: false,
          folder: null,
          affectedCount: 0,
          errorMessage: 'Built-in folders cannot be renamed.',
        );
      }
      final trimmedNew = newName.trim();
      if (trimmedNew.isEmpty) {
        return (
          ok: false,
          folder: null,
          affectedCount: 0,
          errorMessage: 'Folder name cannot be empty.',
        );
      }
      if (NoteDomainHelpers.isReservedFolderName(trimmedNew)) {
        return (
          ok: false,
          folder: null,
          affectedCount: 0,
          errorMessage: '"$trimmedNew" is a reserved view name.',
        );
      }
      final newNorm = NoteDomainHelpers.normalizeFlutterCategory(trimmedNew);
      if (newNorm == oldNorm) {
        return (
          ok: true,
          folder: newNorm,
          affectedCount: 0,
          errorMessage: null,
        );
      }
      if (_state.availableAllCategories.contains(newNorm)) {
        return (
          ok: false,
          folder: null,
          affectedCount: 0,
          errorMessage: 'Folder "$trimmedNew" already exists.',
        );
      }

      var renamedCount = 0;
      final updatedById = <String, NoteEntity>{};
      try {
        for (final note in _state.notes) {
          if (NoteDomainHelpers.isTrashed(note)) continue;
          if (note.category != oldNorm) continue;
          final saved = await _repository.updateNote(
            note.copyWith(
              category: newNorm,
              updatedAt: EthiopiaClock.nowUtc(),
            ),
          );
          updatedById[saved.id] = saved;
          renamedCount++;
        }

        final nextNotes = _state.notes
            .map((n) => updatedById[n.id] ?? n)
            .toList(growable: false);
        final nextCustomFolders = _normalizeFolderList([
          for (final f in _state.customFolders)
            if (f != oldNorm) f,
          newNorm,
        ]);
        if (_saveCustomFolders != null) {
          await _saveCustomFolders(nextCustomFolders);
        }
        _state = _state.copyWith(
          notes: List<NoteEntity>.unmodifiable(nextNotes),
          customFolders: nextCustomFolders,
          categoryFilter: _state.categoryFilter == oldNorm
              ? newNorm
              : _state.categoryFilter,
          clearError: true,
        );
        notifyListeners();
        return (
          ok: true,
          folder: newNorm,
          affectedCount: renamedCount,
          errorMessage: null,
        );
      } catch (e) {
        final reason = e.toString();
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (
          ok: false,
          folder: null,
          affectedCount: renamedCount,
          errorMessage: reason,
        );
      }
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
      final targetNorm = NoteDomainHelpers.normalizeFlutterCategory(folderName);
      if (NoteEntity.defaultCategories.contains(targetNorm)) {
        return (
          ok: false,
          movedCount: 0,
          destinationFolder: 'general',
          errorMessage: 'Built-in folders cannot be deleted.',
        );
      }
      final candidateDest = destinationFolder.trim().isEmpty
          ? 'general'
          : NoteDomainHelpers.normalizeFlutterCategory(destinationFolder);
      final safeDest = candidateDest == targetNorm ? 'general' : candidateDest;

      var movedCount = 0;
      final updatedById = <String, NoteEntity>{};
      try {
        for (final note in _state.notes) {
          if (NoteDomainHelpers.isTrashed(note)) continue;
          if (note.category != targetNorm) continue;
          final saved = await _repository.updateNote(
            note.copyWith(
              category: safeDest,
              updatedAt: EthiopiaClock.nowUtc(),
            ),
          );
          updatedById[saved.id] = saved;
          movedCount++;
        }

        final nextNotes = _state.notes
            .map((n) => updatedById[n.id] ?? n)
            .toList(growable: false);
        final nextCustomFolders = _normalizeFolderList(
          _state.customFolders.where((f) => f != targetNorm),
        );
        if (_saveCustomFolders != null) {
          await _saveCustomFolders(nextCustomFolders);
        }
        _state = _state.copyWith(
          notes: List<NoteEntity>.unmodifiable(nextNotes),
          customFolders: nextCustomFolders,
          categoryFilter: _state.categoryFilter == targetNorm
              ? 'all'
              : _state.categoryFilter,
          clearError: true,
        );
        notifyListeners();
        return (
          ok: true,
          movedCount: movedCount,
          destinationFolder: safeDest,
          errorMessage: null,
        );
      } catch (e) {
        final reason = e.toString();
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (
          ok: false,
          movedCount: movedCount,
          destinationFolder: safeDest,
          errorMessage: reason,
        );
      }
    });
  }

  // --- Authoritative Nested-Folder Operations (Stage 3C.1 / Schema v17) ---

  Future<List<NoteFolderEntity>?> _safeFetchFolders(
    INotesFolderRepository folderRepo,
  ) async {
    try {
      return _sortFolders(await folderRepo.getFolders());
    } catch (_) {
      return null;
    }
  }

  Future<List<NoteEntity>?> _safeFetchNotes() async {
    try {
      final persisted = await _repository.getNotes(
        includeArchived: true,
        includeTrashed: true,
      );
      return List<NoteEntity>.unmodifiable(persisted);
    } catch (_) {
      return null;
    }
  }

  String _formatNestedFolderError(Object error) {
    if (error is ArgumentError) {
      final msg = error.message?.toString().trim() ?? '';
      return msg.isNotEmpty ? msg : 'Invalid folder input.';
    }
    if (error is StateError) {
      final msg = error.message.trim();
      if (msg.startsWith('Parent folder ') && msg.endsWith(' not found.')) {
        return 'Parent folder no longer exists. It may have been deleted.';
      }
      if (msg.startsWith('Destination folder ') &&
          msg.endsWith(' not found.')) {
        return 'Destination folder no longer exists. It may have been deleted.';
      }
      if (msg.startsWith('Reassignment target folder ') &&
          msg.endsWith(' not found.')) {
        return 'Destination folder no longer exists. It may have been deleted.';
      }
      if (msg.startsWith('Folder ') && msg.endsWith(' not found.')) {
        return 'Folder no longer exists. It may have been deleted.';
      }
      if (msg.isNotEmpty) return msg;
    }
    return error.toString();
  }

  bool _isNestedFolderValidationException(Object error) {
    if (error is ArgumentError) return true;
    if (error is StateError) {
      final msg = error.message.trim();
      return msg.endsWith('is a reserved view name.') ||
          (msg.startsWith('Parent folder ') && msg.endsWith(' not found.')) ||
          (msg.startsWith('Destination folder ') &&
              msg.endsWith(' not found.')) ||
          (msg.startsWith('Reassignment target folder ') &&
              msg.endsWith(' not found.')) ||
          (msg.startsWith('Folder ') && msg.endsWith(' not found.')) ||
          msg.endsWith('already exists in this location.') ||
          msg.endsWith('already exists in the destination.') ||
          msg == 'A folder cannot be its own parent.' ||
          msg.contains('into itself or one of its subfolders.') ||
          msg.contains('protected system ID') ||
          msg.contains('cannot be renamed.') ||
          msg.contains('cannot be moved.') ||
          msg.contains('cannot be deleted.') ||
          msg.contains('while it contains') ||
          msg.contains('while it still contains subfolders.') ||
          msg.startsWith('Cannot reassign notes to the folder being deleted');
    }
    return false;
  }

  Future<({bool ok, NoteFolderEntity? folder, String? errorMessage})>
      createNestedFolder({
    String? id,
    required String name,
    String? parentId,
    int? sortOrder,
  }) {
    return _enqueue(() async {
      final folderRepo = _folderRepository;
      if (folderRepo == null) {
        const reason = 'Folder repository is unavailable.';
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (ok: false, folder: null, errorMessage: reason);
      }

      final trimmedName = name.trim();
      if (trimmedName.isEmpty) {
        return (
          ok: false,
          folder: null,
          errorMessage: 'Folder name cannot be empty.',
        );
      }

      final normalizedParentId =
          (parentId?.trim().isEmpty ?? true) ? null : parentId!.trim();
      final requestedId = (id?.trim().isEmpty ?? true) ? null : id!.trim();
      if (normalizedParentId != null &&
          requestedId != null &&
          normalizedParentId == requestedId) {
        return (
          ok: false,
          folder: null,
          errorMessage: 'A folder cannot be its own parent.',
        );
      }
      if (requestedId != null &&
          BuiltInNoteFolderIds.isProtectedSystemId(requestedId)) {
        return (
          ok: false,
          folder: null,
          errorMessage:
              'Cannot create custom folder with protected system ID "$requestedId".',
        );
      }
      if (normalizedParentId == null &&
          NoteDomainHelpers.isReservedFolderName(trimmedName)) {
        return (
          ok: false,
          folder: null,
          errorMessage: '"$trimmedName" is a reserved view name.',
        );
      }
      if (!NoteFolderTree.isSiblingNameUnique(
        folders: _state.folders,
        parentId: normalizedParentId,
        candidateName: trimmedName,
      )) {
        return (
          ok: false,
          folder: null,
          errorMessage:
              'A folder named "$trimmedName" already exists in this location.',
        );
      }

      try {
        final created = await folderRepo.createFolder(
          id: requestedId,
          name: trimmedName,
          parentId: normalizedParentId,
          sortOrder: sortOrder,
        );
        final refreshed = _sortFolders(await folderRepo.getFolders());
        final nextExpanded = created.parentId != null
            ? _withAncestorsExpanded(
                _state.expandedFolderIds,
                created.id,
                refreshed,
              )
            : _state.expandedFolderIds;
        _state = _state.copyWith(
          folders: refreshed,
          expandedFolderIds: nextExpanded,
          clearError: true,
        );
        notifyListeners();
        return (ok: true, folder: created, errorMessage: null);
      } catch (e) {
        final reason = _formatNestedFolderError(e);
        final isValidation = _isNestedFolderValidationException(e);
        final resynced = await _safeFetchFolders(folderRepo);
        final clearSelected =
            resynced != null && _shouldClearSelectedFolder(resynced);
        final nextExpanded = resynced != null
            ? _reconcileExpandedFolderIds(
                current: _state.expandedFolderIds,
                folders: resynced,
                selectedFolderId:
                    clearSelected ? null : _state.selectedFolderId,
                pruneMissing: true,
              )
            : _state.expandedFolderIds;
        _state = _state.copyWith(
          folders: resynced,
          clearSelectedFolder: clearSelected,
          expandedFolderIds: nextExpanded,
          errorMessage: isValidation ? _state.errorMessage : reason,
        );
        notifyListeners();
        return (ok: false, folder: null, errorMessage: reason);
      }
    });
  }

  Future<({bool ok, NoteFolderEntity? folder, String? errorMessage})>
      renameNestedFolder({
    required String folderId,
    required String newName,
  }) {
    return _enqueue(() async {
      final folderRepo = _folderRepository;
      if (folderRepo == null) {
        const reason = 'Folder repository is unavailable.';
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (ok: false, folder: null, errorMessage: reason);
      }
      final cleanId = folderId.trim();
      if (cleanId.isEmpty) {
        return (
          ok: false,
          folder: null,
          errorMessage: 'Folder no longer exists. It may have been deleted.',
        );
      }
      final existing = _state.findFolderById(cleanId);
      if (BuiltInNoteFolderIds.isProtectedSystemId(cleanId) ||
          (existing != null && !NoteFolderTree.canRenameFolder(existing))) {
        final label = existing?.name ?? cleanId;
        return (
          ok: false,
          folder: null,
          errorMessage: 'Built-in system folder "$label" cannot be renamed.',
        );
      }
      final trimmedNew = newName.trim();
      if (trimmedNew.isEmpty) {
        return (
          ok: false,
          folder: null,
          errorMessage: 'Folder name cannot be empty.',
        );
      }
      if (existing != null) {
        if (existing.parentId == null &&
            NoteDomainHelpers.isReservedFolderName(trimmedNew)) {
          return (
            ok: false,
            folder: null,
            errorMessage: '"$trimmedNew" is a reserved view name.',
          );
        }
        if (!NoteFolderTree.isSiblingNameUnique(
          folders: _state.folders,
          parentId: existing.parentId,
          candidateName: trimmedNew,
          excludeFolderId: existing.id,
        )) {
          return (
            ok: false,
            folder: null,
            errorMessage:
                'A folder named "$trimmedNew" already exists in this location.',
          );
        }
      }
      try {
        final renamed = await folderRepo.renameFolder(
          folderId: cleanId,
          newName: trimmedNew,
        );
        final refreshed = _sortFolders(await folderRepo.getFolders());
        final nextExpanded = _reconcileExpandedFolderIds(
          current: _state.expandedFolderIds,
          folders: refreshed,
          selectedFolderId: _state.selectedFolderId,
          pruneMissing: true,
        );
        _state = _state.copyWith(
          folders: refreshed,
          expandedFolderIds: nextExpanded,
          clearError: true,
        );
        notifyListeners();
        return (ok: true, folder: renamed, errorMessage: null);
      } catch (e) {
        final reason = _formatNestedFolderError(e);
        final isValidation = _isNestedFolderValidationException(e);
        final resynced = await _safeFetchFolders(folderRepo);
        final clearSelected =
            resynced != null && _shouldClearSelectedFolder(resynced);
        final nextExpanded = resynced != null
            ? _reconcileExpandedFolderIds(
                current: _state.expandedFolderIds,
                folders: resynced,
                selectedFolderId:
                    clearSelected ? null : _state.selectedFolderId,
                pruneMissing: true,
              )
            : _state.expandedFolderIds;
        _state = _state.copyWith(
          folders: resynced,
          clearSelectedFolder: clearSelected,
          expandedFolderIds: nextExpanded,
          errorMessage: isValidation ? _state.errorMessage : reason,
        );
        notifyListeners();
        return (ok: false, folder: null, errorMessage: reason);
      }
    });
  }

  Future<({bool ok, NoteFolderEntity? folder, String? errorMessage})>
      moveNestedFolder({
    required String folderId,
    required String? newParentId,
  }) {
    return _enqueue(() async {
      final folderRepo = _folderRepository;
      if (folderRepo == null) {
        const reason = 'Folder repository is unavailable.';
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (ok: false, folder: null, errorMessage: reason);
      }
      final cleanId = folderId.trim();
      if (cleanId.isEmpty) {
        return (
          ok: false,
          folder: null,
          errorMessage: 'Folder no longer exists. It may have been deleted.',
        );
      }
      final normalizedParentId =
          (newParentId?.trim().isEmpty ?? true) ? null : newParentId!.trim();
      final existing = _state.findFolderById(cleanId);
      if (BuiltInNoteFolderIds.isProtectedSystemId(cleanId) ||
          (existing != null && !NoteFolderTree.canMoveFolder(existing))) {
        final label = existing?.name ?? cleanId;
        return (
          ok: false,
          folder: null,
          errorMessage: 'Built-in system folder "$label" cannot be moved.',
        );
      }
      if (normalizedParentId == cleanId ||
          (existing != null &&
              NoteFolderTree.wouldCreateCycle(
                folders: _state.folders,
                folderId: existing.id,
                targetParentId: normalizedParentId,
              ))) {
        final label = existing?.name ?? cleanId;
        return (
          ok: false,
          folder: null,
          errorMessage:
              'Cannot move folder "$label" into itself or one of its subfolders.',
        );
      }
      if (existing != null) {
        if (normalizedParentId == null &&
            NoteDomainHelpers.isReservedFolderName(existing.name)) {
          return (
            ok: false,
            folder: null,
            errorMessage: '"${existing.name}" is a reserved view name.',
          );
        }
        if (!NoteFolderTree.isSiblingNameUnique(
          folders: _state.folders,
          parentId: normalizedParentId,
          candidateName: existing.name,
          excludeFolderId: existing.id,
        )) {
          return (
            ok: false,
            folder: null,
            errorMessage:
                'A folder named "${existing.name}" already exists in the destination.',
          );
        }
      }
      try {
        final moved = await folderRepo.moveFolder(
          folderId: cleanId,
          newParentId: normalizedParentId,
        );
        final refreshed = _sortFolders(await folderRepo.getFolders());
        final withDestinationAncestors = _withAncestorsExpanded(
          _state.expandedFolderIds,
          moved.id,
          refreshed,
        );
        final nextExpanded = _reconcileExpandedFolderIds(
          current: withDestinationAncestors,
          folders: refreshed,
          selectedFolderId: _state.selectedFolderId,
          pruneMissing: true,
        );
        _state = _state.copyWith(
          folders: refreshed,
          expandedFolderIds: nextExpanded,
          clearError: true,
        );
        notifyListeners();
        return (ok: true, folder: moved, errorMessage: null);
      } catch (e) {
        final reason = _formatNestedFolderError(e);
        final isValidation = _isNestedFolderValidationException(e);
        final resynced = await _safeFetchFolders(folderRepo);
        final clearSelected =
            resynced != null && _shouldClearSelectedFolder(resynced);
        final nextExpanded = resynced != null
            ? _reconcileExpandedFolderIds(
                current: _state.expandedFolderIds,
                folders: resynced,
                selectedFolderId:
                    clearSelected ? null : _state.selectedFolderId,
                pruneMissing: true,
              )
            : _state.expandedFolderIds;
        _state = _state.copyWith(
          folders: resynced,
          clearSelectedFolder: clearSelected,
          expandedFolderIds: nextExpanded,
          errorMessage: isValidation ? _state.errorMessage : reason,
        );
        notifyListeners();
        return (ok: false, folder: null, errorMessage: reason);
      }
    });
  }

  Future<({bool ok, String? errorMessage})> deleteNestedFolder(
    String folderId, {
    String? reassignNotesToFolderId,
    bool? selectDestinationOnDelete,
  }) {
    return _enqueue(() async {
      final folderRepo = _folderRepository;
      if (folderRepo == null) {
        const reason = 'Folder repository is unavailable.';
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (ok: false, errorMessage: reason);
      }
      final cleanId = folderId.trim();
      if (cleanId.isEmpty) {
        return (
          ok: false,
          errorMessage: 'Folder no longer exists. It may have been deleted.',
        );
      }
      final existing = _state.findFolderById(cleanId);
      if (BuiltInNoteFolderIds.isProtectedSystemId(cleanId) ||
          (existing != null && !NoteFolderTree.canDeleteFolder(existing))) {
        final label = existing?.name ?? cleanId;
        final reason = 'Built-in system folder "$label" cannot be deleted.';
        return (ok: false, errorMessage: reason);
      }

      final rawTarget = reassignNotesToFolderId?.trim();
      final explicitTarget =
          (rawTarget != null && rawTarget.isNotEmpty) ? rawTarget : null;
      if (explicitTarget != null && explicitTarget == cleanId) {
        return (
          ok: false,
          errorMessage:
              'Notes cannot be reassigned to the folder being deleted.',
        );
      }
      if (existing != null) {
        final childCount =
            _state.folders.where((f) => f.parentId == existing.id).length;
        if (childCount > 0) {
          return (
            ok: false,
            errorMessage:
                'Cannot delete "${existing.name}" while it contains $childCount child '
                '${childCount == 1 ? 'folder' : 'folders'}. Move child folders elsewhere first.',
          );
        }
      }
      if (explicitTarget != null) {
        final destFolder = await folderRepo.getFolderById(explicitTarget);
        if (destFolder == null) {
          final resyncedFolders = await _safeFetchFolders(folderRepo);
          final clearSelected = resyncedFolders != null &&
              _shouldClearSelectedFolder(resyncedFolders);
          final nextExpanded = resyncedFolders != null
              ? _reconcileExpandedFolderIds(
                  current: _state.expandedFolderIds,
                  folders: resyncedFolders,
                  selectedFolderId:
                      clearSelected ? null : _state.selectedFolderId,
                  pruneMissing: true,
                )
              : _state.expandedFolderIds;
          _state = _state.copyWith(
            folders: resyncedFolders,
            clearSelectedFolder: clearSelected,
            expandedFolderIds: nextExpanded,
          );
          notifyListeners();
          return (
            ok: false,
            errorMessage:
                'Destination folder no longer exists. It may have been deleted.',
          );
        }
      }

      try {
        await folderRepo.deleteFolder(
          cleanId,
          reassignNotesToFolderId: explicitTarget,
        );
        final refreshedFolders = _sortFolders(await folderRepo.getFolders());
        final refreshedNotes = await _repository.getNotes(
          includeArchived: true,
          includeTrashed: true,
        );
        final fallbackDestinationId = explicitTarget ??
            (existing?.parentId != null && existing!.parentId!.trim().isNotEmpty
                ? existing.parentId!.trim()
                : BuiltInNoteFolderIds.general);
        final resolvedDestExists =
            refreshedFolders.any((f) => f.id == fallbackDestinationId);
        final safeFallbackDestinationId = resolvedDestExists
            ? fallbackDestinationId
            : (refreshedFolders.any((f) => f.id == BuiltInNoteFolderIds.general)
                ? BuiltInNoteFolderIds.general
                : null);

        final currentSelected = _state.selectedFolderId;
        final bool wasDeletedSelected = currentSelected == cleanId;
        final bool wasOrphanedSelection = currentSelected != null &&
            !wasDeletedSelected &&
            !refreshedFolders.any((f) => f.id == currentSelected);
        final bool shouldSelectDestination =
            selectDestinationOnDelete ?? (explicitTarget != null);

        String? nextSelectedFolderId = currentSelected;
        bool clearSelection = false;
        if (wasOrphanedSelection) {
          if (safeFallbackDestinationId != null) {
            nextSelectedFolderId = safeFallbackDestinationId;
          } else {
            nextSelectedFolderId = null;
            clearSelection = true;
          }
        } else if (wasDeletedSelected) {
          if (shouldSelectDestination && safeFallbackDestinationId != null) {
            nextSelectedFolderId = safeFallbackDestinationId;
          } else {
            nextSelectedFolderId = null;
            clearSelection = true;
          }
        }

        final nextExpanded = _reconcileExpandedFolderIds(
          current: _state.expandedFolderIds,
          folders: refreshedFolders,
          selectedFolderId: nextSelectedFolderId,
          pruneMissing: true,
        );
        final reconciledPinned = _normalizePinnedFolderIds(
          _state.pinnedFolderIds,
          eligibleFolders: refreshedFolders,
        );
        final pinnedChanged =
            !_stringListsEqual(_state.pinnedFolderIds, reconciledPinned);
        _state = _state.copyWith(
          folders: refreshedFolders,
          notes: List<NoteEntity>.unmodifiable(refreshedNotes),
          selectedFolderId: clearSelection ? null : nextSelectedFolderId,
          clearSelectedFolder: clearSelection,
          expandedFolderIds: nextExpanded,
          pinnedFolderIds: reconciledPinned,
          clearError: true,
        );
        if (pinnedChanged) {
          await _persistPinnedFolderIdsSafely(reconciledPinned);
        }
        notifyListeners();
        return (ok: true, errorMessage: null);
      } catch (e) {
        final reason = _formatNestedFolderError(e);
        final isValidation = _isNestedFolderValidationException(e);
        final resyncedFolders = await _safeFetchFolders(folderRepo);
        final resyncedNotes = await _safeFetchNotes();
        final clearSelected = resyncedFolders != null &&
            _shouldClearSelectedFolder(resyncedFolders);
        final nextExpanded = resyncedFolders != null
            ? _reconcileExpandedFolderIds(
                current: _state.expandedFolderIds,
                folders: resyncedFolders,
                selectedFolderId:
                    clearSelected ? null : _state.selectedFolderId,
                pruneMissing: true,
              )
            : _state.expandedFolderIds;
        final reconciledPinned = resyncedFolders != null
            ? _normalizePinnedFolderIds(
                _state.pinnedFolderIds,
                eligibleFolders: resyncedFolders,
              )
            : _state.pinnedFolderIds;
        final pinnedChanged = resyncedFolders != null &&
            !_stringListsEqual(_state.pinnedFolderIds, reconciledPinned);
        _state = _state.copyWith(
          folders: resyncedFolders,
          notes: resyncedNotes,
          clearSelectedFolder: clearSelected,
          expandedFolderIds: nextExpanded,
          pinnedFolderIds: reconciledPinned,
          errorMessage: isValidation ? _state.errorMessage : reason,
        );
        if (pinnedChanged) {
          await _persistPinnedFolderIdsSafely(reconciledPinned);
        }
        notifyListeners();
        return (ok: false, errorMessage: reason);
      }
    });
  }

  bool _isNoteMoveValidationException(Object error) {
    if (_isNestedFolderValidationException(error)) return true;
    if (error is StateError) {
      final msg = error.message.trim();
      return msg.startsWith('Note ') && msg.endsWith(' not found.');
    }
    return false;
  }

  String _formatNoteMoveError(Object error) {
    if (error is StateError) {
      final msg = error.message.trim();
      if (msg.startsWith('Note ') && msg.endsWith(' not found.')) {
        return 'Note no longer exists. It may have been deleted.';
      }
      if (msg.startsWith('Folder ') && msg.endsWith(' not found.')) {
        return 'Destination folder no longer exists. It may have been deleted.';
      }
    }
    return _formatNestedFolderError(error);
  }

  Future<({bool saved, NoteEntity? note, String? errorMessage})>
      _assignNoteToFolderInternal({
    required String noteId,
    required String folderId,
    required bool activeOnly,
  }) {
    return _enqueue(() async {
      final folderRepo = _folderRepository;
      if (folderRepo == null) {
        const reason = 'Folder repository is unavailable.';
        _state = _state.copyWith(errorMessage: reason);
        notifyListeners();
        return (saved: false, note: null, errorMessage: reason);
      }
      final cleanNoteId = noteId.trim();
      final cleanFolderId = folderId.trim();
      final existing = _state.findById(cleanNoteId);
      if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
        final reason = existing == null
            ? 'Note no longer exists.'
            : 'Restore note from Trash before moving folders.';
        if (!activeOnly) {
          _state = _state.copyWith(errorMessage: reason);
          notifyListeners();
        }
        return (saved: false, note: null, errorMessage: reason);
      }
      if (activeOnly && NoteDomainHelpers.isArchived(existing)) {
        return (
          saved: false,
          note: null,
          errorMessage: 'Unarchive note before moving folders.',
        );
      }
      if (cleanFolderId.isEmpty) {
        const reason = 'Target folder ID cannot be empty.';
        if (!activeOnly) {
          _state = _state.copyWith(errorMessage: reason);
          notifyListeners();
        }
        return (saved: false, note: null, errorMessage: reason);
      }
      if (activeOnly) {
        final freshNote = await _repository.getNoteById(cleanNoteId);
        if (freshNote == null) {
          final resyncedNotes = await _safeFetchNotes();
          _state = _state.copyWith(notes: resyncedNotes);
          notifyListeners();
          return (
            saved: false,
            note: null,
            errorMessage: 'Note no longer exists. It may have been deleted.',
          );
        }
        if (NoteDomainHelpers.isTrashed(freshNote)) {
          final resyncedNotes = await _safeFetchNotes();
          _state = _state.copyWith(notes: resyncedNotes);
          notifyListeners();
          return (
            saved: false,
            note: null,
            errorMessage: 'Restore note from Trash before moving folders.',
          );
        }
        if (NoteDomainHelpers.isArchived(freshNote)) {
          final resyncedNotes = await _safeFetchNotes();
          _state = _state.copyWith(notes: resyncedNotes);
          notifyListeners();
          return (
            saved: false,
            note: null,
            errorMessage: 'Unarchive note before moving folders.',
          );
        }
        if (freshNote.folderId == cleanFolderId) {
          final destFolder = await folderRepo.getFolderById(cleanFolderId);
          if (destFolder == null) {
            final resyncedFolders = await _safeFetchFolders(folderRepo);
            final clearSelected = resyncedFolders != null &&
                _shouldClearSelectedFolder(resyncedFolders);
            final nextExpanded = resyncedFolders != null
                ? _reconcileExpandedFolderIds(
                    current: _state.expandedFolderIds,
                    folders: resyncedFolders,
                    selectedFolderId:
                        clearSelected ? null : _state.selectedFolderId,
                    pruneMissing: true,
                  )
                : _state.expandedFolderIds;
            _state = _state.copyWith(
              folders: resyncedFolders,
              clearSelectedFolder: clearSelected,
              expandedFolderIds: nextExpanded,
            );
            notifyListeners();
            return (
              saved: false,
              note: null,
              errorMessage:
                  'Destination folder no longer exists. It may have been deleted.',
            );
          }
          _upsertInState(freshNote);
          notifyListeners();
          return (saved: true, note: freshNote, errorMessage: null);
        }
      }
      try {
        final saved = await folderRepo.assignNoteToFolder(
          noteId: cleanNoteId,
          folderId: cleanFolderId,
        );
        _upsertInState(saved);
        notifyListeners();
        return (saved: true, note: saved, errorMessage: null);
      } catch (e) {
        final reason = _formatNoteMoveError(e);
        final isValidation = _isNoteMoveValidationException(e);
        final resyncedFolders = await _safeFetchFolders(folderRepo);
        final resyncedNotes = await _safeFetchNotes();
        final clearSelected = resyncedFolders != null &&
            _shouldClearSelectedFolder(resyncedFolders);
        final nextExpanded = resyncedFolders != null
            ? _reconcileExpandedFolderIds(
                current: _state.expandedFolderIds,
                folders: resyncedFolders,
                selectedFolderId:
                    clearSelected ? null : _state.selectedFolderId,
                pruneMissing: true,
              )
            : _state.expandedFolderIds;
        _state = _state.copyWith(
          notes: resyncedNotes,
          folders: resyncedFolders,
          clearSelectedFolder: clearSelected,
          expandedFolderIds: nextExpanded,
          errorMessage: isValidation ? _state.errorMessage : reason,
        );
        notifyListeners();
        return (saved: false, note: null, errorMessage: reason);
      }
    });
  }

  /// Assigns an existing non-trashed note to [folderId] without altering its
  /// legacy [NoteEntity.category] field.
  Future<({bool saved, NoteEntity? note, String? errorMessage})>
      assignNoteToFolder({
    required String noteId,
    required String folderId,
  }) {
    return _assignNoteToFolderInternal(
      noteId: noteId,
      folderId: folderId,
      activeOnly: false,
    );
  }

  /// Moves an active note to [targetFolderId] without modifying its legacy
  /// [NoteEntity.category] field.
  Future<({bool saved, NoteEntity? note, String? errorMessage})>
      moveNoteBetweenFolders({
    required String noteId,
    required String targetFolderId,
  }) {
    return _assignNoteToFolderInternal(
      noteId: noteId,
      folderId: targetFolderId,
      activeOnly: true,
    );
  }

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
        if (allowReassign == false) {
          return null;
        }
        if (allowReassign == null &&
            (existing.linkedModule != pair.$1 ||
                existing.linkedModule == NoteEntity.calendarLinkModule)) {
          return null;
        }
      }

      final updated = existing.copyWith(
        linkedModule: pair.$1,
        linkedId: pair.$2,
        updatedAt: EthiopiaClock.nowUtc(),
      );

      try {
        final saved = await _repository.updateNote(updated);
        _upsertInState(saved);
        notifyListeners();
        return saved;
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
        notifyListeners();
        return null;
      }
    });
  }

  Future<NoteEntity?> unlinkNote(String id) {
    return _enqueue(() async {
      final existing = _state.findById(id);
      if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
        return null;
      }
      if (existing.linkedModule == null && existing.linkedId == null) {
        return existing;
      }

      final updated = existing.copyWith(
        clearLink: true,
        updatedAt: EthiopiaClock.nowUtc(),
      );

      try {
        final saved = await _repository.updateNote(updated);
        _upsertInState(saved);
        notifyListeners();
        return saved;
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
        notifyListeners();
        return null;
      }
    });
  }

  Future<void> clearLinksForTarget({
    required String module,
    required String targetId,
  }) {
    return _enqueue(() async {
      final pair = NoteEntity.normalizeLinkPair(module, targetId);
      if (pair.$1 == null || pair.$2 == null) return;
      try {
        await _repository.clearLinksForTarget(
          linkedModule: pair.$1!,
          linkedId: pair.$2!,
        );
        final now = EthiopiaClock.nowUtc();
        final next = _state.notes.map((n) {
          if (n.linkedModule == pair.$1 && n.linkedId == pair.$2) {
            return n.copyWith(clearLink: true, updatedAt: now);
          }
          return n;
        }).toList(growable: false);
        _state = _state.copyWith(
          notes: List<NoteEntity>.unmodifiable(next),
          clearError: true,
        );
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
      }
      notifyListeners();
    });
  }

  Future<void> togglePin(String id) {
    return _enqueue(() async {
      final existing = _state.findById(id);
      if (existing == null || NoteDomainHelpers.isTrashed(existing)) return;

      final updated = existing.copyWith(isPinned: !existing.isPinned);
      try {
        final saved = await _repository.updateNote(updated);
        _upsertInState(saved);
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
      }
      notifyListeners();
    });
  }

  Future<void> toggleFavorite(String id) {
    return _enqueue(() async {
      final existing = _state.findById(id);
      if (existing == null || NoteDomainHelpers.isTrashed(existing)) return;

      final updated = existing.copyWith(isFavorite: !existing.isFavorite);
      try {
        final saved = await _repository.updateNote(updated);
        _upsertInState(saved);
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
      }
      notifyListeners();
    });
  }

  Future<void> toggleArchive(String id) {
    return _enqueue(() async {
      final existing = _state.findById(id);
      if (existing == null || NoteDomainHelpers.isTrashed(existing)) return;

      final updated = existing.copyWith(isArchived: !existing.isArchived);
      try {
        final saved = await _repository.updateNote(updated);
        _upsertInState(saved);
        if (saved.isArchived) {
          await _pruneRecentOpenedIds(<String>{saved.id});
        }
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
      }
      notifyListeners();
    });
  }

  Future<void> deleteNote(String id) {
    return _enqueue(() async {
      final existing = _state.findById(id);
      if (existing == null || NoteDomainHelpers.isTrashed(existing)) return;

      final trashed = existing.copyWith(isTrashed: true);
      try {
        final saved = await _repository.updateNote(trashed);
        _upsertInState(saved);
        await _pruneRecentOpenedIds(<String>{saved.id});
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
      }
      notifyListeners();
    });
  }

  Future<void> permanentlyDeleteNote(String id) {
    return _enqueue(() async {
      try {
        await _repository.deleteNote(id);
        final remaining = _state.notes.where((n) => n.id != id).toList();
        _state = _state.copyWith(
          notes: List<NoteEntity>.unmodifiable(remaining),
          clearError: true,
        );
        await _pruneRecentOpenedIds(<String>{id});
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
      }
      notifyListeners();
    });
  }

  Future<void> restoreFromTrash(String id) {
    return _enqueue(() async {
      final existing = _state.findById(id);
      if (existing == null || !NoteDomainHelpers.isTrashed(existing)) return;

      final restored = existing.copyWith(isTrashed: false);
      try {
        final saved = await _repository.updateNote(restored);
        _upsertInState(saved);
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
      }
      notifyListeners();
    });
  }

  Future<void> emptyTrash() {
    return _enqueue(() async {
      final trashedIds =
          _state.notes.where((n) => n.isTrashed).map((n) => n.id).toList();
      if (trashedIds.isEmpty) return;
      try {
        for (final id in trashedIds) {
          await _repository.deleteNote(id);
        }
        final remaining = _state.notes.where((n) => !n.isTrashed).toList();
        _state = _state.copyWith(
          notes: List<NoteEntity>.unmodifiable(remaining),
          clearError: true,
        );
        await _pruneRecentOpenedIds(trashedIds.toSet());
      } catch (e) {
        _state = _state.copyWith(errorMessage: e.toString());
      }
      notifyListeners();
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
