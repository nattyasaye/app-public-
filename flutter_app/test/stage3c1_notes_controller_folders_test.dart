import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';

import 'support/sqlite_test_helper.dart';

/// Forwarding wrapper over [INotesFolderRepository] supporting fault injection
/// and execution-order gating for concurrency tests.
class _SpyNotesFolderRepository implements INotesFolderRepository {
  final INotesFolderRepository inner;
  final List<String> events = <String>[];
  Future<void> Function(String op)? onBeforeOp;
  bool failNextRename = false;
  bool failNextDelete = false;
  bool failNextAssign = false;
  int getFoldersCalls = 0;

  _SpyNotesFolderRepository(this.inner);

  @override
  Future<List<NoteFolderEntity>> getFolders() async {
    getFoldersCalls++;
    return inner.getFolders();
  }

  @override
  Future<NoteFolderEntity?> getFolderById(String id) => inner.getFolderById(id);

  @override
  Future<List<NoteEntity>> getNotesInFolder(
    String folderId, {
    bool includeSubfolders = false,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) {
    return inner.getNotesInFolder(
      folderId,
      includeSubfolders: includeSubfolders,
      includeArchived: includeArchived,
      includeTrashed: includeTrashed,
    );
  }

  @override
  Future<NoteFolderEntity> createFolder({
    String? id,
    required String name,
    String? parentId,
    int? sortOrder,
  }) async {
    events.add('start:create:$name');
    if (onBeforeOp != null) await onBeforeOp!('create:$name');
    final result = await inner.createFolder(
      id: id,
      name: name,
      parentId: parentId,
      sortOrder: sortOrder,
    );
    events.add('end:create:$name');
    return result;
  }

  @override
  Future<NoteFolderEntity> renameFolder({
    required String folderId,
    required String newName,
  }) async {
    events.add('start:rename:$newName');
    if (onBeforeOp != null) await onBeforeOp!('rename:$newName');
    if (failNextRename) {
      failNextRename = false;
      events.add('fail:rename:$newName');
      throw StateError('Injected rename failure');
    }
    final result = await inner.renameFolder(
      folderId: folderId,
      newName: newName,
    );
    events.add('end:rename:$newName');
    return result;
  }

  @override
  Future<NoteFolderEntity> moveFolder({
    required String folderId,
    required String? newParentId,
  }) async {
    events.add('start:move:$folderId');
    if (onBeforeOp != null) await onBeforeOp!('move:$folderId');
    final result = await inner.moveFolder(
      folderId: folderId,
      newParentId: newParentId,
    );
    events.add('end:move:$folderId');
    return result;
  }

  @override
  Future<void> deleteFolder(
    String folderId, {
    String? reassignNotesToFolderId,
  }) async {
    events.add('start:delete:$folderId');
    if (onBeforeOp != null) await onBeforeOp!('delete:$folderId');
    if (failNextDelete) {
      failNextDelete = false;
      events.add('fail:delete:$folderId');
      throw StateError('Injected delete failure');
    }
    await inner.deleteFolder(
      folderId,
      reassignNotesToFolderId: reassignNotesToFolderId,
    );
    events.add('end:delete:$folderId');
  }

  @override
  Future<NoteEntity> assignNoteToFolder({
    required String noteId,
    required String folderId,
  }) async {
    events.add('start:assign:$noteId->$folderId');
    if (onBeforeOp != null) await onBeforeOp!('assign:$noteId->$folderId');
    if (failNextAssign) {
      failNextAssign = false;
      events.add('fail:assign:$noteId->$folderId');
      throw StateError('Injected assign failure');
    }
    final result = await inner.assignNoteToFolder(
      noteId: noteId,
      folderId: folderId,
    );
    events.add('end:assign:$noteId->$folderId');
    return result;
  }
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3C.1 — NotesController Nested-Folder Integration', () {
    late AppDatabase db;
    late DriftNotesRepository repo;
    late NotesController controller;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = DriftNotesRepository(db);
      controller = NotesController(repository: repo);
      await controller.loadNotes();
    });

    tearDown(() async {
      controller.dispose();
      await db.close();
    });

    test('1. Loads nested folder hierarchy, children, and breadcrumbs',
        () async {
      expect(controller.hasFolderRepository, isTrue);
      expect(
        controller.state.folders.map((f) => f.id).toSet(),
        containsAll(BuiltInNoteFolderIds.allIds),
      );

      final work = await repo.createFolder(name: 'Work');
      final eng = await repo.createFolder(
        name: 'Engineering',
        parentId: work.id,
      );
      final specs = await repo.createFolder(
        name: 'Specs',
        parentId: eng.id,
      );

      final refreshed = await controller.loadFolders();
      expect(refreshed.length, greaterThanOrEqualTo(7));
      expect(controller.getFolderById(specs.id)?.name, 'Specs');
      expect(
        controller.getChildFolders(work.id).map((f) => f.id).toList(),
        <String>[eng.id],
      );
      expect(
        controller.getFolderBreadcrumbs(specs.id).map((f) => f.name).toList(),
        <String>['Work', 'Engineering', 'Specs'],
      );
      final tree = controller.getFolderTree();
      final workNode = tree.firstWhere((n) => n.folder.id == work.id);
      expect(workNode.children.single.folder.id, eng.id);
      expect(workNode.children.single.children.single.folder.id, specs.id);

      final flat = controller.getFlattenedFolders();
      final flatSpecs = flat.firstWhere((e) => e.folder.id == specs.id);
      expect(flatSpecs.depth, 2);
      expect(flatSpecs.hasChildren, isFalse);
      expect(flatSpecs.ancestorIds, <String>[work.id, eng.id]);
    });

    test(
        '2. Creates note inside selected folder without overwriting legacy category',
        () async {
      final workRes = await controller.createNestedFolder(name: 'Work');
      expect(workRes.ok, isTrue);
      final subRes = await controller.createNestedFolder(
        name: 'Roadmap',
        parentId: workRes.folder!.id,
      );
      expect(subRes.ok, isTrue);
      final subId = subRes.folder!.id;

      // Implicit selectedFolderId inheritance.
      controller.setSelectedFolder(subId);
      final implicitNote = await controller.createNote(
        title: 'Q3 Plan',
        content: 'Milestones',
        category: 'reference',
      );
      expect(implicitNote.folderId, subId);
      expect(implicitNote.category, 'reference');

      // Explicit folderId overrides selectedFolderId.
      final explicitNote = await controller.createNote(
        title: 'Root Note',
        content: 'Overview',
        category: 'learning',
        folderId: workRes.folder!.id,
      );
      expect(explicitNote.folderId, workRes.folder!.id);
      expect(explicitNote.category, 'learning');

      expect(
        controller.getNotesInFolder(subId).map((n) => n.id).toList(),
        <String>[implicitNote.id],
      );
      expect(
        controller
            .getNotesInFolder(workRes.folder!.id, includeSubfolders: true)
            .map((n) => n.id)
            .toSet(),
        <String>{implicitNote.id, explicitNote.id},
      );
      expect(
        (await controller.fetchNotesInFolder(
          workRes.folder!.id,
          includeSubfolders: true,
        ))
            .map((n) => n.id)
            .toSet(),
        <String>{implicitNote.id, explicitNote.id},
      );

      // Selected folder filter on state.filteredNotes.
      expect(
        controller.state.filteredNotes.map((n) => n.id).toList(),
        <String>[implicitNote.id],
      );
      controller.setSelectedFolder(workRes.folder!.id, includeSubfolders: true);
      expect(
        controller.state.filteredNotes.map((n) => n.id).toSet(),
        <String>{implicitNote.id, explicitNote.id},
      );
      controller.clearFilters();
      expect(controller.state.selectedFolderId, isNull);
    });

    test('3. Moves note between folders while preserving metadata and category',
        () async {
      final folderA =
          (await controller.createNestedFolder(name: 'Alpha')).folder!;
      final folderB =
          (await controller.createNestedFolder(name: 'Beta')).folder!;
      await db.into(db.projects).insert(
            ProjectsCompanion.insert(
              id: 'proj-1',
              title: 'Architecture Project',
              createdAt: DateTime.utc(2026, 1, 1),
            ),
          );

      final note = await controller.createNote(
        title: 'Design Doc',
        content: 'Details',
        category: 'reflection',
        folderId: folderA.id,
        projectId: 'proj-1',
        linkedModule: 'tasks',
        linkedId: 'task-9',
        tags: const <String>['arch'],
        isPinned: true,
        isFavorite: true,
      );

      final moveRes = await controller.moveNoteBetweenFolders(
        noteId: note.id,
        targetFolderId: folderB.id,
      );
      expect(moveRes.saved, isTrue);
      expect(moveRes.note?.folderId, folderB.id);
      expect(moveRes.note?.category, 'reflection');
      expect(moveRes.note?.projectId, 'proj-1');
      expect(moveRes.note?.linkedModule, 'tasks');
      expect(moveRes.note?.linkedId, 'task-9');
      expect(moveRes.note?.tags, const <String>['arch']);
      expect(moveRes.note?.isPinned, isTrue);
      expect(moveRes.note?.isFavorite, isTrue);

      final persisted = await repo.getNoteById(note.id);
      expect(persisted?.folderId, folderB.id);
      expect(persisted?.category, 'reflection');

      // Moving to unknown folder fails cleanly without mutating state.
      final badMove = await controller.assignNoteToFolder(
        noteId: note.id,
        folderId: 'folder-does-not-exist',
      );
      expect(badMove.saved, isFalse);
      expect(controller.state.findById(note.id)?.folderId, folderB.id);
    });

    test('4. Duplicates note while preserving folderId and legacy category',
        () async {
      final custom =
          (await controller.createNestedFolder(name: 'Deep Work')).folder!;
      final original = await controller.createNote(
        title: 'Template',
        content: 'Body text',
        category: 'learning',
        folderId: custom.id,
        tags: const <String>['daily'],
        isPinned: true,
        isFavorite: true,
      );

      final copy = await controller.duplicateNote(original.id);
      expect(copy, isNotNull);
      expect(copy!.id, isNot(original.id));
      expect(copy.folderId, custom.id);
      expect(copy.category, 'learning');
      expect(copy.isPinned, isFalse);
      expect(copy.isFavorite, isFalse);

      final persistedCopy = await repo.getNoteById(copy.id);
      expect(persistedCopy?.folderId, custom.id);
      expect(persistedCopy?.category, 'learning');
    });

    test('5. Renames and moves folders while guarding duplicates and cycles',
        () async {
      final parentA =
          (await controller.createNestedFolder(name: 'Area A')).folder!;
      final parentB =
          (await controller.createNestedFolder(name: 'Area B')).folder!;
      final child = (await controller.createNestedFolder(
        name: 'Notes',
        parentId: parentA.id,
      ))
          .folder!;
      final grandchild = (await controller.createNestedFolder(
        name: 'Sub',
        parentId: child.id,
      ))
          .folder!;

      final note = await controller.createNote(
        title: 'Pinned spec',
        content: 'Spec',
        category: 'reference',
        folderId: child.id,
      );

      final renamed = await controller.renameNestedFolder(
        folderId: child.id,
        newName: 'Specs',
      );
      expect(renamed.ok, isTrue);
      expect(controller.getFolderById(child.id)?.name, 'Specs');
      // Note's legacy category stays unchanged.
      expect(controller.state.findById(note.id)?.category, 'reference');

      // Cycle rejected.
      final cycleRes = await controller.moveNestedFolder(
        folderId: parentA.id,
        newParentId: grandchild.id,
      );
      expect(cycleRes.ok, isFalse);
      expect(controller.getFolderById(parentA.id)?.parentId, isNull);

      // Valid move updates parent and breadcrumbs.
      final moved = await controller.moveNestedFolder(
        folderId: child.id,
        newParentId: parentB.id,
      );
      expect(moved.ok, isTrue);
      expect(
        controller
            .getFolderBreadcrumbs(grandchild.id)
            .map((f) => f.name)
            .toList(),
        <String>['Area B', 'Specs', 'Sub'],
      );

      // Duplicate sibling name rejected case-insensitively.
      final dupRes = await controller.createNestedFolder(
        name: 'specs',
        parentId: parentB.id,
      );
      expect(dupRes.ok, isFalse);
    });

    test('6. Deletes folders while preserving notes and child folders',
        () async {
      final parent =
          (await controller.createNestedFolder(name: 'Projects')).folder!;
      final child = (await controller.createNestedFolder(
        name: 'Client X',
        parentId: parent.id,
      ))
          .folder!;
      final noteInChild = await controller.createNote(
        title: 'Brief',
        content: 'Scope',
        category: 'learning',
        folderId: child.id,
      );
      final noteInParent = await controller.createNote(
        title: 'Index',
        content: 'Links',
        category: 'reference',
        folderId: parent.id,
      );

      // Stage 3B policy: deleting a folder with child folders is rejected,
      // preserving child folders and all notes untouched.
      final blockedDelete = await controller.deleteNestedFolder(parent.id);
      expect(blockedDelete.ok, isFalse);
      expect(controller.getFolderById(parent.id), isNotNull);
      expect(controller.getFolderById(child.id), isNotNull);
      expect(controller.state.findById(noteInChild.id)?.folderId, child.id);

      // Deleting leaf folder reassigns its notes to parent by default and
      // clears selectedFolderId if it pointed at the deleted folder.
      controller.setSelectedFolder(child.id);
      final deleteChild = await controller.deleteNestedFolder(child.id);
      expect(deleteChild.ok, isTrue);
      expect(controller.getFolderById(child.id), isNull);
      expect(controller.state.selectedFolderId, isNull);
      expect(controller.state.findById(noteInChild.id)?.folderId, parent.id);
      expect(controller.state.findById(noteInChild.id)?.category, 'learning');

      // Explicit reassignment target works for deleting now-empty parent.
      final deleteParent = await controller.deleteNestedFolder(
        parent.id,
        reassignNotesToFolderId: BuiltInNoteFolderIds.reference,
      );
      expect(deleteParent.ok, isTrue);
      expect(
        controller.state.findById(noteInChild.id)?.folderId,
        BuiltInNoteFolderIds.reference,
      );
      expect(
        controller.state.findById(noteInParent.id)?.folderId,
        BuiltInNoteFolderIds.reference,
      );
      expect(
        (await repo.getNoteById(noteInChild.id))?.folderId,
        BuiltInNoteFolderIds.reference,
      );
    });

    test('7. Preserves archived and trashed note folder assignments', () async {
      final parent =
          (await controller.createNestedFolder(name: 'ArchiveParent')).folder!;
      final leaf = (await controller.createNestedFolder(
        name: 'Leaf',
        parentId: parent.id,
      ))
          .folder!;

      final archivedNote = await controller.createNote(
        title: 'Old Doc',
        content: 'Archived',
        category: 'general',
        folderId: leaf.id,
      );
      await controller.toggleArchive(archivedNote.id);
      expect(controller.state.findById(archivedNote.id)?.isArchived, isTrue);
      expect(controller.state.findById(archivedNote.id)?.folderId, leaf.id);

      final trashedNote = await controller.createNote(
        title: 'Discard Doc',
        content: 'Trashed',
        category: 'general',
        folderId: leaf.id,
      );
      await controller.deleteNote(trashedNote.id);
      expect(controller.state.findById(trashedNote.id)?.isTrashed, isTrue);
      expect(controller.state.findById(trashedNote.id)?.folderId, leaf.id);

      // Direct move of trashed note is rejected until restored.
      final blockedMove = await controller.assignNoteToFolder(
        noteId: trashedNote.id,
        folderId: BuiltInNoteFolderIds.general,
      );
      expect(blockedMove.saved, isFalse);
      expect(controller.state.findById(trashedNote.id)?.folderId, leaf.id);

      // Deleting leaf folder reassigns both archived and trashed notes cleanly
      // without losing their archive/trash flags.
      final delRes = await controller.deleteNestedFolder(leaf.id);
      expect(delRes.ok, isTrue);

      final archivedAfter = controller.state.findById(archivedNote.id)!;
      expect(archivedAfter.isArchived, isTrue);
      expect(archivedAfter.isTrashed, isFalse);
      expect(archivedAfter.folderId, parent.id);

      final trashedAfter = controller.state.findById(trashedNote.id)!;
      expect(trashedAfter.isTrashed, isTrue);
      expect(trashedAfter.folderId, parent.id);

      // Restoring from trash preserves reassigned folderId.
      await controller.restoreFromTrash(trashedNote.id);
      final restored = controller.state.findById(trashedNote.id)!;
      expect(restored.isTrashed, isFalse);
      expect(restored.folderId, parent.id);
    });

    test('8. Prevents invalid protected system-folder operations', () async {
      for (final systemId in BuiltInNoteFolderIds.allIds) {
        final renameRes = await controller.renameNestedFolder(
          folderId: systemId,
          newName: 'Hacked',
        );
        expect(renameRes.ok, isFalse);

        final moveRes = await controller.moveNestedFolder(
          folderId: systemId,
          newParentId: null,
        );
        expect(moveRes.ok, isFalse);

        final deleteRes = await controller.deleteNestedFolder(systemId);
        expect(deleteRes.ok, isFalse);
      }

      final createProtectedId = await controller.createNestedFolder(
        id: BuiltInNoteFolderIds.general,
        name: 'Fake General',
      );
      expect(createProtectedId.ok, isFalse);
      expect(
        controller.getFolderById(BuiltInNoteFolderIds.general)?.name,
        'General',
      );
    });

    test('9. Refreshes controller state after successful and failed mutations',
        () async {
      final spyRepo = _SpyNotesFolderRepository(repo);
      final spyController = NotesController(
        repository: repo,
        folderRepository: spyRepo,
      );
      addTearDown(spyController.dispose);
      await spyController.loadNotes();

      final created = await spyController.createNestedFolder(name: 'Docs');
      expect(created.ok, isTrue);
      expect(spyController.state.errorMessage, isNull);

      final note = await spyController.createNote(
        title: 'Spec',
        content: 'Body',
        folderId: created.folder!.id,
      );

      // Failed rename records error and resyncs authoritative state.
      final callsBeforeFail = spyRepo.getFoldersCalls;
      spyRepo.failNextRename = true;
      final failedRename = await spyController.renameNestedFolder(
        folderId: created.folder!.id,
        newName: 'RenamedDocs',
      );
      expect(failedRename.ok, isFalse);
      expect(spyController.state.errorMessage, contains('Injected rename'));
      expect(spyRepo.getFoldersCalls, greaterThan(callsBeforeFail));
      expect(spyController.getFolderById(created.folder!.id)?.name, 'Docs');

      // Subsequent successful rename clears error and updates state.
      final okRename = await spyController.renameNestedFolder(
        folderId: created.folder!.id,
        newName: 'RenamedDocs',
      );
      expect(okRename.ok, isTrue);
      expect(spyController.state.errorMessage, isNull);
      expect(
        spyController.getFolderById(created.folder!.id)?.name,
        'RenamedDocs',
      );

      // Failed delete and assign preserve state and populate errorMessage.
      spyRepo.failNextDelete = true;
      final failedDelete =
          await spyController.deleteNestedFolder(created.folder!.id);
      expect(failedDelete.ok, isFalse);
      expect(spyController.getFolderById(created.folder!.id), isNotNull);

      spyRepo.failNextAssign = true;
      final failedAssign = await spyController.assignNoteToFolder(
        noteId: note.id,
        folderId: BuiltInNoteFolderIds.learning,
      );
      expect(failedAssign.saved, isFalse);
      expect(
        spyController.state.findById(note.id)?.folderId,
        created.folder!.id,
      );
    });

    test('10. Serializes concurrent folder mutations via mutation queue',
        () async {
      final spyRepo = _SpyNotesFolderRepository(repo);
      final firstGate = Completer<void>();
      final firstStarted = Completer<void>();
      spyRepo.onBeforeOp = (String op) async {
        if (op == 'create:First') {
          firstStarted.complete();
          await firstGate.future;
        }
      };

      final spyController = NotesController(
        repository: repo,
        folderRepository: spyRepo,
      );
      addTearDown(spyController.dispose);
      await spyController.loadNotes();

      final f1 = spyController.createNestedFolder(name: 'First');
      await firstStarted.future;

      final f2 = spyController.createNestedFolder(name: 'Second');
      final f3 = spyController.createNote(
        title: 'Queued note',
        content: 'Body',
      );

      // Second folder mutation must not start while first is still awaiting.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(spyRepo.events, <String>['start:create:First']);

      firstGate.complete();
      final results = await Future.wait<Object?>(<Future<Object?>>[f1, f2, f3]);
      expect(results.length, 3);
      expect(spyRepo.events, <String>[
        'start:create:First',
        'end:create:First',
        'start:create:Second',
        'end:create:Second',
      ]);
      expect(
        spyController.state.folders.any((f) => f.name == 'First'),
        isTrue,
      );
      expect(
        spyController.state.folders.any((f) => f.name == 'Second'),
        isTrue,
      );
      expect(
        spyController.state.notes.any((n) => n.title == 'Queued note'),
        isTrue,
      );
    });
  });
}
