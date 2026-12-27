import '../../domain/notes/note_folder_models.dart';
import '../../domain/notes/note_folder_tree.dart';
import '../../domain/notes/note_helpers.dart';
import '../../domain/notes/note_models.dart';

/// Immutable state container for the Daywell Notes & Knowledge module.
class NotesModuleState {
  final List<NoteEntity> notes;
  final List<NoteFolderEntity> folders;
  final List<String> customFolders;
  final List<String> recentlyOpenedNoteIds;
  final List<String> pinnedFolderIds;

  // Presentation / Filter State
  final String searchQuery;
  final String
      categoryFilter; // 'all', 'general', 'reference', 'reflection', 'learning', or custom folder
  final String? selectedFolderId; // Authoritative nested-folder ID filter
  final bool includeSubfolderNotes;
  final Set<String> expandedFolderIds;
  final String tagFilter; // 'all' or tag name
  final String
      dateFilter; // 'all', 'updated_7d', 'updated_30d', 'created_7d', 'created_30d'
  final String
      sectionFilter; // 'active', 'recent', 'pinned', 'favorites', 'archive', 'trash'
  final String sortBy; // 'recent', 'created', 'alpha', 'oldest'
  final bool isGridView;
  final int zoomPercent;
  final bool isLoading;
  final String? errorMessage;

  const NotesModuleState({
    this.notes = const [],
    this.folders = const [],
    this.customFolders = const [],
    this.recentlyOpenedNoteIds = const [],
    this.pinnedFolderIds = const [],
    this.searchQuery = '',
    this.categoryFilter = 'all',
    this.selectedFolderId,
    this.includeSubfolderNotes = false,
    this.expandedFolderIds = const <String>{},
    this.tagFilter = 'all',
    this.dateFilter = 'all',
    this.sectionFilter = 'active',
    this.sortBy = 'recent',
    this.isGridView = false,
    this.zoomPercent = 100,
    this.isLoading = false,
    this.errorMessage,
  });

