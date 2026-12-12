import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
// ignore: depend_on_referenced_packages
import 'package:sqlite3/sqlite3.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3B — Drift v16 -> v17 NotesFolders Migration & Repository', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('daywell_stage3b_v17_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      '1. Fresh install creates notes_folders, notes.folder_id, indices, and seeds 4 built-in root folders',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await db.ensureInitialized();

        expect(
          (await db.customSelect('PRAGMA user_version').get())
              .single
              .read<int>('user_version'),
          db.schemaVersion,
        );
        expect(
          await db.customSelect('PRAGMA foreign_key_check').get(),
          isEmpty,
        );

        final repo = DriftNotesRepository(db);
        final folders = await repo.getFolders();
        expect(folders.length, 4);
        expect(
          folders.map((f) => (id: f.id, name: f.name, isSystem: f.isSystem)),
          equals([
            (id: BuiltInNoteFolderIds.general, name: 'General', isSystem: true),
            (
              id: BuiltInNoteFolderIds.reference,
              name: 'Reference',
              isSystem: true,
            ),
            (
              id: BuiltInNoteFolderIds.reflection,
              name: 'Reflection',
              isSystem: true,
            ),
            (
              id: BuiltInNoteFolderIds.learning,
              name: 'Learning',
              isSystem: true,
            ),
          ]),
        );

        final createdNote = await repo.createNote(
          NoteEntity(
            id: 'note-fresh-1',
            title: 'Fresh Note',
            content: 'Body',
            category: 'learning',
          ),
        );
        expect(createdNote.folderId, BuiltInNoteFolderIds.learning);
      },
    );

    test(
      '2. v16 -> v17 migration migrates custom settings and distinct archived/trashed categories without merging similar names or modifying note fields',
      () async {
        final dbFile = File(p.join(tempDir.path, 'v16_notes_folders.sqlite'));
        const tsCreated = 1793520000;
        const tsUpdated = 1794304800;
        final docA = NoteDocumentCodec.ensureDocumentJson('Active body A');
        final docB = NoteDocumentCodec.ensureDocumentJson('Archived body B');
        final docC = NoteDocumentCodec.ensureDocumentJson('Trashed body C');
        final docD =
            NoteDocumentCodec.ensureDocumentJson('Underscore vs space');
        final docE = NoteDocumentCodec.ensureDocumentJson('Empty category');
        const customFoldersJson = '["Client Work", "Amharic Poetry"]';

        _seedRawV16Database(
          dbFile,
          customFoldersSettingValue: customFoldersJson,
          notesSeed: [
            (
              id: 'n-built-in',
              title: 'Ref Note',
              content: docA,
              category: 'Reference',
              isFavorite: 1,
              isPinned: 1,
              isArchived: 0,
              isTrashed: 0,
              linkedModule: 'tasks',
              linkedId: 'task-v16-1',
              createdAt: tsCreated,
              updatedAt: tsUpdated,
            ),
            (
              id: 'n-archived-custom',
              title: 'Archived Custom',
              content: docB,
              category: 'ArchiveOnlyFolder',
              isFavorite: 1,
              isPinned: 0,
              isArchived: 1,
              isTrashed: 0,
              linkedModule: null,
              linkedId: null,
              createdAt: tsCreated,
              updatedAt: tsUpdated,
            ),
            (
              id: 'n-trashed-custom',
              title: 'Trashed Custom',
              content: docC,
              category: 'TrashOnlyFolder',
              isFavorite: 0,
              isPinned: 0,
              isArchived: 0,
              isTrashed: 1,
              linkedModule: null,
              linkedId: null,
              createdAt: tsCreated,
              updatedAt: tsUpdated,
            ),
            (
              id: 'n-similar-underscore',
              title: 'Work Underscore',
              content: docD,
              category: 'work_notes',
              isFavorite: 0,
              isPinned: 0,
              isArchived: 0,
              isTrashed: 0,
              linkedModule: null,
              linkedId: null,
              createdAt: tsCreated,
              updatedAt: tsUpdated,
            ),
            (
              id: 'n-similar-space',
              title: 'Work Space',
              content: docD,
              category: 'work notes',
              isFavorite: 0,
              isPinned: 0,
              isArchived: 0,
              isTrashed: 0,
              linkedModule: null,
              linkedId: null,
              createdAt: tsCreated,
              updatedAt: tsUpdated,
            ),
            (
              id: 'n-empty-cat',
              title: 'Blank Category',
              content: docE,
              category: '',
              isFavorite: 0,
              isPinned: 0,
              isArchived: 0,
              isTrashed: 0,
              linkedModule: null,
              linkedId: null,
              createdAt: tsCreated,
              updatedAt: tsUpdated,
            ),
          ],
        );

        final db = AppDatabase(NativeDatabase(dbFile));
        await db.ensureInitialized();

        expect(
          (await db.customSelect('PRAGMA user_version').get())
              .single
              .read<int>('user_version'),
          db.schemaVersion,
        );
        expect(
          await db.customSelect('PRAGMA foreign_key_check').get(),
          isEmpty,
        );

        final repo = DriftNotesRepository(db);
        final folders = await repo.getFolders();
        final names = folders.map((f) => f.name).toSet();
        expect(
          names,
          containsAll(<String>[
            'General',
            'Reference',
            'Reflection',
            'Learning',
            'Client Work',
            'Amharic Poetry',
            'ArchiveOnlyFolder',
            'TrashOnlyFolder',
            'work_notes',
            'work notes',
          ]),
        );

        // Distinct custom names must produce distinct folder rows and IDs
        final workUnderscoreFolder =
            folders.singleWhere((f) => f.name == 'work_notes');
        final workSpaceFolder =
            folders.singleWhere((f) => f.name == 'work notes');
        expect(workUnderscoreFolder.id, isNot(equals(workSpaceFolder.id)));

        final allNotes = await repo.getNotes(
          includeArchived: true,
          includeTrashed: true,
        );
        expect(allNotes.length, 6);

        final byId = {for (final n in allNotes) n.id: n};
        expect(byId['n-built-in']!.folderId, BuiltInNoteFolderIds.reference);
        expect(byId['n-built-in']!.category, 'reference');
        final rawBuiltIn = await db
            .customSelect("SELECT category FROM notes WHERE id = 'n-built-in'")
            .getSingle();
        expect(rawBuiltIn.read<String>('category'), 'Reference');
        expect(byId['n-built-in']!.isFavorite, isTrue);
        expect(byId['n-built-in']!.isPinned, isTrue);
        expect(byId['n-built-in']!.linkedModule, 'tasks');
        expect(byId['n-built-in']!.linkedId, 'task-v16-1');
        expect(byId['n-built-in']!.content, docA);
        expect(
          byId['n-built-in']!.createdAt,
          DateTime.fromMillisecondsSinceEpoch(tsCreated * 1000, isUtc: true),
        );
        expect(
          byId['n-built-in']!.updatedAt,
          DateTime.fromMillisecondsSinceEpoch(tsUpdated * 1000, isUtc: true),
        );

        expect(
          byId['n-archived-custom']!.folderId,
          BuiltInNoteFolderIds.legacyFolderIdForName('ArchiveOnlyFolder'),
        );
        expect(byId['n-archived-custom']!.isArchived, isTrue);

        expect(
          byId['n-trashed-custom']!.folderId,
          BuiltInNoteFolderIds.legacyFolderIdForName('TrashOnlyFolder'),
        );
        expect(byId['n-trashed-custom']!.isTrashed, isTrue);

        expect(byId['n-similar-underscore']!.folderId, workUnderscoreFolder.id);
        expect(byId['n-similar-space']!.folderId, workSpaceFolder.id);
        expect(byId['n-empty-cat']!.folderId, BuiltInNoteFolderIds.general);

        // Transition compatibility: notes_custom_folders remains intact
        expect(
          await db.readAppSetting('notes_custom_folders'),
          customFoldersJson,
        );

        await db.close();

        // Idempotent reopen preserves everything identically
        final reopened = AppDatabase(NativeDatabase(dbFile));
        await reopened.ensureInitialized();
        final reopenedFolders =
            await DriftNotesRepository(reopened).getFolders();
        expect(reopenedFolders.length, folders.length);
        await reopened.close();
      },
    );

    test(
      '3. v16 -> v17 tolerates malformed notes_custom_folders JSON and idempotently handles pre-existing partial schema objects',
      () async {
        final dbFile =
            File(p.join(tempDir.path, 'malformed_partial_v17.sqlite'));
        const ts = 1794304800;
        final doc =
            NoteDocumentCodec.ensureDocumentJson('Note under malformed JSON');

        _seedRawV16Database(
          dbFile,
          customFoldersSettingValue: '{not valid json [[[',
          notesSeed: [
            (
              id: 'n-malformed-1',
              title: 'Still Migrated',
              content: doc,
              category: 'FieldNotes',
              isFavorite: 0,
              isPinned: 0,
              isArchived: 0,
              isTrashed: 0,
              linkedModule: null,
              linkedId: null,
              createdAt: ts,
              updatedAt: ts,
            ),
          ],
          preCreatePartialV17Objects: true,
        );

        final db = AppDatabase(NativeDatabase(dbFile));
        await db.ensureInitialized();
        addTearDown(db.close);

        final repo = DriftNotesRepository(db);
        final folders = await repo.getFolders();
        expect(folders.any((f) => f.name == 'FieldNotes'), isTrue);
        final note = await repo.getNoteById('n-malformed-1');
        expect(
          note?.folderId,
          BuiltInNoteFolderIds.legacyFolderIdForName('FieldNotes'),
        );
        expect(
          await db.readAppSetting('notes_custom_folders'),
          '{not valid json [[[',
        );
      },
    );

    test(
      '4. Transactional DriftNotesRepository folder CRUD enforces protected folders, sibling uniqueness, cycle checks, and safe deletion',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await db.ensureInitialized();

        final repo = DriftNotesRepository(db);

        // Create nested hierarchy with duplicate names under distinct parents
        final engineering = await repo.createFolder(
          id: 'f-eng',
          name: '  Engineering  ',
          parentId: BuiltInNoteFolderIds.learning,
        );
        expect(engineering.name, 'Engineering');
        expect(engineering.parentId, BuiltInNoteFolderIds.learning);

        final specs = await repo.createFolder(
          id: 'f-specs',
          name: 'Specs',
          parentId: engineering.id,
        );
        final generalSub = await repo.createFolder(
          id: 'f-sub-general',
          name: 'General',
          parentId: engineering.id,
        );
        expect(generalSub.name, 'General');

        // Case-insensitive sibling uniqueness rejected
        await expectLater(
          () => repo.createFolder(
            name: 'specs',
            parentId: engineering.id,
          ),
          throwsStateError,
        );

        // Protected built-in folder rename / move / delete rejected
        await expectLater(
          () => repo.renameFolder(
            folderId: BuiltInNoteFolderIds.general,
            newName: 'Renamed',
          ),
          throwsStateError,
        );
        await expectLater(
          () => repo.moveFolder(
            folderId: BuiltInNoteFolderIds.learning,
            newParentId: engineering.id,
          ),
          throwsStateError,
        );
        await expectLater(
          () => repo.deleteFolder(BuiltInNoteFolderIds.reference),
          throwsStateError,
        );

        // Cycle prevention on self and descendant move
        await expectLater(
          () => repo.moveFolder(
            folderId: engineering.id,
            newParentId: specs.id,
          ),
          throwsStateError,
        );

        // Assign note and verify category compatibility string stays untouched
        final note = await repo.createNote(
          NoteEntity(
            id: 'note-nested-1',
            title: 'RFC 017',
            content: 'Nested content',
            category: 'learning',
            folderId: specs.id,
          ),
        );
        expect(note.folderId, specs.id);
        expect(note.category, 'learning');

        final renamedSpecs = await repo.renameFolder(
          folderId: specs.id,
          newName: 'Design Specs',
        );
        expect(renamedSpecs.name, 'Design Specs');
        expect((await repo.getNoteById(note.id))!.category, 'learning');

        // Subtree vs direct queries
        expect(
          (await repo.getNotesInFolder(engineering.id)).length,
          0,
        );
        expect(
          (await repo.getNotesInFolder(
            engineering.id,
            includeSubfolders: true,
          ))
              .single
              .id,
          note.id,
        );

        // Valid moveFolder reparents folder cleanly without cycle
        final movedSpecs = await repo.moveFolder(
          folderId: specs.id,
          newParentId: BuiltInNoteFolderIds.learning,
        );
        expect(movedSpecs.parentId, BuiltInNoteFolderIds.learning);
        expect(
          (await repo.getNotesInFolder(
            engineering.id,
            includeSubfolders: true,
          )),
          isEmpty,
        );
        expect(
          (await repo.getNotesInFolder(
            BuiltInNoteFolderIds.learning,
            includeSubfolders: true,
          ))
              .single
              .id,
          note.id,
        );

        // Reject deleting parent with child folders
        await expectLater(
          () => repo.deleteFolder(engineering.id),
          throwsStateError,
        );

        // Deleting leaf folder reassigns its notes without deleting notes or changing category
        await repo.deleteFolder(specs.id);
        final afterDelete = await repo.getNoteById(note.id);
        expect(afterDelete, isNotNull);
        expect(afterDelete!.folderId, BuiltInNoteFolderIds.learning);
        expect(afterDelete.category, 'learning');

        // Reassign note explicitly
        final movedNote = await repo.assignNoteToFolder(
          noteId: note.id,
          folderId: BuiltInNoteFolderIds.reference,
        );
        expect(movedNote.folderId, BuiltInNoteFolderIds.reference);
        expect(movedNote.category, 'learning');
      },
    );
  });
}

