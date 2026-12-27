import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

class N73InMemoryNotesRepository implements INotesRepository {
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
    return store.values
        .where(
          (NoteEntity n) =>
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
  }) async =>
      0;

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
}

Widget buildNotesBlockLayoutEditorHarness({
  required EditorState editorState,
  required bool editable,
  ThemeData? theme,
  double textScaleFactor = 1.0,
  TextScaler? textScaler,
  double viewportHeight = 820.0,
  TextDirection textDirection = TextDirection.ltr,
  void Function(Node node)? onToggleTodoNode,
}) {
  return MaterialApp(
    theme: theme ?? DaywellTheme.light,
    home: Directionality(
      textDirection: textDirection,
      child: Builder(
        builder: (BuildContext context) {
          final baseMedia = MediaQuery.of(context);
          return MediaQuery(
            data: baseMedia.copyWith(
              textScaler: textScaler ?? TextScaler.linear(textScaleFactor),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: DaywellAppFlowyNoteEditor(
                  editorState: editorState,
                  editable: editable,
                  viewportHeight: viewportHeight,
                  onToggleTodoNode: onToggleTodoNode,
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

Row numberedRowForMarker(WidgetTester tester, String markerLabel) {
  final rowFinder = find.ancestor(
    of: find.text(markerLabel),
    matching: find.byType(Row),
  );
  return tester.widget<Row>(rowFinder.first);
}

Finder richTextFinderContaining(String snippet) {
  return find.byWidgetPredicate((Widget widget) {
    if (widget is! AppFlowyRichText) return false;
    return (widget.node.delta?.toPlainText() ?? '').contains(snippet);
  });
}

Finder listRowFinderContaining(String snippet) {
  return find.ancestor(
    of: richTextFinderContaining(snippet),
    matching: find.byType(Row),
  );
}

Finder bulletMarkerFinder() {
  return find.byWidgetPredicate((Widget widget) {
    if (widget is! Container) return false;
    final decoration = widget.decoration;
    if (decoration is! BoxDecoration) return false;
    final constraints = widget.constraints;
    if (constraints == null ||
        constraints.maxWidth > 10.0 ||
        constraints.maxHeight > 10.0) {
      return false;
    }
    return decoration.shape == BoxShape.circle ||
        decoration.borderRadius == BorderRadius.circular(1.5);
  });
}

List<BoxDecoration> bulletMarkerDecorations(WidgetTester tester) {
  final finder = bulletMarkerFinder();
  final result = <BoxDecoration>[];
  for (final Container container in tester.widgetList<Container>(finder)) {
    final decoration = container.decoration;
    if (decoration is BoxDecoration) {
      result.add(decoration);
    }
  }
  return result;
}

List<int?> storedNumberedListNumbers(List<Node> nodes) {
  return nodes
      .where((Node n) => n.type == NumberedListBlockKeys.type)
      .map((Node n) => n.attributes[NumberedListBlockKeys.number] as int?)
      .toList();
}

Future<void> settleEditorUi(
  WidgetTester tester, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  await tester.pump();
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    timeout,
  );
}

Future<void> setEditorSelection(
  WidgetTester tester,
  EditorState editorState,
  Selection? selection, {
  SelectionUpdateReason reason = SelectionUpdateReason.uiEvent,
}) async {
  // In appflowy_editor 6.2.0, updateSelectionWithReason(uiEvent) completes
  // its returned Future inside WidgetsBinding.addPostFrameCallback, so a
  // frame must be pumped before awaiting it under FakeAsync.
  final pending = editorState.updateSelectionWithReason(
    selection,
    reason: reason,
  );
  tester.binding.scheduleFrame();
  await tester.pump();
  await pending;
  await settleEditorUi(tester);
}

Future<void> unmountEditorHarness(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 120));
}

Future<bool> dispatchEditorCharShortcut(
  WidgetTester tester,
  EditorState editorState,
  String character,
) async {
  final editor = tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor));
  for (final event in editor.characterShortcutEvents) {
    if (event.character == character) {
      if (await event.handler(editorState)) {
        await settleEditorUi(tester);
        return true;
      }
    }
  }
  await settleEditorUi(tester);
  return false;
}

Future<KeyEventResult> dispatchEditorCommandByKey(
  WidgetTester tester,
  EditorState editorState,
  String key,
) async {
  final editor = tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor));
  final cmd = editor.commandShortcutEvents.firstWhere(
    (CommandShortcutEvent e) => e.key == key,
  );
  final result = cmd.handler(editorState);
  await settleEditorUi(tester);
  return result;
}
