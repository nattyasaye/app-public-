import 'note_folder_models.dart';
import 'note_models.dart';

/// Domain contract for personal notes, reflections, and reference knowledge persistence.
abstract class INotesRepository {
  Future<List<NoteEntity>> getNotes({
    String? category,
    String? projectId,
    String? goalId,
    String? linkedModule,
    String? linkedId,
    bool includeArchived = false,
    bool includeTrashed = false,
  });

  Future<List<NoteEntity>> getNotesByLink({
    required String linkedModule,
    required String linkedId,
    bool includeArchived = true,
    bool includeTrashed = false,
  });

  Future<NoteEntity?> getNoteById(String id);
  Future<NoteEntity> createNote(NoteEntity note);
  Future<NoteEntity> updateNote(NoteEntity note);
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  });
  Future<void> deleteNote(String id);
  Future<List<NoteEntity>> searchNotes(String query);
}

/// Domain contract for nested Note folders persistence (Schema v17).
abstract class INotesFolderRepository {
  Future<List<NoteFolderEntity>> getFolders();
  Future<NoteFolderEntity?> getFolderById(String id);
  Future<List<NoteEntity>> getNotesInFolder(
    String folderId, {
    bool includeSubfolders = false,
    bool includeArchived = false,
    bool includeTrashed = false,
  });
  Future<NoteFolderEntity> createFolder({
    String? id,
    required String name,
    String? parentId,
    int? sortOrder,
  });
  Future<NoteFolderEntity> renameFolder({
    required String folderId,
    required String newName,
  });
  Future<NoteFolderEntity> moveFolder({
    required String folderId,
    required String? newParentId,
  });
  Future<void> deleteFolder(
    String folderId, {
    String? reassignNotesToFolderId,
  });
  Future<NoteEntity> assignNoteToFolder({
    required String noteId,
    required String folderId,
  });
}
