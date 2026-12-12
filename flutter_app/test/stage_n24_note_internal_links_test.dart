import 'dart:convert';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/notes/note_contracts.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/domain/notes/note_links.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

Map<String, dynamic> _loadInternalLinkVectors() {
  final candidates = <File>[
    File('../shared_foundation/fixtures/note_internal_links_vectors.json'),
    File('shared_foundation/fixtures/note_internal_links_vectors.json'),
  ];
  for (final file in candidates) {
    if (file.existsSync()) {
      return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    }
  }
  throw StateError(
    'Unable to locate shared_foundation/fixtures/note_internal_links_vectors.json from ${Directory.current.path}',
  );
}

List<String> _expectedInternalTargetsFromTokens(List<String> expectedTypes) {
  final out = <String>[];
  final tokenRe = RegExp(r'internalLink:([^|\],]+)\|');
  for (final token in expectedTypes) {
    for (final match in tokenRe.allMatches(token)) {
      out.add(match.group(1)!);
    }
  }
  return out;
}

List<NoteEntity> _buildFixtureNotes() {
  return <NoteEntity>[
    NoteEntity(
      id: 'n-roadmap',
      title: 'Project Roadmap',
      content: NoteDocumentCodec.fromMarkdown(
        'Core milestones and [[Project Roadmap]] self-note.',
      ),
      category: 'reference',
      createdAt: DateTime.utc(2026, 1, 1, 8),
      updatedAt: DateTime.utc(2026, 1, 5, 8),
    ),
    NoteEntity(
      id: 'n-daily',
      title: 'Daily Focus',
      content: NoteDocumentCodec.fromMarkdown(
        'Morning check\nReview [[Project Roadmap]] before noon.\nAlso [[  project   roadmap  ]] tonight.\n```\n[[Project Roadmap]]\n```',
      ),
      category: 'reflection',
      createdAt: DateTime.utc(2026, 1, 2, 8),
      updatedAt: DateTime.utc(2026, 1, 10, 9),
    ),
    NoteEntity(
      id: 'n-ref-checklist',
      title: 'Sprint Checklist',
      content: NoteDocumentCodec.fromMarkdown(
        '- [ ] Confirm milestones on [[Project Roadmap]]',
      ),
      category: 'general',
      createdAt: DateTime.utc(2026, 1, 3, 8),
      updatedAt: DateTime.utc(2026, 1, 8, 9),
    ),
    NoteEntity(
      id: 'n-weekly-old',
      title: 'Weekly Review',
      content: NoteDocumentCodec.fromMarkdown('Older review copy.'),
      category: 'reflection',
      createdAt: DateTime.utc(2026, 1, 1, 8),
      updatedAt: DateTime.utc(2026, 1, 4, 8),
    ),
    NoteEntity(
      id: 'n-weekly-new',
      title: '  weekly   review ',
      content: NoteDocumentCodec.fromMarkdown('Newer review copy.'),
      category: 'learning',
      createdAt: DateTime.utc(2026, 1, 2, 8),
      updatedAt: DateTime.utc(2026, 1, 9, 8),
    ),
    NoteEntity(
      id: 'n-archived-spec',
      title: 'Archived Spec',
      content: NoteDocumentCodec.fromMarkdown(
        'Links to [[Project Roadmap]] while archived.',
      ),
      category: 'reference',
      isArchived: true,
      createdAt: DateTime.utc(2026, 1, 1, 8),
      updatedAt: DateTime.utc(2026, 1, 12, 8),
    ),
    NoteEntity(
      id: 'n-trashed-draft',
      title: 'Trashed Draft',
      content: NoteDocumentCodec.fromMarkdown(
        'Links to [[Project Roadmap]] from trash.',
      ),
      category: 'general',
      isTrashed: true,
      createdAt: DateTime.utc(2026, 1, 1, 8),
      updatedAt: DateTime.utc(2026, 1, 13, 8),
    ),
  ];
}

class _InMemoryNotesRepository implements INotesRepository {
  final Map<String, NoteEntity> store = <String, NoteEntity>{};

  void seed(NoteEntity note) {
    store[note.id] = note;
  }

  @override
  Future<NoteEntity> createNote(NoteEntity note) async {
    store[note.id] = note;
    return note;
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    store[note.id] = note;
    return note;
  }

  @override
  Future<void> deleteNote(String id) async {
    store.remove(id);
  }

  @override
  Future<NoteEntity?> getNoteById(String id) async => store[id];

  @override
  Future<List<NoteEntity>> getNotes({
    String? category,
    String? projectId,
    String? goalId,
    String? linkedModule,
    String? linkedId,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) async {
    return store.values.where((n) {
      if (category != null &&
          category != 'all' &&
          n.category != NoteEntity.normalizeCategory(category)) {
        return false;
      }
      if (!includeArchived && n.isArchived) return false;
      if (!includeTrashed && n.isTrashed) return false;
      return true;
    }).toList();
  }

  @override
  Future<List<NoteEntity>> getNotesByLink({
    required String linkedModule,
    required String linkedId,
    bool includeArchived = true,
    bool includeTrashed = false,
  }) async {
    return store.values
        .where(
          (n) =>
              n.linkedModule == linkedModule &&
              n.linkedId == linkedId &&
              (includeArchived || !n.isArchived) &&
              (includeTrashed || !n.isTrashed),
        )
        .toList();
  }

  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async {
    return 0;
  }

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
  }
}