void _seedRawV16Database(
  File dbFile, {
  String? customFoldersSettingValue,
  required List<
          ({
            String id,
            String title,
            String content,
            String category,
            int isFavorite,
            int isPinned,
            int isArchived,
            int isTrashed,
            String? linkedModule,
            String? linkedId,
            int createdAt,
            int updatedAt,
          })>
      notesSeed,
  bool preCreatePartialV17Objects = false,
}) {
  final rawDb = sqlite3.open(dbFile.path);
  const ts = 1794304800;
  try {
    rawDb.execute('''
      PRAGMA foreign_keys = ON;
      CREATE TABLE inbox_items (id TEXT NOT NULL PRIMARY KEY, raw_text TEXT NOT NULL, category TEXT NOT NULL DEFAULT 'general', is_processed INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
      CREATE TABLE goals (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, description TEXT, target_date TEXT, status TEXT NOT NULL DEFAULT 'active', created_at INTEGER NOT NULL);
      CREATE TABLE projects (id TEXT NOT NULL PRIMARY KEY, goal_id TEXT REFERENCES goals (id) ON DELETE SET NULL, title TEXT NOT NULL, description TEXT, status TEXT NOT NULL DEFAULT 'active', target_date TEXT, is_archived INTEGER NOT NULL DEFAULT 0, start_date TEXT, custom_fields_json TEXT NOT NULL DEFAULT '{}', created_at INTEGER NOT NULL, updated_at INTEGER);
      CREATE TABLE milestones (id TEXT NOT NULL PRIMARY KEY, project_id TEXT NOT NULL REFERENCES projects (id) ON DELETE CASCADE, title TEXT NOT NULL, due_date TEXT, is_completed INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
      CREATE TABLE tasks (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, description TEXT, status TEXT NOT NULL DEFAULT 'inbox', priority TEXT NOT NULL DEFAULT 'medium', completed_at INTEGER, due_date TEXT, scheduled_date TEXT, scheduled_time TEXT, estimated_duration_minutes INTEGER, project_id TEXT REFERENCES projects (id) ON DELETE SET NULL, milestone_id TEXT REFERENCES milestones (id) ON DELETE SET NULL, subtasks_json TEXT NOT NULL DEFAULT '[]', labels_json TEXT NOT NULL DEFAULT '[]', is_pinned INTEGER NOT NULL DEFAULT 0, is_my_day INTEGER NOT NULL DEFAULT 0, my_day_date TEXT, recurrence_rule TEXT, recurrence_config_json TEXT, is_archived INTEGER NOT NULL DEFAULT 0, sort_order INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
      CREATE TABLE daily_planning_entries (id TEXT NOT NULL PRIMARY KEY, plan_date TEXT NOT NULL, task_id TEXT NOT NULL REFERENCES tasks (id) ON DELETE CASCADE, action TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER, UNIQUE(task_id, plan_date));
      CREATE TABLE daily_rhythm_days (date_iso TEXT NOT NULL PRIMARY KEY, bible_study_done INTEGER NOT NULL DEFAULT 0, bible_study_completed_at TEXT, prayer_done INTEGER NOT NULL DEFAULT 0, prayer_completed_at TEXT, task_review_confirmed INTEGER NOT NULL DEFAULT 0, task_reviewed_at TEXT, task_review_evidence_json TEXT, finance_close_status TEXT NOT NULL DEFAULT 'open', finance_closed_at TEXT, updated_at TEXT NOT NULL);
      CREATE TABLE notes (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, content TEXT NOT NULL, category TEXT NOT NULL DEFAULT 'general', project_id TEXT REFERENCES projects (id) ON DELETE SET NULL, goal_id TEXT REFERENCES goals (id) ON DELETE SET NULL, linked_module TEXT, linked_id TEXT, tags_json TEXT NOT NULL DEFAULT '[]', is_pinned INTEGER NOT NULL DEFAULT 0, is_favorite INTEGER NOT NULL DEFAULT 0, is_archived INTEGER NOT NULL DEFAULT 0, is_trashed INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
      CREATE TABLE calendar_events (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, date_iso TEXT NOT NULL, end_date_iso TEXT, start_time TEXT, end_time TEXT, is_all_day INTEGER NOT NULL DEFAULT 0, category TEXT NOT NULL DEFAULT 'personal', color_hex TEXT NOT NULL DEFAULT '#1B4D3E', has_reminder INTEGER NOT NULL DEFAULT 0, notes TEXT, location TEXT, recurrence TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
      CREATE TABLE project_tracking_blocks (id TEXT NOT NULL PRIMARY KEY, project_id TEXT NOT NULL REFERENCES projects (id) ON DELETE CASCADE, block_type TEXT NOT NULL, title TEXT NOT NULL, sort_order INTEGER NOT NULL DEFAULT 0, unit_label TEXT, target_value REAL, daily_target_value REAL, config_json TEXT NOT NULL DEFAULT '{}', is_archived INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
      CREATE TABLE project_tracking_records (id TEXT NOT NULL PRIMARY KEY, project_id TEXT NOT NULL REFERENCES projects (id) ON DELETE CASCADE, block_id TEXT NOT NULL REFERENCES project_tracking_blocks (id) ON DELETE CASCADE, parent_record_id TEXT REFERENCES project_tracking_records (id) ON DELETE RESTRICT, record_type TEXT NOT NULL, title TEXT, sort_order INTEGER NOT NULL DEFAULT 0, target_value REAL, delta_value REAL, duration_minutes INTEGER, is_completed INTEGER NOT NULL DEFAULT 0, completed_at INTEGER, recorded_date TEXT, scheduled_date TEXT, linked_task_id TEXT REFERENCES tasks (id) ON DELETE SET NULL, metadata_json TEXT NOT NULL DEFAULT '{}', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
      CREATE TABLE financial_categories (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, type TEXT NOT NULL, parent_id TEXT REFERENCES financial_categories (id) ON DELETE RESTRICT, sort_order INTEGER NOT NULL DEFAULT 0, color_hex TEXT NOT NULL DEFAULT '#4CAF50', is_default INTEGER NOT NULL DEFAULT 0, is_archived INTEGER NOT NULL DEFAULT 0);
      CREATE TABLE accounts_table (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, type TEXT NOT NULL, sub_type TEXT NOT NULL DEFAULT 'cash', is_system INTEGER NOT NULL DEFAULT 0, currency_code TEXT NOT NULL DEFAULT 'ETB', opening_balance_cents INTEGER NOT NULL DEFAULT 0, opening_balance_date TEXT, is_archived INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
      CREATE TABLE parties_table (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, phone TEXT, notes TEXT, is_archived INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
      CREATE TABLE journal_entries_table (id TEXT NOT NULL PRIMARY KEY, entry_type TEXT NOT NULL, description TEXT NOT NULL, occurrence_date TEXT NOT NULL, is_voided INTEGER NOT NULL DEFAULT 0, void_reason TEXT, legacy_source_tx_id TEXT, corrected_from_entry_id TEXT REFERENCES journal_entries_table (id) ON DELETE RESTRICT, created_at INTEGER NOT NULL);
      CREATE TABLE postings_table (id TEXT NOT NULL PRIMARY KEY, entry_id TEXT NOT NULL REFERENCES journal_entries_table (id) ON DELETE RESTRICT, account_id TEXT NOT NULL REFERENCES accounts_table (id) ON DELETE RESTRICT, amount_cents INTEGER NOT NULL, direction TEXT NOT NULL, account_movement_date TEXT NOT NULL, category_id TEXT REFERENCES financial_categories (id) ON DELETE RESTRICT, note TEXT);
      CREATE TABLE debts_table (id TEXT NOT NULL PRIMARY KEY, origin_entry_id TEXT NOT NULL REFERENCES journal_entries_table (id) ON DELETE RESTRICT, party_id TEXT REFERENCES parties_table (id) ON DELETE RESTRICT, debt_type TEXT NOT NULL, principal_cents INTEGER NOT NULL, outstanding_cents INTEGER NOT NULL, due_date TEXT, status TEXT NOT NULL DEFAULT 'active', write_off_entry_id TEXT REFERENCES journal_entries_table (id) ON DELETE RESTRICT, description TEXT, created_at INTEGER NOT NULL);
      CREATE TABLE settlement_allocations_table (id TEXT NOT NULL PRIMARY KEY, settlement_entry_id TEXT NOT NULL REFERENCES journal_entries_table (id) ON DELETE RESTRICT, debt_id TEXT NOT NULL REFERENCES debts_table (id) ON DELETE RESTRICT, allocated_cents INTEGER NOT NULL, settlement_date TEXT NOT NULL);
      CREATE TABLE budgets_table (id TEXT NOT NULL PRIMARY KEY, category_id TEXT NOT NULL REFERENCES financial_categories (id) ON DELETE RESTRICT, month_iso TEXT NOT NULL, limit_cents INTEGER NOT NULL, rollover_enabled INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
      CREATE TABLE recurring_rules_table (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, rule_type TEXT NOT NULL, amount_cents INTEGER NOT NULL, frequency TEXT NOT NULL, interval INTEGER NOT NULL DEFAULT 1, start_date TEXT NOT NULL, next_occurrence_date TEXT NOT NULL, end_date TEXT, account_id TEXT REFERENCES accounts_table (id) ON DELETE RESTRICT, destination_account_id TEXT REFERENCES accounts_table (id) ON DELETE RESTRICT, category_id TEXT REFERENCES financial_categories (id) ON DELETE RESTRICT, linked_debt_id TEXT REFERENCES debts_table (id) ON DELETE RESTRICT, is_active INTEGER NOT NULL DEFAULT 1, auto_post INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
      CREATE TABLE financial_transactions (id TEXT NOT NULL PRIMARY KEY, category_id TEXT NOT NULL REFERENCES financial_categories (id) ON DELETE RESTRICT, amount_cents INTEGER NOT NULL, type TEXT NOT NULL, transaction_date TEXT NOT NULL, note TEXT, payee TEXT, account_id TEXT, destination_account_id TEXT, is_superseded INTEGER NOT NULL DEFAULT 0, corrected_from_id TEXT, correction_reason TEXT, created_at INTEGER NOT NULL);
      CREATE TABLE financial_commitments (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, amount_cents INTEGER NOT NULL, due_date TEXT NOT NULL, is_paid INTEGER NOT NULL DEFAULT 0, direction TEXT NOT NULL DEFAULT 'outflow', legacy_paid_unverified INTEGER NOT NULL DEFAULT 0, recurring_rule TEXT, linked_account_id TEXT REFERENCES accounts_table (id) ON DELETE RESTRICT, category_id TEXT REFERENCES financial_categories (id) ON DELETE RESTRICT, linked_debt_id TEXT REFERENCES debts_table (id) ON DELETE RESTRICT, settlement_entry_id TEXT REFERENCES journal_entries_table (id) ON DELETE RESTRICT, recurring_rule_id TEXT REFERENCES recurring_rules_table (id) ON DELETE RESTRICT, created_at INTEGER NOT NULL);
      CREATE TABLE commitment_settlements_table (id TEXT NOT NULL PRIMARY KEY, commitment_id TEXT NOT NULL REFERENCES financial_commitments (id) ON DELETE RESTRICT, entry_id TEXT NOT NULL REFERENCES journal_entries_table (id) ON DELETE RESTRICT, amount_cents INTEGER NOT NULL, settled_date TEXT NOT NULL, created_at INTEGER NOT NULL);
      CREATE TABLE savings_goals (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, target_cents INTEGER NOT NULL, current_allocated_cents INTEGER NOT NULL DEFAULT 0, target_date TEXT, linked_account_id TEXT REFERENCES accounts_table (id) ON DELETE RESTRICT, status TEXT NOT NULL DEFAULT 'active', created_at INTEGER NOT NULL);
      CREATE TABLE reminders (id TEXT NOT NULL PRIMARY KEY, target_id TEXT NOT NULL, target_type TEXT NOT NULL, title TEXT, channel_id TEXT, trigger_time_utc INTEGER NOT NULL, is_active INTEGER NOT NULL DEFAULT 1, created_at INTEGER NOT NULL);
      CREATE TABLE app_settings (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL, updated_at INTEGER NOT NULL);
      CREATE TABLE sms_drafts_table (id TEXT NOT NULL PRIMARY KEY, provider TEXT NOT NULL, fingerprint TEXT NOT NULL, transaction_reference TEXT, receipt_url TEXT, suggested_type TEXT NOT NULL DEFAULT 'unknown', direction TEXT NOT NULL DEFAULT 'uncertain', principal_cents INTEGER NOT NULL DEFAULT 0, service_fee_cents INTEGER NOT NULL DEFAULT 0, vat_cents INTEGER NOT NULL DEFAULT 0, other_charges_cents INTEGER NOT NULL DEFAULT 0, total_amount_cents INTEGER, has_amount_mismatch INTEGER NOT NULL DEFAULT 0, currency_code TEXT NOT NULL DEFAULT 'ETB', account_hint TEXT, counterparty_name TEXT, counterparty_hint TEXT, reported_balance_cents INTEGER, transaction_timestamp_utc INTEGER, transaction_date_iso TEXT, received_at_utc INTEGER NOT NULL, confidence TEXT NOT NULL DEFAULT 'unrecognized', status TEXT NOT NULL DEFAULT 'needs_review', is_non_ledger_notice INTEGER NOT NULL DEFAULT 0, parse_notes TEXT, suggested_account_id TEXT, suggested_category_id TEXT, approved_entry_id TEXT, raw_sms_text TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);

      INSERT INTO app_settings (key, value, updated_at)
      VALUES ('initial_seed_completed', 'true', $ts),
             ('v6_ledger_migrated', 'true', $ts),
             ('finance_setup_completed', 'true', $ts);
    ''');

    if (customFoldersSettingValue != null) {
      rawDb.execute(
        'INSERT INTO app_settings (key, value, updated_at) VALUES (?, ?, ?);',
        <Object?>['notes_custom_folders', customFoldersSettingValue, ts],
      );
    }

    if (preCreatePartialV17Objects) {
      rawDb.execute('''
        CREATE TABLE notes_folders (
          id TEXT NOT NULL PRIMARY KEY,
          name TEXT NOT NULL,
          parent_id TEXT REFERENCES notes_folders (id) ON DELETE RESTRICT,
          sort_order INTEGER NOT NULL DEFAULT 0,
          is_system INTEGER NOT NULL DEFAULT 0,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        );
        ALTER TABLE notes ADD COLUMN folder_id TEXT REFERENCES notes_folders (id) ON DELETE SET NULL;
      ''');
    }

    for (final n in notesSeed) {
      rawDb.execute(
        'INSERT INTO notes (id, title, content, category, linked_module, linked_id, is_pinned, is_favorite, is_archived, is_trashed, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);',
        <Object?>[
          n.id,
          n.title,
          n.content,
          n.category,
          n.linkedModule,
          n.linkedId,
          n.isPinned,
          n.isFavorite,
          n.isArchived,
          n.isTrashed,
          n.createdAt,
          n.updatedAt,
        ],
      );
    }

    rawDb.execute('PRAGMA user_version = 16;');
  } finally {
    rawDb.dispose();
  }
}
