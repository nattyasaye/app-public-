import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.3.3.2 — Move Notes Between Folders', () {
    testWidgets(
      '1. Move to Folder action appears in note list contextual menu with 48dp touch target',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        await f.repo.createNote(
          NoteEntity(
            id: 'note-card-menu',
            title: 'Card Menu Target',
            content: NoteDocumentCodec.fromMarkdown('Hello card'),
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        final menuBtn = find.byKey(
          NotesView.noteCardActionsKey('note-card-menu'),
        );
        expect(menuBtn, findsOneWidget);
        expect(tester.getSize(menuBtn).height, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(menuBtn).width, greaterThanOrEqualTo(48.0));

        await tester.tap(menuBtn);
        await settleNotesUi(tester);

        final moveAction = find.byKey(NotesView.noteCardMoveToFolderActionKey);
        expect(moveAction, findsOneWidget);
        expect(find.text('Move to Folder'), findsOneWidget);
        expect(tester.getSize(moveAction).height, greaterThanOrEqualTo(48.0));
      }),
    );

    testWidgets(
      '2. Move to Folder action appears in note detail overflow menu on wide and mobile layouts',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await f.repo.createNote(
          NoteEntity(
            id: 'note-detail-menu',
            title: 'Detail Menu Note',
            content: NoteDocumentCodec.fromMarkdown('Body text'),
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await f.controller.loadNotes();

        // Wide embedded editor.
        await setNotesViewport(tester, const Size(1280, 800));
        await f.pumpNotesView(tester);
        await tester.tap(find.text('Detail Menu Note'));
        await settleNotesUi(tester);

        final wideOverflow = find.byKey(NotesView.noteEditorOverflowMenuKey);
        expect(wideOverflow, findsOneWidget);
        expect(tester.getSize(wideOverflow).height, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(wideOverflow).width, greaterThanOrEqualTo(48.0));

        await tester.tap(wideOverflow);
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesView.noteEditorMoveToFolderActionKey),
          findsOneWidget,
        );
        await tester.tapAt(const Offset(10, 10));
        await settleNotesUi(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 120));

        // Mobile pushed editor screen.
        await setNotesViewport(tester, const Size(390, 844));
        await f.pumpNotesView(tester);
        await tester.tap(find.text('Detail Menu Note'));
        await settleNotesUi(tester);

        final mobileOverflow = find.byKey(NotesView.noteEditorOverflowMenuKey);
        expect(mobileOverflow, findsOneWidget);
        expect(
          tester.getSize(mobileOverflow).height,
          greaterThanOrEqualTo(48.0),
        );

        await tester.tap(mobileOverflow);
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesView.noteEditorMoveToFolderActionKey),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '3. Mobile destination picker renders modal bottom sheet with 48dp targets and moves note',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        final custom = await f.repo.createFolder(
          id: 'f-mob-target',
          name: 'Mobile Destination',
          sortOrder: 10,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-mob-move',
            title: 'Mobile Move Note',
            content: NoteDocumentCodec.fromMarkdown('Move me on mobile'),
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesView.noteCardActionsKey('note-mob-move')),
        );
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
        await settleNotesUi(tester);

        expect(find.byKey(NotesView.noteMoveSheetKey), findsOneWidget);
        expect(find.byKey(NotesView.noteMoveDialogKey), findsNothing);

        final destOpt = find.byKey(NotesView.noteMoveOptionKey(custom.id));
        await tester.ensureVisible(destOpt);
        expect(tester.getSize(destOpt).height, greaterThanOrEqualTo(48.0));
        expect(
          tester.getSize(find.byKey(NotesView.noteMoveSubmitKey)).height,
          greaterThanOrEqualTo(48.0),
        );

        await tester.tap(destOpt);
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await settleNotesUi(tester);

        expect(find.byKey(NotesView.noteMoveSheetKey), findsNothing);
        expect(
          (await f.repo.getNoteById('note-mob-move'))?.folderId,
          custom.id,
        );
      }),
    );

    testWidgets(
      '4. Wide-screen destination picker renders compact dialog and moves note',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final custom = await f.repo.createFolder(
          id: 'f-wide-target',
          name: 'Wide Destination',
          sortOrder: 10,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-wide-move',
            title: 'Wide Move Note',
            content: NoteDocumentCodec.fromMarkdown('Move me on desktop'),
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesView.noteCardActionsKey('note-wide-move')),
        );
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
        await settleNotesUi(tester);

        expect(find.byKey(NotesView.noteMoveDialogKey), findsOneWidget);
        expect(find.byKey(NotesView.noteMoveSheetKey), findsNothing);

        final destOpt = find.byKey(NotesView.noteMoveOptionKey(custom.id));
        await tester.ensureVisible(destOpt);
        await settleNotesUi(tester);
        await tester.tap(destOpt);
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await settleNotesUi(tester);

        expect(find.byKey(NotesView.noteMoveDialogKey), findsNothing);
        expect(
          (await f.repo.getNoteById('note-wide-move'))?.folderId,
          custom.id,
        );
      }),
    );

    testWidgets(
      '5, 6 & 7. Built-in folders and nested custom hierarchy appear cleanly with Current marker and no folder management buttons',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final customRoot = await f.repo.createFolder(
          id: 'f-company',
          name: 'Company',
          sortOrder: 10,
        );
        final child = await f.repo.createFolder(
          id: 'f-eng',
          name: 'Engineering',
          parentId: customRoot.id,
          sortOrder: 0,
        );
        final grandchild = await f.repo.createFolder(
          id: 'f-specs',
          name: 'Specs',
          parentId: child.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-hier',
            title: 'Architecture Brief',
            content: NoteDocumentCodec.fromMarkdown('Architecture notes'),
            folderId: child.id,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(find.byKey(NotesView.noteCardActionsKey('note-hier')));
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
        await settleNotesUi(tester);

        // Built-in destinations are all selectable.
        for (final builtInId in BuiltInNoteFolderIds.allIds) {
          expect(
            find.byKey(NotesView.noteMoveOptionKey(builtInId)),
            findsOneWidget,
          );
        }
        // Custom root & nested folders all appear with breadcrumb paths.
        expect(
          find.byKey(NotesView.noteMoveOptionKey(customRoot.id)),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesView.noteMoveOptionKey(child.id)),
          findsOneWidget,
        );
        expect(find.text('Company / Engineering'), findsOneWidget);
        expect(
          find.text('Current location: Company / Engineering'),
          findsOneWidget,
        );
        expect(find.text('Current'), findsOneWidget);

        final dialogFinder = find.byKey(NotesView.noteMoveDialogKey);
        final dialogListScrollable = find.descendant(
          of: find.descendant(
            of: dialogFinder,
            matching: find.byType(ListView),
          ),
          matching: find.byType(Scrollable),
        );
        final grandchildOpt = find.byKey(
          NotesView.noteMoveOptionKey(grandchild.id),
        );
        await tester.scrollUntilVisible(
          grandchildOpt,
          80.0,
          scrollable: dialogListScrollable,
        );
        await settleNotesUi(tester);
        expect(grandchildOpt, findsOneWidget);
        expect(find.text('Company / Engineering / Specs'), findsOneWidget);

        // No folder create, rename, or delete actions inside picker.
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.textContaining('New Folder'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.textContaining('Rename'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.textContaining('Delete'),
          ),
          findsNothing,
        );

        // Moving to a built-in folder (Learning) keeps built-in folder protected.
        final learningOpt = find.byKey(
          NotesView.noteMoveOptionKey(BuiltInNoteFolderIds.learning),
        );
        await tester.scrollUntilVisible(
          learningOpt,
          -80.0,
          scrollable: dialogListScrollable,
        );
        await tester.ensureVisible(learningOpt);
        await settleNotesUi(tester);
        await tester.tap(learningOpt);
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await settleNotesUi(tester);

        expect(
          (await f.repo.getNoteById('note-hier'))?.folderId,
          BuiltInNoteFolderIds.learning,
        );
        final builtInLearning = await f.repo.getFolderById(
          BuiltInNoteFolderIds.learning,
        );
        expect(builtInLearning?.name, 'Learning');
        expect(builtInLearning?.isSystem, isTrue);
        expect(builtInLearning?.parentId, isNull);
      }),
    );
  });
}
