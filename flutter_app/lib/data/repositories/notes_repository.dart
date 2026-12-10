import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../core/date/shared_date.dart';
import '../database/app_database.dart';
import '../../domain/notes/note_helpers.dart';
import '../../domain/notes/note_folder_models.dart';
import '../../domain/notes/note_folder_tree.dart';
import '../../domain/notes/note_models.dart';
import '../../domain/notes/note_contracts.dart';
import '../../domain/notes/note_document_codec.dart';

export '../../domain/notes/note_folder_models.dart';
export '../../domain/notes/note_folder_tree.dart';
export '../../domain/notes/note_models.dart';
export '../../domain/notes/note_contracts.dart';

/// Drift SQLite implementation of [INotesRepository] and [INotesFolderRepository].
///
/// Authoritative persistent owner for personal notes, nested folders (`notes_folders`),
/// tags, pins, favorites, archive status, soft-trash status, and full Unicode search
/// under Drift SQLite schema v17.
class DriftNotesRepository implements INotesRepository, INotesFolderRepository {
  static const Uuid _uuid = Uuid();
  final AppDatabase _db;

  DriftNotesRepository(this._db);

  static DateTime _nowUtcSecondPrecision() {
    final raw = EthiopiaClock.nowUtc();
    return DateTime.fromMillisecondsSinceEpoch(
      (raw.millisecondsSinceEpoch ~/ 1000) * 1000,
      isUtc: true,
    );
  }

