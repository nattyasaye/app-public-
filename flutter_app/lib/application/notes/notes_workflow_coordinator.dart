import 'package:uuid/uuid.dart';

import '../../core/date/shared_date.dart';
import '../../domain/notes/note_contracts.dart';
import '../../domain/notes/note_document_codec.dart';
import '../../domain/notes/note_helpers.dart';
import '../../domain/notes/note_models.dart';
import 'notes_state.dart';

typedef NotesNotifyOutcome = ({NotesModuleState state, bool notify});
typedef NotesSaveOutcome = ({
  NotesModuleState state,
  bool notify,
  bool saved,
  String? errorMessage,
});
typedef NotesNoteOutcome = ({
  NotesModuleState state,
  bool notify,
  NoteEntity? note,
});

/// Application-layer coordinator for Note CRUD, cross-module link persistence,
/// and lifecycle flag mutations.
///
/// Stateless worker invoked strictly inside [NotesController]'s serialized
/// mutation queue. Never owns mutable module state or calls `notifyListeners()`.
class NotesWorkflowCoordinator {
  static const Uuid _uuid = Uuid();

  final INotesRepository _repository;

  const NotesWorkflowCoordinator({
    required INotesRepository repository,
  }) : _repository = repository;

  NotesModuleState upsertInState(NotesModuleState state, NoteEntity note) {
    final idx = state.notes.indexWhere((n) => n.id == note.id);
    final next = List<NoteEntity>.from(state.notes);
    if (idx == -1) {
      next.insert(0, note);
    } else {
      next[idx] = note;
    }
    return state.copyWith(
      notes: List<NoteEntity>.unmodifiable(next),
      clearError: true,
    );
  }

  Future<({NotesModuleState state, NoteEntity note})> createNote(
    NotesModuleState state, {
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
  }) async {
    final now = EthiopiaClock.nowUtc();
    final linkPair = NoteEntity.normalizeLinkPair(linkedModule, linkedId);
    final trimmedFolderId = folderId?.trim();
    final effectiveFolderId =
        (trimmedFolderId != null && trimmedFolderId.isNotEmpty)
            ? trimmedFolderId
            : state.selectedFolderId;
    final note = NoteEntity(
      id: id ?? 'note-${_uuid.v4()}',
      title: NoteEntity.clampTitle(title),
      content: NoteDocumentCodec.ensureDocumentJson(content),
      category: category,
      folderId: effectiveFolderId,
      projectId: projectId,
      goalId: goalId,
      linkedModule: linkPair.$1,
      linkedId: linkPair.$2,
      tags: NoteDomainHelpers.normalizeTags(tags),
      isPinned: isPinned,
      isFavorite: isFavorite,
      isArchived: false,
      isTrashed: false,
      createdAt: now,
      updatedAt: now,
    );

    try {
      final created = await _repository.createNote(note);
      return (state: upsertInState(state, created), note: created);
    } catch (e) {
      return (state: state.copyWith(errorMessage: e.toString()), note: note);
    }
  }

  Future<({NotesModuleState state, bool saved, String? errorMessage})>
      updateNote(
    NotesModuleState state, {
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
  }) async {
    final existing = state.findById(id);
    if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
      final reason = existing == null
          ? 'Note no longer exists and could not be updated.'
          : 'Cannot update a trashed note. Restore it from Trash first.';
      return (
        state: state.copyWith(errorMessage: reason),
        saved: false,
        errorMessage: reason,
      );
    }

    final trimmedProjectId = projectId?.trim();
    final effectiveProjectId = clearProjectId
        ? null
        : (trimmedProjectId != null && trimmedProjectId.isNotEmpty
            ? trimmedProjectId
            : existing.projectId);
    final updated = existing.copyWith(
      title: NoteEntity.clampTitle(title),
      content: NoteDocumentCodec.ensureDocumentJson(content),
      category: category ?? existing.category,
      tags:
          tags != null ? NoteDomainHelpers.normalizeTags(tags) : existing.tags,
      projectId: effectiveProjectId,
      clearProjectId: clearProjectId,
      linkedModule: linkedModule,
      linkedId: linkedId,
      clearLink: clearLink,
      updatedAt: EthiopiaClock.nowUtc(),
    );

