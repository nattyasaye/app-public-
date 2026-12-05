import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/shared_foundation_bridge.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/data/repositories/calendar_repository.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/data/repositories/projects_repository.dart';
import 'package:personal_management_app/data/repositories/search_repository.dart';
import 'package:personal_management_app/data/repositories/tasks_repository.dart';
import 'package:personal_management_app/domain/notes/calendar_notes_helpers.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/domain/notes/note_helpers.dart';
import 'package:personal_management_app/domain/notes/note_links.dart';
import 'package:personal_management_app/domain/notes/note_markdown_export.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/domain/notes/project_notes_helpers.dart';
import 'package:personal_management_app/domain/notes/task_notes_helpers.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';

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

void main() {
  configureSqliteForHostTests();

  group('Stage N6.5 — Complete AppFlowy Notes Integration & Retirement Guard',
      () {
    test(
        'obsolete Flutter Markdown note parser/formatter domain files remain retired',
        () {
      expect(
        File('lib/domain/notes/note_markdown.dart').existsSync() ||
            File('flutter_app/lib/domain/notes/note_markdown.dart')
                .existsSync(),
        isFalse,
      );
      expect(
        File('lib/domain/notes/note_editor_formatting.dart').existsSync() ||
            File('flutter_app/lib/domain/notes/note_editor_formatting.dart')
                .existsSync(),
        isFalse,
      );
    });

    test(
        'Search, Previews, Links, Checklists, and Empty Detection operate cleanly on canonical AppFlowy JSON without structure leakage',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      addTearDown(db.close);

      final notesRepo = DriftNotesRepository(db);
      final tasksRepo = DriftTasksRepository(db);
      final projectsRepo = DriftProjectsRepository(db);
      final calendarRepo = DriftCalendarRepository(db);
      final searchRepo = DriftSearchRepository(db);
      final notesCtrl = NotesController(repository: notesRepo);
      addTearDown(notesCtrl.dispose);

      final project = await projectsRepo.createProject(
        ProjectEntity(
          id: 'proj-n65',
          title: 'Daywell Knowledge Hub',
        ),
      );
      final task = await tasksRepo.createTask(
        TaskEntity(
          id: 'task-n65',
          title: 'Audit Notes Integration',
          description: 'Ensure canonical JSON everywhere.',
          projectId: project.id,
        ),
      );
      final event = await calendarRepo.createEvent(
        CalendarEventEntity(
          id: 'evt-n65',
          title: 'Architecture Sync',
          dateIso: '2026-11-20',
        ),
      );

      final blankNote = await notesCtrl.createNote(
        id: 'note-blank-n65',
        title: 'Blank Canvas',
        content: '',
      );
      expect(
        NoteDocumentCodec.isCanonicalDocumentJson(blankNote.content),
        isTrue,
      );
      expect(NoteDomainHelpers.isContentBlank(blankNote.content), isTrue);
      expect(NoteDomainHelpers.buildContentPreview(blankNote.content), '');

      final targetNote = await notesCtrl.createNote(
        id: 'note-target-n65',
        title: 'Addis Planning',
        content: '## Core Focus\n\nKeep offline integrity.',
        category: 'reference',
      );
      expect(
        NoteDocumentCodec.isCanonicalDocumentJson(targetNote.content),
        isTrue,
      );

      final taskNote = await notesCtrl.createNote(
        id: 'note-task-n65',
        title: TaskNotesHelper.buildDefaultTaskNoteTitle(task),
        content:
            'Review [[Addis Planning]] and **milestones**.\n\n- [ ] Verify search\n- [x] Ship AppFlowy\n```\n[[Addis Planning]]\n```',
        category: 'learning',
        projectId: project.id,
        linkedModule: NoteEntity.taskLinkModule,
        linkedId: task.id,
        tags: const <String>['Architecture', 'Offline'],
      );
      expect(
        NoteDocumentCodec.isCanonicalDocumentJson(taskNote.content),
        isTrue,
      );
      expect(NoteDomainHelpers.isContentBlank(taskNote.content), isFalse);

      final eventNote = await notesCtrl.createNote(
        id: 'note-event-n65',
        title: CalendarNotesHelper.buildDefaultEventNoteTitle(event),
        content: 'የሳምንቱ ዕቅድ ከ[[Addis Planning]] ጋር',
        linkedModule: NoteEntity.calendarLinkModule,
        linkedId: event.id,
      );
      expect(
        NoteDocumentCodec.isCanonicalDocumentJson(eventNote.content),
        isTrue,
      );

      // Cross-module previews never leak raw AppFlowy JSON or Markdown markers
      final taskPreview =
          TaskNotesHelper.buildContentPreview(taskNote.content);
      final projectPreview =
          ProjectNotesHelper.buildContentPreview(taskNote.content);
      final eventPreview =
          CalendarNotesHelper.buildContentPreview(eventNote.content);
      expect(taskPreview, contains('Review Addis Planning and milestones.'));
      expect(taskPreview, isNot(contains('"document"')));
      expect(taskPreview, isNot(contains('"paragraph"')));
      expect(taskPreview, isNot(contains('**')));
      expect(projectPreview, taskPreview);
      expect(eventPreview, contains('የሳምንቱ ዕቅድ'));
      expect(eventPreview, isNot(contains('"delta"')));

      // Search matches readable prose, tags, Amharic text, project title, and calendar event title,
      // while NEVER matching raw AppFlowy JSON wrapper keys.
      for (final forbiddenStructureQuery in const <String>[
        'paragraph',
        'children',
        'delta',
        'todo_list',
        'todo',
      ]) {
        final structuralMatches = await searchRepo.searchAll(
          forbiddenStructureQuery,
          entityFilter: 'note',
        );
        expect(
          structuralMatches,
          isEmpty,
          reason: 'Unexpected JSON key match for "$forbiddenStructureQuery"',
        );
      }

      // Note: "page" or "document" must also not match canonical wrappers
      expect(
        await searchRepo.searchAll('document', entityFilter: 'note'),
        isEmpty,
      );
      expect(
        await searchRepo.searchAll('page', entityFilter: 'note'),
        isEmpty,
      );

      final proseMatches =
          await searchRepo.searchAll('milestones', entityFilter: 'note');
      expect(proseMatches.map((r) => r.id).toList(), <String>[taskNote.id]);
      expect(proseMatches.single.snippet, isNot(contains('{')));
      expect(proseMatches.single.snippet, isNot(contains('"document"')));

      final projectSearch = await searchRepo.searchAll(
        'Daywell Knowledge Hub',
        entityFilter: 'note',
      );
      expect(projectSearch.map((r) => r.id).toList(), <String>[taskNote.id]);

      final eventSearch = await searchRepo.searchAll(
        'Architecture Sync',
        entityFilter: 'note',
      );
      expect(eventSearch.map((r) => r.id).toList(), <String>[eventNote.id]);

      final amharicSearch =
          await searchRepo.searchAll('የሳምንቱ', entityFilter: 'note');
      expect(amharicSearch.map((r) => r.id).toList(), <String>[eventNote.id]);

      // Malformed AppFlowy JSON payload must not expose structure keys to search or previews
      const malformedPayload =
          '{"document":{"type":"page","children":[{"type":"paragraph","data":{"delta":[{"insert":"Recovered prose"}]}}]';
      expect(
        NoteDomainHelpers.matchesNoteSearchQuery(
          title: 'Mal',
          content: malformedPayload,
          category: 'general',
          tags: const <String>[],
          rawQuery: 'paragraph',
        ),
        isFalse,
      );
      expect(
        NoteDomainHelpers.matchesNoteSearchQuery(
          title: 'Mal',
          content: malformedPayload,
          category: 'general',
          tags: const <String>[],
          rawQuery: 'Recovered prose',
        ),
        isTrue,
      );
      expect(
        NoteDomainHelpers.buildContentPreview(malformedPayload),
        'Recovered prose',
      );

      // Internal links & backlinks respect code block exclusion and emit clean snippets
      final backlinks = NoteLinksDomain.findBacklinks(
        targetNote,
        notesCtrl.state.notes,
      );
      expect(backlinks.length, 2);
      final taskBacklink =
          backlinks.firstWhere((b) => b.note.id == taskNote.id);
      expect(taskBacklink.linkCount, 1); // Fenced code block link excluded
      expect(taskBacklink.snippet, contains('Review Addis Planning'));
      expect(taskBacklink.snippet, isNot(contains('"document"')));

      // Checklist inspection & toggling preserves canonical JSON
      final summary = NoteDocumentCodec.inspectChecklists(taskNote.content);
      expect(summary.totalCount, 2);
      expect(summary.uncheckedCount, 1);
      expect(summary.checkedCount, 1);

      final toggled =
          NoteDocumentCodec.toggleChecklistAtIndex(taskNote.content, 0);
      expect(toggled, isNotNull);
      expect(
        NoteDocumentCodec.isCanonicalDocumentJson(toggled!.content),
        isTrue,
      );
      expect(
        NoteDocumentCodec.inspectChecklists(toggled.content).checkedCount,
        2,
      );

      // Dashboard recent notes summary excludes blank/raw JSON leakage
      final dashboardSummary =
          NoteDomainHelpers.buildDashboardRecentNotesSummary(
        notesCtrl.state.notes,
      );
      expect(dashboardSummary.totalActiveCount, 4);
      for (final n in dashboardSummary.recentNotes) {
        expect(NoteDocumentCodec.isCanonicalDocumentJson(n.content), isTrue);
        expect(
          NoteDomainHelpers.buildContentPreview(n.content)
              .contains('"document"'),
          isFalse,
        );
      }

      // Duplication retains canonical AppFlowy JSON cleanly
      final copy = await notesCtrl.duplicateNote(taskNote.id);
      expect(copy, isNotNull);
      expect(NoteDocumentCodec.isCanonicalDocumentJson(copy!.content), isTrue);
      expect(
        NoteDocumentCodec.toPlainText(copy.content),
        NoteDocumentCodec.toPlainText(taskNote.content),
      );

      // Markdown .md export converts canonical AppFlowy JSON to clean UTF-8 Markdown
      final exported = NoteMarkdownExportHelper.buildExport(taskNote);
      expect(exported.ok, isTrue);
      expect(exported.markdownContent, contains('# Audit Notes Integration'));
      expect(exported.markdownContent, contains('- [ ] Verify search'));
      expect(exported.markdownContent, isNot(contains('"document"')));
    });

    test(
        'Backup, Restore, and Web Exchange preserve canonical JSON losslessly while projecting Markdown safely at exchange boundaries',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('daywell_n65_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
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

      const markdownInput =
          '## Quarterly Plan\n\n| Area | Status |\n| --- | --- |\n| Notes | Ready |\n\n- [x] Ship [[Next Step]]';
      final created = await appState.notesController.createNote(
        id: 'note-backup-n65',
        title: 'Backup Fidelity',
        content: markdownInput,
        category: 'reference',
      );
      expect(NoteDocumentCodec.isCanonicalDocumentJson(created.content), isTrue);

      // Full SQLite snapshot preserves canonical JSON (including table nodes)
      final fullSnapshot =
          await DatabasePersistenceCoordinator(db).exportSnapshot();
      final fullNotes =
          (fullSnapshot['notes'] as List).cast<Map<String, dynamic>>();
      expect(
        NoteDocumentCodec.isCanonicalDocumentJson(
          fullNotes.single['content'] as String,
        ),
        isTrue,
      );

      // Web exchange projects canonical JSON -> Markdown without leaking AppFlowy JSON
      final webExchangeJson =
          await SharedFoundationBridge.exportForWebExchangeJson(appState);
      final webExchange =
          jsonDecode(webExchangeJson) as Map<String, dynamic>;
      final webNotes =
          (webExchange['notes'] as List).cast<Map<String, dynamic>>();
      expect(
        NoteDocumentCodec.isCanonicalDocumentJson(
          webNotes.single['content'] as String,
        ),
        isFalse,
      );
      expect(webNotes.single['content'], contains('| Area | Status |'));
      expect(webNotes.single['content'], contains('- [x] Ship [[Next Step]]'));

      // Restore into fresh DB preserves canonical AppFlowy JSON losslessly
      final restoreDb = AppDatabase(NativeDatabase.memory());
      await restoreDb.ensureInitialized();
      addTearDown(restoreDb.close);

      final report = await DatabasePersistenceCoordinator(restoreDb)
          .importSnapshotDetailed(fullSnapshot);
      expect(report.diagnostics, isEmpty);

      final restored = await DriftNotesRepository(restoreDb)
          .getNoteById('note-backup-n65');
      expect(restored, isNotNull);
      expect(restored!.content, created.content);
    });

    testWidgets(
      'Malformed AppFlowy JSON with zero inserts, partial delta inserts, or mixed corrupt nodes never leaks raw JSON to editor, previews, search, cross-module helpers, or export while preserving rawPayload',
      (WidgetTester tester) async {
        const truncatedJsonWithProse =
            '{"document":{"type":"page","children":[{"type":"paragraph","data":{"delta":[{"insert":"Recovered prose"}]}}]';
        final ensuredTruncated = NoteDocumentCodec.ensureDocumentJson(
          truncatedJsonWithProse,
        );
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(ensuredTruncated),
          isTrue,
        );
        expect(
          NoteDocumentCodec.isEffectivelyEmpty(ensuredTruncated),
          isFalse,
        );
        expect(
          NoteDocumentCodec.toPlainText(ensuredTruncated),
          'Recovered prose',
        );
        expect(
          NoteDocumentCodec.toMarkdown(ensuredTruncated),
          'Recovered prose',
        );
        expect(
          NoteDocumentCodec.extractPreservedMalformedPayloads(ensuredTruncated),
          <String>[truncatedJsonWithProse],
        );
        expect(
          NoteDocumentCodec.inspectContent(ensuredTruncated)
              .hasRecoveredMalformedPayload,
          isTrue,
        );

        const mixedStructuredJson =
            '{"document":{"type":"page","children":[{"type":"heading","data":{"level":1,"delta":[{"insert":"Kept Heading"}]}},{"type":"paragraph","data":{"delta":[{"insert":123}]}}]}}';
        final ensuredMixed = NoteDocumentCodec.ensureDocumentJson(
          mixedStructuredJson,
        );
        expect(NoteDocumentCodec.isCanonicalDocumentJson(ensuredMixed), isTrue);
        expect(NoteDocumentCodec.toPlainText(ensuredMixed), 'Kept Heading');
        expect(NoteDocumentCodec.toMarkdown(ensuredMixed), '# Kept Heading');
        expect(
          NoteDocumentCodec.extractPreservedMalformedPayloads(ensuredMixed),
          <String>[mixedStructuredJson],
        );

        final decoded = DaywellAppFlowyDocumentAdapter.decodeDocument(
          truncatedJsonWithProse,
        );
        expect(
          DaywellAppFlowyDocumentAdapter.toPlainText(decoded),
          'Recovered prose',
        );
        expect(
          DaywellAppFlowyMarkdownCodec.encode(decoded),
          'Recovered prose',
        );

        const malformedZeroInserts =
            '{"document":{"type":"page","children":"bad"}}';
        final preservedZeroInserts = NoteDocumentCodec.ensureDocumentJson(
          malformedZeroInserts,
        );
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(preservedZeroInserts),
          isTrue,
        );
        expect(
          NoteDocumentCodec.isEffectivelyEmpty(preservedZeroInserts),
          isFalse,
        );
        expect(NoteDocumentCodec.toPlainText(preservedZeroInserts), isEmpty);
        expect(NoteDocumentCodec.toMarkdown(preservedZeroInserts), isEmpty);
        expect(
          NoteDomainHelpers.buildContentPreview(preservedZeroInserts),
          isEmpty,
        );
        expect(
          TaskNotesHelper.buildContentPreview(preservedZeroInserts),
          isEmpty,
        );
        expect(
          ProjectNotesHelper.buildContentPreview(preservedZeroInserts),
          isEmpty,
        );
        expect(
          CalendarNotesHelper.buildContentPreview(preservedZeroInserts),
          isEmpty,
        );
        expect(
          NoteDocumentCodec.extractPreservedMalformedPayloads(
            preservedZeroInserts,
          ),
          <String>[malformedZeroInserts],
        );
        expect(
          NoteDocumentCodec.ensureDocumentJson(preservedZeroInserts),
          preservedZeroInserts,
        );

        final fixture = await tester.runAsync(() async {
          final db = AppDatabase(NativeDatabase.memory());
          await db.ensureInitialized();
          final now = DateTime.now().toUtc();
          await db.into(db.notes).insert(
                NotesCompanion.insert(
                  id: 'note-malformed-prose-n66',
                  title: 'Truncated Recovery Note',
                  content: truncatedJsonWithProse,
                  createdAt: now,
                  updatedAt: now,
                ),
              );
          await db.into(db.notes).insert(
                NotesCompanion.insert(
                  id: 'note-malformed-zero-n66',
                  title: 'Zero Insert Recovery Note',
                  content: malformedZeroInserts,
                  createdAt: now,
                  updatedAt: now,
                ),
              );
          final searchMatches = await DriftSearchRepository(db).searchAll(
            'document',
            entityFilter: 'note',
          );
          expect(searchMatches, isEmpty);
          final repo = DriftNotesRepository(db);
          final ctrl = NotesController(repository: repo);
          await ctrl.loadNotes();
          return (db: db, ctrl: ctrl);
        });
        final data = fixture!;
        addTearDown(() async {
          await tester.runAsync(() async {
            data.ctrl.dispose();
            await data.db.close();
          });
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: NotesView(controller: data.ctrl),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Truncated Recovery Note'));
        await tester.pumpAndSettle();

        expect(find.text('Recovered malformed note document'), findsOneWidget);
        expect(find.text('Recovered unparsed note block'), findsOneWidget);
        expect(
          find.textContaining('Recovered prose', findRichText: true),
          findsOneWidget,
        );
        expect(
          find.textContaining('"document"', findRichText: true),
          findsNothing,
        );

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Zero Insert Recovery Note'));
        await tester.pumpAndSettle();

        expect(find.text('Recovered malformed note document'), findsOneWidget);
        expect(find.text('Recovered unparsed note block'), findsOneWidget);
        expect(
          find.textContaining('"document"', findRichText: true),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
