import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_notes_formatting_toolbar.dart';

class _Stage2CInMemoryNotesRepository implements INotesRepository {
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
    return store.values.where((NoteEntity n) {
      if (!includeArchived && n.isArchived) return false;
      if (!includeTrashed && n.isTrashed) return false;
      if (category != null &&
          category != 'all' &&
          n.category != NoteEntity.normalizeCategory(category)) {
        return false;
      }
      if (projectId != null && n.projectId != projectId) return false;
      if (linkedModule != null && n.linkedModule != linkedModule) return false;
      if (linkedId != null && n.linkedId != linkedId) return false;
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
    return store.values.where((NoteEntity n) {
      if (n.linkedModule != linkedModule || n.linkedId != linkedId) {
        return false;
      }
      if (!includeArchived && n.isArchived) return false;
      if (!includeTrashed && n.isTrashed) return false;
      return true;
    }).toList();
  }

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((NoteEntity n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    store[note.id] = note;
    return note;
  }

  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async {
    return 0;
  }
}

void main() {
  const Key floatingToolbarKey = Key('daywell_mobile_clipboard_toolbar');
  final TargetPlatformVariant androidOnly =
      TargetPlatformVariant.only(TargetPlatform.android);

  Future<EditorState> openHostNoteInEditMode(
    WidgetTester tester, {
    String hostBody = 'Read Daywell guide today',
  }) async {
    final _Stage2CInMemoryNotesRepository repo =
        _Stage2CInMemoryNotesRepository();
    repo.seed(
      NoteEntity(
        id: 'note-host',
        title: 'Host Note',
        content: NoteDocumentCodec.fromMarkdown(hostBody),
        category: 'general',
      ),
    );
    repo.seed(
      NoteEntity(
        id: 'note-target',
        title: 'Target Spec',
        content: NoteDocumentCodec.fromMarkdown('Target note body.'),
        category: 'general',
      ),
    );

    final NotesController controller = NotesController(repository: repo);
    addTearDown(controller.dispose);
    await controller.loadNotes();

    await tester.pumpWidget(
      MaterialApp(
        theme: DaywellTheme.light,
        home: NotesView(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Host Note').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Edit text'));
    await tester.pumpAndSettle();

    return tester
        .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
        .editorState;
  }

  Future<void> setSelection(
    WidgetTester tester,
    EditorState editorState,
    Selection? selection,
  ) async {
    final Future<void> pending = editorState.updateSelectionWithReason(
      selection,
      reason: SelectionUpdateReason.uiEvent,
    );
    tester.binding.scheduleFrame();
    await tester.pump();
    await pending;
    await tester.pump();
  }

  group('Stage 2C — Selection preservation around link dialogs', () {
    testWidgets(
      '1. Expanded selection survives opening and dismissing the internal-link picker',
      (WidgetTester tester) async {
        final EditorState editorState = await openHostNoteInEditMode(tester);
        final Selection expanded = Selection.single(
          path: <int>[0],
          startOffset: 5,
          endOffset: 12,
        );
        await setSelection(tester, editorState, expanded);

        // Invoke real internal-link picker while expanded range is selected.
        tester
            .widget<DaywellNotesFormattingToolbar>(
              find.byType(DaywellNotesFormattingToolbar),
            )
            .onOpenInternalLinkPicker();
        await tester.pumpAndSettle();
        expect(find.text('Link Existing Note'), findsOneWidget);

        // Simulate Android focus-blur clearing selection while sheet is open.
        await setSelection(tester, editorState, null);
        expect(editorState.selection, isNull);

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        expect(find.text('Link Existing Note'), findsNothing);
        expect(editorState.selection, expanded);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '2. Expanded selection survives opening and dismissing the external-link dialog',
      (WidgetTester tester) async {
        final EditorState editorState = await openHostNoteInEditMode(tester);
        final Selection expanded = Selection.single(
          path: <int>[0],
          startOffset: 5,
          endOffset: 12,
        );
        await setSelection(tester, editorState, expanded);

        final Finder externalLinkBtn = find.byTooltip('External link');
        await tester.ensureVisible(externalLinkBtn);
        await tester.pump();
        await tester.tap(externalLinkBtn);
        await tester.pumpAndSettle();
        expect(find.text('Insert External Link'), findsOneWidget);

        // Simulate Android focus-blur clearing selection while dialog is open.
        await setSelection(tester, editorState, null);
        expect(editorState.selection, isNull);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(find.text('Insert External Link'), findsNothing);
        expect(editorState.selection, expanded);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '3. Confirming an internal link replaces the original selection (not doc end) and leaves a valid selection',
      (WidgetTester tester) async {
        final EditorState editorState = await openHostNoteInEditMode(tester);
        final Selection expanded = Selection.single(
          path: <int>[0],
          startOffset: 5,
          endOffset: 12,
        );
        await setSelection(tester, editorState, expanded);

        tester
            .widget<DaywellNotesFormattingToolbar>(
              find.byType(DaywellNotesFormattingToolbar),
            )
            .onOpenInternalLinkPicker();
        await tester.pumpAndSettle();

        // Simulate focus-blur clearing selection before picking a note.
        await setSelection(tester, editorState, null);

        await tester.tap(find.text('Target Spec'));
        await tester.pumpAndSettle();

        final Node node = editorState.document.nodeAtPath(<int>[0])!;
        final String plain = node.delta!.toPlainText();
        expect(plain, 'Read Target Spec guide today');
        final bool hasInternalLinkAttr =
            node.delta!.whereType<TextInsert>().any(
                  (TextInsert op) =>
                      op.text == 'Target Spec' &&
                      op.attributes?[DaywellAppFlowyMarkdownCodec
                              .internalLinkAttributeKey] ==
                          'Target Spec',
                );
        expect(hasInternalLinkAttr, isTrue);
        expect(editorState.selection, isNotNull);
        expect(
          editorState.selection,
          Selection.collapsed(
            Position(path: <int>[0], offset: 5 + 'Target Spec'.length),
          ),
        );
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '4. Confirming an external link formats the original selection and keeps selection available',
      (WidgetTester tester) async {
        final EditorState editorState = await openHostNoteInEditMode(tester);
        final Selection expanded = Selection.single(
          path: <int>[0],
          startOffset: 5,
          endOffset: 12,
        );
        await setSelection(tester, editorState, expanded);

        final Finder externalLinkBtn = find.byTooltip('External link');
        await tester.ensureVisible(externalLinkBtn);
        await tester.pump();
        await tester.tap(externalLinkBtn);
        await tester.pumpAndSettle();

        // Simulate focus-blur clearing selection while typing URL.
        await setSelection(tester, editorState, null);

        final Finder urlField = find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .last;
        await tester.enterText(urlField, 'https://daywell.app/guide');
        await tester.pump();
        await tester.tap(find.text('Insert'));
        await tester.pumpAndSettle();

        final Node node = editorState.document.nodeAtPath(<int>[0])!;
        expect(node.delta!.toPlainText(), 'Read Daywell guide today');
        final bool hasHref = node.delta!.whereType<TextInsert>().any(
              (TextInsert op) =>
                  op.text == 'Daywell' &&
                  op.attributes?[BuiltInAttributeKey.href] ==
                      'https://daywell.app/guide',
            );
        expect(hasHref, isTrue);
        expect(editorState.selection, expanded);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '5. Collapsed caret position is preserved across modal dismissal',
      (WidgetTester tester) async {
        final EditorState editorState = await openHostNoteInEditMode(tester);
        final Selection caret = Selection.collapsed(
          Position(path: <int>[0], offset: 12),
        );
        await setSelection(tester, editorState, caret);

        final Finder linkNoteBtn = find.byTooltip('Link note');
        await tester.ensureVisible(linkNoteBtn);
        await tester.pump();
        await tester.tap(linkNoteBtn);
        await tester.pumpAndSettle();
        expect(find.text('Link Existing Note'), findsOneWidget);

        await setSelection(tester, editorState, null);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        expect(editorState.selection, caret);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '6. A newer deliberate user selection is never overwritten by an older snapshot',
      (WidgetTester tester) async {
        final EditorState editorState = await openHostNoteInEditMode(tester);
        final Selection original = Selection.single(
          path: <int>[0],
          startOffset: 0,
          endOffset: 4,
        );
        final Selection newer = Selection.single(
          path: <int>[0],
          startOffset: 13,
          endOffset: 18,
        );
        await setSelection(tester, editorState, original);

        final Finder externalLinkBtn = find.byTooltip('External link');
        await tester.ensureVisible(externalLinkBtn);
        await tester.pump();
        await tester.tap(externalLinkBtn);
        await tester.pumpAndSettle();

        // Simulate a newer selection set before dialog closes.
        await setSelection(tester, editorState, newer);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(editorState.selection, newer);

        // Also verify direct helper guard.
        final DaywellEditorSelectionSnapshot snapshot =
            DaywellEditorSelectionSnapshot(
          editorState: editorState,
          selection: original,
        );
        final bool restored = await snapshot.restoreIfCleared(editorState);
        expect(restored, isFalse);
        expect(editorState.selection, newer);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '7. Switching to another note prevents restoring a stale selection into the new EditorState and rejects out-of-bounds snapshots',
      (WidgetTester tester) async {
        final EditorState noteA = EditorState(
          document: Document.blank()
            ..insert(<int>[0], <Node>[paragraphNode(text: 'Alpha note body')]),
        );
        final EditorState noteB = EditorState(
          document: Document.blank()
            ..insert(<int>[0], <Node>[paragraphNode(text: 'Beta note')]),
        );
        var disposed = false;
        addTearDown(() {
          if (!disposed) {
            noteA.dispose();
            noteB.dispose();
          }
        });

        final Selection selA = Selection.single(
          path: <int>[0],
          startOffset: 0,
          endOffset: 5,
        );
        await setSelection(tester, noteA, selA);
        final DaywellEditorSelectionSnapshot snapshotA =
            DaywellEditorSelectionSnapshot.capture(noteA);

        // Attempt to restore noteA's snapshot onto noteB -> rejected.
        expect(noteB.selection, isNull);
        final bool restoredIntoB = await snapshotA.restoreIfCleared(noteB);
        expect(restoredIntoB, isFalse);
        expect(noteB.selection, isNull);

        // Out-of-bounds snapshot after document truncation -> rejected safely.
        final Selection longSel = Selection.single(
          path: <int>[0],
          startOffset: 0,
          endOffset: 15,
        );
        final DaywellEditorSelectionSnapshot staleLengthSnapshot =
            DaywellEditorSelectionSnapshot(
          editorState: noteA,
          selection: longSel,
        );
        final Transaction tx = noteA.transaction;
        tx.deleteText(noteA.document.nodeAtPath(<int>[0])!, 4, 11);
        await noteA.apply(tx);
        await setSelection(tester, noteA, null);
        final bool restoredOutOfBounds =
            await staleLengthSnapshot.restoreIfCleared(noteA);
        expect(restoredOutOfBounds, isFalse);
        expect(noteA.selection, isNull);
        await tester.pump(const Duration(milliseconds: 100));
        noteA.dispose();
        noteB.dispose();
        disposed = true;
      },
      variant: androidOnly,
    );

    testWidgets(
      '8. Stage 1C unsafe URL rejection remains intact and preserves original selection on cancel',
      (WidgetTester tester) async {
        final EditorState editorState = await openHostNoteInEditMode(tester);
        final Selection expanded = Selection.single(
          path: <int>[0],
          startOffset: 5,
          endOffset: 12,
        );
        await setSelection(tester, editorState, expanded);

        final Finder externalLinkBtn = find.byTooltip('External link');
        await tester.ensureVisible(externalLinkBtn);
        await tester.pump();
        await tester.tap(externalLinkBtn);
        await tester.pumpAndSettle();

        await setSelection(tester, editorState, null);

        final Finder urlField = find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .last;
        await tester.enterText(urlField, 'javascript:alert(1)');
        await tester.pump();
        await tester.tap(find.text('Insert'));
        await tester.pumpAndSettle();

        // Dialog stays open with inline validation error.
        expect(find.text('Insert External Link'), findsOneWidget);
        expect(
          find.text('Enter a valid http://, https://, or mailto: URL.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(editorState.selection, expanded);
        final Node node = editorState.document.nodeAtPath(<int>[0])!;
        final bool hasAnyHref = node.delta!.whereType<TextInsert>().any(
              (TextInsert op) =>
                  op.attributes?[BuiltInAttributeKey.href] != null,
            );
        expect(hasAnyHref, isFalse);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '9. Stage 2B floating clipboard toolbar remains available after modal dismissal restores an expanded selection',
      (WidgetTester tester) async {
        final EditorState editorState = await openHostNoteInEditMode(tester);
        final Selection expanded = Selection.single(
          path: <int>[0],
          startOffset: 5,
          endOffset: 12,
        );
        await setSelection(tester, editorState, expanded);
        expect(find.byKey(floatingToolbarKey), findsOneWidget);

        final Finder externalLinkBtn = find.byTooltip('External link');
        await tester.ensureVisible(externalLinkBtn);
        await tester.pump();
        await tester.tap(externalLinkBtn);
        await tester.pumpAndSettle();

        // Focus-blur clears selection and hides floating toolbar.
        await setSelection(tester, editorState, null);
        expect(find.byKey(floatingToolbarKey), findsNothing);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Restoring the expanded selection brings back the floating clipboard bar.
        expect(editorState.selection, expanded);
        expect(find.byKey(floatingToolbarKey), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );
  });
}