  NotesModuleState copyWith({
    List<NoteEntity>? notes,
    List<NoteFolderEntity>? folders,
    List<String>? customFolders,
    List<String>? recentlyOpenedNoteIds,
    List<String>? pinnedFolderIds,
    String? searchQuery,
    String? categoryFilter,
    String? selectedFolderId,
    bool clearSelectedFolder = false,
    bool? includeSubfolderNotes,
    Set<String>? expandedFolderIds,
    String? tagFilter,
    String? dateFilter,
    String? sectionFilter,
    String? sortBy,
    bool? isGridView,
    int? zoomPercent,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return NotesModuleState(
      notes: notes ?? this.notes,
      folders: folders ?? this.folders,
      customFolders: customFolders ?? this.customFolders,
      recentlyOpenedNoteIds:
          recentlyOpenedNoteIds ?? this.recentlyOpenedNoteIds,
      pinnedFolderIds: pinnedFolderIds ?? this.pinnedFolderIds,
      searchQuery: searchQuery ?? this.searchQuery,
      categoryFilter: categoryFilter ?? this.categoryFilter,
      selectedFolderId: clearSelectedFolder
          ? null
          : (selectedFolderId ?? this.selectedFolderId),
      includeSubfolderNotes:
          includeSubfolderNotes ?? this.includeSubfolderNotes,
      expandedFolderIds: expandedFolderIds ?? this.expandedFolderIds,
      tagFilter: tagFilter ?? this.tagFilter,
      dateFilter: dateFilter ?? this.dateFilter,
      sectionFilter: sectionFilter ?? this.sectionFilter,
      sortBy: sortBy ?? this.sortBy,
      isGridView: isGridView ?? this.isGridView,
      zoomPercent: zoomPercent ?? this.zoomPercent,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  NoteEntity? findById(String id) {
    for (final note in notes) {
      if (note.id == id) return note;
    }
    return null;
  }

  /// Active notes ordered by most recently opened first (Stage 3D.1).
  ///
  /// Excludes archived, trashed, and deleted/unavailable notes without
  /// modifying note metadata or redefining recently updated `recentNotes`.
  List<NoteEntity> get recentlyOpenedNotes {
    if (recentlyOpenedNoteIds.isEmpty || notes.isEmpty) {
      return const <NoteEntity>[];
    }
    final byId = <String, NoteEntity>{for (final n in notes) n.id: n};
    final ordered = <NoteEntity>[];
    final seen = <String>{};
    for (final rawId in recentlyOpenedNoteIds) {
      final id = rawId.trim();
      if (id.isEmpty || !seen.add(id)) continue;
      final note = byId[id];
      if (note == null || !NoteDomainHelpers.isActive(note)) continue;
      ordered.add(note);
    }
    return List<NoteEntity>.unmodifiable(ordered);
  }

  // --- Nested Folder Hierarchy Queries (Stage 3C.1 / Stage 3E.2) ---

  NoteFolderEntity? findFolderById(String id) {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return null;
    for (final folder in folders) {
      if (folder.id == cleanId) return folder;
    }
    return null;
  }

  NoteFolderEntity? get selectedFolder =>
      selectedFolderId == null ? null : findFolderById(selectedFolderId!);

  bool isFolderPinned(String folderId) {
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) return false;
    return pinnedFolderIds.contains(cleanId);
  }

  /// Resolves device-local pinned folder IDs in pin order against loaded folders.
  List<NoteFolderEntity> get pinnedFolders {
    if (pinnedFolderIds.isEmpty || folders.isEmpty) {
      return const <NoteFolderEntity>[];
    }
    final byId = <String, NoteFolderEntity>{
      for (final folder in folders) folder.id: folder,
    };
    final ordered = <NoteFolderEntity>[];
    final seen = <String>{};
    for (final rawId in pinnedFolderIds) {
      final id = rawId.trim();
      if (id.isEmpty || !seen.add(id)) continue;
      final folder = byId[id];
      if (folder == null) continue;
      ordered.add(folder);
    }
    return List<NoteFolderEntity>.unmodifiable(ordered);
  }

  bool isFolderExpanded(String folderId) {
    final cleanId = folderId.trim();
    return cleanId.isNotEmpty && expandedFolderIds.contains(cleanId);
  }

  List<NoteFolderTreeNode> get folderTree => NoteFolderTree.buildTree(folders);

  List<FlattenedNoteFolder> get flattenedFolders =>
      NoteFolderTree.flattenTree(folders);

  List<FlattenedNoteFolder> get visibleFlattenedFolders =>
      NoteFolderTree.flattenVisibleTree(folders, expandedFolderIds);

  List<NoteFolderEntity> childFoldersOf(String? parentId) {
    final normalizedParent =
        (parentId?.trim().isEmpty ?? true) ? null : parentId!.trim();
    final children = folders
        .where((f) => f.parentId == normalizedParent)
        .toList(growable: true)
      ..sort(NoteFolderTree.compareFolders);
    return List<NoteFolderEntity>.unmodifiable(children);
  }

  List<NoteFolderEntity> folderAncestors(
    String folderId, {
    bool includeSelf = false,
  }) {
    return NoteFolderTree.getAncestors(
      folders,
      folderId,
      includeSelf: includeSelf,
    );
  }

  List<NoteFolderEntity> folderBreadcrumbs(String folderId) {
    return NoteFolderTree.getBreadcrumbPath(folders, folderId);
  }

  List<NoteFolderEntity> folderDescendants(String folderId) {
    return NoteFolderTree.getDescendants(folders, folderId);
  }

  List<NoteEntity> notesInFolder(
    String folderId, {
    bool includeSubfolders = false,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) {
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) return const <NoteEntity>[];

    final targetIds = includeSubfolders
        ? <String>{
            cleanId,
            ...NoteFolderTree.getDescendantIds(folders, cleanId),
          }
        : <String>{cleanId};

    final matching = notes.where((note) {
      if (note.folderId == null || !targetIds.contains(note.folderId)) {
        return false;
      }
      if (!includeArchived && note.isArchived) return false;
      if (!includeTrashed && note.isTrashed) return false;
      return true;
    });

    return NoteDomainHelpers.sortNotes(
      matching,
      sortBy: NoteDomainHelpers.parseSortMode(sortBy),
      pinFirst: true,
    );
  }

  int noteCountInFolder(
    String folderId, {
    bool includeSubfolders = false,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) {
    return notesInFolder(
      folderId,
      includeSubfolders: includeSubfolders,
      includeArchived: includeArchived,
      includeTrashed: includeTrashed,
    ).length;
  }

  // --- Derived Calculations & Filtered Notes ---

  List<NoteEntity> get filteredNotes => filterNotes();

  List<NoteEntity> filterNotes({
    Map<String, String>? projectTitlesById,
    Map<String, String>? eventTitlesById,
    DateTime? nowUtc,
  }) {
    final parsedDateFilter = NoteDomainHelpers.parseDateFilterMode(dateFilter);
    final activeFolderIds = selectedFolderId == null
        ? null
        : (includeSubfolderNotes
            ? <String>{
                selectedFolderId!,
                ...NoteFolderTree.getDescendantIds(folders, selectedFolderId!),
              }
            : <String>{selectedFolderId!});
    final sourceNotes = sectionFilter == 'recent' ? recentlyOpenedNotes : notes;
    final list = sourceNotes.where((note) {
      if (sectionFilter == 'trash') {
        if (!NoteDomainHelpers.isTrashed(note)) return false;
      } else if (sectionFilter == 'archive') {
        if (!NoteDomainHelpers.isArchived(note)) return false;
      } else {
        if (!NoteDomainHelpers.isActive(note)) return false;
        if (sectionFilter == 'pinned' && !note.isPinned) return false;
        if (sectionFilter == 'favorites' && !note.isFavorite) return false;
      }

      if (activeFolderIds != null &&
          (note.folderId == null || !activeFolderIds.contains(note.folderId))) {
        return false;
      }

      if (categoryFilter != 'all' &&
          note.category !=
              NoteDomainHelpers.normalizeFlutterCategory(categoryFilter)) {
        return false;
      }

      if (!NoteDomainHelpers.matchesTagFilter(note.tags, tagFilter)) {
        return false;
      }

      if (!NoteDomainHelpers.matchesDateFilter(
        note,
        parsedDateFilter,
        nowUtc: nowUtc,
      )) {
        return false;
      }

      final projectTitle = note.projectId != null && projectTitlesById != null
          ? projectTitlesById[note.projectId!]
          : null;
      final linkedEventTitle =
          note.linkedCalendarEventId != null && eventTitlesById != null
              ? eventTitlesById[note.linkedCalendarEventId!]
              : null;
      if (!note.matchesQuery(
        searchQuery,
        projectTitle: projectTitle,
        linkedEventTitle: linkedEventTitle,
      )) {
        return false;
      }

      return true;
    });

    if (sectionFilter == 'recent' && sortBy == 'recent') {
      return List<NoteEntity>.unmodifiable(list);
    }

    return NoteDomainHelpers.sortNotes(
      list,
      sortBy: NoteDomainHelpers.parseSortMode(sortBy),
      pinFirst: sectionFilter != 'trash' &&
          sectionFilter != 'archive' &&
          sectionFilter != 'recent',
    );
  }

  int get activeNotesCount => notes.where(NoteDomainHelpers.isActive).length;
  int get recentlyOpenedNotesCount => recentlyOpenedNotes.length;
  int get pinnedNotesCount =>
      notes.where(NoteDomainHelpers.isPinnedActive).length;
  int get favoriteNotesCount =>
      notes.where(NoteDomainHelpers.isFavoriteActive).length;
  int get archivedNotesCount =>
      notes.where(NoteDomainHelpers.isArchived).length;
  int get trashedNotesCount => notes.where(NoteDomainHelpers.isTrashed).length;

  List<String> get availableTags => NoteDomainHelpers.collectUniqueTags(
        notes,
        includeArchived: true,
        includeTrashed: sectionFilter == 'trash',
      );

  Set<String> get availableCategories {
    final cats = Set<String>.from(NoteEntity.defaultCategories);
    for (final folder in customFolders) {
      if (folder.trim().isNotEmpty) {
        cats.add(NoteDomainHelpers.normalizeFlutterCategory(folder));
      }
    }
    for (final n in notes) {
      if (!n.isTrashed && n.category.isNotEmpty) {
        cats.add(n.category);
      }
    }
    return cats;
  }

  Set<String> get availableAllCategories {
    final cats = Set<String>.from(NoteEntity.defaultCategories);
    for (final folder in customFolders) {
      if (folder.trim().isNotEmpty) {
        cats.add(NoteDomainHelpers.normalizeFlutterCategory(folder));
      }
    }
    for (final n in notes) {
      if (n.category.isNotEmpty) {
        cats.add(n.category);
      }
    }
    return cats;
  }
}
