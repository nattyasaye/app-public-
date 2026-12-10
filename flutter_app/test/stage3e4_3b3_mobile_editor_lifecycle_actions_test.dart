import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/legacy_notes_repository_stub.dart';
import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.4.3B-3 — Mobile Editor Lifecycle Overflow & Wide Actions',
      () {
    testWidgets(
      '15, 16, 17, 18, 19, 20 & 21. Narrow editor exposes Archive/Unarchive and Move to Trash (with confirmation, route stay/close, and draft exclusion) while keeping Move to Folder',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        await f.repo.createNote(
          NoteEntity(
            id: 'n-narrow-life',
            title: 'Mobile Lifecycle Note',
            content: NoteDocumentCodec.fromMarkdown('Mobile body'),
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // 20. Unsaved blank draft excludes saved-note lifecycle overflow items.
        await tester.tap(find.text('New Note'));
        await settleNotesUi(tester);
        expect(find.byKey(NotesView.noteEditorOverflowMenuKey), findsNothing);
        expect(find.byKey(NotesView.noteEditorArchiveActionKey), findsNothing);
        expect(find.byKey(NotesView.noteEditorTrashActionKey), findsNothing);

        // Pop blank draft back to list.
        await tester.pageBack();
        await settleNotesUi(tester);

        // Open saved active note on mobile.
        await tester.tap(find.text('Mobile Lifecycle Note'));
        await settleNotesUi(tester);

        // 15, 17 & 21. Active note shows Move to Folder, Archive, and Trash.
        await tester.tap(find.byKey(NotesView.noteEditorOverflowMenuKey));
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesView.noteEditorMoveToFolderActionKey),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesView.noteEditorArchiveActionKey),
          findsOneWidget,
        );
        expect(find.text('Archive note'), findsOneWidget);
        expect(find.byKey(NotesView.noteEditorTrashActionKey), findsOneWidget);
        expect(find.text('Move to Trash'), findsOneWidget);

        // Archive note -> updates state and keeps narrow editor route open.
        await tester.tap(find.byKey(NotesView.noteEditorArchiveActionKey));
        await settleNotesUi(tester);
        expect((await f.repo.getNoteById('n-narrow-life'))?.isArchived, isTrue);
        expect(notesEditorTitleFieldFinder(), findsOneWidget);
        expect(find.text('Archived'), findsOneWidget);

        // 16. Archived note exposes Unarchive note and Move to Trash only.
        await tester.tap(find.byKey(NotesView.noteEditorOverflowMenuKey));
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesView.noteEditorMoveToFolderActionKey),
          findsNothing,
        );
        expect(find.text('Unarchive note'), findsOneWidget);
        expect(find.text('Move to Trash'), findsOneWidget);

        await tester.tap(find.byKey(NotesView.noteEditorArchiveActionKey));
        await settleNotesUi(tester);
        expect(
          (await f.repo.getNoteById('n-narrow-life'))?.isArchived,
          isFalse,
        );
        expect(notesEditorTitleFieldFinder(), findsOneWidget);

        // 18. Trash confirmation cancellation leaves note & editor open.
        await tester.tap(find.byKey(NotesView.noteEditorOverflowMenuKey));
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteEditorTrashActionKey));
        await settleNotesUi(tester);
        expect(find.byType(DaywellConfirmationDialog), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(DaywellConfirmationDialog),
            matching: find.widgetWithText(DaywellButton, 'Cancel'),
          ),
        );
        await settleNotesUi(tester);
        expect((await f.repo.getNoteById('n-narrow-life'))?.isTrashed, isFalse);
        expect(notesEditorTitleFieldFinder(), findsOneWidget);

        // 19. Confirming Trash trashes note and closes narrow editor route.
        await tester.tap(find.byKey(NotesView.noteEditorOverflowMenuKey));
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteEditorTrashActionKey));
        await settleNotesUi(tester);
        await tester.tap(
          find.descendant(
            of: find.byType(DaywellConfirmationDialog),
            matching: find.widgetWithText(DaywellButton, 'Move to Trash'),
          ),
        );
        await settleNotesUi(tester);

        expect((await f.repo.getNoteById('n-narrow-life'))?.isTrashed, isTrue);
        expect(notesEditorTitleFieldFinder(), findsNothing);
        expect(find.text('Notes & Knowledge'), findsOneWidget);
      }),
    );

    testWidgets(
      '22. Wide embedded editor retains direct Archive/Trash icon buttons and Move to Folder-only overflow menu',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        await f.repo.createNote(
          NoteEntity(
            id: 'n-wide-unchanged',
            title: 'Wide Actions Check',
            content: NoteDocumentCodec.fromMarkdown('Wide body'),
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(find.text('Wide Actions Check'));
        await settleNotesUi(tester);

        expect(find.byTooltip('Archive note'), findsOneWidget);
        expect(find.byTooltip('Move to Trash'), findsOneWidget);

        await tester.tap(find.byKey(NotesView.noteEditorOverflowMenuKey));
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesView.noteEditorMoveToFolderActionKey),
          findsOneWidget,
        );
        expect(find.byKey(NotesView.noteEditorArchiveActionKey), findsNothing);
        expect(find.byKey(NotesView.noteEditorTrashActionKey), findsNothing);
      }),
    );
  });
}
