import 'note_folder_models.dart';

/// Tree node representing a [NoteFolderEntity] and its ordered direct children.
class NoteFolderTreeNode {
  final NoteFolderEntity folder;
  final List<NoteFolderTreeNode> children;

  const NoteFolderTreeNode({
    required this.folder,
    required this.children,
  });
}

/// Flattened DFS preorder entry ready for future indented UI rendering.
class FlattenedNoteFolder {
  final NoteFolderEntity folder;
  final int depth;
  final bool hasChildren;
  final List<String> breadcrumbNames;
  final List<String> ancestorIds;

  const FlattenedNoteFolder({
    required this.folder,
    required this.depth,
    required this.hasChildren,
    required this.breadcrumbNames,
    required this.ancestorIds,
  });
}

/// Pure-Dart iterative tree, path, cycle-detection, and sibling-uniqueness
/// helpers for [NoteFolderEntity] collections.
///
/// Zero dependencies on Flutter widgets or Drift SQLite.
class NoteFolderTree {
  const NoteFolderTree._();

  static String normalizeNameForUniqueness(String rawName) =>
      rawName.trim().toLowerCase();

  static int compareFolders(NoteFolderEntity a, NoteFolderEntity b) {
    final sortCmp = a.sortOrder.compareTo(b.sortOrder);
    if (sortCmp != 0) return sortCmp;
    final lowerCmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    if (lowerCmp != 0) return lowerCmp;
    final exactCmp = a.name.compareTo(b.name);
    if (exactCmp != 0) return exactCmp;
    return a.id.compareTo(b.id);
  }

  static Map<String, NoteFolderEntity> _indexFolders(
    Iterable<NoteFolderEntity> folders,
  ) {
    final byId = <String, NoteFolderEntity>{};
    for (final folder in folders) {
      if (folder.id.isEmpty) continue;
      byId[folder.id] = folder;
    }
    return byId;
  }

  static ({
    Map<String, NoteFolderEntity> byId,
    List<NoteFolderEntity> roots,
    Map<String, List<NoteFolderEntity>> childrenByParent,
  }) _buildAdjacency(Iterable<NoteFolderEntity> folders) {
    final byId = _indexFolders(folders);
    final childrenByParent = <String, List<NoteFolderEntity>>{};
    final roots = <NoteFolderEntity>[];

    for (final folder in byId.values) {
      final parentId = folder.parentId;
      if (parentId == null ||
          parentId == folder.id ||
          !byId.containsKey(parentId)) {
        roots.add(folder);
      } else {
        childrenByParent.putIfAbsent(parentId, () => <NoteFolderEntity>[]).add(
              folder,
            );
      }
    }

    roots.sort(compareFolders);
    for (final children in childrenByParent.values) {
      children.sort(compareFolders);
    }

    // Break any corrupt cycle that leaves components disconnected from roots.
    final visited = <String>{};
    final queue = <String>[for (final r in roots) r.id];
    var head = 0;
    while (head < queue.length) {
      final currentId = queue[head++];
      if (!visited.add(currentId)) continue;
      for (final child
          in childrenByParent[currentId] ?? const <NoteFolderEntity>[]) {
        if (!visited.contains(child.id)) {
          queue.add(child.id);
        }
      }
    }

    if (visited.length < byId.length) {
      final remaining = byId.values
          .where((f) => !visited.contains(f.id))
          .toList()
        ..sort(compareFolders);
      for (final folder in remaining) {
        if (visited.contains(folder.id)) continue;
        roots.add(folder);
        final subQueue = <String>[folder.id];
        var subHead = 0;
        while (subHead < subQueue.length) {
          final currentId = subQueue[subHead++];
          if (!visited.add(currentId)) continue;
          for (final child
              in childrenByParent[currentId] ?? const <NoteFolderEntity>[]) {
            if (!visited.contains(child.id)) {
              subQueue.add(child.id);
            }
          }
        }
      }
      roots.sort(compareFolders);
    }

    return (
      byId: byId,
      roots: roots,
      childrenByParent: childrenByParent,
    );
  }