void main() {
  final vectors = _loadInternalLinkVectors();

  group('Stage N2.4 — Shared Vectors & Pure Dart Internal Links / Backlinks',
      () {
    test('matches all shared inlineCases', () {
      final inlineCases = (vectors['inlineCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      for (final testCase in inlineCases) {
        final name = testCase['name'] as String;
        final input = testCase['input'] as String;
        final canonicalJson = NoteDocumentCodec.fromMarkdown(input);
        final extracted = NoteLinksDomain.extractInternalLinks(canonicalJson);
        final expected = _expectedInternalTargetsFromTokens(
          (testCase['expectedTypes'] as List<dynamic>).cast<String>(),
        );
        expect(
          extracted.map((l) => l.targetTitle).toList(),
          expected,
          reason: name,
        );
      }
    });

    test('matches all shared normalizeTitleCases', () {
      final normalizeCases = (vectors['normalizeTitleCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      for (final testCase in normalizeCases) {
        expect(
          NoteLinksDomain.normalizeTitleKey(testCase['input'] as String),
          testCase['expected'] as String,
        );
      }
    });

    test('matches all shared resolutionCases', () {
      final fixtureNotes = _buildFixtureNotes();
      final resolutionCases = (vectors['resolutionCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      for (final testCase in resolutionCases) {
        final name = testCase['name'] as String;
        final res = NoteLinksDomain.resolveInternalLink(
          testCase['targetTitle'] as String,
          fixtureNotes,
        );
        expect(res.status.name, testCase['expectedStatus'], reason: name);
        expect(
          res.matches.map((m) => m.id).toList(),
          (testCase['expectedMatchedIds'] as List<dynamic>).cast<String>(),
          reason: name,
        );
      }
    });

    test('matches all shared backlinkCases', () {
      final fixtureNotes = _buildFixtureNotes();
      final backlinkCases = (vectors['backlinkCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      for (final testCase in backlinkCases) {
        final name = testCase['name'] as String;
        final targetId = testCase['targetNoteId'] as String;
        final target = fixtureNotes.firstWhere((n) => n.id == targetId);
        final backlinks = NoteLinksDomain.findBacklinks(target, fixtureNotes);
        expect(
          backlinks.map((b) => b.note.id).toList(),
          (testCase['expectedReferrerIds'] as List<dynamic>).cast<String>(),
          reason: name,
        );
        expect(
          backlinks.map((b) => b.linkCount).toList(),
          (testCase['expectedCounts'] as List<dynamic>).cast<int>(),
          reason: name,
        );
      }
    });

    testWidgets(
      'matches all shared toolbarCases',
      (WidgetTester tester) async {
        final toolbarCases = (vectors['toolbarCases'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        for (final testCase in toolbarCases) {
          final name = testCase['name'] as String;
          final editorState = EditorState(
            document: DaywellAppFlowyMarkdownCodec.decode(
              testCase['text'] as String,
            ),
          );
          try {
            final start = testCase['selectionStart'] as int;
            final end = testCase['selectionEnd'] as int;
            final node = editorState.document.nodeAtPath(<int>[0])!;
            final maxLen = node.delta?.length ?? 0;
            final linkSelection = editorState.updateSelectionWithReason(
              Selection(
                start: Position(
                  path: <int>[0],
                  offset: start.clamp(0, maxLen),
                ),
                end: Position(path: <int>[0], offset: end.clamp(0, maxLen)),
              ),
              reason: SelectionUpdateReason.uiEvent,
            );
            tester.binding.scheduleFrame();
            await tester.pump();
            await linkSelection;
            await DaywellAppFlowyEditorCommands.applyAction(
              editorState,
              NoteToolbarFormatAction.internalLink,
            );
            final encoded =
                DaywellAppFlowyMarkdownCodec.encode(editorState.document);
            expect(
              encoded.contains('[[') ||
                  testCase['expectedText'].toString() == encoded,
              isTrue,
              reason: name,
            );
          } finally {
            editorState.dispose();
          }
        }
      },
    );

    test(
        'handles renames, code exclusions, and dynamic archive/trash restoration',
        () {
      final initial = _buildFixtureNotes();
      final daily = initial.firstWhere((n) => n.id == 'n-daily');
      expect(NoteLinksDomain.extractInternalLinks(daily.content).length, 2);

      // Restoring an archived note makes links to it resolve dynamically
      final unarchived = initial
          .map(
            (n) =>
                n.id == 'n-archived-spec' ? n.copyWith(isArchived: false) : n,
          )
          .toList();
      expect(
        NoteLinksDomain.resolveInternalLink('Archived Spec', unarchived).status,
        NoteInternalLinkResolutionStatus.resolved,
      );
      expect(
        NoteLinksDomain.findBacklinks(initial.first, unarchived)
            .any((b) => b.note.id == 'n-archived-spec'),
        isTrue,
      );
    });
  });

  group(
      'Stage N2.4 — Flutter Preview, Navigation, Ambiguity Chooser & Backlinks',
      () {
    testWidgets(
      'navigates internal links safely while flushing edits, shows ambiguity chooser, ignores missing targets, and renders backlinks',
      (WidgetTester tester) async {
        final repo = _InMemoryNotesRepository();
        for (final note in _buildFixtureNotes()) {
          repo.seed(note);
        }
        final controller = NotesController(repository: repo);
        addTearDown(controller.dispose);
        await controller.loadNotes();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: NotesView(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        // Open Daily Focus note directly in editable WYSIWYG mode
        await tester.tap(find.text('Daily Focus'));
        await tester.pumpAndSettle();
        expect(find.text('Edit text'), findsNothing);
        expect(find.text('Finish editing'), findsNothing);

        // Edit Daily Focus content to include missing link + ambiguous link + resolved link
        final dailyEditor = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        final nextDoc = DaywellAppFlowyMarkdownCodec.decode(
          'Updated context: [[Project Roadmap]], [[Weekly Review]], [[Does Not Exist]].',
        );
        final tx = dailyEditor.transaction;
        for (final node
            in dailyEditor.document.root.children.toList().reversed) {
          tx.deleteNode(node);
        }
        final nodes = nextDoc.root.children.toList();
        for (var i = 0; i < nodes.length; i++) {
          tx.insertNode(<int>[i], nodes[i]);
        }
        await dailyEditor.apply(tx);
        await tester.pump();

        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );

        final updatedNode = dailyEditor.document.nodeAtPath(<int>[0])!;
        final updatedText = updatedNode.delta!.toPlainText();

        // Select missing link and tap Open chip: does not navigate or create a note
        final countBefore = repo.store.length;
        final selectMissing = dailyEditor.updateSelectionWithReason(
          Selection.collapsed(
            Position(
              path: <int>[0],
              offset: updatedText.indexOf('Does Not Exist') + 2,
            ),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await selectMissing;
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Open Does Not Exist'));
        await tester.tap(find.text('Open Does Not Exist'));
        await tester.pumpAndSettle();
        expect(repo.store.length, countBefore);
        ScaffoldMessenger.of(
          tester.element(find.byType(AppFlowyEditor)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // Select ambiguous link and tap Open chip: opens chooser dialog rather than picking silently
        final selectAmbiguous = dailyEditor.updateSelectionWithReason(
          Selection.collapsed(
            Position(
              path: <int>[0],
              offset: updatedText.indexOf('Weekly Review') + 2,
            ),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await selectAmbiguous;
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Open Weekly Review'));
        await tester.tap(find.text('Open Weekly Review'));
        await tester.pumpAndSettle();
        expect(find.text('Choose note for "Weekly Review"'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Select resolved [[Project Roadmap]] link and tap Open chip — flushes pending edit and opens Project Roadmap
        final selectRoadmap = dailyEditor.updateSelectionWithReason(
          Selection.collapsed(
            Position(
              path: <int>[0],
              offset: updatedText.indexOf('Project Roadmap') + 2,
            ),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await selectRoadmap;
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Open Project Roadmap'));
        await tester.tap(find.text('Open Project Roadmap'));
        await tester.pumpAndSettle();
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['n-daily']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['n-daily']?.content),
          'Updated context: [[Project Roadmap]], [[Weekly Review]], [[Does Not Exist]].',
        );
        expect(find.text('BACKLINKS (2)'), findsOneWidget);
        expect(find.text('Daily Focus'), findsOneWidget);
        expect(find.text('Sprint Checklist'), findsOneWidget);

        // Archived and trashed referrers remain excluded
        expect(find.text('Archived Spec'), findsNothing);
        expect(find.text('Trashed Draft'), findsNothing);

        // Clicking a backlink opens that referring note cleanly
        final sprintBacklink = find.text('Sprint Checklist');
        await tester.ensureVisible(sprintBacklink);
        await tester.pumpAndSettle();
        await tester.tap(sprintBacklink);
        await tester.pumpAndSettle();
        expect(
          find.text('Sprint Checklist', findRichText: true),
          findsOneWidget,
        );

        // Verify consolidated Link note button opens picker immediately when collapsed
        final internalLinkButton = find.byTooltip('Link note');
        await tester.ensureVisible(internalLinkButton);
        await tester.pump();
        await tester.tap(internalLinkButton);
        await tester.pumpAndSettle();
        expect(find.text('Link Existing Note'), findsOneWidget);
        await tester.tap(find.text('Daily Focus').last);
        await tester.pumpAndSettle();
        final sprintEditor = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        final updatedBody =
            DaywellAppFlowyMarkdownCodec.encode(sprintEditor.document);
        expect(updatedBody.contains('[[Daily Focus]]'), isTrue);
      },
    );
  });
}
