import '../../core/date/shared_date.dart';
import '../../domain/notes/note_contracts.dart';
import '../../domain/notes/note_folder_models.dart';
import '../../domain/notes/note_helpers.dart';
import '../../domain/notes/note_models.dart';
import 'notes_state.dart';

typedef NotesPinFolderOutcome = ({
  NotesModuleState state,
  bool notify,
  List<String>? idsToPersist,
  bool ok,
  String? errorMessage,
});

typedef NotesRecentCacheOutcome = ({
  NotesModuleState state,
  bool notify,
  List<String>? idsToPersist,
});

typedef NotesLegacyFolderOutcome = ({
  NotesModuleState state,
  bool notify,
  bool ok,
  String? folder,
  String? errorMessage,
});

typedef NotesLegacyRenameOutcome = ({
  NotesModuleState state,
  bool notify,
  bool ok,
  String? folder,
  int affectedCount,
  String? errorMessage,
});

typedef NotesLegacyDeleteOutcome = ({
  NotesModuleState state,
  bool notify,
  bool ok,
  int movedCount,
  String destinationFolder,
  String? errorMessage,
});

/// Application-layer coordinator for device-local Quick Access caches
/// (pinned folders, recently opened history + open-throttle state) and legacy
/// custom category folders (`notes_custom_folders`).
///
/// Invoked under [NotesController] coordination. Never owns module state,
/// never queues operations, and never calls `notifyListeners()`.
class NotesQuickAccessCoordinator {
  final INotesRepository _repository;
  final INotesFolderRepository? _folderRepository;
  final Future<List<String>> Function()? _loadCustomFolders;
  final Future<void> Function(List<String> folders)? _saveCustomFolders;
  final Future<List<String>> Function()? _loadRecentOpenedIds;
  final Future<void> Function(List<String> noteIds)? _saveRecentOpenedIds;
  final Future<List<String>> Function()? _loadPinnedFolderIds;
  final Future<void> Function(List<String> folderIds)? _savePinnedFolderIds;
  final DateTime Function() _nowUtcProvider;
  final Future<List<NoteFolderEntity>?> Function(
    INotesFolderRepository folderRepo,
  ) _safeFetchFolders;
  final int maxRecentOpenedNotes;
  final int maxPinnedFolders;
  final Duration recentOpenedThrottleWindow;

  String? _lastRecordedOpenedNoteId;
  DateTime? _lastRecordedOpenedAtUtc;

  NotesQuickAccessCoordinator({
    required INotesRepository repository,
    required INotesFolderRepository? folderRepository,
    required Future<List<String>> Function()? loadCustomFolders,
    required Future<void> Function(List<String> folders)? saveCustomFolders,
    required Future<List<String>> Function()? loadRecentOpenedIds,
    required Future<void> Function(List<String> noteIds)? saveRecentOpenedIds,
    required Future<List<String>> Function()? loadPinnedFolderIds,
    required Future<void> Function(List<String> folderIds)? savePinnedFolderIds,
    required DateTime Function() nowUtcProvider,
    required Future<List<NoteFolderEntity>?> Function(
      INotesFolderRepository folderRepo,
    ) safeFetchFolders,
    this.maxRecentOpenedNotes = 20,
    this.maxPinnedFolders = 5,
    this.recentOpenedThrottleWindow = const Duration(seconds: 60),
  })  : _repository = repository,
        _folderRepository = folderRepository,
        _loadCustomFolders = loadCustomFolders,
        _saveCustomFolders = saveCustomFolders,
        _loadRecentOpenedIds = loadRecentOpenedIds,
        _saveRecentOpenedIds = saveRecentOpenedIds,
        _loadPinnedFolderIds = loadPinnedFolderIds,
        _savePinnedFolderIds = savePinnedFolderIds,
        _nowUtcProvider = nowUtcProvider,
        _safeFetchFolders = safeFetchFolders;

