import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/app_settings_policy.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_helpers.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';

import 'support/sqlite_test_helper.dart';

class _SpyNotesRepository extends DriftNotesRepository {
  int updateCallCount = 0;

  _SpyNotesRepository(super.db);

  @override
  Future<NoteEntity> updateNote(NoteEntity note) {
    updateCallCount++;
    return super.updateNote(note);
  }
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3D.1 — Recently Opened Notes Tracking', () {
    late AppDatabase db;
    late DriftNotesRepository driftRepo;
    late _SpyNotesRepository spyRepo;
    late DateTime fakeNow;
    late int saveCallCount;

    Future<List<String>> readCache() async {
      final raw = await db.readAppSetting(
        NotesController.recentOpenedIdsCacheKey,
      );
      if (raw == null || raw.trim().isEmpty) return const <String>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <String>[];
      return decoded.whereType<String>().toList(growable: false);
    }

    Future<void> writeCache(List<String> ids) async {
      saveCallCount++;
      await db.writeAppSetting(
        NotesController.recentOpenedIdsCacheKey,
        jsonEncode(ids),
      );
    }

    NotesController buildController({
      Future<List<String>> Function()? loadOverride,
      Future<void> Function(List<String>)? saveOverride,
    }) {
      return NotesController(
        repository: spyRepo,
        folderRepository: driftRepo,
        loadRecentOpenedIds: loadOverride ?? readCache,
        saveRecentOpenedIds: saveOverride ?? writeCache,
        nowUtcProvider: () => fakeNow,
      );
    }

