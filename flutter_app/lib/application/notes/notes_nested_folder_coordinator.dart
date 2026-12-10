import '../../domain/notes/note_contracts.dart';
import '../../domain/notes/note_folder_models.dart';
import '../../domain/notes/note_folder_tree.dart';
import '../../domain/notes/note_helpers.dart';
import '../../domain/notes/note_models.dart';
import 'notes_state.dart';

typedef NotesLoadFoldersOutcome = ({
  NotesModuleState state,
  bool notify,
  List<NoteFolderEntity> folders,
  List<String>? pinnedIdsToPersist,
});

typedef NotesNestedFolderOutcome = ({
  NotesModuleState state,
  bool notify,
  bool ok,
  NoteFolderEntity? folder,
  String? errorMessage,
});

typedef NotesDeleteFolderOutcome = ({
  NotesModuleState state,
  bool notify,
  List<String>? pinnedIdsToPersist,
  bool ok,
  String? errorMessage,
});

typedef NotesFolderAssignmentOutcome = ({
  NotesModuleState state,
  bool notify,
  bool saved,
  NoteEntity? note,
  String? errorMessage,
});

/// Application-layer coordinator for authoritative nested folders (Schema v17)
/// and folder-note assignment workflows.
///
/// Stateless worker invoked strictly inside [NotesController]'s serialized
/// mutation queue. Never owns mutable module state or calls `notifyListeners()`.
class NotesNestedFolderCoordinator {
  static const String _repoUnavailableMsg = 'Folder repository is unavailable.';

  final INotesRepository _repository;
  final INotesFolderRepository? _folderRepository;
  final List<String> Function(
    Iterable<String> raw, {
    Iterable<NoteFolderEntity>? eligibleFolders,
  }) _normalizePinnedFolderIds;
  final NotesModuleState Function(NotesModuleState state, NoteEntity note)
      _upsertInState;

  const NotesNestedFolderCoordinator({
    required INotesRepository repository,
    required INotesFolderRepository? folderRepository,
    required List<String> Function(
      Iterable<String> raw, {
      Iterable<NoteFolderEntity>? eligibleFolders,
    }) normalizePinnedFolderIds,
    required NotesModuleState Function(NotesModuleState state, NoteEntity note)
        upsertInState,
  })  : _repository = repository,
        _folderRepository = folderRepository,
        _normalizePinnedFolderIds = normalizePinnedFolderIds,
        _upsertInState = upsertInState;

  List<NoteFolderEntity> sortFolders(Iterable<NoteFolderEntity> raw) {
    final sorted = List<NoteFolderEntity>.from(raw)
      ..sort(NoteFolderTree.compareFolders);
    return List<NoteFolderEntity>.unmodifiable(sorted);
  }

  bool shouldClearSelectedFolder(
    String? selectedFolderId,
    List<NoteFolderEntity> folders,
  ) =>
      selectedFolderId != null && !folders.any((f) => f.id == selectedFolderId);

  Set<String> withAncestorsExpanded(
    Set<String> base,
    String? folderId,
    List<NoteFolderEntity> folders,
  ) {
    final cleanId = folderId?.trim();
    if (cleanId == null || cleanId.isEmpty) return base;
    final ancestors =
        NoteFolderTree.getAncestors(folders, cleanId, includeSelf: false);
    if (ancestors.isEmpty) return base;
    var changed = false;
    final next = Set<String>.from(base);
    for (final ancestor in ancestors) {
      if (next.add(ancestor.id)) changed = true;
    }
    return changed ? Set<String>.unmodifiable(next) : base;
  }