  static bool stringListsEqual(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  List<String> normalizeFolderList(Iterable<String> raw) {
    final seen = <String>{};
    final out = <String>[];
    for (final entry in raw) {
      final trimmed = entry.trim();
      if (trimmed.isEmpty) continue;
      final norm = NoteDomainHelpers.normalizeFlutterCategory(trimmed);
      if (NoteEntity.defaultCategories.contains(norm)) continue;
      if (seen.add(norm)) out.add(norm);
    }
    return List<String>.unmodifiable(out);
  }

  List<String> normalizeRecentOpenedIds(
    Iterable<String> raw, {
    Iterable<NoteEntity>? eligibleNotes,
  }) {
    final activeIds = eligibleNotes == null
        ? null
        : <String>{
            for (final n in eligibleNotes)
              if (NoteDomainHelpers.isActive(n)) n.id,
          };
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

  List<String> normalizePinnedFolderIds(
    Iterable<String> raw, {
    Iterable<NoteFolderEntity>? eligibleFolders,
  }) {
    final validIds = eligibleFolders == null
        ? null
        : <String>{
            for (final folder in eligibleFolders)
              if (folder.id.trim().isNotEmpty) folder.id.trim(),
          };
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

  Future<void> persistRecentOpenedIdsSafely(List<String> ids) async {
    final saver = _saveRecentOpenedIds;
    if (saver == null) return;
    try {
      await saver(ids);
    } catch (_) {
      // Device-local history cache failures must never block note workflows.
    }
  }

  Future<void> persistPinnedFolderIdsSafely(List<String> ids) async {
    final saver = _savePinnedFolderIds;
    if (saver == null) return;
    try {
      await saver(ids);
    } catch (_) {
      // Device-local pinned-folder cache failures must never block note workflows.
    }
  }

  Future<List<String>> loadCustomFoldersOrKeep(List<String> fallback) async {
    final loader = _loadCustomFolders;
    if (loader == null) return fallback;
    try {
      return normalizeFolderList(await loader());
    } catch (_) {
      return fallback;
    }
  }

  Future<({List<String> ids, List<String>? idsToPersist})>
      loadAndReconcileRecentOpenedIds({
    required List<String> currentIds,
    required List<NoteEntity> persistedNotes,
  }) async {
    var rawRecentIds = currentIds;
    var loadedFromStorage = false;
    final loader = _loadRecentOpenedIds;
    if (loader != null) {
      try {
        rawRecentIds = await loader();
        loadedFromStorage = true;
      } catch (_) {}
    }
    final reconciled = normalizeRecentOpenedIds(
      rawRecentIds,
      eligibleNotes: persistedNotes,
    );
    if (_lastRecordedOpenedNoteId != null &&
        !reconciled.contains(_lastRecordedOpenedNoteId)) {
      _lastRecordedOpenedNoteId = null;
      _lastRecordedOpenedAtUtc = null;
    }
    final shouldPersist = loadedFromStorage &&
        !stringListsEqual(rawRecentIds.toList(growable: false), reconciled);
    return (ids: reconciled, idsToPersist: shouldPersist ? reconciled : null);
  }

  Future<({List<String> ids, List<String>? idsToPersist})>
      loadAndReconcilePinnedFolderIds({
    required List<String> currentIds,
    required List<NoteFolderEntity>? loadedFolders,
  }) async {
    var rawPinnedIds = currentIds;
    var loadedFromStorage = false;
    final loader = _loadPinnedFolderIds;
    if (loader != null) {
      try {
        rawPinnedIds = await loader();
        loadedFromStorage = true;
      } catch (_) {}
    }
    final reconciled = normalizePinnedFolderIds(
      rawPinnedIds,
      eligibleFolders: loadedFolders,
    );
    final shouldPersist = loadedFromStorage &&
        !stringListsEqual(rawPinnedIds.toList(growable: false), reconciled);
    return (ids: reconciled, idsToPersist: shouldPersist ? reconciled : null);
  }

  Future<NotesPinFolderOutcome> pinFolder(
    NotesModuleState state,
    String folderId,
  ) async {
    const missingFolderMsg =
        'Folder no longer exists. It may have been deleted.';
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) {
      return (
        state: state,
        notify: false,
        idsToPersist: null,
        ok: false,
        errorMessage: missingFolderMsg,
      );
    }

    final currentNormalized = normalizePinnedFolderIds(
      state.pinnedFolderIds,
      eligibleFolders: _folderRepository != null ? state.folders : null,
    );

    if (currentNormalized.contains(cleanId)) {
      final changed = !stringListsEqual(
        state.pinnedFolderIds,
        currentNormalized,
      );
      return (
        state: changed
            ? state.copyWith(pinnedFolderIds: currentNormalized)
            : state,
        notify: changed,
        idsToPersist: changed ? currentNormalized : null,
        ok: true,
        errorMessage: null,
      );
    }

    var latestFolders = state.folders;
    final folderRepo = _folderRepository;
    var target = state.findFolderById(cleanId);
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

    if ((folderRepo != null || latestFolders.isNotEmpty) && target == null) {
      return (
        state: state,
        notify: false,
        idsToPersist: null,
        ok: false,
        errorMessage: missingFolderMsg,
      );
    }

    final reconciled = normalizePinnedFolderIds(
      currentNormalized,
      eligibleFolders: folderRepo != null ? latestFolders : null,
    );
    if (reconciled.length >= maxPinnedFolders) {
      return (
        state: state,
        notify: false,
        idsToPersist: null,
        ok: false,
        errorMessage:
            'You can pin up to $maxPinnedFolders folders. Unpin one to add another.',
      );
    }

    final nextIds = List<String>.unmodifiable(<String>[...reconciled, cleanId]);
    return (
      state: state.copyWith(folders: latestFolders, pinnedFolderIds: nextIds),
      notify: true,
      idsToPersist: nextIds,
      ok: true,
      errorMessage: null,
    );
  }

  NotesPinFolderOutcome unpinFolder(NotesModuleState state, String folderId) {
    final cleanId = folderId.trim();
    if (cleanId.isEmpty || !state.pinnedFolderIds.contains(cleanId)) {
      return (
        state: state,
        notify: false,
        idsToPersist: null,
        ok: true,
        errorMessage: null,
      );
    }
    final filtered = state.pinnedFolderIds
        .where((id) => id.trim() != cleanId)
        .toList(growable: false);
    final nextIds = normalizePinnedFolderIds(
      filtered,
      eligibleFolders: _folderRepository != null ? state.folders : null,
    );
    if (stringListsEqual(state.pinnedFolderIds, nextIds)) {
      return (
        state: state,
        notify: false,
        idsToPersist: null,
        ok: true,
        errorMessage: null,
      );
    }
    return (
      state: state.copyWith(pinnedFolderIds: nextIds),
      notify: true,
      idsToPersist: nextIds,
      ok: true,
      errorMessage: null,
    );
  }

  ({NotesModuleState state, List<String>? idsToPersist})
      pruneRecentOpenedIdsInState(
    NotesModuleState state,
    Set<String> removedIds,
  ) {
    if (removedIds.isEmpty) return (state: state, idsToPersist: null);
    if (_lastRecordedOpenedNoteId != null &&
        removedIds.contains(_lastRecordedOpenedNoteId)) {
      _lastRecordedOpenedNoteId = null;
      _lastRecordedOpenedAtUtc = null;
    }
    final current = state.recentlyOpenedNoteIds;
    final filtered =
        current.where((id) => !removedIds.contains(id)).toList(growable: false);
    if (stringListsEqual(current, filtered)) {
      return (state: state, idsToPersist: null);
    }
    final next = List<String>.unmodifiable(filtered);
    return (
      state: state.copyWith(recentlyOpenedNoteIds: next),
      idsToPersist: next,
    );
  }

  ({
    NotesModuleState state,
    bool notify,
    bool recorded,
    bool persistBeforeNotify,
    List<String>? idsToPersist,
  }) prepareRecordNoteOpened(NotesModuleState state, String noteId) {
    final cleanId = noteId.trim();
    if (cleanId.isEmpty) {
      return (
        state: state,
        notify: false,
        recorded: false,
        persistBeforeNotify: false,
        idsToPersist: null,
      );
    }

    final note = state.findById(cleanId);
    if (note == null || !NoteDomainHelpers.isActive(note)) {
      final hadStale = state.recentlyOpenedNoteIds.contains(cleanId);
      final pruned = pruneRecentOpenedIdsInState(state, <String>{cleanId});
      return (
        state: pruned.state,
        notify: hadStale,
        recorded: false,
        persistBeforeNotify: true,
        idsToPersist: pruned.idsToPersist,
      );
    }

    final nowUtc = _nowUtcProvider().toUtc();
    final isSameTopNote = _lastRecordedOpenedNoteId == cleanId &&
        state.recentlyOpenedNoteIds.isNotEmpty &&
        state.recentlyOpenedNoteIds.first == cleanId;
    if (isSameTopNote && _lastRecordedOpenedAtUtc != null) {
      final elapsed = nowUtc.difference(_lastRecordedOpenedAtUtc!);
      if (!elapsed.isNegative && elapsed < recentOpenedThrottleWindow) {
        return (
          state: state,
          notify: false,
          recorded: false,
          persistBeforeNotify: false,
          idsToPersist: null,
        );
      }
    }

    final nextIds = normalizeRecentOpenedIds(
      <String>[cleanId, ...state.recentlyOpenedNoteIds],
      eligibleNotes: state.notes,
    );
    _lastRecordedOpenedNoteId = cleanId;
    _lastRecordedOpenedAtUtc = nowUtc;

    return (
      state: state.copyWith(recentlyOpenedNoteIds: nextIds),
      notify: true,
      recorded: true,
      persistBeforeNotify: false,
      idsToPersist: nextIds,
    );
  }

  NotesRecentCacheOutcome prepareRemoveFromRecentlyOpened(
    NotesModuleState state,
    String noteId,
  ) {
    final cleanId = noteId.trim();
    if (cleanId.isEmpty) {
      return (state: state, notify: false, idsToPersist: null);
    }
    final hadId = state.recentlyOpenedNoteIds.contains(cleanId);
    final pruned = pruneRecentOpenedIdsInState(state, <String>{cleanId});
    return (
      state: pruned.state,
      notify: hadId,
      idsToPersist: pruned.idsToPersist,
    );
  }

  NotesRecentCacheOutcome prepareReconcileRecentlyOpenedNotes(
    NotesModuleState state,
  ) {
    final current = state.recentlyOpenedNoteIds;
    final cleaned =
        normalizeRecentOpenedIds(current, eligibleNotes: state.notes);
    if (_lastRecordedOpenedNoteId != null &&
        !cleaned.contains(_lastRecordedOpenedNoteId)) {
      _lastRecordedOpenedNoteId = null;
      _lastRecordedOpenedAtUtc = null;
    }
    if (stringListsEqual(current, cleaned)) {
      return (state: state, notify: false, idsToPersist: null);
    }
    return (
      state: state.copyWith(recentlyOpenedNoteIds: cleaned),
      notify: true,
      idsToPersist: cleaned,
    );
  }

  // --- Legacy Custom Category Folders (notes_custom_folders) ---

  Future<NotesLegacyFolderOutcome> createFolder(
    NotesModuleState state,
    String rawName,
  ) async {
    NotesLegacyFolderOutcome fail(String msg, {bool notify = false}) => (
          state: notify ? state.copyWith(errorMessage: msg) : state,
          notify: notify,
          ok: false,
          folder: null,
          errorMessage: msg,
        );
    final trimmed = rawName.trim();
    if (trimmed.isEmpty) return fail('Folder name cannot be empty.');
    if (NoteDomainHelpers.isReservedFolderName(trimmed)) {
      return fail('"$trimmed" is a reserved view name.');
    }
    final normalized = NoteDomainHelpers.normalizeFlutterCategory(trimmed);
    if (state.availableAllCategories.contains(normalized)) {
      return fail('Folder "$trimmed" already exists.');
    }
    final nextCustomFolders =
        normalizeFolderList([...state.customFolders, normalized]);
    try {
      if (_saveCustomFolders != null) {
        await _saveCustomFolders(nextCustomFolders);
      }
      return (
        state: state.copyWith(
          customFolders: nextCustomFolders,
          clearError: true,
        ),
        notify: true,
        ok: true,
        folder: normalized,
        errorMessage: null,
      );
    } catch (e) {
      return fail(e.toString(), notify: true);
    }
  }

  Future<NotesLegacyRenameOutcome> renameFolder(
    NotesModuleState state,
    String oldName,
    String newName,
  ) async {
    NotesLegacyRenameOutcome fail(
      String msg, {
      int affected = 0,
      bool notify = false,
    }) =>
        (
          state: notify ? state.copyWith(errorMessage: msg) : state,
          notify: notify,
          ok: false,
          folder: null,
          affectedCount: affected,
          errorMessage: msg,
        );
    final oldNorm = NoteDomainHelpers.normalizeFlutterCategory(oldName);
    if (NoteEntity.defaultCategories.contains(oldNorm)) {
      return fail('Built-in folders cannot be renamed.');
    }
    final trimmedNew = newName.trim();
    if (trimmedNew.isEmpty) return fail('Folder name cannot be empty.');
    if (NoteDomainHelpers.isReservedFolderName(trimmedNew)) {
      return fail('"$trimmedNew" is a reserved view name.');
    }
    final newNorm = NoteDomainHelpers.normalizeFlutterCategory(trimmedNew);
    if (newNorm == oldNorm) {
      return (
        state: state,
        notify: false,
        ok: true,
        folder: newNorm,
        affectedCount: 0,
        errorMessage: null,
      );
    }
    if (state.availableAllCategories.contains(newNorm)) {
      return fail('Folder "$trimmedNew" already exists.');
    }

    var renamedCount = 0;
    final updatedById = <String, NoteEntity>{};
    try {
      for (final note in state.notes) {
        if (NoteDomainHelpers.isTrashed(note) || note.category != oldNorm) {
          continue;
        }
        final saved = await _repository.updateNote(
          note.copyWith(category: newNorm, updatedAt: EthiopiaClock.nowUtc()),
        );
        updatedById[saved.id] = saved;
        renamedCount++;
      }

      final nextNotes = state.notes
          .map((n) => updatedById[n.id] ?? n)
          .toList(growable: false);
      final nextCustomFolders = normalizeFolderList([
        for (final f in state.customFolders)
          if (f != oldNorm) f,
        newNorm,
      ]);
      if (_saveCustomFolders != null) {
        await _saveCustomFolders(nextCustomFolders);
      }
      return (
        state: state.copyWith(
          notes: List<NoteEntity>.unmodifiable(nextNotes),
          customFolders: nextCustomFolders,
          categoryFilter:
              state.categoryFilter == oldNorm ? newNorm : state.categoryFilter,
          clearError: true,
        ),
        notify: true,
        ok: true,
        folder: newNorm,
        affectedCount: renamedCount,
        errorMessage: null,
      );
    } catch (e) {
      return fail(e.toString(), affected: renamedCount, notify: true);
    }
  }

  Future<NotesLegacyDeleteOutcome> deleteFolder(
    NotesModuleState state,
    String folderName, {
    String destinationFolder = 'general',
  }) async {
    final targetNorm = NoteDomainHelpers.normalizeFlutterCategory(folderName);
    if (NoteEntity.defaultCategories.contains(targetNorm)) {
      return (
        state: state,
        notify: false,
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
      for (final note in state.notes) {
        if (NoteDomainHelpers.isTrashed(note) || note.category != targetNorm) {
          continue;
        }
        final saved = await _repository.updateNote(
          note.copyWith(category: safeDest, updatedAt: EthiopiaClock.nowUtc()),
        );
        updatedById[saved.id] = saved;
        movedCount++;
      }

      final nextNotes = state.notes
          .map((n) => updatedById[n.id] ?? n)
          .toList(growable: false);
      final nextCustomFolders = normalizeFolderList(
        state.customFolders.where((f) => f != targetNorm),
      );
      if (_saveCustomFolders != null) {
        await _saveCustomFolders(nextCustomFolders);
      }
      return (
        state: state.copyWith(
          notes: List<NoteEntity>.unmodifiable(nextNotes),
          customFolders: nextCustomFolders,
          categoryFilter:
              state.categoryFilter == targetNorm ? 'all' : state.categoryFilter,
          clearError: true,
        ),
        notify: true,
        ok: true,
        movedCount: movedCount,
        destinationFolder: safeDest,
        errorMessage: null,
      );
    } catch (e) {
      final reason = e.toString();
      return (
        state: state.copyWith(errorMessage: reason),
        notify: true,
        ok: false,
        movedCount: movedCount,
        destinationFolder: safeDest,
        errorMessage: reason,
      );
    }
  }
}