    Future<NoteEntity> seedNote(
      String id, {
      String title = 'Note',
      String content = 'Body',
      bool isArchived = false,
      bool isTrashed = false,
      DateTime? updatedAt,
    }) {
      final ts = updatedAt ?? DateTime.utc(2026, 1, 1, 10, 0);
      return driftRepo.createNote(
        NoteEntity(
          id: id,
          title: '$title $id',
          content: content,
          category: 'general',
          isArchived: isArchived,
          isTrashed: isTrashed,
          createdAt: ts,
          updatedAt: ts,
        ),
      );
    }

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.ensureInitialized();
      driftRepo = DriftNotesRepository(db);
      spyRepo = _SpyNotesRepository(db);
      fakeNow = DateTime.utc(2026, 12, 8, 12, 0, 0);
      saveCallCount = 0;
    });

    tearDown(() async {
      await db.close();
    });

    test('1. Opening a note records its ID under local_cache_notes_recent_ids',
        () async {
      await seedNote('n-1');
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      expect(controller.recentlyOpenedNotes, isEmpty);
      final recorded = await controller.recordNoteOpened('n-1');
      expect(recorded, isTrue);
      expect(controller.state.recentlyOpenedNoteIds, ['n-1']);
      expect(controller.recentlyOpenedNotes.map((n) => n.id), ['n-1']);
      expect(await readCache(), ['n-1']);
      expect(
        NotesController.recentOpenedIdsCacheKey,
        'local_cache_notes_recent_ids',
      );
    });

    test('2. Newest opened note appears first', () async {
      await seedNote('n-1');
      await seedNote('n-2');
      await seedNote('n-3');
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      await controller.recordNoteOpened('n-1');
      await controller.recordNoteOpened('n-2');
      await controller.recordNoteOpened('n-3');

      expect(
        controller.recentlyOpenedNotes.map((n) => n.id),
        ['n-3', 'n-2', 'n-1'],
      );
    });

    test('3. Reopening a note moves its ID to the front', () async {
      await seedNote('n-1');
      await seedNote('n-2');
      await seedNote('n-3');
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      await controller.recordNoteOpened('n-1');
      await controller.recordNoteOpened('n-2');
      await controller.recordNoteOpened('n-3');
      await controller.recordNoteOpened('n-1');

      expect(
        controller.recentlyOpenedNotes.map((n) => n.id),
        ['n-1', 'n-3', 'n-2'],
      );
    });

    test('4. Duplicate IDs are eliminated on record and load', () async {
      await seedNote('n-1');
      await seedNote('n-2');
      await db.writeAppSetting(
        NotesController.recentOpenedIdsCacheKey,
        jsonEncode(['n-1', 'n-2', 'n-1', 'n-2', '  n-1  ']),
      );
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      expect(controller.state.recentlyOpenedNoteIds, ['n-1', 'n-2']);
      expect(await readCache(), ['n-1', 'n-2']);

      await controller.recordNoteOpened('n-2');
      expect(controller.state.recentlyOpenedNoteIds, ['n-2', 'n-1']);
    });

    test('5. History is capped at 20 unique note IDs', () async {
      for (var i = 1; i <= 25; i++) {
        await seedNote('n-$i');
      }
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      for (var i = 1; i <= 25; i++) {
        await controller.recordNoteOpened('n-$i');
      }

      expect(controller.state.recentlyOpenedNoteIds.length, 20);
      expect(controller.state.recentlyOpenedNoteIds.first, 'n-25');
      expect(controller.state.recentlyOpenedNoteIds.last, 'n-6');
      expect(
        controller.state.recentlyOpenedNoteIds.contains('n-1'),
        isFalse,
      );
    });

    test('6. Repeated opening of the same note within 60 seconds is throttled',
        () async {
      await seedNote('n-1');
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      expect(await controller.recordNoteOpened('n-1'), isTrue);
      expect(saveCallCount, 1);

      fakeNow = fakeNow.add(const Duration(seconds: 30));
      expect(await controller.recordNoteOpened('n-1'), isFalse);
      expect(saveCallCount, 1);

      fakeNow = fakeNow.add(const Duration(seconds: 29));
      expect(await controller.recordNoteOpened('n-1'), isFalse);
      expect(saveCallCount, 1);

      fakeNow = fakeNow.add(const Duration(seconds: 1));
      expect(await controller.recordNoteOpened('n-1'), isTrue);
      expect(saveCallCount, 2);
    });

    test('7. Opening a different note is not blocked by throttling', () async {
      await seedNote('n-1');
      await seedNote('n-2');
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      expect(await controller.recordNoteOpened('n-1'), isTrue);
      fakeNow = fakeNow.add(const Duration(seconds: 5));
      expect(await controller.recordNoteOpened('n-2'), isTrue);
      expect(saveCallCount, 2);
      expect(controller.state.recentlyOpenedNoteIds, ['n-2', 'n-1']);
    });

    test('8. History persists across controller recreation', () async {
      await seedNote('n-1');
      await seedNote('n-2');

      final first = buildController();
      await first.loadNotes();
      await first.recordNoteOpened('n-1');
      await first.recordNoteOpened('n-2');
      first.dispose();

      final second = buildController();
      addTearDown(second.dispose);
      await second.loadNotes();

      expect(
        second.recentlyOpenedNotes.map((n) => n.id),
        ['n-2', 'n-1'],
      );
    });

    test('9. Archived notes are excluded and removed on archive', () async {
      await seedNote('n-1');
      await seedNote('n-arch', isArchived: true);
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      expect(await controller.recordNoteOpened('n-arch'), isFalse);
      expect(await controller.recordNoteOpened('n-1'), isTrue);
      expect(controller.recentlyOpenedNotes.map((n) => n.id), ['n-1']);

      await controller.toggleArchive('n-1');
      expect(controller.recentlyOpenedNotes, isEmpty);
      expect(await readCache(), isEmpty);
    });

    test('10. Trashed notes are excluded and removed on soft delete', () async {
      await seedNote('n-1');
      await seedNote('n-trash', isTrashed: true);
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      expect(await controller.recordNoteOpened('n-trash'), isFalse);
      expect(await controller.recordNoteOpened('n-1'), isTrue);

      await controller.deleteNote('n-1');
      expect(controller.recentlyOpenedNotes, isEmpty);
      expect(await readCache(), isEmpty);
    });

    test('11. Deleted and unavailable note IDs are cleaned on load & delete',
        () async {
      await seedNote('n-keep');
      await seedNote('n-del');
      await db.writeAppSetting(
        NotesController.recentOpenedIdsCacheKey,
        jsonEncode(['n-missing', 'n-keep', 'n-del', 'n-gone']),
      );

      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      expect(controller.state.recentlyOpenedNoteIds, ['n-keep', 'n-del']);
      expect(await readCache(), ['n-keep', 'n-del']);

      await controller.permanentlyDeleteNote('n-del');
      expect(controller.state.recentlyOpenedNoteIds, ['n-keep']);
      expect(await readCache(), ['n-keep']);
    });

    test('12. Restored notes are not automatically re-added until reopened',
        () async {
      await seedNote('n-arch');
      await seedNote('n-trash');
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      await controller.recordNoteOpened('n-arch');
      await controller.recordNoteOpened('n-trash');

      await controller.toggleArchive('n-arch');
      await controller.toggleArchive('n-arch'); // Restore from archive.
      expect(
        controller.recentlyOpenedNotes.any((n) => n.id == 'n-arch'),
        isFalse,
      );

      await controller.deleteNote('n-trash');
      await controller.restoreFromTrash('n-trash');
      expect(
        controller.recentlyOpenedNotes.any((n) => n.id == 'n-trash'),
        isFalse,
      );

      // Genuine reopen adds it back immediately (even within 60s).
      expect(await controller.recordNoteOpened('n-arch'), isTrue);
      expect(controller.recentlyOpenedNotes.map((n) => n.id), ['n-arch']);
    });

    test('13. Recording history does not modify note updatedAt or recentNotes',
        () async {
      final older = DateTime.utc(2025, 1, 1, 8, 0);
      final newer = DateTime.utc(2026, 6, 1, 8, 0);
      await seedNote('n-old', updatedAt: older);
      await seedNote('n-new', updatedAt: newer);

      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      final before = await driftRepo.getNoteById('n-old');
      await controller.recordNoteOpened('n-old');
      final after = await driftRepo.getNoteById('n-old');

      expect(after!.updatedAt, before!.updatedAt);
      expect(controller.state.findById('n-old')!.updatedAt, before.updatedAt);

      // Existing recently updated helper stays sorted by updatedAt.
      final summary = NoteDomainHelpers.buildDashboardRecentNotesSummary(
        controller.state.notes,
      );
      expect(summary.recentNotes.first.id, 'n-new');
      expect(controller.recentlyOpenedNotes.first.id, 'n-old');
    });

    test('14. Recording history triggers zero repository updateNote mutations',
        () async {
      await seedNote('n-1', content: 'Untouched');
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();

      spyRepo.updateCallCount = 0;
      await controller.recordNoteOpened('n-1');
      expect(spyRepo.updateCallCount, 0);
    });

    test('15. local_cache_notes_recent_ids is excluded from backup & export',
        () async {
      expect(
        AppSettingsBackupPolicy.isExportableUserSetting(
          NotesController.recentOpenedIdsCacheKey,
        ),
        isFalse,
      );
      expect(
        AppSettingsBackupPolicy.isSecretOrDeviceKey(
          NotesController.recentOpenedIdsCacheKey,
        ),
        isTrue,
      );

      await seedNote('n-1');
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.loadNotes();
      await controller.recordNoteOpened('n-1');

      final coordinator = DatabasePersistenceCoordinator(db);
      final snapshot = await coordinator.exportSnapshot();
      final exportedSettings =
          (snapshot['appSettings'] as List).cast<Map<String, dynamic>>();
      expect(
        exportedSettings.any(
          (s) => s['key'] == NotesController.recentOpenedIdsCacheKey,
        ),
        isFalse,
      );

      final exchange = await coordinator.exportWebExchangeSnapshot();
      final exchangeSettings =
          (exchange['appSettings'] as List).cast<Map<String, dynamic>>();
      expect(
        exchangeSettings.any(
          (s) => s['key'] == NotesController.recentOpenedIdsCacheKey,
        ),
        isFalse,
      );
    });

    test('16. Storage read/write failures do not prevent loading or opening',
        () async {
      await seedNote('n-1');
      final controller = buildController(
        loadOverride: () async => throw Exception('Disk read failed'),
        saveOverride: (_) async => throw Exception('Disk write failed'),
      );
      addTearDown(controller.dispose);

      await controller.loadNotes();
      expect(controller.state.errorMessage, isNull);
      expect(controller.state.notes.map((n) => n.id), ['n-1']);

      final recorded = await controller.recordNoteOpened('n-1');
      expect(recorded, isTrue);
      expect(controller.state.errorMessage, isNull);
      expect(controller.recentlyOpenedNotes.map((n) => n.id), ['n-1']);
    });
  });
}
