import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';

import 'support/appflowy_persistence_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage N6C.2 — Integration Reliability & Verification', () {
    testWidgets(
      '1. App lifecycle inactive/hidden/paused flushes pending AppFlowy edits on 2-hop wiki-link route once without duplicate SQLite writes',
      (WidgetTester tester) async {
        final repo = ControllableNotesTestRepo(requireExistingOnUpdate: false);
        repo.seed(
          NoteEntity(
            id: 'note-hub',
            title: 'Hub Note',
            content: 'Jump to [[Linked Leaf]]',
            category: 'general',
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-leaf',
            title: 'Linked Leaf',
            content: 'Initial leaf content',
            category: 'reference',
          ),
        );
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

        // 1-hop open Hub Note -> jump to [[Linked Leaf]] via toolbar chip
        // to push 2-hop _NoteEditorScreen.
        await tester.tap(find.text('Hub Note'));
        await tester.pumpAndSettle();
        final hubEditorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        final hubNode = hubEditorState.document.nodeAtPath(<int>[0])!;
        final leafOffset =
            hubNode.delta!.toPlainText().indexOf('Linked Leaf') + 2;
        final selectLeaf = hubEditorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[0], offset: leafOffset)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await selectLeaf;
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Open Linked Leaf'));
        await tester.tap(find.text('Open Linked Leaf'));
        await tester.pumpAndSettle();

        // Linked Leaf opens directly editable; mutate before 600ms debounce expires.
        await replaceAppFlowyBody(tester, 'Lifecycle background edit');
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Saving...'), findsOneWidget);
        expect(repo.updateCalls, 0);

        // Background transitions must flush immediately & coalesce duplicates.
        addTearDown(() => resumeAppLifecycle(tester));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.hidden,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.paused,
        );
        await tester.pumpAndSettle();

        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['note-leaf']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-leaf']?.content),
          'Lifecycle background edit',
        );
        expect(repo.updateCalls, 1);

        // Resume to re-enable SchedulerBinding frames and verify Saved badge.
        resumeAppLifecycle(tester);
        await tester.pumpAndSettle();
        expect(find.text('Saved'), findsOneWidget);

        // Unmounting after lifecycle flush must NOT double-write same
        // revision.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(repo.updateCalls, 1);
        expect(tester.takeException(), isNull);
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    testWidgets(
      '2. Wide-layout keeps EditorState/selection stable across autosave rebuilds, cleanly swaps EditorState across blank notes, and flushes before Copy Content',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        String? copiedClipboardText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (MethodCall methodCall) async {
            if (methodCall.method == 'Clipboard.setData') {
              final args = methodCall.arguments as Map<dynamic, dynamic>?;
              copiedClipboardText = args?['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        final repo = ControllableNotesTestRepo(requireExistingOnUpdate: false);
        repo.seed(
          NoteEntity(
            id: 'note-empty-a',
            title: 'Empty Alpha',
            content: '',
            category: 'general',
            createdAt: DateTime.utc(2026, 4, 2),
            updatedAt: DateTime.utc(2026, 4, 2),
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-empty-b',
            title: 'Empty Beta',
            content: '',
            category: 'general',
            createdAt: DateTime.utc(2026, 4, 1),
            updatedAt: DateTime.utc(2026, 4, 1),
          ),
        );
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

        // Select first blank note -> opens in AppFlowyEditor.
        await tester.tap(find.text('Empty Alpha'));
        await tester.pumpAndSettle();
        expect(find.byType(AppFlowyEditor), findsOneWidget);
        final alphaEditorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;

        await replaceAppFlowyBody(
          tester,
          'Alpha persisted content',
          selection: Selection.collapsed(
            Position(path: <int>[0], offset: 5),
          ),
        );
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();

        // Same EditorState instance & cursor offset survive autosave rebuild.
        expect(
          identical(
            tester
                .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
                .editorState,
            alphaEditorState,
          ),
          isTrue,
        );
        expect(alphaEditorState.selection?.start.offset, 5);
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['note-empty-a']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-empty-a']?.content),
          'Alpha persisted content',
        );

        // Switch directly to second blank note -> mounts fresh EditorState.
        await tester.tap(find.text('Empty Beta'));
        await tester.pumpAndSettle();
        expect(find.byType(AppFlowyEditor), findsOneWidget);
        final betaEditorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        expect(identical(alphaEditorState, betaEditorState), isFalse);

        // Edit Empty Beta & immediately trigger card Copy Content before 600ms.
        await replaceAppFlowyBody(tester, 'Beta flushed on copy');
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('note-card-note-empty-b')),
            matching: find.byTooltip('Note actions'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.text('Copy Content'));
        await pumpAppFlowyUntil(
          tester,
          () => copiedClipboardText != null,
          reason: 'Copy Content never reached the clipboard.',
        );

        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['note-empty-b']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-empty-b']?.content),
          'Beta flushed on copy',
        );
        expect(copiedClipboardText, 'Empty Beta\n\nBeta flushed on copy');
        expect(tester.takeException(), isNull);
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );
  });
}
