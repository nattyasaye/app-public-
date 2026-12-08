import 'dart:convert';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:drift/drift.dart' show MigrationStrategy, Migrator;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
// ignore: depend_on_referenced_packages
import 'package:sqlite3/sqlite3.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/shared_foundation_bridge.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/data/repositories/search_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/domain/notes/note_helpers.dart';
import 'package:personal_management_app/domain/notes/note_links.dart';
import 'package:personal_management_app/domain/notes/note_markdown_export.dart';
import 'package:personal_management_app/domain/notes/task_notes_helpers.dart';
import 'package:personal_management_app/domain/tasks/task_models.dart';
import 'package:personal_management_app/services/backup/encryption_backup_service.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

import 'support/sqlite_test_helper.dart';

class _NoOpNotificationService implements INotificationService {
  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {}

  @override
  Future<void> cancelReminder(String id) async {}

  @override
  Future<void> cancelAllReminders() async {}
}

class _FailingV15Database extends AppDatabase {
  _FailingV15Database(super.e);

  @override
  MigrationStrategy get migration {
    final base = super.migration;
    return MigrationStrategy(
      onCreate: (Migrator m) => base.onCreate(m),
      onUpgrade: (Migrator m, int from, int to) async {
        await transaction(() async {
          await base.onUpgrade(m, from, to);
          throw StateError('Simulated v14 -> v15 note migration failure');
        });
      },
      beforeOpen: base.beforeOpen,
    );
  }
}

