import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/services/backup/daywell_backup_service.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3C.2 — Nested Folder Backup Export', () {
    late AppDatabase db;
    late DriftNotesRepository repo;
    late DatabasePersistenceCoordinator coordinator;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.ensureInitialized();
      repo = DriftNotesRepository(db);
      coordinator = DatabasePersistenceCoordinator(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('1. Exports all built-in and custom Notes folders with full metadata',
        () async {
      final created = await repo.createFolder(
        id: 'folder-work',
        name: 'Work',
        sortOrder: 10,
      );

      final snapshot = await coordinator.exportSnapshot();
      expect(snapshot['schemaVersion'], 5);
      expect(snapshot['snapshotFormatVersion'], 2);
      expect(snapshot['databaseSchemaVersion'], 17);

      final exportedFolders =
          (snapshot['noteFolders'] as List).cast<Map<String, dynamic>>();
      expect(exportedFolders.length, 5);

      final byId = <String, Map<String, dynamic>>{
        for (final f in exportedFolders) f['id'] as String: f,
      };
      for (final spec in BuiltInNoteFolderIds.definitions) {
        final sys = byId[spec.id];
        expect(sys, isNotNull);
        expect(sys!['name'], spec.name);
        expect(sys['parentId'], isNull);
        expect(sys['sortOrder'], spec.sortOrder);
        expect(sys['isSystem'], isTrue);
        expect(sys['createdAt'], isA<String>());
        expect(sys['updatedAt'], isA<String>());
      }

      final work = byId[created.id]!;
      expect(work['name'], 'Work');
      expect(work['parentId'], isNull);
      expect(work['sortOrder'], 10);
      expect(work['isSystem'], isFalse);
      expect(
        DateTime.parse(work['createdAt'] as String).toUtc(),
        created.createdAt,
      );
      expect(
        DateTime.parse(work['updatedAt'] as String).toUtc(),
        created.updatedAt,
      );
    });

    test('2. Exports multi-level nested folders preserving hierarchy in DFS',
        () async {
      final l1 = await repo.createFolder(id: 'f-l1', name: 'Company');
      final l2 = await repo.createFolder(
        id: 'f-l2',
        name: 'Engineering',
        parentId: l1.id,
      );
      final l3 = await repo.createFolder(
        id: 'f-l3',
        name: 'Mobile',
        parentId: l2.id,
      );
      final l4 = await repo.createFolder(
        id: 'f-l4',
        name: 'Specs',
        parentId: l3.id,
      );
      // Same leaf name under a different parent stays distinct.
      final siblingSpecs = await repo.createFolder(
        id: 'f-other-specs',
        name: 'Specs',
        parentId: l1.id,
      );

      final snapshot = await coordinator.exportSnapshot();
      final folders =
          (snapshot['noteFolders'] as List).cast<Map<String, dynamic>>();
      final ids = folders.map((f) => f['id'] as String).toList();
      final byId = <String, Map<String, dynamic>>{
        for (final f in folders) f['id'] as String: f,
      };

      expect(byId[l1.id]!['parentId'], isNull);
      expect(byId[l2.id]!['parentId'], l1.id);
      expect(byId[l3.id]!['parentId'], l2.id);
      expect(byId[l4.id]!['parentId'], l3.id);
      expect(byId[siblingSpecs.id]!['parentId'], l1.id);

      // Every parent appears before its descendants.
      expect(ids.indexOf(l1.id), lessThan(ids.indexOf(l2.id)));
      expect(ids.indexOf(l2.id), lessThan(ids.indexOf(l3.id)));
      expect(ids.indexOf(l3.id), lessThan(ids.indexOf(l4.id)));
      expect(ids.indexOf(l1.id), lessThan(ids.indexOf(siblingSpecs.id)));
    });

    test(
        '3-7. Exports note folderId, null folderId, legacy category, '
        'flags, relationships, and canonical AppFlowy content', () async {
      final root = await repo.createFolder(id: 'f-area', name: 'Research');
      final sub = await repo.createFolder(
        id: 'f-leaf',
        name: 'Field Notes',
        parentId: root.id,
      );

      final now = DateTime.utc(2026, 12, 8, 12, 0, 0);
      await db.into(db.goals).insert(
            GoalsCompanion.insert(
              id: 'goal-1',
              title: 'Ship v2',
              createdAt: now,
            ),
          );
      await db.into(db.projects).insert(
            ProjectsCompanion.insert(
              id: 'proj-1',
              title: 'Daywell Notes',
              goalId: const Value('goal-1'),
              createdAt: now,
              updatedAt: Value(now),
            ),
          );

      final canonicalJson = NoteDocumentCodec.fromPlainText(
        'Heading line\nBody with unicode: ሰላም',
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-active',
          title: 'Active Nested Note',
          content: canonicalJson,
          category: 'reflection',
          folderId: sub.id,
          projectId: 'proj-1',
          goalId: 'goal-1',
          linkedModule: 'tasks',
          linkedId: 'task-42',
          tags: const <String>['alpha', 'beta'],
          isPinned: true,
          isFavorite: true,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-archived',
          title: 'Archived Note',
          content: 'Archived body',
          category: 'learning',
          folderId: sub.id,
          isArchived: true,
          isFavorite: true,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-trashed',
          title: 'Trashed Note',
          content: 'Trashed body',
          category: 'reference',
          folderId: root.id,
          isTrashed: true,
          createdAt: now,
          updatedAt: now,
        ),
      );
      // Insert a note directly with explicit NULL folder_id.
      await db.into(db.notes).insert(
            NotesCompanion.insert(
              id: 'note-unassigned',
              title: 'Unassigned Note',
              content: NoteDocumentCodec.fromPlainText('No folder'),
              category: const Value('general'),
              folderId: const Value(null),
              createdAt: now,
              updatedAt: now,
            ),
          );

      final snapshot = await coordinator.exportSnapshot();
      final notes = (snapshot['notes'] as List).cast<Map<String, dynamic>>();
      final byId = <String, Map<String, dynamic>>{
        for (final n in notes) n['id'] as String: n,
      };

      final active = byId['note-active']!;
      expect(active['folderId'], sub.id);
      // Legacy category preserved verbatim (NOT replaced with "Field Notes").
      expect(active['category'], 'reflection');
      expect(active['title'], 'Active Nested Note');
      expect(active['content'], canonicalJson);
      expect(active['projectId'], 'proj-1');
      expect(active['goalId'], 'goal-1');
      expect(active['linkedModule'], 'tasks');
      expect(active['linkedId'], 'task-42');
      expect(active['tags'], const <String>['alpha', 'beta']);
      expect(active['isPinned'], isTrue);
      expect(active['isFavorite'], isTrue);
      expect(active['isArchived'], isFalse);
      expect(active['isTrashed'], isFalse);
      expect(active['createdAt'], isA<String>());
      expect(active['updatedAt'], isA<String>());

      final archived = byId['note-archived']!;
      expect(archived['folderId'], sub.id);
      expect(archived['category'], 'learning');
      expect(archived['isArchived'], isTrue);
      expect(archived['isFavorite'], isTrue);

      final trashed = byId['note-trashed']!;
      expect(trashed['folderId'], root.id);
      expect(trashed['category'], 'reference');
      expect(trashed['isTrashed'], isTrue);

      final unassigned = byId['note-unassigned']!;
      expect(unassigned.containsKey('folderId'), isTrue);
      expect(unassigned['folderId'], isNull);
      expect(unassigned['category'], 'general');

      // Web exchange export also retains noteFolders and folderId.
      final webSnap = await coordinator.exportWebExchangeSnapshot();
      expect((webSnap['noteFolders'] as List).length, 6);
      final webActive = (webSnap['notes'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((n) => n['id'] == 'note-active');
      expect(webActive['folderId'], sub.id);
      expect(webActive['category'], 'reflection');
    });

    test('8. Exports noteFolders in deterministic order regardless of inserts',
        () async {
      final dbA = AppDatabase.forTesting(NativeDatabase.memory());
      final dbB = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(dbA.close);
      addTearDown(dbB.close);
      await dbA.ensureInitialized();
      await dbB.ensureInitialized();

      final repoA = DriftNotesRepository(dbA);
      final repoB = DriftNotesRepository(dbB);

      // Insert order A.
      await repoA.createFolder(id: 'f-z', name: 'Zebra', sortOrder: 2);
      await repoA.createFolder(id: 'f-a', name: 'Alpha', sortOrder: 1);
      await repoA.createFolder(
        id: 'f-a2',
        name: 'Second',
        parentId: 'f-a',
        sortOrder: 1,
      );
      await repoA.createFolder(
        id: 'f-a1',
        name: 'First',
        parentId: 'f-a',
        sortOrder: 0,
      );

      // Reversed insert order B.
      await repoB.createFolder(id: 'f-a', name: 'Alpha', sortOrder: 1);
      await repoB.createFolder(
        id: 'f-a1',
        name: 'First',
        parentId: 'f-a',
        sortOrder: 0,
      );
      await repoB.createFolder(
        id: 'f-a2',
        name: 'Second',
        parentId: 'f-a',
        sortOrder: 1,
      );
      await repoB.createFolder(id: 'f-z', name: 'Zebra', sortOrder: 2);

      final snapA = await DatabasePersistenceCoordinator(dbA).exportSnapshot();
      final snapB = await DatabasePersistenceCoordinator(dbB).exportSnapshot();

      final orderA = (snapA['noteFolders'] as List)
          .cast<Map<String, dynamic>>()
          .map((f) => f['id'] as String)
          .toList();
      final orderB = (snapB['noteFolders'] as List)
          .cast<Map<String, dynamic>>()
          .map((f) => f['id'] as String)
          .toList();

      expect(orderA, orderB);
      expect(
        orderA.where((id) => id.startsWith('f-')).toList(),
        <String>['f-a', 'f-a1', 'f-a2', 'f-z'],
      );
    });

    test(
        '9. Rejects dangling folder refs, duplicate IDs, cycles, '
        'and inconsistent system folders', () async {
      final ts = DateTime.utc(2026, 12, 8);
      const validate =
          DatabasePersistenceCoordinator.validateAndOrderNoteFoldersForExport;

      // Duplicate folder ID.
      expect(
        () => validate(
          folders: [
            (
              id: 'dup',
              name: 'One',
              parentId: null,
              sortOrder: 0,
              isSystem: false,
              createdAt: ts,
              updatedAt: ts,
            ),
            (
              id: 'dup',
              name: 'Two',
              parentId: null,
              sortOrder: 1,
              isSystem: false,
              createdAt: ts,
              updatedAt: ts,
            ),
          ],
          notes: const [],
        ),
        throwsA(
          isA<BackupValidationException>().having(
            (e) => e.kind,
            'kind',
            BackupFailureKind.invalidPayload,
          ),
        ),
      );

      // Unknown system folder ID.
      expect(
        () => validate(
          folders: [
            (
              id: 'folder-fake-sys',
              name: 'Fake',
              parentId: null,
              sortOrder: 0,
              isSystem: true,
              createdAt: ts,
              updatedAt: ts,
            ),
          ],
          notes: const [],
        ),
        throwsA(isA<BackupValidationException>()),
      );

      // Built-in system folder with isSystem == false.
      expect(
        () => validate(
          folders: [
            (
              id: BuiltInNoteFolderIds.general,
              name: 'General',
              parentId: null,
              sortOrder: 0,
              isSystem: false,
              createdAt: ts,
              updatedAt: ts,
            ),
          ],
          notes: const [],
        ),
        throwsA(isA<BackupValidationException>()),
      );

      // DB-level corrupt cases bypassing SQLite FK constraints.
      await db.customStatement('PRAGMA foreign_keys = OFF;');

      // Dangling note.folderId.
      await db.customStatement(
        "INSERT INTO notes (id, title, content, category, folder_id, tags_json, "
        "is_pinned, is_favorite, is_archived, is_trashed, created_at, updated_at) "
        "VALUES ('n-bad', 'Bad', '{}', 'general', 'missing-folder', '[]', "
        "0, 0, 0, 0, 1796731200, 1796731200);",
      );
      await expectLater(
        coordinator.exportSnapshot(),
        throwsA(
          isA<BackupValidationException>().having(
            (e) => e.kind,
            'kind',
            BackupFailureKind.invalidPayload,
          ),
        ),
      );
      await db.customStatement("DELETE FROM notes WHERE id = 'n-bad';");

      // Dangling folder.parentId.
      await db.customStatement(
        "INSERT INTO notes_folders (id, name, parent_id, sort_order, is_system, "
        "created_at, updated_at) "
        "VALUES ('f-orphan', 'Orphan', 'missing-parent', 0, 0, 1796731200, 1796731200);",
      );
      await expectLater(
        coordinator.exportSnapshot(),
        throwsA(isA<BackupValidationException>()),
      );
      await db.customStatement(
        "DELETE FROM notes_folders WHERE id = 'f-orphan';",
      );

      // 3-node cycle: c1 -> c2 -> c3 -> c1.
      await db.customStatement(
        "INSERT INTO notes_folders (id, name, parent_id, sort_order, is_system, "
        "created_at, updated_at) VALUES "
        "('c1', 'C1', 'c3', 0, 0, 1796731200, 1796731200), "
        "('c2', 'C2', 'c1', 0, 0, 1796731200, 1796731200), "
        "('c3', 'C3', 'c2', 0, 0, 1796731200, 1796731200);",
      );
      await expectLater(
        coordinator.exportSnapshot(),
        throwsA(
          isA<BackupValidationException>().having(
            (e) => e.message,
            'message',
            contains('Cycle'),
          ),
        ),
      );
      await db.customStatement(
        "DELETE FROM notes_folders WHERE id IN ('c1', 'c2', 'c3');",
      );

      // Self-parent cycle.
      await db.customStatement(
        "INSERT INTO notes_folders (id, name, parent_id, sort_order, is_system, "
        "created_at, updated_at) VALUES "
        "('self-f', 'Self', 'self-f', 0, 0, 1796731200, 1796731200);",
      );
      await expectLater(
        coordinator.exportSnapshot(),
        throwsA(isA<BackupValidationException>()),
      );
    });

    test(
        '10. Preserves older-snapshot compatibility and Finance-only isolation',
        () async {
      final exported = await coordinator.exportSnapshot();
      final interp =
          DatabasePersistenceCoordinator.validateAndInterpretCanonicalSnapshot(
        exported,
      );
      expect(interp.schemaVersion, 5);
      expect(interp.snapshotFormatVersion, 2);
      expect(interp.databaseSchemaVersion, 17);

      // Legacy snapshot omitting noteFolders and note.folderId remains valid.
      final legacy = <String, dynamic>{
        'schemaVersion': 5,
        'snapshotFormatVersion': 2,
        'databaseSchemaVersion': 16,
        'notes': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'legacy-note-1',
            'title': 'Legacy Note',
            'content': 'Plain text',
            'category': 'general',
          },
        ],
      };
      expect(
        () => DatabasePersistenceCoordinator
            .validateAndInterpretCanonicalSnapshot(legacy),
        returnsNormally,
      );

      // Non-list noteFolders is rejected fail-closed.
      final malformed = Map<String, dynamic>.from(legacy)
        ..['noteFolders'] = 'not-a-list';
      expect(
        () => DatabasePersistenceCoordinator
            .validateAndInterpretCanonicalSnapshot(malformed),
        throwsA(
          isA<BackupValidationException>().having(
            (e) => e.kind,
            'kind',
            BackupFailureKind.invalidPayload,
          ),
        ),
      );

      // Finance-only snapshot excludes noteFolders.
      final financeOnly = await coordinator.exportFinanceOnlySnapshot();
      expect(financeOnly.containsKey('noteFolders'), isFalse);
    });

    test(
        '11. Preserves nested folders and notes across unencrypted .daywell export/restore',
        () async {
      final folder = await repo.createFolder(id: 'f-enc', name: 'Private');
      await repo.createNote(
        NoteEntity(
          id: 'n-enc',
          title: 'Private Note',
          content: 'Nested folder content',
          category: 'reflection',
          folderId: folder.id,
        ),
      );

      final snapshot = await coordinator.exportSnapshot();
      final rawJson = jsonEncode(snapshot);
      final service = DaywellBackupService();

      final archiveJson = await service.createBackupPayload(
        rawDatabaseJson: rawJson,
        schemaVersion: snapshot['schemaVersion'] as int,
      );

      final envelope = DaywellBackupService.validateAndParseEnvelope(
        archiveJson,
      );
      expect(envelope.format, DaywellBackupService.supportedFormat);
      expect(
        envelope.formatVersion,
        DaywellBackupService.supportedFormatVersion,
      );
      expect(envelope.schemaVersion, 5);
      expect(envelope.checksumSha256, hasLength(64));

      // Tampering checksum triggers integrityFailure
      final tamperedMap = jsonDecode(archiveJson) as Map<String, dynamic>;
      (tamperedMap['header'] as Map<String, dynamic>)['checksum_sha256'] =
          '0' * 64;
      await expectLater(
        service.restoreBackupPayload(
          backupEnvelopeJson: jsonEncode(tamperedMap),
        ),
        throwsA(
          isA<BackupValidationException>().having(
            (e) => e.kind,
            'kind',
            BackupFailureKind.integrityFailure,
          ),
        ),
      );

      final restoredJson = await service.restoreBackupPayload(
        backupEnvelopeJson: archiveJson,
      );
      final decoded = jsonDecode(restoredJson) as Map<String, dynamic>;
      final decodedFolders =
          (decoded['noteFolders'] as List).cast<Map<String, dynamic>>();
      expect(decodedFolders.any((f) => f['id'] == 'f-enc'), isTrue);

      final decodedNotes =
          (decoded['notes'] as List).cast<Map<String, dynamic>>();
      final note = decodedNotes.firstWhere((n) => n['id'] == 'n-enc');
      expect(note['folderId'], 'f-enc');
      expect(note['category'], 'reflection');
    });
  });
}