  /// Builds an ordered folder tree iteratively without recursion limits.
  static List<NoteFolderTreeNode> buildTree(
    Iterable<NoteFolderEntity> folders,
  ) {
    final adj = _buildAdjacency(folders);
    final postOrder = <NoteFolderEntity>[];
    final childrenForNode = <String, List<NoteFolderEntity>>{};
    final visited = <String>{};
    final stack = <({NoteFolderEntity folder, bool expanded})>[
      for (var i = adj.roots.length - 1; i >= 0; i--)
        (folder: adj.roots[i], expanded: false),
    ];

    while (stack.isNotEmpty) {
      final top = stack.removeLast();
      if (top.expanded) {
        postOrder.add(top.folder);
        continue;
      }
      if (!visited.add(top.folder.id)) continue;

      final children =
          adj.childrenByParent[top.folder.id] ?? const <NoteFolderEntity>[];
      final validChildren = <NoteFolderEntity>[];
      for (final child in children) {
        if (!visited.contains(child.id)) {
          validChildren.add(child);
        }
      }
      childrenForNode[top.folder.id] = validChildren;

      stack.add((folder: top.folder, expanded: true));
      for (var i = validChildren.length - 1; i >= 0; i--) {
        stack.add((folder: validChildren[i], expanded: false));
      }
    }

    final builtNodes = <String, NoteFolderTreeNode>{};
    for (final folder in postOrder) {
      final childEntities =
          childrenForNode[folder.id] ?? const <NoteFolderEntity>[];
      final childNodes = <NoteFolderTreeNode>[
        for (final child in childEntities)
          if (builtNodes.containsKey(child.id)) builtNodes[child.id]!,
      ];
      builtNodes[folder.id] = NoteFolderTreeNode(
        folder: folder,
        children: List<NoteFolderTreeNode>.unmodifiable(childNodes),
      );
    }

    return List<NoteFolderTreeNode>.unmodifiable(<NoteFolderTreeNode>[
      for (final root in adj.roots)
        if (builtNodes.containsKey(root.id)) builtNodes[root.id]!,
    ]);
  }

  /// Returns ancestors ordered root-to-parent (or root-to-self when
  /// [includeSelf] is true). Returns an empty list if [folderId] is not found.
  static List<NoteFolderEntity> getAncestors(
    Iterable<NoteFolderEntity> folders,
    String folderId, {
    bool includeSelf = false,
  }) {
    final byId = _indexFolders(folders);
    final start = byId[folderId.trim()];
    if (start == null) return const <NoteFolderEntity>[];

    final pathReversed = <NoteFolderEntity>[];
    final visited = <String>{start.id};
    if (includeSelf) {
      pathReversed.add(start);
    }

    var currentParentId = start.parentId;
    while (currentParentId != null) {
      if (!visited.add(currentParentId)) break;
      final parent = byId[currentParentId];
      if (parent == null) break;
      pathReversed.add(parent);
      currentParentId = parent.parentId;
    }

    return List<NoteFolderEntity>.unmodifiable(pathReversed.reversed);
  }

  /// Returns the root-to-target breadcrumb path of [NoteFolderEntity] items.
  static List<NoteFolderEntity> getBreadcrumbPath(
    Iterable<NoteFolderEntity> folders,
    String folderId,
  ) {
    return getAncestors(folders, folderId, includeSelf: true);
  }

  /// Flattens the folder tree in DFS preorder using an explicit stack so deep
  /// hierarchies never risk call-stack overflow.
  static List<FlattenedNoteFolder> flattenTree(
    Iterable<NoteFolderEntity> folders,
  ) {
    final adj = _buildAdjacency(folders);
    final flattened = <FlattenedNoteFolder>[];
    final visited = <String>{};

    final stack = <({
      NoteFolderEntity folder,
      int depth,
      List<String> breadcrumbNames,
      List<String> ancestorIds,
    })>[
      for (var i = adj.roots.length - 1; i >= 0; i--)
        (
          folder: adj.roots[i],
          depth: 0,
          breadcrumbNames: <String>[adj.roots[i].name],
          ancestorIds: const <String>[],
        ),
    ];

    while (stack.isNotEmpty) {
      final frame = stack.removeLast();
      if (!visited.add(frame.folder.id)) continue;

      final children =
          (adj.childrenByParent[frame.folder.id] ?? const <NoteFolderEntity>[])
              .where((c) => !visited.contains(c.id))
              .toList(growable: false);

      flattened.add(
        FlattenedNoteFolder(
          folder: frame.folder,
          depth: frame.depth,
          hasChildren: children.isNotEmpty,
          breadcrumbNames: List<String>.unmodifiable(frame.breadcrumbNames),
          ancestorIds: List<String>.unmodifiable(frame.ancestorIds),
        ),
      );

      final nextAncestorIds = <String>[...frame.ancestorIds, frame.folder.id];
      for (var i = children.length - 1; i >= 0; i--) {
        final child = children[i];
        stack.add((
          folder: child,
          depth: frame.depth + 1,
          breadcrumbNames: <String>[...frame.breadcrumbNames, child.name],
          ancestorIds: nextAncestorIds,
        ));
      }
    }

    return List<FlattenedNoteFolder>.unmodifiable(flattened);
  }

