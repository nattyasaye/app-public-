import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/services/backup/encryption_backup_service.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3C.3 — Nested Folder Backup Restoration', () {
    late AppDatabase sourceDb;
    late DriftNotesRepository sourceRepo;
    late DatabasePersistenceCoordinator sourceCoordinator;

    late AppDatabase targetDb;
    late DriftNotesRepository targetRepo;
    late DatabasePersistenceCoordinator targetCoordinator;

    setUp(() async {
      sourceDb = AppDatabase.forTesting(NativeDatabase.memory());
      await sourceDb.ensureInitialized();
      sourceRepo = DriftNotesRepository(sourceDb);
      sourceCoordinator = DatabasePersistenceCoordinator(sourceDb);

      targetDb = AppDatabase.forTesting(NativeDatabase.memory());
      await targetDb.ensureInitialized();
      targetRepo = DriftNotesRepository(targetDb);
      targetCoordinator = DatabasePersistenceCoordinator(targetDb);
    });

    tearDown(() async {
      await sourceDb.close();
      await targetDb.close();
    });

    Map<String, dynamic> builtInFoldersJson({
      String ts = '2026-01-15T08:00:00.000Z',
    }) {
      return <String, dynamic>{
        'schemaVersion': 5,
        'snapshotFormatVersion': 2,
        'databaseSchemaVersion': 17,
        'noteFolders': <Map<String, dynamic>>[
          for (final spec in BuiltInNoteFolderIds.definitions)
            <String, dynamic>{
              'id': spec.id,
              'name': spec.name,
              'parentId': null,
              'sortOrder': spec.sortOrder,
              'isSystem': true,
              'createdAt': ts,
              'updatedAt': ts,
            },
        ],
        'notes': <Map<String, dynamic>>[],
      };
    }

    test('1. Restores a flat folder hierarchy with protected built-ins',
        () async {
      await sourceRepo.createFolder(
        id: 'f-work',
        name: 'Work',
        sortOrder: 4,
      );
      await sourceRepo.createFolder(
        id: 'f-home',
        name: 'Home',
        sortOrder: 5,
      );

      final snapshot = await sourceCoordinator.exportSnapshot();
      final report = await targetCoordinator.importSnapshotDetailed(snapshot);
      expect(report.restoredRecordCounts['noteFolders'], 6);

      final restored = await targetRepo.getFolders();
      expect(restored.length, 6);
      final byId = {for (final f in restored) f.id: f};
      for (final spec in BuiltInNoteFolderIds.definitions) {
        expect(byId[spec.id], isNotNull);
        expect(byId[spec.id]!.isSystem, isTrue);
        expect(byId[spec.id]!.name, spec.name);
        expect(byId[spec.id]!.parentId, isNull);
      }
      expect(byId['f-work']!.name, 'Work');
      expect(byId['f-work']!.parentId, isNull);
      expect(byId['f-home']!.name, 'Home');
      expect(byId['f-home']!.parentId, isNull);
    });

    test(
        '2. Restores multi-level nested folders even when backup lists '
        'children before parents', () async {
      final root = await sourceRepo.createFolder(id: 'f-l0', name: 'Root');
      final l1 = await sourceRepo.createFolder(
        id: 'f-l1',
        name: 'Department',
        parentId: root.id,
      );
      final l2 = await sourceRepo.createFolder(
        id: 'f-l2',
        name: 'Team',
        parentId: l1.id,
      );
      await sourceRepo.createFolder(
        id: 'f-l3',
        name: 'Sprint',
        parentId: l2.id,
      );
      // Duplicate leaf name under a different parent must be allowed.
      final other = await sourceRepo.createFolder(id: 'f-alt', name: 'Alt');
      await sourceRepo.createFolder(
        id: 'f-alt-sprint',
        name: 'Sprint',
        parentId: other.id,
      );

      final snapshot = await sourceCoordinator.exportSnapshot();
      // Reverse folder list so leaves appear before ancestors.
      final reversed =
          (snapshot['noteFolders'] as List).reversed.toList(growable: false);
      snapshot['noteFolders'] = reversed;

      await targetCoordinator.importSnapshot(snapshot);
      final restored = await targetRepo.getFolders();
      final byId = {for (final f in restored) f.id: f};

      expect(byId['f-l0']!.parentId, isNull);
      expect(byId['f-l1']!.parentId, 'f-l0');
      expect(byId['f-l2']!.parentId, 'f-l1');
      expect(byId['f-l3']!.parentId, 'f-l2');
      expect(byId['f-l3']!.name, 'Sprint');
      expect(byId['f-alt-sprint']!.parentId, 'f-alt');
      expect(byId['f-alt-sprint']!.name, 'Sprint');
    });

    test('3. Restores exact folder IDs and full metadata', () async {
      final created = DateTime.utc(2025, 3, 10, 9, 30, 15);
      final updated = DateTime.utc(2025, 9, 22, 14, 45, 5);
      final snap = builtInFoldersJson();
      (snap['noteFolders'] as List).add(<String, dynamic>{
        'id': 'folder-stable-uuid-999',
        'name': 'Ethiopian History',
        'parentId': BuiltInNoteFolderIds.learning,
        'sortOrder': 42,
        'isSystem': false,
        'createdAt': created.toIso8601String(),
        'updatedAt': updated.toIso8601String(),
      });

      await targetCoordinator.importSnapshot(snap);
      final folder = await targetRepo.getFolderById('folder-stable-uuid-999');
      expect(folder, isNotNull);
      expect(folder!.id, 'folder-stable-uuid-999');
      expect(folder.name, 'Ethiopian History');
      expect(folder.parentId, BuiltInNoteFolderIds.learning);
      expect(folder.sortOrder, 42);
      expect(folder.isSystem, isFalse);
      expect(folder.createdAt, created);
      expect(folder.updatedAt, updated);
    });

    test('4. Restores notes assigned to nested folders', () async {
      final parent = await sourceRepo.createFolder(id: 'f-p', name: 'Projects');
      final child = await sourceRepo.createFolder(
        id: 'f-c',
        name: 'Mobile',
        parentId: parent.id,
      );
      await sourceRepo.createNote(
        NoteEntity(
          id: 'n-nested',
          title: 'Release Checklist',
          content: 'Verify build artifacts',
          category: 'general',
          folderId: child.id,
        ),
      );

      final snapshot = await sourceCoordinator.exportSnapshot();
      await targetCoordinator.importSnapshot(snapshot);

      final note = await targetRepo.getNoteById('n-nested');
      expect(note, isNotNull);
      expect(note!.folderId, 'f-c');

      final direct = await targetRepo.getNotesInFolder('f-c');
      expect(direct.map((n) => n.id), ['n-nested']);
      final subtree = await targetRepo.getNotesInFolder(
        'f-p',
        includeSubfolders: true,
      );
      expect(subtree.map((n) => n.id), ['n-nested']);
    });

    test('5. Preserves explicitly null folderId assignments', () async {
      final ts = DateTime.utc(2026, 2, 1, 10, 0);
      await sourceDb.into(sourceDb.notes).insert(
            NotesCompanion.insert(
              id: 'n-unassigned',
              title: 'Loose Thought',
              content: NoteDocumentCodec.fromPlainText('No folder assigned'),
              category: const Value('reference'),
              folderId: const Value(null),
              createdAt: ts,
              updatedAt: ts,
            ),
          );

      final snapshot = await sourceCoordinator.exportSnapshot();
      await targetCoordinator.importSnapshot(snapshot);

      final note = await targetRepo.getNoteById('n-unassigned');
      expect(note, isNotNull);
      expect(note!.folderId, isNull);
      expect(note.category, 'reference');
    });

    test('6. Preserves legacy categories independently of folder names',
        () async {
      final folder = await sourceRepo.createFolder(
        id: 'f-q4',
        name: 'Q4 Specs',
      );
      await sourceRepo.createNote(
        NoteEntity(
          id: 'n-cat',
          title: 'Architecture Note',
          content: 'Keep legacy category intact',
          category: 'Legacy Journal',
          folderId: folder.id,
        ),
      );

      final snapshot = await sourceCoordinator.exportSnapshot();
      await targetCoordinator.importSnapshot(snapshot);

      final note = await targetRepo.getNoteById('n-cat');
      expect(note, isNotNull);
      expect(note!.folderId, 'f-q4');
      expect(note.category, 'legacy journal');
    });

    test('7. Restores active, archived, and trashed notes with folderIds',
        () async {
      final folder = await sourceRepo.createFolder(
        id: 'f-states',
        name: 'States',
      );
      await sourceRepo.createNote(
        NoteEntity(
          id: 'n-active',
          title: 'Active',
          content: 'A',
          category: 'general',
          folderId: folder.id,
          isPinned: true,
          isFavorite: true,
        ),
      );
      await sourceRepo.createNote(
        NoteEntity(
          id: 'n-archived',
          title: 'Archived',
          content: 'B',
          category: 'general',
          folderId: folder.id,
          isArchived: true,
        ),
      );
      await sourceRepo.createNote(
        NoteEntity(
          id: 'n-trashed',
          title: 'Trashed',
          content: 'C',
          category: 'general',
          folderId: folder.id,
          isTrashed: true,
        ),
      );

      final snapshot = await sourceCoordinator.exportSnapshot();
      await targetCoordinator.importSnapshot(snapshot);

      final active = await targetRepo.getNoteById('n-active');
      final archived = await targetRepo.getNoteById('n-archived');
      final trashed = await targetRepo.getNoteById('n-trashed');

      expect(active!.folderId, 'f-states');
      expect(active.isPinned, isTrue);
      expect(active.isFavorite, isTrue);
      expect(archived!.folderId, 'f-states');
      expect(archived.isArchived, isTrue);
      expect(trashed!.folderId, 'f-states');
      expect(trashed.isTrashed, isTrue);
    });

    test('8. Preserves canonical AppFlowy JSON and cross-module relationships',
        () async {
      final ts = DateTime.utc(2026, 4, 1, 10, 0);
      await sourceDb.into(sourceDb.goals).insert(
            GoalsCompanion.insert(
              id: 'g-1',
              title: 'Ship v2',
              createdAt: ts,
            ),
          );
      await sourceDb.into(sourceDb.projects).insert(
            ProjectsCompanion.insert(
              id: 'p-1',
              title: 'Daywell Notes',
              goalId: const Value('g-1'),
              createdAt: ts,
              updatedAt: Value(ts),
            ),
          );
      await sourceDb.into(sourceDb.tasks).insert(
            TasksCompanion.insert(
              id: 't-1',
              title: 'Write restore tests',
              projectId: const Value('p-1'),
              createdAt: ts,
              updatedAt: ts,
            ),
          );

      final folder = await sourceRepo.createFolder(id: 'f-rel', name: 'Linked');
      final canonicalDoc = NoteDocumentCodec.fromPlainText(
        'Line one\nLine two — ሰላም',
      );
      await sourceRepo.createNote(
        NoteEntity(
          id: 'n-rel',
          title: 'Linked Note',
          content: canonicalDoc,
          category: 'reference',
          folderId: folder.id,
          projectId: 'p-1',
          goalId: 'g-1',
          linkedModule: 'tasks',
          linkedId: 't-1',
          tags: const ['backup', 'stage-3c3'],
          createdAt: ts,
          updatedAt: ts,
        ),
      );

      final snapshot = await sourceCoordinator.exportSnapshot();
      await targetCoordinator.importSnapshot(snapshot);

      final restored = await targetRepo.getNoteById('n-rel');
      expect(restored, isNotNull);
      expect(restored!.content, canonicalDoc);
      expect(restored.folderId, 'f-rel');
      expect(restored.projectId, 'p-1');
      expect(restored.goalId, 'g-1');
      expect(restored.linkedModule, 'tasks');
      expect(restored.linkedId, 't-1');
      expect(restored.tags, ['backup', 'stage-3c3']);
    });

    test('9. Restores older backups without noteFolders key or with null',
        () async {
      final legacySnapshot = <String, dynamic>{
        'schemaVersion': 5,
        'snapshotFormatVersion': 2,
        'databaseSchemaVersion': 16,
        'notes': [
          <String, dynamic>{
            'id': 'n-leg-1',
            'title': 'Old General',
            'content': 'Body 1',
            'category': 'general',
            'createdAt': '2025-01-01T00:00:00.000Z',
            'updatedAt': '2025-01-01T00:00:00.000Z',
          },
          <String, dynamic>{
            'id': 'n-leg-2',
            'title': 'Old Reference',
            'content': 'Body 2',
            'category': 'Reference',
            'createdAt': '2025-01-01T00:00:00.000Z',
            'updatedAt': '2025-01-01T00:00:00.000Z',
          },
        ],
      };

      await targetCoordinator.importSnapshot(legacySnapshot);
      expect(
        (await targetRepo.getNoteById('n-leg-1'))!.folderId,
        BuiltInNoteFolderIds.general,
      );
      expect(
        (await targetRepo.getNoteById('n-leg-2'))!.folderId,
        BuiltInNoteFolderIds.reference,
      );

      // Explicit null noteFolders is also accepted as legacy.
      legacySnapshot['noteFolders'] = null;
      await targetCoordinator.importSnapshot(legacySnapshot);
      final folders = await targetRepo.getFolders();
      expect(folders.length, 4);
    });

    test(
        '10. Reconstructs legacy custom folders deterministically across '
        'active, archived, trashed notes and malformed settings', () async {
      final legacySnapshot = <String, dynamic>{
        'schemaVersion': 5,
        'snapshotFormatVersion': 2,
        'databaseSchemaVersion': 15,
        'appSettings': [
          <String, dynamic>{
            'key': 'notes_custom_folders',
            'value': jsonEncode(['Finance Docs', 'Empty Custom', 42, '']),
          },
        ],
        'notes': [
          <String, dynamic>{
            'id': 'n-a',
            'title': 'Active Custom',
            'content': 'A',
            'category': 'Finance Docs',
          },
          <String, dynamic>{
            'id': 'n-b',
            'title': 'Archived Custom',
            'content': 'B',
            'category': 'Travel',
            'isArchived': true,
          },
          <String, dynamic>{
            'id': 'n-c',
            'title': 'Trashed Custom',
            'content': 'C',
            'category': 'Archive Bin',
            'isTrashed': true,
          },
        ],
      };

      await targetCoordinator.importSnapshot(legacySnapshot);
      final firstIds =
          (await targetRepo.getFolders()).map((f) => f.id).toList();

      final financeId =
          BuiltInNoteFolderIds.legacyFolderIdForName('Finance Docs');
      final emptyId =
          BuiltInNoteFolderIds.legacyFolderIdForName('Empty Custom');
      final travelId = BuiltInNoteFolderIds.legacyFolderIdForName('Travel');
      final binId = BuiltInNoteFolderIds.legacyFolderIdForName('Archive Bin');

      expect(firstIds, containsAll([financeId, emptyId, travelId, binId]));
      expect((await targetRepo.getNoteById('n-a'))!.folderId, financeId);
      expect((await targetRepo.getNoteById('n-b'))!.folderId, travelId);
      expect((await targetRepo.getNoteById('n-c'))!.folderId, binId);

      // Re-importing produces the exact same deterministic IDs.
      await targetCoordinator.importSnapshot(legacySnapshot);
      final secondIds =
          (await targetRepo.getFolders()).map((f) => f.id).toList();
      expect(secondIds, firstIds);

      // Malformed notes_custom_folders JSON must not fail restore.
      legacySnapshot['appSettings'] = [
        <String, dynamic>{
          'key': 'notes_custom_folders',
          'value': '{not-valid-json',
        },
      ];
      await targetCoordinator.importSnapshot(legacySnapshot);
      expect((await targetRepo.getNoteById('n-a'))!.folderId, financeId);
      expect((await targetRepo.getNoteById('n-b'))!.folderId, travelId);
      expect((await targetRepo.getNoteById('n-c'))!.folderId, binId);
    });

    test('11. Handles missing vs explicit null folderId fields correctly',
        () async {
      // Legacy backup with explicit null folderId resolves from category.
      final legacy = <String, dynamic>{
        'schemaVersion': 5,
        'notes': [
          <String, dynamic>{
            'id': 'n-leg-null',
            'title': 'Legacy Null',
            'content': 'X',
            'category': 'learning',
            'folderId': null,
          },
        ],
      };
      await targetCoordinator.importSnapshot(legacy);
      expect(
        (await targetRepo.getNoteById('n-leg-null'))!.folderId,
        BuiltInNoteFolderIds.learning,
      );

      // Modern backup with explicit noteFolders:
      // - explicit null stays null
      // - omitted folderId resolves to matching built-in folder if present
      final modern = builtInFoldersJson();
      modern['notes'] = [
        <String, dynamic>{
          'id': 'n-mod-null',
          'title': 'Explicit Null',
          'content': 'Y',
          'category': 'learning',
          'folderId': null,
        },
        <String, dynamic>{
          'id': 'n-mod-omitted',
          'title': 'Omitted Key',
          'content': 'Z',
          'category': 'reflection',
        },
      ];
      await targetCoordinator.importSnapshot(modern);
      expect((await targetRepo.getNoteById('n-mod-null'))!.folderId, isNull);
      expect(
        (await targetRepo.getNoteById('n-mod-omitted'))!.folderId,
        BuiltInNoteFolderIds.reflection,
      );
    });

    test('12. Rejects dangling parent references and dangling note folderIds',
        () async {
      final badParent = builtInFoldersJson();
      (badParent['noteFolders'] as List).add(<String, dynamic>{
        'id': 'f-orphan',
        'name': 'Orphan',
        'parentId': 'f-does-not-exist',
        'sortOrder': 4,
        'isSystem': false,
      });
      await expectLater(
        targetCoordinator.importSnapshot(badParent),
        throwsA(
          isA<BackupValidationException>().having(
            (e) => e.kind,
            'kind',
            BackupFailureKind.invalidPayload,
          ),
        ),
      );

      final badNoteRef = builtInFoldersJson();
      badNoteRef['notes'] = [
        <String, dynamic>{
          'id': 'n-bad',
          'title': 'Bad Ref',
          'content': 'Body',
          'category': 'general',
          'folderId': 'f-missing',
        },
      ];
      await expectLater(
        targetCoordinator.importSnapshot(badNoteRef),
        throwsA(isA<BackupValidationException>()),
      );

      final blankNoteRef = builtInFoldersJson();
      blankNoteRef['notes'] = [
        <String, dynamic>{
          'id': 'n-blank',
          'title': 'Blank Ref',
          'content': 'Body',
          'category': 'general',
          'folderId': '   ',
        },
      ];
      await expectLater(
        targetCoordinator.importSnapshot(blankNoteRef),
        throwsA(isA<BackupValidationException>()),
      );
    });

    test(
        '13. Rejects duplicate IDs, duplicate sibling names, self-parenting, '
        'and multi-node cycles', () async {
      // Duplicate ID
      final dupId = builtInFoldersJson();
      (dupId['noteFolders'] as List).addAll(<Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'f-dup',
          'name': 'One',
          'parentId': null,
          'sortOrder': 4,
          'isSystem': false,
        },
        <String, dynamic>{
          'id': 'f-dup',
          'name': 'Two',
          'parentId': null,
          'sortOrder': 5,
          'isSystem': false,
        },
      ]);
      await expectLater(
        targetCoordinator.importSnapshot(dupId),
        throwsA(isA<BackupValidationException>()),
      );

      // Duplicate sibling name (case-insensitive under same parent)
      final dupSibling = builtInFoldersJson();
      (dupSibling['noteFolders'] as List).addAll(<Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'f-s1',
          'name': 'Work',
          'parentId': null,
          'sortOrder': 4,
          'isSystem': false,
        },
        <String, dynamic>{
          'id': 'f-s2',
          'name': 'work',
          'parentId': null,
          'sortOrder': 5,
          'isSystem': false,
        },
      ]);
      await expectLater(
        targetCoordinator.importSnapshot(dupSibling),
        throwsA(isA<BackupValidationException>()),
      );

      // Self-parenting
      final selfLoop = builtInFoldersJson();
      (selfLoop['noteFolders'] as List).add(<String, dynamic>{
        'id': 'f-self',
        'name': 'Self',
        'parentId': 'f-self',
        'sortOrder': 4,
        'isSystem': false,
      });
      await expectLater(
        targetCoordinator.importSnapshot(selfLoop),
        throwsA(isA<BackupValidationException>()),
      );

      // 3-node cycle
      final cycle = builtInFoldersJson();
      (cycle['noteFolders'] as List).addAll(<Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'f-c1',
          'name': 'C1',
          'parentId': 'f-c3',
          'sortOrder': 4,
          'isSystem': false,
        },
        <String, dynamic>{
          'id': 'f-c2',
          'name': 'C2',
          'parentId': 'f-c1',
          'sortOrder': 5,
          'isSystem': false,
        },
        <String, dynamic>{
          'id': 'f-c3',
          'name': 'C3',
          'parentId': 'f-c2',
          'sortOrder': 6,
          'isSystem': false,
        },
      ]);
      await expectLater(
        targetCoordinator.importSnapshot(cycle),
        throwsA(isA<BackupValidationException>()),
      );
    });

    test('14. Rejects invalid built-in system-folder definitions', () async {
      // Built-in marked non-system
      final notSystem = builtInFoldersJson();
      ((notSystem['noteFolders'] as List).first
          as Map<String, dynamic>)['isSystem'] = false;
      await expectLater(
        targetCoordinator.importSnapshot(notSystem),
        throwsA(isA<BackupValidationException>()),
      );

      // Built-in renamed
      final renamed = builtInFoldersJson();
      ((renamed['noteFolders'] as List).first as Map<String, dynamic>)['name'] =
          'Renamed';
      await expectLater(
        targetCoordinator.importSnapshot(renamed),
        throwsA(isA<BackupValidationException>()),
      );

      // Built-in nested under another folder
      final nestedSys = builtInFoldersJson();
      (nestedSys['noteFolders'] as List).add(<String, dynamic>{
        'id': 'f-host',
        'name': 'Host',
        'parentId': null,
        'sortOrder': 4,
        'isSystem': false,
      });
      ((nestedSys['noteFolders'] as List).first
          as Map<String, dynamic>)['parentId'] = 'f-host';
      await expectLater(
        targetCoordinator.importSnapshot(nestedSys),
        throwsA(isA<BackupValidationException>()),
      );

      // Unknown ID claiming isSystem == true
      final fakeSys = builtInFoldersJson();
      (fakeSys['noteFolders'] as List).add(<String, dynamic>{
        'id': 'folder-fake',
        'name': 'Fake',
        'parentId': null,
        'sortOrder': 4,
        'isSystem': true,
      });
      await expectLater(
        targetCoordinator.importSnapshot(fakeSys),
        throwsA(isA<BackupValidationException>()),
      );
    });

    test('15. Rolls back transaction completely on invalid folder data',
        () async {
      final keepFolder = await targetRepo.createFolder(
        id: 'f-keep',
        name: 'Keep Me',
      );
      await targetRepo.createNote(
        NoteEntity(
          id: 'n-keep',
          title: 'Pre-existing Note',
          content: 'Must survive failed restore',
          category: 'general',
          folderId: keepFolder.id,
        ),
      );

      // Case A: Phase A validation rejection preserves existing DB state.
      final invalidSnap = builtInFoldersJson();
      (invalidSnap['noteFolders'] as List).add(<String, dynamic>{
        'id': 'f-bad',
        'name': 'Bad',
        'parentId': 'f-nonexistent',
        'sortOrder': 4,
        'isSystem': false,
      });
      await expectLater(
        targetCoordinator.importSnapshot(invalidSnap),
        throwsA(isA<BackupValidationException>()),
      );

      expect(await targetRepo.getFolderById('f-keep'), isNotNull);
      expect((await targetRepo.getNoteById('n-keep'))!.folderId, 'f-keep');

      // Case B: Mid-transaction FK failure (bypassing Phase A via prepared)
      // must roll back the clearExisting delete inside _db.transaction.
      final validBase = builtInFoldersJson();
      final preparedBase =
          DatabasePersistenceCoordinator.validateAndPrepareSnapshot(validBase);
      final ts = DateTime.utc(2026, 5, 1);
      final brokenPlan = PreparedSnapshotImport(
        snapshotVersion: preparedBase.snapshotVersion,
        versionInterpretation: preparedBase.versionInterpretation,
        preImportDiagnostics: preparedBase.preImportDiagnostics,
        restoredRecordCounts: preparedBase.restoredRecordCounts,
        categories: preparedBase.categories,
        accounts: preparedBase.accounts,
        parties: preparedBase.parties,
        goals: preparedBase.goals,
        projects: preparedBase.projects,
        milestones: preparedBase.milestones,
        tasks: preparedBase.tasks,
        noteFolders: [
          ...preparedBase.noteFolders,
          NotesFoldersCompanion.insert(
            id: 'f-tx-broken',
            name: 'Broken',
            parentId: const Value('f-ghost-parent'),
            sortOrder: const Value(9),
            isSystem: const Value(false),
            createdAt: ts,
            updatedAt: ts,
          ),
        ],
        notes: preparedBase.notes,
        inboxItems: preparedBase.inboxItems,
        calendarEvents: preparedBase.calendarEvents,
        transactions: preparedBase.transactions,
        journalEntries: preparedBase.journalEntries,
        postings: preparedBase.postings,
        debts: preparedBase.debts,
        settlementAllocations: preparedBase.settlementAllocations,
        savingsGoals: preparedBase.savingsGoals,
        budgets: preparedBase.budgets,
        recurringRules: preparedBase.recurringRules,
        commitments: preparedBase.commitments,
        commitmentSettlements: preparedBase.commitmentSettlements,
        reminders: preparedBase.reminders,
        appSettings: preparedBase.appSettings,
        hasExplicitNoteFolders: true,
        hasExplicitReminders: preparedBase.hasExplicitReminders,
        hasExplicitAppSettings: preparedBase.hasExplicitAppSettings,
        hasExplicitOpeningBalanceCents:
            preparedBase.hasExplicitOpeningBalanceCents,
        openingBalanceCents: preparedBase.openingBalanceCents,
        explicitIsFinanceSetupCompleted:
            preparedBase.explicitIsFinanceSetupCompleted,
        hasUserAccountsInSnapshot: preparedBase.hasUserAccountsInSnapshot,
        ledgerMigrationReportV7: preparedBase.ledgerMigrationReportV7,
      );

      await expectLater(
        targetCoordinator.importSnapshotDetailed(
          validBase,
          prepared: brokenPlan,
        ),
        throwsA(anything),
      );

      expect(await targetRepo.getFolderById('f-keep'), isNotNull);
      expect(await targetRepo.getFolderById('f-tx-broken'), isNull);
      expect((await targetRepo.getNoteById('n-keep'))!.folderId, 'f-keep');
    });

    test('16. Repeated restore does not create duplicate folders', () async {
      final root = await sourceRepo.createFolder(id: 'f-r', name: 'Root');
      final sub = await sourceRepo.createFolder(
        id: 'f-s',
        name: 'Sub',
        parentId: root.id,
      );
      await sourceRepo.createNote(
        NoteEntity(
          id: 'n-rep',
          title: 'Repeated',
          content: 'Idempotent restore',
          category: 'general',
          folderId: sub.id,
        ),
      );

      final snapshot = await sourceCoordinator.exportSnapshot();

      // Replace restore twice.
      await targetCoordinator.importSnapshot(snapshot, clearExisting: true);
      await targetCoordinator.importSnapshot(snapshot, clearExisting: true);
      expect((await targetRepo.getFolders()).length, 6);

      // Merge restore twice.
      await targetCoordinator.importSnapshot(snapshot, clearExisting: false);
      await targetCoordinator.importSnapshot(snapshot, clearExisting: false);
      final folders = await targetRepo.getFolders();
      expect(folders.length, 6);
      expect(folders.map((f) => f.id).toSet().length, 6);
      expect((await targetRepo.getNoteById('n-rep'))!.folderId, 'f-s');
    });

    test('17. Full .daywell encrypted backup export/import round-trip',
        () async {
      final work = await sourceRepo.createFolder(id: 'f-w', name: 'Work');
      final deep = await sourceRepo.createFolder(
        id: 'f-d',
        name: 'Confidential',
        parentId: work.id,
      );
      await sourceRepo.createNote(
        NoteEntity(
          id: 'n-secret',
          title: 'Secret Plan',
          content: 'Top secret body',
          category: 'Custom Legacy',
          folderId: deep.id,
          isFavorite: true,
        ),
      );
      final nullTs = DateTime.utc(2026, 2, 1, 10, 0);
      await sourceDb.into(sourceDb.notes).insert(
            NotesCompanion.insert(
              id: 'n-null',
              title: 'Unfiled Secret',
              content: NoteDocumentCodec.fromPlainText('Null folder preserved'),
              category: const Value('general'),
              folderId: const Value(null),
              createdAt: nullTs,
              updatedAt: nullTs,
            ),
          );

      final exported = await sourceCoordinator.exportSnapshot();
      final service = EncryptionBackupService();
      final encrypted = await service.encryptDatabasePayload(
        rawDatabaseJson: jsonEncode(exported),
        passphrase: 'stage-3c3-strong-passphrase',
        schemaVersion: exported['schemaVersion'] as int,
      );

      final envelope = EncryptionBackupService.validateAndParseEnvelope(
        encrypted,
      );
      final decryptedJson = await service.decryptDatabasePayload(
        encryptedEnvelopeJson: encrypted,
        passphrase: 'stage-3c3-strong-passphrase',
      );
      final decoded = jsonDecode(decryptedJson) as Map<String, dynamic>;
      final prepared =
          DatabasePersistenceCoordinator.validateAndPrepareSnapshot(
        decoded,
        expectedHeaderVersion: envelope.schemaVersion,
      );

      await targetCoordinator.importSnapshotDetailed(
        decoded,
        prepared: prepared,
      );
      await DatabasePersistenceCoordinator.verifyRestoredDatabaseInvariants(
        targetDb,
      );

      final restoredDeep = await targetRepo.getFolderById('f-d');
      expect(restoredDeep, isNotNull);
      expect(restoredDeep!.parentId, 'f-w');
      expect(restoredDeep.name, 'Confidential');

      final secret = await targetRepo.getNoteById('n-secret');
      expect(secret!.folderId, 'f-d');
      expect(secret.category, 'custom legacy');
      expect(secret.isFavorite, isTrue);

      final unfiled = await targetRepo.getNoteById('n-null');
      expect(unfiled!.folderId, isNull);
    });
  });
}
