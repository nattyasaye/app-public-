import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/domain/notes/note_folder_models.dart';
import 'package:personal_management_app/domain/notes/note_folder_tree.dart';

void main() {
  group('Stage 3B — BuiltInNoteFolderIds & NoteFolderEntity', () {
    test('defines the four protected built-in root folders deterministically',
        () {
      expect(BuiltInNoteFolderIds.definitions.length, 4);
      expect(
        BuiltInNoteFolderIds.definitions.map((d) => d.id).toList(),
        const [
          BuiltInNoteFolderIds.general,
          BuiltInNoteFolderIds.reference,
          BuiltInNoteFolderIds.reflection,
          BuiltInNoteFolderIds.learning,
        ],
      );
      expect(
        BuiltInNoteFolderIds.definitions.map((d) => d.name).toList(),
        const ['General', 'Reference', 'Reflection', 'Learning'],
      );
      expect(
          BuiltInNoteFolderIds.isProtectedSystemId('folder-general'), isTrue);
      expect(
        BuiltInNoteFolderIds.isProtectedSystemId(' folder-learning '),
        isTrue,
      );
      expect(
          BuiltInNoteFolderIds.isProtectedSystemId('folder-custom'), isFalse);
      expect(BuiltInNoteFolderIds.isProtectedSystemId(null), isFalse);
    });

    test(
        'maps built-in categories case-insensitively and preserves distinct custom names',
        () {
      expect(BuiltInNoteFolderIds.builtInFolderIdForCategory(null),
          BuiltInNoteFolderIds.general);
      expect(BuiltInNoteFolderIds.builtInFolderIdForCategory('   '),
          BuiltInNoteFolderIds.general);
      expect(BuiltInNoteFolderIds.builtInFolderIdForCategory('General'),
          BuiltInNoteFolderIds.general);
      expect(BuiltInNoteFolderIds.builtInFolderIdForCategory('REFERENCE'),
          BuiltInNoteFolderIds.reference);
      expect(BuiltInNoteFolderIds.builtInFolderIdForCategory(' reflection '),
          BuiltInNoteFolderIds.reflection);
      expect(BuiltInNoteFolderIds.builtInFolderIdForCategory('Learning'),
          BuiltInNoteFolderIds.learning);
      expect(
          BuiltInNoteFolderIds.builtInFolderIdForCategory('Projects'), isNull);

      final idA = BuiltInNoteFolderIds.legacyFolderIdForName('work_notes');
      final idB = BuiltInNoteFolderIds.legacyFolderIdForName('work notes');
      final idC = BuiltInNoteFolderIds.legacyFolderIdForName('Work');
      final idD = BuiltInNoteFolderIds.legacyFolderIdForName('work');
      expect(idA, startsWith('folder-legacy-'));
      expect(idA, isNot(equals(idB)));
      expect(idC, isNot(equals(idD)));
      expect(
        BuiltInNoteFolderIds.legacyFolderIdForName('  Work  '),
        equals(idC),
      );
    });

    test(
        'NoteFolderEntity trims name preserving capitalization and round-trips JSON',
        () {
      final ts = DateTime.utc(2026, 12, 8, 9, 30);
      final folder = NoteFolderEntity(
        id: ' folder-1 ',
        name: '  Amharic Grammar  ',
        parentId: '   ',
        sortOrder: 4,
        isSystem: false,
        createdAt: ts,
        updatedAt: ts,
      );

      expect(folder.id, 'folder-1');
      expect(folder.name, 'Amharic Grammar');
      expect(folder.parentId, isNull);
      expect(folder.isRoot, isTrue);
      expect(folder.isProtected, isFalse);

      final roundTripped = NoteFolderEntity.fromJson(folder.toJson());
      expect(roundTripped, equals(folder));

      final systemCopy = NoteFolderEntity(
        id: BuiltInNoteFolderIds.reference,
        name: 'Reference',
        isSystem: false,
      );
      expect(systemCopy.isProtected, isTrue);
    });
  });

  group('Stage 3B — NoteFolderTree Helpers', () {
    List<NoteFolderEntity> sampleFolders() {
      final now = DateTime.utc(2026, 12, 8);
      return [
        NoteFolderEntity(
          id: BuiltInNoteFolderIds.general,
          name: 'General',
          sortOrder: 0,
          isSystem: true,
          createdAt: now,
          updatedAt: now,
        ),
        NoteFolderEntity(
          id: BuiltInNoteFolderIds.learning,
          name: 'Learning',
          sortOrder: 1,
          isSystem: true,
          createdAt: now,
          updatedAt: now,
        ),
        NoteFolderEntity(
          id: 'f-engineering',
          name: 'Engineering',
          parentId: BuiltInNoteFolderIds.learning,
          sortOrder: 0,
          createdAt: now,
          updatedAt: now,
        ),
        NoteFolderEntity(
          id: 'f-architecture',
          name: 'Architecture',
          parentId: 'f-engineering',
          sortOrder: 1,
          createdAt: now,
          updatedAt: now,
        ),
        NoteFolderEntity(
          id: 'f-algorithms',
          name: 'Algorithms',
          parentId: 'f-engineering',
          sortOrder: 0,
          createdAt: now,
          updatedAt: now,
        ),
        NoteFolderEntity(
          id: 'f-rfc',
          name: 'RFCs',
          parentId: 'f-architecture',
          sortOrder: 0,
          createdAt: now,
          updatedAt: now,
        ),
        NoteFolderEntity(
          id: 'f-rfc-general',
          name: 'General',
          parentId: 'f-engineering',
          sortOrder: 2,
          createdAt: now,
          updatedAt: now,
        ),
      ];
    }

    test(
        'buildTree and flattenTree respect sortOrder and identical names under different parents',
        () {
      final folders = sampleFolders();
      final tree = NoteFolderTree.buildTree(folders);
      expect(tree.length, 2);
      expect(tree[0].folder.id, BuiltInNoteFolderIds.general);
      expect(tree[1].folder.id, BuiltInNoteFolderIds.learning);

      final learningNode = tree[1];
      expect(learningNode.children.single.folder.id, 'f-engineering');
      final engChildren = learningNode.children.single.children;
      expect(
        engChildren.map((n) => n.folder.id).toList(),
        const ['f-algorithms', 'f-architecture', 'f-rfc-general'],
      );
      expect(engChildren[1].children.single.folder.id, 'f-rfc');

      final flat = NoteFolderTree.flattenTree(folders);
      expect(
        flat.map((e) => '${e.depth}:${e.folder.id}').toList(),
        const [
          '0:folder-general',
          '0:folder-learning',
          '1:f-engineering',
          '2:f-algorithms',
          '2:f-architecture',
          '3:f-rfc',
          '2:f-rfc-general',
        ],
      );
      expect(flat[5].breadcrumbNames,
          const ['Learning', 'Engineering', 'Architecture', 'RFCs']);
      expect(flat[5].ancestorIds,
          const ['folder-learning', 'f-engineering', 'f-architecture']);
      expect(flat[4].hasChildren, isTrue);
      expect(flat[5].hasChildren, isFalse);
    });

    test('getAncestors and getBreadcrumbPath return ordered paths', () {
      final folders = sampleFolders();
      expect(
        NoteFolderTree.getAncestors(folders, 'f-rfc').map((f) => f.id).toList(),
        const ['folder-learning', 'f-engineering', 'f-architecture'],
      );
      expect(
        NoteFolderTree.getBreadcrumbPath(folders, 'f-rfc')
            .map((f) => f.id)
            .toList(),
        const ['folder-learning', 'f-engineering', 'f-architecture', 'f-rfc'],
      );
      expect(NoteFolderTree.getAncestors(folders, 'missing'), isEmpty);
    });

    test(
        'getDescendants and wouldCreateCycle detect self and deep descendant moves',
        () {
      final folders = sampleFolders();
      expect(
        NoteFolderTree.getDescendantIds(folders, 'f-engineering'),
        equals(const {
          'f-algorithms',
          'f-architecture',
          'f-rfc',
          'f-rfc-general',
        }),
      );

      expect(
        NoteFolderTree.wouldCreateCycle(
          folders: folders,
          folderId: 'f-engineering',
          targetParentId: 'f-engineering',
        ),
        isTrue,
      );
      expect(
        NoteFolderTree.wouldCreateCycle(
          folders: folders,
          folderId: 'f-engineering',
          targetParentId: 'f-rfc',
        ),
        isTrue,
      );
      expect(
        NoteFolderTree.wouldCreateCycle(
          folders: folders,
          folderId: 'f-rfc',
          targetParentId: BuiltInNoteFolderIds.general,
        ),
        isFalse,
      );
      expect(
        NoteFolderTree.wouldCreateCycle(
          folders: folders,
          folderId: 'f-rfc',
          targetParentId: null,
        ),
        isFalse,
      );
    });

    test(
        'isSiblingNameUnique enforces case-insensitive uniqueness per parent only',
        () {
      final folders = sampleFolders();

      // Same parent conflict case-insensitively
      expect(
        NoteFolderTree.isSiblingNameUnique(
          folders: folders,
          parentId: 'f-engineering',
          candidateName: '  algorithms ',
        ),
        isFalse,
      );
      // Same folder excluded passes rename-in-place
      expect(
        NoteFolderTree.isSiblingNameUnique(
          folders: folders,
          parentId: 'f-engineering',
          candidateName: 'algorithms',
          excludeFolderId: 'f-algorithms',
        ),
        isTrue,
      );
      // Different parent allows identical folder name ('General' under root and under f-engineering)
      expect(
        NoteFolderTree.isSiblingNameUnique(
          folders: folders,
          parentId: 'f-architecture',
          candidateName: 'General',
        ),
        isTrue,
      );
      // Blank names rejected
      expect(
        NoteFolderTree.isSiblingNameUnique(
          folders: folders,
          parentId: null,
          candidateName: '   ',
        ),
        isFalse,
      );
    });

    test('protected system folder guards disallow rename, move, and delete',
        () {
      final systemFolder = NoteFolderEntity(
        id: BuiltInNoteFolderIds.general,
        name: 'General',
        isSystem: true,
      );
      final customFolder = NoteFolderEntity(
        id: 'custom-1',
        name: 'Projects',
        isSystem: false,
      );

      expect(NoteFolderTree.canRenameFolder(systemFolder), isFalse);
      expect(NoteFolderTree.canMoveFolder(systemFolder), isFalse);
      expect(NoteFolderTree.canDeleteFolder(systemFolder), isFalse);

      expect(NoteFolderTree.canRenameFolder(customFolder), isTrue);
      expect(NoteFolderTree.canMoveFolder(customFolder), isTrue);
      expect(NoteFolderTree.canDeleteFolder(customFolder), isTrue);
    });

    test(
        'iterative tree algorithms handle 500-level nesting and corrupted cycles without stack overflow',
        () {
      final deep = <NoteFolderEntity>[
        for (var i = 0; i < 500; i++)
          NoteFolderEntity(
            id: 'node-$i',
            name: 'Level $i',
            parentId: i == 0 ? null : 'node-${i - 1}',
            sortOrder: 0,
          ),
      ];

      final tree = NoteFolderTree.buildTree(deep);
      expect(tree.length, 1);
      final flat = NoteFolderTree.flattenTree(deep);
      expect(flat.length, 500);
      expect(flat.last.depth, 499);
      expect(flat.last.folder.id, 'node-499');
      expect(
        NoteFolderTree.wouldCreateCycle(
          folders: deep,
          folderId: 'node-0',
          targetParentId: 'node-499',
        ),
        isTrue,
      );

      // Corrupted 2-node cycle + dangling orphan
      final corrupted = [
        NoteFolderEntity(id: 'cyc-a', name: 'A', parentId: 'cyc-b'),
        NoteFolderEntity(id: 'cyc-b', name: 'B', parentId: 'cyc-a'),
        NoteFolderEntity(
          id: 'orphan',
          name: 'Orphan',
          parentId: 'missing-parent',
        ),
      ];
      final safeFlat = NoteFolderTree.flattenTree(corrupted);
      expect(safeFlat.map((f) => f.folder.id).toSet(),
          equals(const {'cyc-a', 'cyc-b', 'orphan'}));
    });
  });
}