  /// Flattens only the folders whose full ancestor chain is contained in
  /// [expandedFolderIds], preserving DFS preorder and sibling sort order.
  static List<FlattenedNoteFolder> flattenVisibleTree(
    Iterable<NoteFolderEntity> folders,
    Set<String> expandedFolderIds,
  ) {
    final flattened = flattenTree(folders);
    if (flattened.isEmpty) return flattened;
    final visible = <FlattenedNoteFolder>[];
    for (final entry in flattened) {
      var allAncestorsExpanded = true;
      for (final ancestorId in entry.ancestorIds) {
        if (!expandedFolderIds.contains(ancestorId)) {
          allAncestorsExpanded = false;
          break;
        }
      }
      if (allAncestorsExpanded) {
        visible.add(entry);
      }
    }
    return List<FlattenedNoteFolder>.unmodifiable(visible);
  }

  /// Returns all descendants of [folderId] (excluding [folderId] itself) in
  /// iterative BFS order, sorted cleanly at each level.
  static List<NoteFolderEntity> getDescendants(
    Iterable<NoteFolderEntity> folders,
    String folderId,
  ) {
    final cleanId = folderId.trim();
    if (cleanId.isEmpty) return const <NoteFolderEntity>[];

    final adj = _buildAdjacency(folders);
    if (!adj.byId.containsKey(cleanId)) return const <NoteFolderEntity>[];

    final descendants = <NoteFolderEntity>[];
    final visited = <String>{cleanId};
    final queue = <String>[cleanId];
    var head = 0;

    while (head < queue.length) {
      final currentId = queue[head++];
      final children =
          adj.childrenByParent[currentId] ?? const <NoteFolderEntity>[];
      for (final child in children) {
        if (visited.add(child.id)) {
          descendants.add(child);
          queue.add(child.id);
        }
      }
    }

    return List<NoteFolderEntity>.unmodifiable(descendants);
  }

  static Set<String> getDescendantIds(
    Iterable<NoteFolderEntity> folders,
    String folderId,
  ) {
    return getDescendants(folders, folderId).map((f) => f.id).toSet();
  }

  /// Returns `true` if moving [folderId] under [targetParentId] would attach a
  /// folder to itself or any of its descendants (creating a cycle).
  static bool wouldCreateCycle({
    required Iterable<NoteFolderEntity> folders,
    required String folderId,
    required String? targetParentId,
  }) {
    final cleanFolderId = folderId.trim();
    final cleanTargetId = targetParentId?.trim();
    if (cleanFolderId.isEmpty ||
        cleanTargetId == null ||
        cleanTargetId.isEmpty) {
      return false;
    }
    if (cleanTargetId == cleanFolderId) return true;

    if (getDescendantIds(folders, cleanFolderId).contains(cleanTargetId)) {
      return true;
    }

    // Defensive upward walk in case targetParentId sits on an existing cycle.
    final byId = _indexFolders(folders);
    final visited = <String>{};
    String? cursor = cleanTargetId;
    while (cursor != null) {
      if (cursor == cleanFolderId) return true;
      if (!visited.add(cursor)) break;
      cursor = byId[cursor]?.parentId;
    }
    return false;
  }

  /// Finds any sibling folder sharing [candidateName] case-insensitively under
  /// the same [parentId], excluding [excludeFolderId] if provided.
  static NoteFolderEntity? findSiblingNameConflict({
    required Iterable<NoteFolderEntity> folders,
    required String? parentId,
    required String candidateName,
    String? excludeFolderId,
  }) {
    final normalizedCandidate = normalizeNameForUniqueness(candidateName);
    if (normalizedCandidate.isEmpty) return null;

    final normalizedParent =
        (parentId?.trim().isEmpty ?? true) ? null : parentId!.trim();
    final normalizedExclude = excludeFolderId?.trim();

    for (final folder in folders) {
      if (normalizedExclude != null && folder.id == normalizedExclude) {
        continue;
      }
      if (folder.parentId != normalizedParent) continue;
      if (normalizeNameForUniqueness(folder.name) == normalizedCandidate) {
        return folder;
      }
    }
    return null;
  }

  /// Returns `true` when [candidateName] is non-empty and unique
  /// (case-insensitively) among siblings with the same [parentId].
  static bool isSiblingNameUnique({
    required Iterable<NoteFolderEntity> folders,
    required String? parentId,
    required String candidateName,
    String? excludeFolderId,
  }) {
    if (candidateName.trim().isEmpty) return false;
    return findSiblingNameConflict(
          folders: folders,
          parentId: parentId,
          candidateName: candidateName,
          excludeFolderId: excludeFolderId,
        ) ==
        null;
  }

  static bool canRenameFolder(NoteFolderEntity folder) => !folder.isProtected;

  static bool canMoveFolder(NoteFolderEntity folder) => !folder.isProtected;

  static bool canDeleteFolder(NoteFolderEntity folder) => !folder.isProtected;
}