void _seedRawV14Database(
  File dbFile, {
  required Map<String, String> legacyNoteContents,
  required String canonicalJsonPreMigrated,
}) {
  final rawDb = sqlite3.open(dbFile.path);
  const createdTs = 1793520000; // 2026-11-01T08:00:00Z
  const updatedTs = 1794304800; // 2026-11-10T10:00:00Z
  try {
    rawDb.execute('''
      PRAGMA foreign_keys = ON;
      CREATE TABLE inbox_items (id TEXT NOT NULL PRIMARY KEY, raw_text TEXT NOT NULL, category TEXT NOT NULL DEFAULT 'general', is_processed INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
      CREATE TABLE goals (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, description TEXT, target_date TEXT, status TEXT NOT NULL DEFAULT 'active', created_at INTEGER NOT NULL);
      CREATE TABLE projects (id TEXT NOT NULL PRIMARY KEY, goal_id TEXT REFERENCES goals (id) ON DELETE SET NULL, title TEXT NOT NULL, description TEXT, status TEXT NOT NULL DEFAULT 'active', target_date TEXT, is_archived INTEGER NOT NULL DEFAULT 0, start_date TEXT, custom_fields_json TEXT NOT NULL DEFAULT '{}', created_at INTEGER NOT NULL, updated_at INTEGER);
      CREATE TABLE milestones (id TEXT NOT NULL PRIMARY KEY, project_id TEXT NOT NULL REFERENCES projects (id) ON DELETE CASCADE, title TEXT NOT NULL, due_date TEXT, is_completed INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
      CREATE TABLE tasks (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, description TEXT, status TEXT NOT NULL DEFAULT 'inbox', priority TEXT NOT NULL DEFAULT 'medium', completed_at INTEGER, due_date TEXT, scheduled_date TEXT, scheduled_time TEXT, estimated_duration_minutes INTEGER, project_id TEXT REFERENCES projects (id) ON DELETE SET NULL, milestone_id TEXT REFERENCES milestones (id) ON DELETE SET NULL, subtasks_json TEXT NOT NULL DEFAULT '[]', labels_json TEXT NOT NULL DEFAULT '[]', is_pinned INTEGER NOT NULL DEFAULT 0, is_my_day INTEGER NOT NULL DEFAULT 0, my_day_date TEXT, recurrence_rule TEXT, recurrence_config_json TEXT, is_archived INTEGER NOT NULL DEFAULT 0, sort_order INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
      CREATE TABLE daily_planning_entries (id TEXT NOT NULL PRIMARY KEY, plan_date TEXT NOT NULL, task_id TEXT NOT NULL REFERENCES tasks (id) ON DELETE CASCADE, action TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER, UNIQUE(task_id, plan_date));
      CREATE TABLE daily_rhythm_days (date_iso TEXT NOT NULL PRIMARY KEY, bible_study_done INTEGER NOT NULL DEFAULT 0, bible_study_completed_at INTEGER, prayer_done INTEGER NOT NULL DEFAULT 0, prayer_completed_at INTEGER, task_review_confirmed INTEGER NOT NULL DEFAULT 0, task_reviewed_at INTEGER, task_review_evidence_json TEXT NOT NULL DEFAULT '{}', finance_close_status TEXT NOT NULL DEFAULT 'pending', finance_closed_at INTEGER, updated_at INTEGER NOT NULL);
      CREATE TABLE notes (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, content TEXT NOT NULL, category TEXT NOT NULL DEFAULT 'general', project_id TEXT REFERENCES projects (id) ON DELETE SET NULL, goal_id TEXT REFERENCES goals (id) ON DELETE SET NULL, linked_module TEXT, linked_id TEXT, tags_json TEXT NOT NULL DEFAULT '[]', is_pinned INTEGER NOT NULL DEFAULT 0, is_favorite INTEGER NOT NULL DEFAULT 0, is_archived INTEGER NOT NULL DEFAULT 0, is_trashed INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
      CREATE INDEX idx_notes_linked ON notes(linked_module, linked_id);
      CREATE TABLE calendar_events (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, date_iso TEXT NOT NULL, end_date_iso TEXT, start_time TEXT, end_time TEXT, is_all_day INTEGER NOT NULL DEFAULT 0, category TEXT NOT NULL DEFAULT 'personal', color_hex TEXT NOT NULL DEFAULT '#1B4D3E', has_reminder INTEGER NOT NULL DEFAULT 0, notes TEXT, location TEXT, recurrence TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
      CREATE TABLE project_tracking_blocks (id TEXT NOT NULL PRIMARY KEY, project_id TEXT NOT NULL REFERENCES projects (id) ON DELETE CASCADE, block_type TEXT NOT NULL, title TEXT NOT NULL, sort_order INTEGER NOT NULL DEFAULT 0, unit_label TEXT, target_value REAL, daily_target_value REAL, config_json TEXT NOT NULL DEFAULT '{}', is_archived INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
      CREATE TABLE project_tracking_records (id TEXT NOT NULL PRIMARY KEY, project_id TEXT NOT NULL REFERENCES projects (id) ON DELETE CASCADE, block_id TEXT NOT NULL REFERENCES project_tracking_blocks (id) ON DELETE CASCADE, parent_record_id TEXT REFERENCES project_tracking_records (id) ON DELETE RESTRICT, record_type TEXT NOT NULL, title TEXT, sort_order INTEGER NOT NULL DEFAULT 0, target_value REAL, delta_value REAL, duration_minutes INTEGER, is_completed INTEGER NOT NULL DEFAULT 0, completed_at INTEGER, recorded_date TEXT, scheduled_date TEXT, linked_task_id TEXT REFERENCES tasks (id) ON DELETE SET NULL, metadata_json TEXT NOT NULL DEFAULT '{}', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
      CREATE TABLE financial_categories (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, type TEXT NOT NULL, parent_id TEXT REFERENCES financial_categories (id) ON DELETE RESTRICT, sort_order INTEGER NOT NULL DEFAULT 0, color_hex TEXT NOT NULL DEFAULT '#4CAF50', is_default INTEGER NOT NULL DEFAULT 0, is_archived INTEGER NOT NULL DEFAULT 0);
      CREATE TABLE accounts_table (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, type TEXT NOT NULL, sub_type TEXT NOT NULL DEFAULT 'cash', is_system INTEGER NOT NULL DEFAULT 0, currency_code TEXT NOT NULL DEFAULT 'ETB', opening_balance_cents INTEGER NOT NULL DEFAULT 0, opening_balance_date TEXT, is_archived INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
      CREATE TABLE parties_table (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, phone TEXT, notes TEXT, is_archived INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
      CREATE TABLE journal_entries_table (id TEXT NOT NULL PRIMARY KEY, entry_type TEXT NOT NULL, description TEXT NOT NULL, occurrence_date TEXT NOT NULL, is_voided INTEGER NOT NULL DEFAULT 0, void_reason TEXT, legacy_source_tx_id TEXT, corrected_from_entry_id TEXT REFERENCES journal_entries_table (id) ON DELETE RESTRICT, created_at INTEGER NOT NULL);
      CREATE TABLE postings_table (id TEXT NOT NULL PRIMARY KEY, entry_id TEXT NOT NULL REFERENCES journal_entries_table (id) ON DELETE RESTRICT, account_id TEXT NOT NULL REFERENCES accounts_table (id) ON DELETE RESTRICT, amount_cents INTEGER NOT NULL, direction TEXT NOT NULL, account_movement_date TEXT NOT NULL, category_id TEXT REFERENCES financial_categories (id) ON DELETE RESTRICT, note TEXT);
      CREATE TABLE debts_table (id TEXT NOT NULL PRIMARY KEY, origin_entry_id TEXT NOT NULL REFERENCES journal_entries_table (id) ON DELETE RESTRICT, party_id TEXT NOT NULL REFERENCES parties_table (id) ON DELETE RESTRICT, debt_type TEXT NOT NULL, principal_cents INTEGER NOT NULL, outstanding_cents INTEGER NOT NULL, due_date TEXT, status TEXT NOT NULL DEFAULT 'active', write_off_entry_id TEXT REFERENCES journal_entries_table (id) ON DELETE RESTRICT, created_at INTEGER NOT NULL);
      CREATE TABLE settlement_allocations_table (id TEXT NOT NULL PRIMARY KEY, settlement_entry_id TEXT NOT NULL REFERENCES journal_entries_table (id) ON DELETE RESTRICT, debt_id TEXT NOT NULL REFERENCES debts_table (id) ON DELETE RESTRICT, allocated_cents INTEGER NOT NULL, settlement_date TEXT NOT NULL);
      CREATE TABLE budgets_table (id TEXT NOT NULL PRIMARY KEY, category_id TEXT NOT NULL REFERENCES financial_categories (id) ON DELETE RESTRICT, month_iso TEXT NOT NULL, limit_cents INTEGER NOT NULL, rollover_enabled INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
      CREATE TABLE recurring_rules_table (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, rule_type TEXT NOT NULL, amount_cents INTEGER NOT NULL, frequency TEXT NOT NULL, interval INTEGER NOT NULL DEFAULT 1, start_date TEXT NOT NULL, next_occurrence_date TEXT NOT NULL, end_date TEXT, account_id TEXT REFERENCES accounts_table (id) ON DELETE RESTRICT, destination_account_id TEXT REFERENCES accounts_table (id) ON DELETE RESTRICT, category_id TEXT REFERENCES financial_categories (id) ON DELETE RESTRICT, linked_debt_id TEXT REFERENCES debts_table (id) ON DELETE RESTRICT, is_active INTEGER NOT NULL DEFAULT 1, auto_post INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
      CREATE TABLE financial_transactions (id TEXT NOT NULL PRIMARY KEY, category_id TEXT NOT NULL REFERENCES financial_categories (id) ON DELETE RESTRICT, amount_cents INTEGER NOT NULL, type TEXT NOT NULL, transaction_date TEXT NOT NULL, note TEXT, payee TEXT, account_id TEXT, destination_account_id TEXT, is_superseded INTEGER NOT NULL DEFAULT 0, corrected_from_id TEXT, correction_reason TEXT, created_at INTEGER NOT NULL);
      CREATE TABLE financial_commitments (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, amount_cents INTEGER NOT NULL, due_date TEXT NOT NULL, is_paid INTEGER NOT NULL DEFAULT 0, direction TEXT NOT NULL DEFAULT 'outflow', legacy_paid_unverified INTEGER NOT NULL DEFAULT 0, recurring_rule TEXT, linked_account_id TEXT REFERENCES accounts_table (id) ON DELETE RESTRICT, category_id TEXT REFERENCES financial_categories (id) ON DELETE RESTRICT, linked_debt_id TEXT REFERENCES debts_table (id) ON DELETE RESTRICT, settlement_entry_id TEXT REFERENCES journal_entries_table (id) ON DELETE RESTRICT, recurring_rule_id TEXT REFERENCES recurring_rules_table (id) ON DELETE RESTRICT, created_at INTEGER NOT NULL);
      CREATE TABLE commitment_settlements_table (id TEXT NOT NULL PRIMARY KEY, commitment_id TEXT NOT NULL REFERENCES financial_commitments (id) ON DELETE RESTRICT, entry_id TEXT NOT NULL REFERENCES journal_entries_table (id) ON DELETE RESTRICT, amount_cents INTEGER NOT NULL, settled_date TEXT NOT NULL, created_at INTEGER NOT NULL);
      CREATE TABLE savings_goals (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL, target_cents INTEGER NOT NULL, current_allocated_cents INTEGER NOT NULL DEFAULT 0, target_date TEXT, linked_account_id TEXT REFERENCES accounts_table (id) ON DELETE RESTRICT, status TEXT NOT NULL DEFAULT 'active', created_at INTEGER NOT NULL);
      CREATE TABLE reminders (id TEXT NOT NULL PRIMARY KEY, target_id TEXT NOT NULL, target_type TEXT NOT NULL, title TEXT, channel_id TEXT, trigger_time_utc INTEGER NOT NULL, is_active INTEGER NOT NULL DEFAULT 1, created_at INTEGER NOT NULL);
      CREATE TABLE app_settings (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL, updated_at INTEGER NOT NULL);

      INSERT INTO goals (id, title, target_date, created_at)
      VALUES ('goal-n61', 'Ethiopian Architecture', '2026-12-31', $createdTs);
      INSERT INTO projects (id, goal_id, title, target_date, created_at, updated_at)
      VALUES ('proj-n61', 'goal-n61', 'AppFlowy Core', '2026-12-15', $createdTs, $updatedTs);
      INSERT INTO tasks (id, title, status, priority, project_id, created_at, updated_at)
      VALUES ('task-n61', 'Verify schema migration', 'in_progress', 'high', 'proj-n61', $createdTs, $updatedTs);
      INSERT INTO calendar_events (id, title, date_iso, location, recurrence, created_at, updated_at)
      VALUES ('evt-n61', 'Design Review', '2026-11-18', 'Addis Ababa', NULL, $createdTs, $updatedTs);
      INSERT INTO financial_categories (id, name, type) VALUES ('cat-other-exp', 'Other Expense', 'expense');
      INSERT INTO accounts_table (id, name, type, sub_type, is_system, opening_balance_cents, opening_balance_date, created_at)
      VALUES ('acc-sys-equity', 'Opening Equity', 'equity', 'opening_equity', 1, 0, NULL, $createdTs),
             ('acc-sys-income', 'Income Equity', 'equity', 'nominal_income', 1, 0, NULL, $createdTs),
             ('acc-sys-expense', 'Expense Equity', 'equity', 'nominal_expense', 1, 0, NULL, $createdTs),
             ('acc-sys-receivable', 'Receivable Control', 'asset', 'receivable', 1, 0, NULL, $createdTs),
             ('acc-sys-payable', 'Payable Control', 'liability', 'payable', 1, 0, NULL, $createdTs),
             ('acc-sys-legacy-offset', 'Legacy Offset', 'equity', 'legacy_clearing', 1, 0, NULL, $createdTs);
      INSERT INTO app_settings (key, value, updated_at)
      VALUES ('initial_seed_completed', 'true', $createdTs),
             ('v6_ledger_migrated', 'true', $createdTs);
    ''');

    final insertNote = rawDb.prepare(
      'INSERT INTO notes ('
      'id, title, content, category, project_id, goal_id, '
      'linked_module, linked_id, tags_json, is_pinned, is_favorite, '
      'is_archived, is_trashed, created_at, updated_at'
      ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);',
    );
    try {
      insertNote.execute(<Object?>[
        'note-rich',
        'Sprint Spec',
        legacyNoteContents['note-rich'],
        'work_projects',
        'proj-n61',
        'goal-n61',
        'tasks',
        'task-n61',
        '["architecture","checklist"]',
        1,
        1,
        0,
        0,
        createdTs,
        updatedTs,
      ]);
      insertNote.execute(<Object?>[
        'note-amharic',
        'የሳምንቱ ዕቅድ',
        legacyNoteContents['note-amharic'],
        'reflection',
        null,
        'goal-n61',
        'calendar',
        'evt-n61',
        '["amharic"]',
        0,
        1,
        1,
        0,
        createdTs + 100,
        updatedTs + 200,
      ]);
      insertNote.execute(<Object?>[
        'note-unsupported',
        'Legacy Edge Constructs',
        legacyNoteContents['note-unsupported'],
        'reference',
        null,
        null,
        null,
        null,
        '[]',
        0,
        0,
        0,
        0,
        createdTs + 200,
        updatedTs + 300,
      ]);
      insertNote.execute(<Object?>[
        'note-trashed',
        'Trashed Draft',
        legacyNoteContents['note-trashed'],
        'general',
        null,
        null,
        null,
        null,
        '["draft"]',
        0,
        0,
        0,
        1,
        createdTs + 300,
        updatedTs + 400,
      ]);
      insertNote.execute(<Object?>[
        'note-already-canonical',
        'Pre-Migrated Canonical',
        canonicalJsonPreMigrated,
        'reference',
        null,
        null,
        null,
        null,
        '[]',
        1,
        0,
        0,
        0,
        createdTs + 400,
        updatedTs + 500,
      ]);
    } finally {
      insertNote.dispose();
    }

    rawDb.execute('PRAGMA user_version = 14;');
  } finally {
    rawDb.dispose();
  }
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage N6.1 — Canonical AppFlowy Document Architecture & Adapter', () {
    test(
      '1. Pure-Dart NoteDocumentCodec and UI DaywellAppFlowyDocumentAdapter support Markdown <-> Document JSON, links, plain text, checklists, Amharic, and malformed/unsupported detection',
      () {
        const markdown = '''# የዕለት ማስታወሻ — Daily Plan

Paragraph with **bold**, *italic*, ~~strike~~, <u>underline</u>, `inline()`, [Daywell](https://daywell.local/docs), and [[Sprint Spec]].

- Bullet parent
  - Nested bullet
1. Ordered step
- [ ] Open checklist
- [x] Done checklist with [[Target Note]]

> Quoted reminder

---

```dart
final ignored = '[[NotALink]]';
```

| Metric | Value |
| --- | --- |
| Status | Ready |''';

        final canonicalJson = NoteDocumentCodec.fromMarkdown(markdown);
        expect(
            NoteDocumentCodec.isCanonicalDocumentJson(canonicalJson), isTrue);

        final decodedMap = jsonDecode(canonicalJson) as Map<String, dynamic>;
        final documentRoot = decodedMap['document'] as Map<String, dynamic>;
        expect(documentRoot['type'], 'page');
        expect(documentRoot['children'], isA<List<dynamic>>());

        // Real appflowy_editor 6.2.0 Document.fromJson / toJson round-trip
        final liveDoc = DaywellAppFlowyDocumentAdapter.fromJson(decodedMap);
        final reSerialized =
            DaywellAppFlowyDocumentAdapter.encodeDocumentJson(liveDoc);
        expect(NoteDocumentCodec.isCanonicalDocumentJson(reSerialized), isTrue);

        // Links & plain text exclude code blocks and JSON wrapper keys
        final extractedLinks =
            DaywellAppFlowyDocumentAdapter.extractInternalLinks(liveDoc);
        expect(
          extractedLinks.map((l) => l.targetTitle).toList(),
          <String>['Sprint Spec', 'Target Note'],
        );

        final plainText = DaywellAppFlowyDocumentAdapter.toPlainText(liveDoc);
        expect(plainText, contains('የዕለት ማስታወሻ — Daily Plan'));
        expect(plainText, contains('Done checklist with Target Note'));
        expect(plainText.contains('"document"'), isFalse);
        expect(plainText.contains('"type"'), isFalse);

        // Checklist state inspection & toggling
        final checklistSummary =
            DaywellAppFlowyDocumentAdapter.inspectChecklists(liveDoc);
        expect(checklistSummary.totalCount, 2);
        expect(checklistSummary.uncheckedCount, 1);
        expect(checklistSummary.checkedCount, 1);
        expect(checklistSummary.items[0].checked, isFalse);
        expect(checklistSummary.items[0].text, 'Open checklist');
        expect(checklistSummary.items[1].checked, isTrue);

        final toggled =
            NoteDocumentCodec.toggleChecklistAtIndex(canonicalJson, 0);
        expect(toggled, isNotNull);
        expect(toggled!.checked, isTrue);
        expect(
          NoteDocumentCodec.inspectChecklists(toggled.content).checkedCount,
          2,
        );

        // Canonical inspection is clean
        final validInspection =
            DaywellAppFlowyDocumentAdapter.inspectContent(canonicalJson);
        expect(validInspection.format, NoteDocumentFormatKind.canonicalJson);
        expect(validInspection.hasUnsupportedContent, isFalse);

        // Malformed document JSON detection & non-dropping fallback
        const malformedDocJson =
            '{"document":{"type":"invalid_root","children":"bad"}}';
        final malformedInspection =
            NoteDocumentCodec.inspectContent(malformedDocJson);
        expect(
          malformedInspection.format,
          NoteDocumentFormatKind.malformedDocumentJson,
        );
        expect(malformedInspection.isMalformed, isTrue);
        expect(malformedInspection.issues, isNotEmpty);

        final recoveredFromMalformed =
            NoteDocumentCodec.ensureDocumentJson(malformedDocJson);
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(recoveredFromMalformed),
          isTrue,
        );
        expect(
          NoteDocumentCodec.isEffectivelyEmpty(recoveredFromMalformed),
          isFalse,
        );
        expect(
          NoteDocumentCodec.extractPreservedMalformedPayloads(
            recoveredFromMalformed,
          ),
          <String>[malformedDocJson],
        );
        expect(
          NoteDocumentCodec.toPlainText(recoveredFromMalformed),
          isEmpty,
        );

        // Unsupported AppFlowy node type & attribute detection
        final unsupportedNodeDocJson = jsonEncode(<String, dynamic>{
          'document': <String, dynamic>{
            'type': 'page',
            'children': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'custom_widget',
                'data': <String, dynamic>{
                  'delta': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'insert': 'Keep this text',
                      'attributes': <String, dynamic>{'font_family': 'Mono'},
                    },
                  ],
                },
              },
            ],
          },
        });
        final unsupportedNodeInspection =
            NoteDocumentCodec.inspectContent(unsupportedNodeDocJson);
        expect(
          unsupportedNodeInspection.format,
          NoteDocumentFormatKind.canonicalJsonWithUnsupportedContent,
        );
        expect(
          unsupportedNodeInspection.unsupportedNodeTypes,
          contains('custom_widget'),
        );
        expect(
          unsupportedNodeInspection.unsupportedAttributes,
          contains('font_family'),
        );
        expect(
          NoteDocumentCodec.toPlainText(unsupportedNodeDocJson),
          'Keep this text',
        );

        // Unsupported Markdown constructs preserved safely without silent drop
        const unsupportedMarkdown = '''#### Deep H4 Heading

![Architecture Diagram](https://example.com/arch.png)

<div class="callout">Legacy HTML wrapper</div>

Reference note[^1]

[^1]: Preserved footnote explanation.''';
        final mdInspection =
            NoteDocumentCodec.inspectContent(unsupportedMarkdown);
        expect(mdInspection.format, NoteDocumentFormatKind.legacyMarkdown);
        expect(
          mdInspection.unsupportedMarkdownConstructs,
          containsAll(<String>[
            'headings_h4_to_h6',
            'images',
            'raw_html_block',
            'footnotes',
          ]),
        );
        final preservedDocJson =
            NoteDocumentCodec.fromMarkdown(unsupportedMarkdown);
        final preservedPlain = NoteDocumentCodec.toPlainText(preservedDocJson);
        expect(preservedPlain, contains('Deep H4 Heading'));
        expect(preservedPlain, contains('Architecture Diagram'));
        expect(preservedPlain, contains('Legacy HTML wrapper'));
        expect(preservedPlain, contains('Preserved footnote explanation.'));
        expect(
          preservedPlain,
          contains('[^1]: Preserved footnote explanation.'),
        );
        expect(
          preservedPlain,
          contains('![Architecture Diagram](https://example.com/arch.png)'),
        );
        expect(
          preservedPlain,
          isNot(contains('([https://example.com/arch.png]')),
        );
        expect(
          NoteDocumentCodec.inspectContent('<!-- comment -->')
              .unsupportedMarkdownConstructs,
          contains('raw_html_block'),
        );
        expect(
          NoteDocumentCodec.inspectContent(
            '<u>Underline</u>\n\n<https://example.com>\n\n```html\n<div>ok</div>\n```',
          ).unsupportedMarkdownConstructs,
          isNot(contains('raw_html_block')),
        );

        // Unsafe link schemes are stripped in DaywellAppFlowyDocumentAdapter while
        // safe https links are preserved.
        final sanitizedDoc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '[Unsafe](javascript:alert(1)) and [Safe](https://daywell.local/path)',
        );
        final sanitizedMd =
            DaywellAppFlowyDocumentAdapter.toMarkdown(sanitizedDoc);
        expect(sanitizedMd, isNot(contains('javascript:')));
        expect(sanitizedMd, contains('[Safe](https://daywell.local/path)'));

        // Empty content and non-AppFlowy JSON strings normalize cleanly without
        // dropping plain text or misclassifying arbitrary JSON as canonical docs.
        final blankCanonical = NoteDocumentCodec.ensureDocumentJson('');
        expect(
            NoteDocumentCodec.isCanonicalDocumentJson(blankCanonical), isTrue);
        expect(NoteDocumentCodec.isEffectivelyEmpty(blankCanonical), isTrue);

        const nonAppFlowyJsonText = '{"foo":"bar"}';
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(nonAppFlowyJsonText),
          isFalse,
        );
        final wrappedJsonText =
            NoteDocumentCodec.ensureDocumentJson(nonAppFlowyJsonText);
        expect(
            NoteDocumentCodec.isCanonicalDocumentJson(wrappedJsonText), isTrue);
        expect(
          NoteDocumentCodec.toPlainText(wrappedJsonText),
          nonAppFlowyJsonText,
        );

        // Live EditorState works directly over Document built from canonical JSON
        final editorState = EditorState(document: liveDoc);
        expect(editorState.document.root.children.isNotEmpty, isTrue);
        editorState.dispose();
      },
    );
  });

  group(
      'Stage N6.1 — SQLite v14 -> v15 Migration, Consumers & Exchange Boundaries',
      () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('daywell_n61_migration_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      '2. Real v14 SQLite database upgrades transactionally & idempotently to v15 converting legacy Markdown to AppFlowy JSON while preserving all metadata and rolling back atomically on failure',
      () async {
        const legacyRich = '''## Checklist Header

- [x] Migrated completed task
- [ ] Migrated open task [[Pre-Migrated Canonical]]

1. Parent item
  - Child nested item

[External Docs](https://daywell.local)

| Col A | Col B |
| --- | --- |
| Val 1 | Val 2 |

```sql
SELECT id FROM notes;
```''';
        const legacyAmharic = 'ሰላም! የ[[Sprint Spec]] ማስታወሻ\n\n- [ ] የዕለት ተግባር';
        const legacyUnsupported =
            '![Chart](https://example.com/chart.png)\n\n[^f1]: Keep footnote text';
        const legacyTrashed = 'Deleted body with [[Sprint Spec]]';
        final preCanonical =
            NoteDocumentCodec.fromMarkdown('Already canonical **v15** body.');

        final legacyContents = <String, String>{
          'note-rich': legacyRich,
          'note-amharic': legacyAmharic,
          'note-unsupported': legacyUnsupported,
          'note-trashed': legacyTrashed,
        };

        // Failure path rolls back atomically keeping v14 and raw Markdown intact
        final failDbFile = File(p.join(tempDir.path, 'v14_rollback.sqlite'));
        _seedRawV14Database(
          failDbFile,
          legacyNoteContents: legacyContents,
          canonicalJsonPreMigrated: preCanonical,
        );
        final failingDb = _FailingV15Database(NativeDatabase(failDbFile));
        await expectLater(
          failingDb.ensureInitialized(),
          throwsA(isA<StateError>()),
        );
        await failingDb.close();

        final rawVerifyFail = sqlite3.open(failDbFile.path);
        try {
          expect(
            rawVerifyFail.select('PRAGMA user_version;').single['user_version'],
            14,
          );
          final richRow = rawVerifyFail
              .select("SELECT content FROM notes WHERE id = 'note-rich';")
              .single;
          expect(richRow['content'], legacyRich);
        } finally {
          rawVerifyFail.dispose();
        }

        // Successful v14 -> v15 upgrade
        final dbFile = File(p.join(tempDir.path, 'v14_to_v15.sqlite'));
        _seedRawV14Database(
          dbFile,
          legacyNoteContents: legacyContents,
          canonicalJsonPreMigrated: preCanonical,
        );

        final db = AppDatabase(NativeDatabase(dbFile));
        await db.ensureInitialized();

        expect(
          (await db.customSelect('PRAGMA user_version').get())
              .single
              .read<int>('user_version'),
          17,
        );
        expect(
          await db.customSelect('PRAGMA foreign_key_check').get(),
          isEmpty,
        );

        final notesRepo = DriftNotesRepository(db);
        final allNotes = await notesRepo.getNotes(
          includeArchived: true,
          includeTrashed: true,
        );
        expect(allNotes.length, 5);
        for (final note in allNotes) {
          expect(
            NoteDocumentCodec.isCanonicalDocumentJson(note.content),
            isTrue,
            reason: 'Expected ${note.id} to be canonical AppFlowy JSON',
          );
        }

        final rich = allNotes.firstWhere((n) => n.id == 'note-rich');
        expect(rich.title, 'Sprint Spec');
        expect(rich.category, 'work_projects');
        expect(rich.projectId, 'proj-n61');
        expect(rich.goalId, 'goal-n61');
        expect(rich.linkedModule, 'tasks');
        expect(rich.linkedId, 'task-n61');
        expect(rich.tags, const <String>['architecture', 'checklist']);
        expect(rich.isPinned, isTrue);
        expect(rich.isFavorite, isTrue);
        expect(rich.isArchived, isFalse);
        expect(rich.isTrashed, isFalse);
        expect(
          rich.createdAt,
          DateTime.fromMillisecondsSinceEpoch(1793520000 * 1000, isUtc: true),
        );
        expect(
          rich.updatedAt,
          DateTime.fromMillisecondsSinceEpoch(1794304800 * 1000, isUtc: true),
        );

        final richChecklists =
            NoteDocumentCodec.inspectChecklists(rich.content);
        expect(richChecklists.totalCount, 2);
        expect(richChecklists.items[0].checked, isTrue);
        expect(richChecklists.items[1].checked, isFalse);
        final richMarkdown = NoteDocumentCodec.toMarkdown(rich.content);
        expect(
            richMarkdown, contains('[External Docs](https://daywell.local)'));
        expect(richMarkdown, contains('[[Pre-Migrated Canonical]]'));
        expect(richMarkdown, contains('| Col A | Col B |'));
        expect(richMarkdown, contains('SELECT id FROM notes;'));

        final amharic = allNotes.firstWhere((n) => n.id == 'note-amharic');
        expect(amharic.title, 'የሳምንቱ ዕቅድ');
        expect(amharic.isArchived, isTrue);
        expect(amharic.isFavorite, isTrue);
        expect(amharic.linkedModule, 'calendar');
        expect(amharic.linkedId, 'evt-n61');
        expect(
          NoteDocumentCodec.toPlainText(amharic.content),
          contains('የዕለት ተግባር'),
        );

        final unsupported =
            allNotes.firstWhere((n) => n.id == 'note-unsupported');
        final unsupportedPlain =
            NoteDocumentCodec.toPlainText(unsupported.content);
        expect(unsupportedPlain, contains('Keep footnote text'));
        expect(unsupportedPlain, contains('[^f1]: Keep footnote text'));
        expect(
          unsupportedPlain,
          contains('![Chart](https://example.com/chart.png)'),
        );
        expect(
          unsupportedPlain,
          isNot(contains('([https://example.com/chart.png]')),
        );

        final trashed = allNotes.firstWhere((n) => n.id == 'note-trashed');
        expect(trashed.isTrashed, isTrue);
        expect(
          NoteDocumentCodec.toPlainText(trashed.content),
          contains('Deleted body'),
        );

        // Pre-canonical row stayed byte-identical (no double-conversion)
        final preMigratedAfter =
            allNotes.firstWhere((n) => n.id == 'note-already-canonical');
        expect(preMigratedAfter.content, preCanonical);

        final firstPassSnapshots = <String, String>{
          for (final n in allNotes) n.id: n.content,
        };
        await db.close();

        // Idempotent reopen on v15 keeps exact JSON byte-for-byte
        final reopened = AppDatabase(NativeDatabase(dbFile));
        await reopened.ensureInitialized();
        final reopenedNotes = await DriftNotesRepository(reopened).getNotes(
          includeArchived: true,
          includeTrashed: true,
        );
        for (final note in reopenedNotes) {
          expect(note.content, firstPassSnapshots[note.id]);
        }
        await reopened.close();
      },
    );

    test(
      '3. Consumers (Search, Preview snippets, Backlinks, Markdown Export, Task/Note write paths) consume canonical AppFlowy JSON cleanly without leaking raw JSON structure',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        addTearDown(db.close);

        final notesRepo = DriftNotesRepository(db);
        final searchRepo = DriftSearchRepository(db);
        final notesCtrl = NotesController(repository: notesRepo);
        addTearDown(notesCtrl.dispose);

        // Creating via TaskNotesHelper / NotesController with Markdown input stores canonical JSON
        final targetNote = await notesCtrl.createNote(
          id: 'note-target',
          title: 'Daywell Architecture',
          content: 'Core milestones and **offline** guarantees.',
          category: 'reference',
        );
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(targetNote.content),
          isTrue,
        );

        final sampleTask = TaskEntity(
          id: 'task-1',
          title: 'Audit Search Index',
        );
        final linkedNote = await notesCtrl.createNote(
          title: TaskNotesHelper.buildDefaultTaskNoteTitle(sampleTask),
          content:
              'Verify [[Daywell Architecture]] and checklists.\n\n- [ ] Run FTS check',
          category: 'general',
          linkedModule: NoteEntity.taskLinkModule,
          linkedId: sampleTask.id,
        );
        expect(NoteDocumentCodec.isCanonicalDocumentJson(linkedNote.content),
            isTrue);

        // Search matches body text, excludes JSON syntax keys, and renders clean snippet
        final bodyMatches = await searchRepo.searchAll(
          'checklists',
          entityFilter: 'note',
        );
        expect(bodyMatches.length, 1);
        expect(bodyMatches.single.id, linkedNote.id);
        expect(bodyMatches.single.snippet,
            contains('Verify Daywell Architecture'));
        expect(bodyMatches.single.snippet!.contains('"document"'), isFalse);
        expect(bodyMatches.single.snippet!.contains('{'), isFalse);

        // Querying JSON internal structure tokens must NOT match canonical JSON body
        final jsonLeakSearch = await searchRepo.searchAll(
          'paragraph',
          entityFilter: 'note',
        );
        expect(jsonLeakSearch, isEmpty);

        // Preview card summary & backlinks operate cleanly on canonical JSON
        final preview =
            NoteDomainHelpers.buildContentPreview(linkedNote.content);
        expect(preview, contains('Verify Daywell Architecture'));
        expect(preview.contains('"document"'), isFalse);

        final backlinks = NoteLinksDomain.findBacklinks(
          targetNote,
          notesCtrl.state.notes,
        );
        expect(backlinks.length, 1);
        expect(backlinks.single.note.id, linkedNote.id);
        expect(backlinks.single.snippet, contains('Daywell Architecture'));

        // Markdown export serializes canonical AppFlowy JSON into clean .md
        final exportedMd = NoteMarkdownExportHelper.buildExport(linkedNote);
        expect(exportedMd.ok, isTrue);
        expect(
          exportedMd.markdownContent,
          contains('- [ ] Run FTS check'),
        );
        expect(exportedMd.markdownContent.contains('"document"'), isFalse);
      },
    );

    test(
      '4. .daywell encrypted backup preserves canonical JSON losslessly, normalizes legacy Markdown backups on restore, and Web exchange exports project to clean Markdown',
      () async {
        final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
        final supportDir = Directory(p.join(tempDir.path, 'support'))
          ..createSync();
        final db = AppDatabase(NativeDatabase.memory());
        final appState = AppStateManager(
          db: db,
          recoveryExporter: RawDatabaseRecoveryExporter(
            documentsDirProvider: () async => docsDir,
            supportDirProvider: () async => supportDir,
          ),
          notificationService: _NoOpNotificationService(),
        );
        addTearDown(() async {
          if (!appState.isDisposed) {
            await appState.disposeAsync();
          }
        });
        await appState.initialize();

        await appState.notesController.createNote(
          id: 'note-web-boundary',
          title: 'Boundary Check',
          content: '## Summary\n\n- [x] Ethiopian ፊደል [[Reference]]',
        );

        // Lossless .daywell snapshot export keeps canonical AppFlowy JSON
        final fullSnapshotJson =
            await SharedFoundationBridge.exportCanonicalSnapshotJson(appState);
        final fullSnapshot =
            jsonDecode(fullSnapshotJson) as Map<String, dynamic>;
        expect(fullSnapshot['databaseSchemaVersion'], 17);
        final exportedNote =
            (fullSnapshot['notes'] as List).cast<Map<String, dynamic>>().single;
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            exportedNote['content'] as String,
          ),
          isTrue,
        );

        // Web exchange snapshot translates AppFlowy JSON -> clean Markdown
        final webExchangeJson =
            await SharedFoundationBridge.exportForWebExchangeJson(appState);
        final webExchange = jsonDecode(webExchangeJson) as Map<String, dynamic>;
        final webNote =
            (webExchange['notes'] as List).cast<Map<String, dynamic>>().single;
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            webNote['content'] as String,
          ),
          isFalse,
        );
        expect(
          webNote['content'],
          '## Summary\n\n- [x] Ethiopian ፊደል [[Reference]]',
        );

        final syncJson = SharedFoundationBridge.exportToCanonicalJson(appState);
        final syncDecoded = jsonDecode(syncJson) as Map<String, dynamic>;
        final syncNote =
            (syncDecoded['notes'] as List).cast<Map<String, dynamic>>().single;
        expect(
          syncNote['content'],
          '## Summary\n\n- [x] Ethiopian ፊደል [[Reference]]',
        );

        // Encrypted .daywell restore of a legacy v12 snapshot with Markdown notes
        // upgrades restored Notes.content into canonical AppFlowy Document JSON.
        final legacyV12Backup = Map<String, dynamic>.from(fullSnapshot)
          ..['databaseSchemaVersion'] = 12
          ..['notes'] = <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'note-legacy-restore',
              'title': 'Restored Legacy Note',
              'content': '# Legacy Header\n\n- [ ] Restored item',
              'category': 'general',
              'tags': const <String>['backup'],
              'isPinned': true,
              'isFavorite': false,
              'isArchived': false,
              'isTrashed': false,
              'createdAt': '2026-11-01T08:00:00.000Z',
              'updatedAt': '2026-11-10T10:00:00.000Z',
            },
          ];

        final enc = EncryptionBackupService();
        final envelope = await enc.encryptDatabasePayload(
          rawDatabaseJson: jsonEncode(legacyV12Backup),
          passphrase: 'DaywellN61BackupPass!',
          schemaVersion: 5,
        );
        final decrypted = jsonDecode(
          await enc.decryptDatabasePayload(
            encryptedEnvelopeJson: envelope,
            passphrase: 'DaywellN61BackupPass!',
          ),
        ) as Map<String, dynamic>;

        final targetDb = AppDatabase(NativeDatabase.memory());
        await targetDb.ensureInitialized();
        addTearDown(targetDb.close);

        final report = await DatabasePersistenceCoordinator(targetDb)
            .importSnapshotDetailed(decrypted);
        expect(report.diagnostics, isEmpty);

        final restored = await DriftNotesRepository(targetDb)
            .getNoteById('note-legacy-restore');
        expect(restored, isNotNull);
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(restored!.content),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(restored.content),
          '# Legacy Header\n\n- [ ] Restored item',
        );
        expect(restored.isPinned, isTrue);
        expect(restored.tags, const <String>['backup']);
      },
    );

    testWidgets(
      '5. Reading and editing widgets open migrated canonical JSON notes and persist edits as canonical AppFlowy JSON',
      (WidgetTester tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final ctrl = NotesController(repository: DriftNotesRepository(db));

        try {
          await ctrl.createNote(
            id: 'note-ui-n61',
            title: 'Widget Migration Check',
            content: '- [ ] Toggle me in reading view',
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: NotesView(controller: ctrl),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Widget Migration Check'));
          await tester.pumpAndSettle();
          expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
          expect(
            tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
            isFalse,
          );

          await tester.tap(find.byTooltip('Mark item complete'));
          await tester.pump(const Duration(milliseconds: 700));
          await tester.pumpAndSettle();

          final persisted =
              await DriftNotesRepository(db).getNoteById('note-ui-n61');
          expect(
            NoteDocumentCodec.isCanonicalDocumentJson(persisted?.content),
            isTrue,
          );
          expect(
            NoteDocumentCodec.inspectChecklists(persisted?.content)
                .checkedCount,
            1,
          );

          await tester.tap(find.text('Edit text'));
          await tester.pumpAndSettle();
          expect(find.byType(AppFlowyEditor), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 20));
          ctrl.dispose();
          await db.close();
        }
      },
    );
  });
}