  Set<String> reconcileExpandedFolderIds({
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
    return Set<String>.unmodifiable(
      withAncestorsExpanded(next, selectedFolderId, folders),
    );
  }

  Future<List<NoteFolderEntity>?> safeFetchFolders(
    INotesFolderRepository folderRepo,
  ) async {
    try {
      return sortFolders(await folderRepo.getFolders());
    } catch (_) {
      return null;
    }
  }

  Future<List<NoteEntity>?> safeFetchNotes() async {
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

  static bool _stringListsEqual(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  NotesNestedFolderOutcome _failFolder(
    NotesModuleState state,
    String message, {
    bool notify = false,
  }) =>
      (
        state: notify ? state.copyWith(errorMessage: message) : state,
        notify: notify,
        ok: false,
        folder: null,
        errorMessage: message,
      );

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
      if ((msg.startsWith('Destination folder ') ||
              msg.startsWith('Reassignment target folder ')) &&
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

  Future<({NotesModuleState state, List<String>? pinnedIdsToPersist})>
      _resyncAfterFailure(
    NotesModuleState state,
    INotesFolderRepository folderRepo, {
    bool fetchNotes = false,
    bool reconcilePinned = false,
    String? errorMessage,
  }) async {
    final resyncedFolders = await safeFetchFolders(folderRepo);
    final resyncedNotes = fetchNotes ? await safeFetchNotes() : null;
    final clearSelected = resyncedFolders != null &&
        shouldClearSelectedFolder(state.selectedFolderId, resyncedFolders);
    final nextExpanded = resyncedFolders != null
        ? reconcileExpandedFolderIds(
            current: state.expandedFolderIds,
            folders: resyncedFolders,
            selectedFolderId: clearSelected ? null : state.selectedFolderId,
            pruneMissing: true,
          )
        : state.expandedFolderIds;
    final reconciledPinned = (reconcilePinned && resyncedFolders != null)
        ? _normalizePinnedFolderIds(
            state.pinnedFolderIds,
            eligibleFolders: resyncedFolders,
          )
        : state.pinnedFolderIds;
    final pinnedChanged = reconcilePinned &&
        resyncedFolders != null &&
        !_stringListsEqual(state.pinnedFolderIds, reconciledPinned);

    return (
      state: state.copyWith(
        folders: resyncedFolders,
        notes: resyncedNotes,
        clearSelectedFolder: clearSelected,
        expandedFolderIds: nextExpanded,
        pinnedFolderIds: reconciledPinned,
        errorMessage: errorMessage ?? state.errorMessage,
      ),
      pinnedIdsToPersist: pinnedChanged ? reconciledPinned : null,
    );
  }

  Future<NotesLoadFoldersOutcome> loadFolders(NotesModuleState state) async {
    final folderRepo = _folderRepository;
    if (folderRepo == null) {
      return (
        state: state,
        notify: false,
        folders: state.folders,
        pinnedIdsToPersist: null,
      );
    }
    try {
      final loaded = sortFolders(await folderRepo.getFolders());
      final clearSelection =
          shouldClearSelectedFolder(state.selectedFolderId, loaded);
      final nextExpanded = reconcileExpandedFolderIds(
        current: state.expandedFolderIds,
        folders: loaded,
        selectedFolderId: clearSelection ? null : state.selectedFolderId,
        pruneMissing: true,
      );
      final reconciledPinned = _normalizePinnedFolderIds(
        state.pinnedFolderIds,
        eligibleFolders: loaded,
      );
      final pinnedChanged =
          !_stringListsEqual(state.pinnedFolderIds, reconciledPinned);
      return (
        state: state.copyWith(
          folders: loaded,
          clearSelectedFolder: clearSelection,
          expandedFolderIds: nextExpanded,
          pinnedFolderIds: reconciledPinned,
          clearError: true,
        ),
        notify: true,
        folders: loaded,
        pinnedIdsToPersist: pinnedChanged ? reconciledPinned : null,
      );
    } catch (e) {
      return (
        state: state.copyWith(errorMessage: e.toString()),
        notify: true,
        folders: state.folders,
        pinnedIdsToPersist: null,
      );
    }
  }

  Future<List<NoteEntity>> fetchNotesInFolder(
    NotesModuleState state,
    String folderId, {
    bool includeSubfolders = false,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) {
    final folderRepo = _folderRepository;
    if (folderRepo == null) {
      return Future<List<NoteEntity>>.value(
        state.notesInFolder(
          folderId,
          includeSubfolders: includeSubfolders,
          includeArchived: includeArchived,
          includeTrashed: includeTrashed,
        ),
      );
    }
    return folderRepo.getNotesInFolder(
      folderId,
      includeSubfolders: includeSubfolders,
      includeArchived: includeArchived,
      includeTrashed: includeTrashed,
    );
  }

  Future<NotesNestedFolderOutcome> createNestedFolder(
    NotesModuleState state, {
    String? id,
    required String name,
    String? parentId,
    int? sortOrder,
  }) async {
    final folderRepo = _folderRepository;
    if (folderRepo == null) {
      return _failFolder(state, _repoUnavailableMsg, notify: true);
    }
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      return _failFolder(state, 'Folder name cannot be empty.');
    }

    final normalizedParentId =
        (parentId?.trim().isEmpty ?? true) ? null : parentId!.trim();
    final requestedId = (id?.trim().isEmpty ?? true) ? null : id!.trim();
    if (normalizedParentId != null &&
        requestedId != null &&
        normalizedParentId == requestedId) {
      return _failFolder(state, 'A folder cannot be its own parent.');
    }
    if (requestedId != null &&
        BuiltInNoteFolderIds.isProtectedSystemId(requestedId)) {
      return _failFolder(
        state,
        'Cannot create custom folder with protected system ID "$requestedId".',
      );
    }
    if (normalizedParentId == null &&
        NoteDomainHelpers.isReservedFolderName(trimmedName)) {
      return _failFolder(state, '"$trimmedName" is a reserved view name.');
    }
    if (!NoteFolderTree.isSiblingNameUnique(
      folders: state.folders,
      parentId: normalizedParentId,
      candidateName: trimmedName,
    )) {
      return _failFolder(
        state,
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
      final refreshed = sortFolders(await folderRepo.getFolders());
      final nextExpanded = created.parentId != null
          ? withAncestorsExpanded(
              state.expandedFolderIds,
              created.id,
              refreshed,
            )
          : state.expandedFolderIds;
      return (
        state: state.copyWith(
          folders: refreshed,
          expandedFolderIds: nextExpanded,
          clearError: true,
        ),
        notify: true,
        ok: true,
        folder: created,
        errorMessage: null,
      );
    } catch (e) {
      final reason = _formatNestedFolderError(e);
      final resynced = await _resyncAfterFailure(
        state,
        folderRepo,
        errorMessage: _isNestedFolderValidationException(e) ? null : reason,
      );
      return (
        state: resynced.state,
        notify: true,
        ok: false,
        folder: null,
        errorMessage: reason,
      );
    }
  }

  Future<NotesNestedFolderOutcome> renameNestedFolder(
    NotesModuleState state, {
    required String folderId,
    required String newName,
  }) async {
    final folderRepo = _folderRepository;
    if (folderRepo == null) {
      return _failFolder(state, _repoUnavailableMsg, notify: true);
    }
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) {
      return _failFolder(
        state,
        'Folder no longer exists. It may have been deleted.',
      );
    }
    final existing = state.findFolderById(cleanId);
    if (BuiltInNoteFolderIds.isProtectedSystemId(cleanId) ||
        (existing != null && !NoteFolderTree.canRenameFolder(existing))) {
      return _failFolder(
        state,
        'Built-in system folder "${existing?.name ?? cleanId}" cannot be renamed.',
      );
    }
    final trimmedNew = newName.trim();
    if (trimmedNew.isEmpty) {
      return _failFolder(state, 'Folder name cannot be empty.');
    }
    if (existing != null) {
      if (existing.parentId == null &&
          NoteDomainHelpers.isReservedFolderName(trimmedNew)) {
        return _failFolder(state, '"$trimmedNew" is a reserved view name.');
      }
      if (!NoteFolderTree.isSiblingNameUnique(
        folders: state.folders,
        parentId: existing.parentId,
        candidateName: trimmedNew,
        excludeFolderId: existing.id,
      )) {
        return _failFolder(
          state,
          'A folder named "$trimmedNew" already exists in this location.',
        );
      }
    }
    try {
      final renamed =
          await folderRepo.renameFolder(folderId: cleanId, newName: trimmedNew);
      final refreshed = sortFolders(await folderRepo.getFolders());
      final nextExpanded = reconcileExpandedFolderIds(
        current: state.expandedFolderIds,
        folders: refreshed,
        selectedFolderId: state.selectedFolderId,
        pruneMissing: true,
      );
      return (
        state: state.copyWith(
          folders: refreshed,
          expandedFolderIds: nextExpanded,
          clearError: true,
        ),
        notify: true,
        ok: true,
        folder: renamed,
        errorMessage: null,
      );
    } catch (e) {
      final reason = _formatNestedFolderError(e);
      final resynced = await _resyncAfterFailure(
        state,
        folderRepo,
        errorMessage: _isNestedFolderValidationException(e) ? null : reason,
      );
      return (
        state: resynced.state,
        notify: true,
        ok: false,
        folder: null,
        errorMessage: reason,
      );
    }
  }

  Future<NotesNestedFolderOutcome> moveNestedFolder(
    NotesModuleState state, {
    required String folderId,
    required String? newParentId,
  }) async {
    final folderRepo = _folderRepository;
    if (folderRepo == null) {
      return _failFolder(state, _repoUnavailableMsg, notify: true);
    }
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) {
      return _failFolder(
        state,
        'Folder no longer exists. It may have been deleted.',
      );
    }
    final normalizedParentId =
        (newParentId?.trim().isEmpty ?? true) ? null : newParentId!.trim();
    final existing = state.findFolderById(cleanId);
    if (BuiltInNoteFolderIds.isProtectedSystemId(cleanId) ||
        (existing != null && !NoteFolderTree.canMoveFolder(existing))) {
      return _failFolder(
        state,
        'Built-in system folder "${existing?.name ?? cleanId}" cannot be moved.',
      );
    }
    if (normalizedParentId == cleanId ||
        (existing != null &&
            NoteFolderTree.wouldCreateCycle(
              folders: state.folders,
              folderId: existing.id,
              targetParentId: normalizedParentId,
            ))) {
      return _failFolder(
        state,
        'Cannot move folder "${existing?.name ?? cleanId}" into itself or one of its subfolders.',
      );
    }
    if (existing != null) {
      if (normalizedParentId == null &&
          NoteDomainHelpers.isReservedFolderName(existing.name)) {
        return _failFolder(
          state,
          '"${existing.name}" is a reserved view name.',
        );
      }
      if (!NoteFolderTree.isSiblingNameUnique(
        folders: state.folders,
        parentId: normalizedParentId,
        candidateName: existing.name,
        excludeFolderId: existing.id,
      )) {
        return _failFolder(
          state,
          'A folder named "${existing.name}" already exists in the destination.',
        );
      }
    }
    try {
      final moved = await folderRepo.moveFolder(
        folderId: cleanId,
        newParentId: normalizedParentId,
      );
      final refreshed = sortFolders(await folderRepo.getFolders());
      final withDest =
          withAncestorsExpanded(state.expandedFolderIds, moved.id, refreshed);
      final nextExpanded = reconcileExpandedFolderIds(
        current: withDest,
        folders: refreshed,
        selectedFolderId: state.selectedFolderId,
        pruneMissing: true,
      );
      return (
        state: state.copyWith(
          folders: refreshed,
          expandedFolderIds: nextExpanded,
          clearError: true,
        ),
        notify: true,
        ok: true,
        folder: moved,
        errorMessage: null,
      );
    } catch (e) {
      final reason = _formatNestedFolderError(e);
      final resynced = await _resyncAfterFailure(
        state,
        folderRepo,
        errorMessage: _isNestedFolderValidationException(e) ? null : reason,
      );
      return (
        state: resynced.state,
        notify: true,
        ok: false,
        folder: null,
        errorMessage: reason,
      );
    }
  }

  Future<NotesDeleteFolderOutcome> deleteNestedFolder(
    NotesModuleState state,
    String folderId, {
    String? reassignNotesToFolderId,
    bool? selectDestinationOnDelete,
  }) async {
    NotesDeleteFolderOutcome failDelete(String msg, {bool notify = false}) =>
        (
          state: notify ? state.copyWith(errorMessage: msg) : state,
          notify: notify,
          pinnedIdsToPersist: null,
          ok: false,
          errorMessage: msg,
        );

    final folderRepo = _folderRepository;
    if (folderRepo == null) {
      return failDelete(_repoUnavailableMsg, notify: true);
    }
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) {
      return failDelete('Folder no longer exists. It may have been deleted.');
    }
    final existing = state.findFolderById(cleanId);
    if (BuiltInNoteFolderIds.isProtectedSystemId(cleanId) ||
        (existing != null && !NoteFolderTree.canDeleteFolder(existing))) {
      return failDelete(
        'Built-in system folder "${existing?.name ?? cleanId}" cannot be deleted.',
      );
    }

    final rawTarget = reassignNotesToFolderId?.trim();
    final explicitTarget =
        (rawTarget != null && rawTarget.isNotEmpty) ? rawTarget : null;
    if (explicitTarget != null && explicitTarget == cleanId) {
      return failDelete(
        'Notes cannot be reassigned to the folder being deleted.',
      );
    }
    if (existing != null) {
      final childCount =
          state.folders.where((f) => f.parentId == existing.id).length;
      if (childCount > 0) {
        return failDelete(
          'Cannot delete "${existing.name}" while it contains $childCount child '
          '${childCount == 1 ? 'folder' : 'folders'}. Move child folders elsewhere first.',
        );
      }
    }
    if (explicitTarget != null &&
        await folderRepo.getFolderById(explicitTarget) == null) {
      final resynced = await _resyncAfterFailure(state, folderRepo);
      return (
        state: resynced.state,
        notify: true,
        pinnedIdsToPersist: null,
        ok: false,
        errorMessage:
            'Destination folder no longer exists. It may have been deleted.',
      );
    }

    try {
      await folderRepo.deleteFolder(
        cleanId,
        reassignNotesToFolderId: explicitTarget,
      );
      final refreshedFolders = sortFolders(await folderRepo.getFolders());
      final refreshedNotes = await _repository.getNotes(
        includeArchived: true,
        includeTrashed: true,
      );
      final fallbackDestId = explicitTarget ??
          (existing?.parentId != null && existing!.parentId!.trim().isNotEmpty
              ? existing.parentId!.trim()
              : BuiltInNoteFolderIds.general);
      final safeFallbackDestId = refreshedFolders
              .any((f) => f.id == fallbackDestId)
          ? fallbackDestId
          : (refreshedFolders.any((f) => f.id == BuiltInNoteFolderIds.general)
              ? BuiltInNoteFolderIds.general
              : null);

      final currentSelected = state.selectedFolderId;
      final wasDeletedSelected = currentSelected == cleanId;
      final wasOrphanedSelection = currentSelected != null &&
          !wasDeletedSelected &&
          !refreshedFolders.any((f) => f.id == currentSelected);
      final shouldSelectDest =
          selectDestinationOnDelete ?? (explicitTarget != null);

      String? nextSelectedFolderId = currentSelected;
      var clearSelection = false;
      if (wasOrphanedSelection || (wasDeletedSelected && shouldSelectDest)) {
        nextSelectedFolderId = safeFallbackDestId;
        clearSelection = safeFallbackDestId == null;
      } else if (wasDeletedSelected) {
        nextSelectedFolderId = null;
        clearSelection = true;
      }

      final nextExpanded = reconcileExpandedFolderIds(
        current: state.expandedFolderIds,
        folders: refreshedFolders,
        selectedFolderId: nextSelectedFolderId,
        pruneMissing: true,
      );
      final reconciledPinned = _normalizePinnedFolderIds(
        state.pinnedFolderIds,
        eligibleFolders: refreshedFolders,
      );
      final pinnedChanged =
          !_stringListsEqual(state.pinnedFolderIds, reconciledPinned);
      return (
        state: state.copyWith(
          folders: refreshedFolders,
          notes: List<NoteEntity>.unmodifiable(refreshedNotes),
          selectedFolderId: clearSelection ? null : nextSelectedFolderId,
          clearSelectedFolder: clearSelection,
          expandedFolderIds: nextExpanded,
          pinnedFolderIds: reconciledPinned,
          clearError: true,
        ),
        notify: true,
        pinnedIdsToPersist: pinnedChanged ? reconciledPinned : null,
        ok: true,
        errorMessage: null,
      );
    } catch (e) {
      final reason = _formatNestedFolderError(e);
      final resynced = await _resyncAfterFailure(
        state,
        folderRepo,
        fetchNotes: true,
        reconcilePinned: true,
        errorMessage: _isNestedFolderValidationException(e) ? null : reason,
      );
      return (
        state: resynced.state,
        notify: true,
        pinnedIdsToPersist: resynced.pinnedIdsToPersist,
        ok: false,
        errorMessage: reason,
      );
    }
  }

  Future<NotesFolderAssignmentOutcome> assignNoteToFolder(
    NotesModuleState state, {
    required String noteId,
    required String folderId,
    required bool activeOnly,
  }) async {
    NotesFolderAssignmentOutcome failMove(
      NotesModuleState nextState,
      String msg, {
      required bool notify,
    }) =>
        (
          state: nextState,
          notify: notify,
          saved: false,
          note: null,
          errorMessage: msg,
        );

    final folderRepo = _folderRepository;
    if (folderRepo == null) {
      return failMove(
        state.copyWith(errorMessage: _repoUnavailableMsg),
        _repoUnavailableMsg,
        notify: true,
      );
    }
    final cleanNoteId = noteId.trim();
    final cleanFolderId = folderId.trim();
    final existing = state.findById(cleanNoteId);
    if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
      final reason = existing == null
          ? 'Note no longer exists.'
          : 'Restore note from Trash before moving folders.';
      return failMove(
        activeOnly ? state : state.copyWith(errorMessage: reason),
        reason,
        notify: !activeOnly,
      );
    }
    if (activeOnly && NoteDomainHelpers.isArchived(existing)) {
      return failMove(state, 'Unarchive note before moving folders.',
          notify: false);
    }
    if (cleanFolderId.isEmpty) {
      const reason = 'Target folder ID cannot be empty.';
      return failMove(
        activeOnly ? state : state.copyWith(errorMessage: reason),
        reason,
        notify: !activeOnly,
      );
    }
    if (activeOnly) {
      final freshNote = await _repository.getNoteById(cleanNoteId);
      if (freshNote == null ||
          NoteDomainHelpers.isTrashed(freshNote) ||
          NoteDomainHelpers.isArchived(freshNote)) {
        final resyncedNotes = await safeFetchNotes();
        final reason = freshNote == null
            ? 'Note no longer exists. It may have been deleted.'
            : (NoteDomainHelpers.isTrashed(freshNote)
                ? 'Restore note from Trash before moving folders.'
                : 'Unarchive note before moving folders.');
        return failMove(
          state.copyWith(notes: resyncedNotes),
          reason,
          notify: true,
        );
      }
      if (freshNote.folderId == cleanFolderId) {
        if (await folderRepo.getFolderById(cleanFolderId) == null) {
          final resynced = await _resyncAfterFailure(state, folderRepo);
          return failMove(
            resynced.state,
            'Destination folder no longer exists. It may have been deleted.',
            notify: true,
          );
        }
        return (
          state: _upsertInState(state, freshNote),
          notify: true,
          saved: true,
          note: freshNote,
          errorMessage: null,
        );
      }
    }
    try {
      final saved = await folderRepo.assignNoteToFolder(
        noteId: cleanNoteId,
        folderId: cleanFolderId,
      );
      return (
        state: _upsertInState(state, saved),
        notify: true,
        saved: true,
        note: saved,
        errorMessage: null,
      );
    } catch (e) {
      final reason = _formatNoteMoveError(e);
      final resynced = await _resyncAfterFailure(
        state,
        folderRepo,
        fetchNotes: true,
        errorMessage: _isNoteMoveValidationException(e) ? null : reason,
      );
      return failMove(resynced.state, reason, notify: true);
    }
  }
}