    try {
      final saved = await _repository.updateNote(updated);
      return (
        state: upsertInState(state, saved),
        saved: true,
        errorMessage: null,
      );
    } catch (e) {
      final reason = e.toString();
      return (
        state: state.copyWith(errorMessage: reason),
        saved: false,
        errorMessage: reason,
      );
    }
  }

  Future<NotesSaveOutcome> setNoteProject(
    NotesModuleState state, {
    required String noteId,
    String? projectId,
  }) async {
    final existing = state.findById(noteId);
    if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
      final reason = existing == null
          ? 'Note not found.'
          : 'Restore note from Trash before changing its project.';
      return (
        state: state.copyWith(errorMessage: reason),
        notify: true,
        saved: false,
        errorMessage: reason,
      );
    }
    final trimmed = projectId?.trim();
    final nextProjectId = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    if (existing.projectId == nextProjectId) {
      return (state: state, notify: false, saved: true, errorMessage: null);
    }
    final updated = existing.copyWith(
      projectId: nextProjectId,
      clearProjectId: nextProjectId == null,
      updatedAt: EthiopiaClock.nowUtc(),
    );
    try {
      final saved = await _repository.updateNote(updated);
      return (
        state: upsertInState(state, saved),
        notify: true,
        saved: true,
        errorMessage: null,
      );
    } catch (e) {
      final reason = e.toString();
      return (
        state: state.copyWith(errorMessage: reason),
        notify: true,
        saved: false,
        errorMessage: reason,
      );
    }
  }

  Future<NotesNoteOutcome> duplicateNote(
    NotesModuleState state,
    String id,
  ) async {
    final existing = state.findById(id);
    if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
      return (state: state, notify: false, note: null);
    }
    final now = EthiopiaClock.nowUtc();
    final note = NoteEntity(
      id: 'note-${_uuid.v4()}',
      title: NoteEntity.clampTitle('${existing.displayTitle} (Copy)'),
      content: NoteDocumentCodec.ensureDocumentJson(existing.content),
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
      return (
        state: upsertInState(state, created),
        notify: true,
        note: created,
      );
    } catch (e) {
      return (
        state: state.copyWith(errorMessage: e.toString()),
        notify: true,
        note: note,
      );
    }
  }

  Future<NotesNotifyOutcome> updateTags(
    NotesModuleState state,
    String id,
    List<String> tags,
  ) async {
    final existing = state.findById(id);
    if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
      return (state: state, notify: false);
    }
    final updated = existing.copyWith(
      tags: NoteDomainHelpers.normalizeTags(tags),
      updatedAt: EthiopiaClock.nowUtc(),
    );
    try {
      final saved = await _repository.updateNote(updated);
      return (state: upsertInState(state, saved), notify: true);
    } catch (e) {
      return (state: state.copyWith(errorMessage: e.toString()), notify: true);
    }
  }

  Future<NotesSaveOutcome> moveNoteToFolder(
    NotesModuleState state,
    String id,
    String targetFolder,
  ) async {
    final existing = state.findById(id);
    if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
      final reason = existing == null
          ? 'Note no longer exists.'
          : 'Restore note from Trash before moving folders.';
      return (
        state: state.copyWith(errorMessage: reason),
        notify: true,
        saved: false,
        errorMessage: reason,
      );
    }
    final normalizedTarget =
        NoteDomainHelpers.normalizeFlutterCategory(targetFolder);
    if (existing.category == normalizedTarget) {
      return (state: state, notify: false, saved: true, errorMessage: null);
    }
    final updated = existing.copyWith(
      category: normalizedTarget,
      updatedAt: EthiopiaClock.nowUtc(),
    );
    try {
      final saved = await _repository.updateNote(updated);
      return (
        state: upsertInState(state, saved),
        notify: true,
        saved: true,
        errorMessage: null,
      );
    } catch (e) {
      final reason = e.toString();
      return (
        state: state.copyWith(errorMessage: reason),
        notify: true,
        saved: false,
        errorMessage: reason,
      );
    }
  }

  Future<({NotesModuleState state, NoteEntity? note})> persistNoteLink(
    NotesModuleState state, {
    required NoteEntity existing,
    required String linkedModule,
    required String linkedId,
  }) async {
    final updated = existing.copyWith(
      linkedModule: linkedModule,
      linkedId: linkedId,
      updatedAt: EthiopiaClock.nowUtc(),
    );
    try {
      final saved = await _repository.updateNote(updated);
      return (state: upsertInState(state, saved), note: saved);
    } catch (e) {
      return (state: state.copyWith(errorMessage: e.toString()), note: null);
    }
  }

  Future<NotesNoteOutcome> unlinkNote(NotesModuleState state, String id) async {
    final existing = state.findById(id);
    if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
      return (state: state, notify: false, note: null);
    }
    if (existing.linkedModule == null && existing.linkedId == null) {
      return (state: state, notify: false, note: existing);
    }
    final updated = existing.copyWith(
      clearLink: true,
      updatedAt: EthiopiaClock.nowUtc(),
    );
    try {
      final saved = await _repository.updateNote(updated);
      return (state: upsertInState(state, saved), notify: true, note: saved);
    } catch (e) {
      return (
        state: state.copyWith(errorMessage: e.toString()),
        notify: true,
        note: null,
      );
    }
  }

  Future<NotesNotifyOutcome> clearLinksForTarget(
    NotesModuleState state, {
    required String module,
    required String targetId,
  }) async {
    final pair = NoteEntity.normalizeLinkPair(module, targetId);
    if (pair.$1 == null || pair.$2 == null) {
      return (state: state, notify: false);
    }
    try {
      await _repository.clearLinksForTarget(
        linkedModule: pair.$1!,
        linkedId: pair.$2!,
      );
      final now = EthiopiaClock.nowUtc();
      final next = state.notes.map((n) {
        if (n.linkedModule == pair.$1 && n.linkedId == pair.$2) {
          return n.copyWith(clearLink: true, updatedAt: now);
        }
        return n;
      }).toList(growable: false);
      return (
        state: state.copyWith(
          notes: List<NoteEntity>.unmodifiable(next),
          clearError: true,
        ),
        notify: true,
      );
    } catch (e) {
      return (state: state.copyWith(errorMessage: e.toString()), notify: true);
    }
  }

  Future<NotesNotifyOutcome> _updateFlag(
    NotesModuleState state,
    String id, {
    required bool requireTrashed,
    required NoteEntity Function(NoteEntity existing) transform,
  }) async {
    final existing = state.findById(id);
    if (existing == null ||
        NoteDomainHelpers.isTrashed(existing) != requireTrashed) {
      return (state: state, notify: false);
    }
    try {
      final saved = await _repository.updateNote(transform(existing));
      return (state: upsertInState(state, saved), notify: true);
    } catch (e) {
      return (state: state.copyWith(errorMessage: e.toString()), notify: true);
    }
  }

  Future<NotesNotifyOutcome> togglePin(NotesModuleState state, String id) =>
      _updateFlag(
        state,
        id,
        requireTrashed: false,
        transform: (n) => n.copyWith(isPinned: !n.isPinned),
      );

  Future<NotesNotifyOutcome> toggleFavorite(
    NotesModuleState state,
    String id,
  ) =>
      _updateFlag(
        state,
        id,
        requireTrashed: false,
        transform: (n) => n.copyWith(isFavorite: !n.isFavorite),
      );

  Future<NotesNotifyOutcome> restoreFromTrash(
    NotesModuleState state,
    String id,
  ) =>
      _updateFlag(
        state,
        id,
        requireTrashed: true,
        transform: (n) => n.copyWith(isTrashed: false),
      );

  Future<({NotesModuleState state, bool notify, String? archivedNoteId})>
      toggleArchive(NotesModuleState state, String id) async {
    final existing = state.findById(id);
    if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
      return (state: state, notify: false, archivedNoteId: null);
    }
    final updated = existing.copyWith(isArchived: !existing.isArchived);
    try {
      final saved = await _repository.updateNote(updated);
      return (
        state: upsertInState(state, saved),
        notify: true,
        archivedNoteId: saved.isArchived ? saved.id : null,
      );
    } catch (e) {
      return (
        state: state.copyWith(errorMessage: e.toString()),
        notify: true,
        archivedNoteId: null,
      );
    }
  }

  Future<({NotesModuleState state, bool notify, String? trashedNoteId})>
      deleteNote(NotesModuleState state, String id) async {
    final existing = state.findById(id);
    if (existing == null || NoteDomainHelpers.isTrashed(existing)) {
      return (state: state, notify: false, trashedNoteId: null);
    }
    try {
      final saved =
          await _repository.updateNote(existing.copyWith(isTrashed: true));
      return (
        state: upsertInState(state, saved),
        notify: true,
        trashedNoteId: saved.id,
      );
    } catch (e) {
      return (
        state: state.copyWith(errorMessage: e.toString()),
        notify: true,
        trashedNoteId: null,
      );
    }
  }

  Future<({NotesModuleState state, String? deletedNoteId})>
      permanentlyDeleteNote(NotesModuleState state, String id) async {
    try {
      await _repository.deleteNote(id);
      final remaining = state.notes.where((n) => n.id != id).toList();
      return (
        state: state.copyWith(
          notes: List<NoteEntity>.unmodifiable(remaining),
          clearError: true,
        ),
        deletedNoteId: id,
      );
    } catch (e) {
      return (
        state: state.copyWith(errorMessage: e.toString()),
        deletedNoteId: null,
      );
    }
  }

  Future<({NotesModuleState state, bool notify, Set<String> purgedIds})>
      emptyTrash(NotesModuleState state) async {
    final trashedIds =
        state.notes.where((n) => n.isTrashed).map((n) => n.id).toList();
    if (trashedIds.isEmpty) {
      return (state: state, notify: false, purgedIds: const <String>{});
    }
    try {
      for (final id in trashedIds) {
        await _repository.deleteNote(id);
      }
      final remaining = state.notes.where((n) => !n.isTrashed).toList();
      return (
        state: state.copyWith(
          notes: List<NoteEntity>.unmodifiable(remaining),
          clearError: true,
        ),
        notify: true,
        purgedIds: trashedIds.toSet(),
      );
    } catch (e) {
      return (
        state: state.copyWith(errorMessage: e.toString()),
        notify: true,
        purgedIds: const <String>{},
      );
    }
  }
}
