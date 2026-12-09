import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/application/notes/notes_state.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/app_settings_policy.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_contracts.dart';
import 'package:personal_management_app/domain/notes/note_folder_models.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';

import 'support/sqlite_test_helper.dart';

/// Legacy repository stub implementing only [INotesRepository] (and NOT
/// [INotesFolderRepository]) to verify missing-folder-repository preservation.
class _LegacyNotesOnlyRepository implements INotesRepository {
  final DriftNotesRepository _delegate;

  _LegacyNotesOnlyRepository(this._delegate);

  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) =>
      _delegate.clearLinksForTarget(
        linkedModule: linkedModule,
        linkedId: linkedId,
      );

  @override
  Future<NoteEntity> createNote(NoteEntity note) => _delegate.createNote(note);

  @override
  Future<void> deleteNote(String id) => _delegate.deleteNote(id);

  @override
  Future<NoteEntity?> getNoteById(String id) => _delegate.getNoteById(id);

  @override
  Future<List<NoteEntity>> getNotes({
    String? category,
    String? projectId,
    String? goalId,
    String? linkedModule,
    String? linkedId,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) =>
      _delegate.getNotes(
        category: category,
        projectId: projectId,
        goalId: goalId,
        linkedModule: linkedModule,
        linkedId: linkedId,
        includeArchived: includeArchived,
        includeTrashed: includeTrashed,
      );

  @override
  Future<List<NoteEntity>> getNotesByLink({
    required String linkedModule,
    required String linkedId,
    bool includeArchived = true,
    bool includeTrashed = false,
  }) =>
      _delegate.getNotesByLink(
        linkedModule: linkedModule,
        linkedId: linkedId,
        includeArchived: includeArchived,
        includeTrashed: includeTrashed,
      );

  @override
  Future<List<NoteEntity>> searchNotes(String query) =>
      _delegate.searchNotes(query);

  @override
  Future<NoteEntity> updateNote(NoteEntity note) => _delegate.updateNote(note);
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.4.2B — Pinned Folders Controller & Device-Local Persistence',
      () {
    late AppDatabase db;
    late DriftNotesRepository driftRepo;
    late int saveCallCount;

    Future<List<String>> readCache() async {
      final raw = await db.readAppSetting(
        NotesController.pinnedFolderIdsCacheKey,
      );
      if (raw == null || raw.trim().isEmpty) return const <String>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <String>[];
      return decoded.whereType<String>().toList(growable: false);
    }

    Future<void> writeCache(List<String> ids) async {
      saveCallCount++;
      await db.writeAppSetting(
        NotesController.pinnedFolderIdsCacheKey,
        jsonEncode(ids),
      );
    }

    NotesController buildController({
      INotesRepository? repository,
      INotesFolderRepository? folderRepository,
      Future<List<String>> Function()? loadOverride,
      Future<void> Function(List<String>)? saveOverride,
    }) {
      return NotesController(
        repository: repository ?? driftRepo,
        folderRepository: folderRepository,
        loadPinnedFolderIds: loadOverride ?? readCache,
        savePinnedFolderIds: saveOverride ?? writeCache,
      );
    }

    Future<NoteFolderEntity> seedFolder(
      String id,
      String name, {
      String? parentId,
      int sortOrder = 10,
    }) {
      return driftRepo.createFolder(
        id: id,
        name: name,
        parentId: parentId,
        sortOrder: sortOrder,
      );
    }

    Future<NoteEntity> seedNote(
      String id, {
      String? folderId,
      String title = 'Note',
    }) {
      final ts = DateTime.utc(2026, 2, 1, 10, 0);
      return driftRepo.createNote(
        NoteEntity(
          id: id,
          title: '$title $id',
          content: 'Body',
          category: 'general',
          folderId: folderId,
          createdAt: ts,
          updatedAt: ts,
        ),
      );
    }

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.ensureInitialized();
      driftRepo = DriftNotesRepository(db);
      saveCallCount = 0;
    });

    tearDown(() async {
      await db.close();
    });

    test('1. Empty default state and copyWith preservation', () async {
      const initial = NotesModuleState();
      expect(initial.pinnedFolderIds, isEmpty);
      expect(initial.pinnedFolders, isEmpty);
      expect(initial.isFolderPinned(BuiltInNoteFolderIds.general), isFalse);

      final withPins = initial.copyWith(
        pinnedFolderIds: const <String>['f-1'],
      );
      expect(withPins.pinnedFolderIds, const <String>['f-1']);
      final copiedWithoutPinsArg = withPins.copyWith(searchQuery: 'hello');
      expect(copiedWithoutPinsArg.pinnedFolderIds, const <String>['f-1']);

      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      expect(controller.state.pinnedFolderIds, isEmpty);
      expect(controller.state.pinnedFolders, isEmpty);
      expect(controller.pinnedFolders, isEmpty);
      expect(
        controller.state.isFolderPinned(BuiltInNoteFolderIds.general),
        isFalse,
      );
      expect(saveCallCount, 0);
    });

    test('2. Pinning folders appends IDs and preserves pin order', () async {
      // Create folders whose alphabetical / sortOrder does not match pin order.
      await seedFolder('f-z', 'Zulu', sortOrder: 30);
      await seedFolder('f-a', 'Alpha', sortOrder: 10);
      await seedFolder('f-m', 'Mike', sortOrder: 20);

      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      final r1 = await controller.pinFolder('f-z');
      expect(r1.ok, isTrue);
      expect(r1.errorMessage, isNull);

      final r2 = await controller.pinFolder('f-a');
      expect(r2.ok, isTrue);

      final toggleRes = await controller.togglePinFolder('f-m');
      expect(toggleRes.ok, isTrue);
      expect(toggleRes.isPinned, isTrue);
      expect(toggleRes.errorMessage, isNull);

      expect(controller.state.pinnedFolderIds, ['f-z', 'f-a', 'f-m']);
      expect(
        controller.pinnedFolders.map((f) => f.id).toList(),
        ['f-z', 'f-a', 'f-m'],
      );
      expect(controller.state.isFolderPinned('f-a'), isTrue);
      expect(await readCache(), ['f-z', 'f-a', 'f-m']);
      expect(
        NotesController.pinnedFolderIdsCacheKey,
        'local_cache_notes_pinned_folder_ids',
      );
    });

    test('3. Duplicate pin request is a no-op without rewriting cache',
        () async {
      await seedFolder('f-1', 'Work');
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      await controller.pinFolder('f-1');
      expect(saveCallCount, 1);

      final dup = await controller.pinFolder('  f-1  ');
      expect(dup.ok, isTrue);
      expect(dup.errorMessage, isNull);
      expect(controller.state.pinnedFolderIds, ['f-1']);
      expect(saveCallCount, 1);
    });

    test('4. Unpinning removes ID and unpinning absent ID is a no-op',
        () async {
      await seedFolder('f-1', 'One');
      await seedFolder('f-2', 'Two');
      await seedFolder('f-3', 'Three');
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      await controller.pinFolder('f-1');
      await controller.pinFolder('f-2');
      await controller.pinFolder('f-3');
      saveCallCount = 0;

      final unpinAbsent = await controller.unpinFolder('does-not-exist');
      expect(unpinAbsent.ok, isTrue);
      expect(unpinAbsent.errorMessage, isNull);
      expect(saveCallCount, 0);

      final toggleOff = await controller.togglePinFolder('f-2');
      expect(toggleOff.ok, isTrue);
      expect(toggleOff.isPinned, isFalse);
      expect(controller.state.pinnedFolderIds, ['f-1', 'f-3']);
      expect(await readCache(), ['f-1', 'f-3']);
      expect(saveCallCount, 1);

      final unpinFirst = await controller.unpinFolder('f-1');
      expect(unpinFirst.ok, isTrue);
      expect(controller.state.pinnedFolderIds, ['f-3']);
      expect(await readCache(), ['f-3']);
    });

    test('5. Maximum of 5 folders enforced and 6th pin fails safely', () async {
      for (var i = 1; i <= 6; i++) {
        await seedFolder('f-$i', 'Folder $i');
      }
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      expect(NotesController.maxPinnedFolders, 5);
      for (var i = 1; i <= 5; i++) {
        final res = await controller.pinFolder('f-$i');
        expect(res.ok, isTrue);
      }
      expect(
        controller.state.pinnedFolderIds,
        ['f-1', 'f-2', 'f-3', 'f-4', 'f-5'],
      );
      saveCallCount = 0;

      final sixth = await controller.pinFolder('f-6');
      expect(sixth.ok, isFalse);
      expect(sixth.errorMessage, isNotNull);
      expect(
        controller.state.pinnedFolderIds,
        ['f-1', 'f-2', 'f-3', 'f-4', 'f-5'],
      );
      expect(controller.state.isFolderPinned('f-6'), isFalse);
      expect(saveCallCount, 0);

      final sixthToggle = await controller.togglePinFolder('f-6');
      expect(sixthToggle.ok, isFalse);
      expect(sixthToggle.isPinned, isFalse);
      expect(saveCallCount, 0);
    });

    test(
        '6. Built-in folders may be pinned/unpinned without altering '
        'system protection or note pins/favorites', () async {
      await seedNote('n-1', folderId: BuiltInNoteFolderIds.general);
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      final pinRes = await controller.pinFolder(BuiltInNoteFolderIds.general);
      expect(pinRes.ok, isTrue);
      expect(
        controller.state.isFolderPinned(BuiltInNoteFolderIds.general),
        isTrue,
      );

      final builtIn = controller.state.findFolderById(
        BuiltInNoteFolderIds.general,
      )!;
      expect(builtIn.isSystem, isTrue);
      expect(builtIn.isProtected, isTrue);

      // System-folder protection remains intact while pinned.
      final renameAttempt = await controller.renameNestedFolder(
        folderId: BuiltInNoteFolderIds.general,
        newName: 'Renamed',
      );
      expect(renameAttempt.ok, isFalse);
      final deleteAttempt = await controller.deleteNestedFolder(
        BuiltInNoteFolderIds.general,
      );
      expect(deleteAttempt.ok, isFalse);

      // Note pinning and Favorites remain completely independent.
      await controller.togglePin('n-1');
      await controller.toggleFavorite('n-1');
      expect(controller.state.findById('n-1')!.isPinned, isTrue);
      expect(controller.state.findById('n-1')!.isFavorite, isTrue);

      final unpinRes =
          await controller.unpinFolder(BuiltInNoteFolderIds.general);
      expect(unpinRes.ok, isTrue);
      expect(
        controller.state.isFolderPinned(BuiltInNoteFolderIds.general),
        isFalse,
      );
      expect(controller.state.findById('n-1')!.isPinned, isTrue);
      expect(controller.state.findById('n-1')!.isFavorite, isTrue);
    });

    test('7. Folder rename and move preserve pinned status and pin order',
        () async {
      await seedFolder('f-parent', 'Projects');
      await seedFolder('f-target', 'Archive');
      await seedFolder('f-child', 'Q1 Plan', parentId: 'f-parent');

      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      await controller.pinFolder('f-parent');
      await controller.pinFolder('f-child');

      final renameRes = await controller.renameNestedFolder(
        folderId: 'f-child',
        newName: 'Q1 Roadmap',
      );
      expect(renameRes.ok, isTrue);
      expect(controller.state.pinnedFolderIds, ['f-parent', 'f-child']);
      expect(controller.pinnedFolders[1].name, 'Q1 Roadmap');

      final moveRes = await controller.moveNestedFolder(
        folderId: 'f-child',
        newParentId: 'f-target',
      );
      expect(moveRes.ok, isTrue);
      expect(controller.state.pinnedFolderIds, ['f-parent', 'f-child']);
      expect(controller.pinnedFolders[1].parentId, 'f-target');
    });

    test('8. Deleting a pinned folder removes its ID from state and cache',
        () async {
      await seedFolder('f-keep', 'Keep');
      await seedFolder('f-del', 'Delete Me');
      await seedNote('n-in-del', folderId: 'f-del');

      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      await controller.pinFolder('f-keep');
      await controller.pinFolder('f-del');
      expect(controller.state.pinnedFolderIds, ['f-keep', 'f-del']);
      saveCallCount = 0;

      final delRes = await controller.deleteNestedFolder(
        'f-del',
        reassignNotesToFolderId: BuiltInNoteFolderIds.general,
      );
      expect(delRes.ok, isTrue);
      expect(controller.state.pinnedFolderIds, ['f-keep']);
      expect(controller.pinnedFolders.map((f) => f.id).toList(), ['f-keep']);
      expect(await readCache(), ['f-keep']);
      expect(saveCallCount, 1);
    });

    test(
        '9. Stale, blank, duplicate, and >5 cached IDs normalize on load '
        'and do not rewrite unchanged cache', () async {
      for (var i = 1; i <= 6; i++) {
        await seedFolder('f-$i', 'Folder $i');
      }
      await db.writeAppSetting(
        NotesController.pinnedFolderIdsCacheKey,
        jsonEncode([
          ' ',
          'missing-folder',
          'f-3',
          'f-1',
          'f-3',
          '  f-2  ',
          'f-4',
          'f-5',
          'f-6',
        ]),
      );

      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      expect(
        controller.state.pinnedFolderIds,
        ['f-3', 'f-1', 'f-2', 'f-4', 'f-5'],
      );
      expect(await readCache(), ['f-3', 'f-1', 'f-2', 'f-4', 'f-5']);
      expect(saveCallCount, 1);

      // Reloading clean data must not rewrite the cache.
      saveCallCount = 0;
      await controller.loadNotes();
      expect(saveCallCount, 0);
      await controller.loadFolders();
      expect(saveCallCount, 0);
    });

    test('10. Pinned folders persist across controller recreation', () async {
      await seedFolder('f-b', 'Beta');
      await seedFolder('f-a', 'Alpha');

      final first = buildController();
      await first.loadNotes();
      await first.pinFolder('f-b');
      await first.pinFolder(BuiltInNoteFolderIds.learning);
      await first.pinFolder('f-a');
      first.dispose();

      final second = buildController();
      addTearDown(second.dispose);
      await second.loadNotes();

      expect(
        second.state.pinnedFolderIds,
        ['f-b', BuiltInNoteFolderIds.learning, 'f-a'],
      );
      expect(
        second.pinnedFolders.map((f) => f.id).toList(),
        ['f-b', BuiltInNoteFolderIds.learning, 'f-a'],
      );
    });

    test('11. Storage read/write errors do not prevent loading or pinning',
        () async {
      await seedFolder('f-1', 'Work');
      final controller = buildController(
        loadOverride: () async => throw Exception('Cache read error'),
        saveOverride: (_) async => throw Exception('Cache write error'),
      );
      addTearDown(controller.dispose);

      await controller.loadNotes();
      expect(controller.state.errorMessage, isNull);
      expect(controller.state.folders.any((f) => f.id == 'f-1'), isTrue);

      final pinRes = await controller.pinFolder('f-1');
      expect(pinRes.ok, isTrue);
      expect(controller.state.errorMessage, isNull);
      expect(controller.state.pinnedFolderIds, ['f-1']);

      final unpinRes = await controller.unpinFolder('f-1');
      expect(unpinRes.ok, isTrue);
      expect(controller.state.pinnedFolderIds, isEmpty);
    });

    test(
        '12. Missing folder repository preserves cached pinned folder IDs '
        'without clearing them', () async {
      await db.writeAppSetting(
        NotesController.pinnedFolderIdsCacheKey,
        jsonEncode(['legacy-f-1', 'legacy-f-2']),
      );

      final controller = NotesController(
        repository: _LegacyNotesOnlyRepository(driftRepo),
        loadPinnedFolderIds: readCache,
        savePinnedFolderIds: writeCache,
      );
      addTearDown(controller.dispose);
      expect(controller.hasFolderRepository, isFalse);

      await controller.loadNotes();
      expect(controller.state.pinnedFolderIds, ['legacy-f-1', 'legacy-f-2']);
      expect(await readCache(), ['legacy-f-1', 'legacy-f-2']);
      expect(saveCallCount, 0);
    });

    test('13. local_cache_notes_pinned_folder_ids is excluded from backups',
        () async {
      expect(
        AppSettingsBackupPolicy.isExportableUserSetting(
          NotesController.pinnedFolderIdsCacheKey,
        ),
        isFalse,
      );
      expect(
        AppSettingsBackupPolicy.isSecretOrDeviceKey(
          NotesController.pinnedFolderIdsCacheKey,
        ),
        isTrue,
      );

      await seedFolder('f-pin', 'Pinned Work');
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();
      await controller.pinFolder('f-pin');

      final coordinator = DatabasePersistenceCoordinator(db);
      final snapshot = await coordinator.exportSnapshot();
      final exportedSettings =
          (snapshot['appSettings'] as List).cast<Map<String, dynamic>>();
      expect(
        exportedSettings.any(
          (s) => s['key'] == NotesController.pinnedFolderIdsCacheKey,
        ),
        isFalse,
      );

      final exchange = await coordinator.exportWebExchangeSnapshot();
      final exchangeSettings =
          (exchange['appSettings'] as List).cast<Map<String, dynamic>>();
      expect(
        exchangeSettings.any(
          (s) => s['key'] == NotesController.pinnedFolderIdsCacheKey,
        ),
        isFalse,
      );
    });

    test(
        '14. Backup restoration keeps device-local cache and reconciles '
        'against restored folders', () async {
      final sourceDb = AppDatabase.forTesting(NativeDatabase.memory());
      await sourceDb.ensureInitialized();
      addTearDown(sourceDb.close);
      final sourceRepo = DriftNotesRepository(sourceDb);
      final sourceCoordinator = DatabasePersistenceCoordinator(sourceDb);

      await sourceRepo.createFolder(id: 'f-restored', name: 'Restored Folder');
      final snapshot = await sourceCoordinator.exportSnapshot();

      // Target device has local pins: one built-in, one that exists in backup,
      // and one old folder that is not present in the restored backup.
      await seedFolder('f-restored', 'Restored Folder');
      await seedFolder('f-local-only', 'Local Only');

      final targetController = buildController();
      addTearDown(targetController.dispose);
      await targetController.loadNotes();
      await targetController.pinFolder(BuiltInNoteFolderIds.reference);
      await targetController.pinFolder('f-local-only');
      await targetController.pinFolder('f-restored');

      final targetCoordinator = DatabasePersistenceCoordinator(db);
      await targetCoordinator.importSnapshotDetailed(
        snapshot,
        clearExisting: true,
      );

      // Device-local cache remains untouched by restore until controller reloads.
      expect(
        await readCache(),
        [BuiltInNoteFolderIds.reference, 'f-local-only', 'f-restored'],
      );

      final beforeEpoch = targetController.reloadEpoch;
      await targetController.loadNotes(fromRestore: true);

      expect(targetController.reloadEpoch, beforeEpoch + 1);
      expect(
        targetController.state.pinnedFolderIds,
        [BuiltInNoteFolderIds.reference, 'f-restored'],
      );
      expect(
        targetController.pinnedFolders.map((f) => f.id).toList(),
        [BuiltInNoteFolderIds.reference, 'f-restored'],
      );
      expect(
        await readCache(),
        [BuiltInNoteFolderIds.reference, 'f-restored'],
      );
    });

    test('15. Pinning a non-existent folder fails safely without saving',
        () async {
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      final missing = await controller.pinFolder('non-existent-folder');
      expect(missing.ok, isFalse);
      expect(missing.errorMessage, isNotNull);
      expect(controller.state.pinnedFolderIds, isEmpty);
      expect(saveCallCount, 0);
    });
  });
}