  static List<String> _decodeTags(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.map((e) => e.toString()).toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  NoteEntity _mapRowToEntity(Note r) {
    return NoteEntity(
      id: r.id,
      title: r.title,
      content: r.content,
      category: r.category,
      folderId: r.folderId,
      projectId: r.projectId,
      goalId: r.goalId,
      linkedModule: r.linkedModule,
      linkedId: r.linkedId,
      tags: _decodeTags(r.tagsJson),
      isPinned: r.isPinned,
      isFavorite: r.isFavorite,
      isArchived: r.isArchived,
      isTrashed: r.isTrashed,
      createdAt: r.createdAt,
      updatedAt: r.updatedAt,
    );
  }

  NoteFolderEntity _mapFolderRowToEntity(NotesFolder row) {
    return NoteFolderEntity(
      id: row.id,
      name: row.name,
      parentId: row.parentId,
      sortOrder: row.sortOrder,
      isSystem: row.isSystem,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  Future<String?> _resolveDefaultFolderIdForCategory(
    String normalizedCategory,
  ) async {
    final candidateId =
        BuiltInNoteFolderIds.legacyFolderIdForName(normalizedCategory);
    final candidateRow = await (_db.select(_db.notesFolders)
          ..where((tbl) => tbl.id.equals(candidateId)))
        .getSingleOrNull();
    if (candidateRow != null) {
      return candidateRow.id;
    }

    final generalRow = await (_db.select(_db.notesFolders)
          ..where((tbl) => tbl.id.equals(BuiltInNoteFolderIds.general)))
        .getSingleOrNull();
    return generalRow?.id;
  }

  @override
  Future<List<NoteEntity>> getNotes({
    String? category,
    String? projectId,
    String? goalId,
    String? linkedModule,
    String? linkedId,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) async {
    final query = _db.select(_db.notes);

    if (category != null && category != 'all') {
      query.where((tbl) =>
          tbl.category.lower().equals(NoteEntity.normalizeCategory(category)));
    }
    if (projectId != null) {
      query.where((tbl) => tbl.projectId.equals(projectId));
    }
    if (goalId != null) {
      query.where((tbl) => tbl.goalId.equals(goalId));
    }
    if (linkedModule != null && linkedModule.trim().isNotEmpty) {
      query.where(
        (tbl) => tbl.linkedModule.equals(linkedModule.trim().toLowerCase()),
      );
    }
    if (linkedId != null && linkedId.trim().isNotEmpty) {
      query.where((tbl) => tbl.linkedId.equals(linkedId.trim()));
    }
    if (!includeArchived) {
      query.where((tbl) => tbl.isArchived.equals(false));
    }
    if (!includeTrashed) {
      query.where((tbl) => tbl.isTrashed.equals(false));
    }

    query.orderBy([
      (tbl) => OrderingTerm.desc(tbl.isPinned),
      (tbl) => OrderingTerm.desc(tbl.updatedAt),
    ]);
    final rows = await query.get();
    return rows.map(_mapRowToEntity).toList();
  }

  @override
  Future<List<NoteEntity>> getNotesByLink({
    required String linkedModule,
    required String linkedId,
    bool includeArchived = true,
    bool includeTrashed = false,
  }) {
    return getNotes(
      linkedModule: linkedModule,
      linkedId: linkedId,
      includeArchived: includeArchived,
      includeTrashed: includeTrashed,
    );
  }

  @override
  Future<NoteEntity?> getNoteById(String id) async {
    final query = _db.select(_db.notes)..where((tbl) => tbl.id.equals(id));
    final r = await query.getSingleOrNull();
    if (r == null) return null;
    return _mapRowToEntity(r);
  }

  @override
  Future<NoteEntity> createNote(NoteEntity note) async {
    final safeTitle = NoteEntity.clampTitle(note.title);
    final normalizedCat = NoteEntity.normalizeCategory(note.category);
    final normalizedTags = NoteDomainHelpers.normalizeTags(note.tags);
    final linkPair =
        NoteEntity.normalizeLinkPair(note.linkedModule, note.linkedId);
    final canonicalContent = NoteDocumentCodec.ensureDocumentJson(note.content);
    final resolvedFolderId = note.folderId ??
        await _resolveDefaultFolderIdForCategory(normalizedCat);

    await _db.into(_db.notes).insert(
          NotesCompanion.insert(
            id: note.id,
            title: safeTitle,
            content: canonicalContent,
            category: Value(normalizedCat),
            folderId: Value(resolvedFolderId),
            projectId: Value(note.projectId),
            goalId: Value(note.goalId),
            linkedModule: Value(linkPair.$1),
            linkedId: Value(linkPair.$2),
            tagsJson: Value(jsonEncode(normalizedTags)),
            isPinned: Value(note.isPinned),
            isFavorite: Value(note.isFavorite),
            isArchived: Value(note.isArchived),
            isTrashed: Value(note.isTrashed),
            createdAt: note.createdAt,
            updatedAt: note.updatedAt,
          ),
        );

    return note.copyWith(
      title: safeTitle,
      content: canonicalContent,
      category: normalizedCat,
      folderId: resolvedFolderId,
      clearFolderId: resolvedFolderId == null,
      tags: normalizedTags,
      linkedModule: linkPair.$1,
      linkedId: linkPair.$2,
      clearLink: linkPair.$1 == null,
      updatedAt: note.updatedAt,
    );
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    final now = _nowUtcSecondPrecision();
    final safeTitle = NoteEntity.clampTitle(note.title);
    final normalizedCat = NoteEntity.normalizeCategory(note.category);
    final normalizedTags = NoteDomainHelpers.normalizeTags(note.tags);
    final linkPair =
        NoteEntity.normalizeLinkPair(note.linkedModule, note.linkedId);
    final canonicalContent = NoteDocumentCodec.ensureDocumentJson(note.content);

    final updatedRows = await (_db.update(_db.notes)
          ..where((tbl) => tbl.id.equals(note.id)))
        .write(
      NotesCompanion(
        title: Value(safeTitle),
        content: Value(canonicalContent),
        category: Value(normalizedCat),
        folderId: Value(note.folderId),
        projectId: Value(note.projectId),
        goalId: Value(note.goalId),
        linkedModule: Value(linkPair.$1),
        linkedId: Value(linkPair.$2),
        tagsJson: Value(jsonEncode(normalizedTags)),
        isPinned: Value(note.isPinned),
        isFavorite: Value(note.isFavorite),
        isArchived: Value(note.isArchived),
        isTrashed: Value(note.isTrashed),
        updatedAt: Value(now),
      ),
    );

    if (updatedRows == 0) {
      throw StateError('Note "${note.id}" not found for update.');
    }

    return note.copyWith(
      title: safeTitle,
      content: canonicalContent,
      category: normalizedCat,
      folderId: note.folderId,
      clearFolderId: note.folderId == null,
      tags: normalizedTags,
      linkedModule: linkPair.$1,
      linkedId: linkPair.$2,
      clearLink: linkPair.$1 == null,
      updatedAt: now,
    );
  }

  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async {
    final pair = NoteEntity.normalizeLinkPair(linkedModule, linkedId);
    if (pair.$1 == null || pair.$2 == null) return 0;
    final now = _nowUtcSecondPrecision();
    return (_db.update(_db.notes)
          ..where(
            (tbl) =>
                tbl.linkedModule.equals(pair.$1!) &
                tbl.linkedId.equals(pair.$2!),
          ))
        .write(
      NotesCompanion(
        linkedModule: const Value(null),
        linkedId: const Value(null),
        updatedAt: Value(now),
      ),
    );
  }

  @override
  Future<void> deleteNote(String id) async {
    await (_db.delete(_db.notes)..where((tbl) => tbl.id.equals(id))).go();
  }

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return [];

    final candidates = await getNotes(
      includeArchived: true,
      includeTrashed: false,
    );
    final matches =
        candidates.where((note) => note.matchesQuery(clean)).toList();
    matches.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return matches;
  }

  @override
  Future<List<NoteFolderEntity>> getFolders() async {
    final rows = await _db.select(_db.notesFolders).get();
    final folders = rows.map(_mapFolderRowToEntity).toList(growable: true)
      ..sort(NoteFolderTree.compareFolders);
    return List<NoteFolderEntity>.unmodifiable(folders);
  }

  @override
  Future<NoteFolderEntity?> getFolderById(String id) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return null;
    final row = await (_db.select(_db.notesFolders)
          ..where((tbl) => tbl.id.equals(cleanId)))
        .getSingleOrNull();
    return row == null ? null : _mapFolderRowToEntity(row);
  }

  @override
  Future<List<NoteEntity>> getNotesInFolder(
    String folderId, {
    bool includeSubfolders = false,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) async {
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) return const <NoteEntity>[];

    final query = _db.select(_db.notes);
    if (includeSubfolders) {
      final folders = await getFolders();
      final targetIds = <String>{
        cleanId,
        ...NoteFolderTree.getDescendantIds(folders, cleanId),
      };
      query.where((tbl) => tbl.folderId.isIn(targetIds));
    } else {
      query.where((tbl) => tbl.folderId.equals(cleanId));
    }

    if (!includeArchived) {
      query.where((tbl) => tbl.isArchived.equals(false));
    }
    if (!includeTrashed) {
      query.where((tbl) => tbl.isTrashed.equals(false));
    }

    query.orderBy([
      (tbl) => OrderingTerm.desc(tbl.isPinned),
      (tbl) => OrderingTerm.desc(tbl.updatedAt),
    ]);

    final rows = await query.get();
    return rows.map(_mapRowToEntity).toList(growable: false);
  }

  static int _nextSortOrder(
    Iterable<NoteFolderEntity> existingFolders,
    String? parentId,
  ) {
    var maxSortOrder = -1;
    for (final folder in existingFolders) {
      if (folder.parentId == parentId && folder.sortOrder > maxSortOrder) {
        maxSortOrder = folder.sortOrder;
      }
    }
    return maxSortOrder + 1;
  }

  @override
  Future<NoteFolderEntity> createFolder({
    String? id,
    required String name,
    String? parentId,
    int? sortOrder,
  }) {
    return _db.transaction(() async {
      final trimmedName = name.trim();
      if (trimmedName.isEmpty) {
        throw ArgumentError.value(name, 'name', 'Folder name cannot be empty.');
      }

      final normalizedParentId =
          (parentId?.trim().isEmpty ?? true) ? null : parentId!.trim();
      if (normalizedParentId == null &&
          NoteDomainHelpers.isReservedFolderName(trimmedName)) {
        throw StateError('"$trimmedName" is a reserved view name.');
      }

      final existingFolders = await getFolders();
      if (normalizedParentId != null &&
          !existingFolders.any((f) => f.id == normalizedParentId)) {
        throw StateError('Parent folder "$normalizedParentId" not found.');
      }

      if (!NoteFolderTree.isSiblingNameUnique(
        folders: existingFolders,
        parentId: normalizedParentId,
        candidateName: trimmedName,
      )) {
        throw StateError(
          'A folder named "$trimmedName" already exists in this location.',
        );
      }

      final requestedId = id?.trim();
      final resolvedId = (requestedId != null && requestedId.isNotEmpty)
          ? requestedId
          : 'folder-${_uuid.v4()}';
      if (normalizedParentId != null && normalizedParentId == resolvedId) {
        throw StateError('A folder cannot be its own parent.');
      }
      if (BuiltInNoteFolderIds.isProtectedSystemId(resolvedId)) {
        throw StateError(
          'Cannot create custom folder with protected system ID "$resolvedId".',
        );
      }
      if (existingFolders.any((f) => f.id == resolvedId)) {
        throw StateError('Folder "$resolvedId" already exists.');
      }

      final now = _nowUtcSecondPrecision();
      final resolvedSortOrder =
          sortOrder ?? _nextSortOrder(existingFolders, normalizedParentId);

      await _db.into(_db.notesFolders).insert(
            NotesFoldersCompanion.insert(
              id: resolvedId,
              name: trimmedName,
              parentId: Value(normalizedParentId),
              sortOrder: Value(resolvedSortOrder),
              isSystem: const Value(false),
              createdAt: now,
              updatedAt: now,
            ),
          );

      return NoteFolderEntity(
        id: resolvedId,
        name: trimmedName,
        parentId: normalizedParentId,
        sortOrder: resolvedSortOrder,
        isSystem: false,
        createdAt: now,
        updatedAt: now,
      );
    });
  }

  @override
  Future<NoteFolderEntity> renameFolder({
    required String folderId,
    required String newName,
  }) {
    return _db.transaction(() async {
      final cleanId = folderId.trim();
      final trimmedName = newName.trim();
      if (trimmedName.isEmpty) {
        throw ArgumentError.value(
          newName,
          'newName',
          'Folder name cannot be empty.',
        );
      }

      final existingFolders = await getFolders();
      final target = existingFolders.where((f) => f.id == cleanId).firstOrNull;
      if (target == null) {
        throw StateError('Folder "$cleanId" not found.');
      }
      if (!NoteFolderTree.canRenameFolder(target)) {
        throw StateError(
          'Built-in system folder "${target.name}" cannot be renamed.',
        );
      }
      if (target.parentId == null &&
          NoteDomainHelpers.isReservedFolderName(trimmedName)) {
        throw StateError('"$trimmedName" is a reserved view name.');
      }
      if (!NoteFolderTree.isSiblingNameUnique(
        folders: existingFolders,
        parentId: target.parentId,
        candidateName: trimmedName,
        excludeFolderId: target.id,
      )) {
        throw StateError(
          'A folder named "$trimmedName" already exists in this location.',
        );
      }
      if (target.name == trimmedName) {
        return target;
      }

      final now = _nowUtcSecondPrecision();
      await (_db.update(_db.notesFolders)
            ..where((tbl) => tbl.id.equals(target.id)))
          .write(
        NotesFoldersCompanion(
          name: Value(trimmedName),
          updatedAt: Value(now),
        ),
      );

      return target.copyWith(
        name: trimmedName,
        updatedAt: now,
      );
    });
  }

  @override
  Future<NoteFolderEntity> moveFolder({
    required String folderId,
    required String? newParentId,
  }) {
    return _db.transaction(() async {
      final cleanId = folderId.trim();
      final normalizedParentId =
          (newParentId?.trim().isEmpty ?? true) ? null : newParentId!.trim();

      final existingFolders = await getFolders();
      final target = existingFolders.where((f) => f.id == cleanId).firstOrNull;
      if (target == null) {
        throw StateError('Folder "$cleanId" not found.');
      }
      if (!NoteFolderTree.canMoveFolder(target)) {
        throw StateError(
          'Built-in system folder "${target.name}" cannot be moved.',
        );
      }
      if (normalizedParentId != null &&
          !existingFolders.any((f) => f.id == normalizedParentId)) {
        throw StateError('Destination folder "$normalizedParentId" not found.');
      }
      if (NoteFolderTree.wouldCreateCycle(
        folders: existingFolders,
        folderId: target.id,
        targetParentId: normalizedParentId,
      )) {
        throw StateError(
          'Cannot move folder "${target.name}" into itself or one of its subfolders.',
        );
      }
      if (normalizedParentId == null &&
          NoteDomainHelpers.isReservedFolderName(target.name)) {
        throw StateError('"${target.name}" is a reserved view name.');
      }
      if (!NoteFolderTree.isSiblingNameUnique(
        folders: existingFolders,
        parentId: normalizedParentId,
        candidateName: target.name,
        excludeFolderId: target.id,
      )) {
        throw StateError(
          'A folder named "${target.name}" already exists in the destination.',
        );
      }
      if (target.parentId == normalizedParentId) {
        return target;
      }

      final now = _nowUtcSecondPrecision();
      final nextSortOrder = _nextSortOrder(existingFolders, normalizedParentId);

      await (_db.update(_db.notesFolders)
            ..where((tbl) => tbl.id.equals(target.id)))
          .write(
        NotesFoldersCompanion(
          parentId: Value(normalizedParentId),
          sortOrder: Value(nextSortOrder),
          updatedAt: Value(now),
        ),
      );

      return target.copyWith(
        parentId: normalizedParentId,
        clearParentId: normalizedParentId == null,
        sortOrder: nextSortOrder,
        updatedAt: now,
      );
    });
  }

  @override
  Future<void> deleteFolder(
    String folderId, {
    String? reassignNotesToFolderId,
  }) {
    return _db.transaction(() async {
      final cleanId = folderId.trim();
      final existingFolders = await getFolders();
      final target = existingFolders.where((f) => f.id == cleanId).firstOrNull;
      if (target == null) {
        throw StateError('Folder "$cleanId" not found.');
      }
      if (BuiltInNoteFolderIds.isProtectedSystemId(target.id) ||
          !NoteFolderTree.canDeleteFolder(target)) {
        throw StateError(
          'Built-in system folder "${target.name}" cannot be deleted.',
        );
      }
      final childCount =
          existingFolders.where((f) => f.parentId == target.id).length;
      if (childCount > 0) {
        throw StateError(
          'Cannot delete "${target.name}" while it contains $childCount child '
          '${childCount == 1 ? 'folder' : 'folders'}. Move child folders elsewhere first.',
        );
      }

      final rawTarget = reassignNotesToFolderId?.trim();
      final fallbackFolderId = (rawTarget != null && rawTarget.isNotEmpty)
          ? rawTarget
          : (target.parentId ?? BuiltInNoteFolderIds.general);
      if (fallbackFolderId == target.id) {
        throw StateError(
          'Cannot reassign notes to the folder being deleted ("${target.id}").',
        );
      }
      if (!existingFolders.any((f) => f.id == fallbackFolderId)) {
        throw StateError(
          'Reassignment target folder "$fallbackFolderId" not found.',
        );
      }

      await (_db.update(_db.notes)
            ..where((tbl) => tbl.folderId.equals(target.id)))
          .write(
        NotesCompanion(
          folderId: Value(fallbackFolderId),
        ),
      );

      await (_db.delete(_db.notesFolders)
            ..where((tbl) => tbl.id.equals(target.id)))
          .go();
    });
  }

  @override
  Future<NoteEntity> assignNoteToFolder({
    required String noteId,
    required String folderId,
  }) {
    return _db.transaction(() async {
      final cleanNoteId = noteId.trim();
      final cleanFolderId = folderId.trim();

      final folderRow = await (_db.select(_db.notesFolders)
            ..where((tbl) => tbl.id.equals(cleanFolderId)))
          .getSingleOrNull();
      if (folderRow == null) {
        throw StateError('Folder "$cleanFolderId" not found.');
      }

      final existingRow = await (_db.select(_db.notes)
            ..where((tbl) => tbl.id.equals(cleanNoteId)))
          .getSingleOrNull();
      if (existingRow == null) {
        throw StateError('Note "$cleanNoteId" not found.');
      }

      final now = _nowUtcSecondPrecision();
      await (_db.update(_db.notes)..where((tbl) => tbl.id.equals(cleanNoteId)))
          .write(
        NotesCompanion(
          folderId: Value(folderRow.id),
          updatedAt: Value(now),
        ),
      );

      return _mapRowToEntity(existingRow).copyWith(
        folderId: folderRow.id,
        updatedAt: now,
      );
    });
  }
}
