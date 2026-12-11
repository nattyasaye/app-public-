import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';

class NoOpTestNotificationService implements INotificationService {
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

class ControllableNotesTestRepo implements INotesRepository {
  ControllableNotesTestRepo({this.requireExistingOnUpdate = true});

  final bool requireExistingOnUpdate;
  final Map<String, NoteEntity> store = <String, NoteEntity>{};
  Completer<void>? nextCreateGate;
  Completer<void>? nextUpdateGate;
  Completer<void>? createStarted;
  Completer<void>? updateStarted;
  bool shouldThrowOnCreate = false;
  bool shouldThrowOnUpdate = false;
  int createCalls = 0;
  int updateCalls = 0;
  int deleteCalls = 0;

  void seed(NoteEntity note) {
    store[note.id] = note;
  }

  @override
  Future<NoteEntity> createNote(NoteEntity note) async {
    createCalls++;
    createStarted?.complete();
    createStarted = null;
    final gate = nextCreateGate;
    if (gate != null) {
      nextCreateGate = null;
      await gate.future;
    }
    if (shouldThrowOnCreate) {
      throw StateError('Simulated SQLite create failure');
    }
    store[note.id] = note;
    return note;
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    updateCalls++;
    updateStarted?.complete();
    updateStarted = null;
    final gate = nextUpdateGate;
    if (gate != null) {
      nextUpdateGate = null;
      await gate.future;
    }
    if (shouldThrowOnUpdate) {
      throw StateError('Simulated SQLite update failure');
    }
    if (requireExistingOnUpdate && !store.containsKey(note.id)) {
      throw StateError('Missing note ${note.id}');
    }
    store[note.id] = note;
    return note;
  }

  @override
  Future<void> deleteNote(String id) async {
    deleteCalls++;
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
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((NoteEntity n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
  }

  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async {
    return 0;
  }
}

Future<void> replaceAppFlowyBody(
  WidgetTester tester,
  String markdown, {
  Selection? selection,
}) async {
  final editor = tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor));
  final editorState = editor.editorState;
  final nextDoc = DaywellAppFlowyMarkdownCodec.decode(markdown);
  final oldNodes = editorState.document.root.children.toList();
  final nodes = nextDoc.root.children.toList();
  final tx = editorState.transaction;
  if (nodes.isNotEmpty) {
    tx.insertNodes(<int>[0], nodes);
  }
  for (final node in oldNodes.reversed) {
    tx.deleteNode(node);
  }
  if (selection != null) {
    tx.afterSelection = selection;
  }
  await editorState.apply(tx);
  await tester.pump();
}

Future<void> settleAppFlowyUi(WidgetTester tester) async {
  await tester.pump();
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Future<void> flushCrossZoneDrift(WidgetTester tester) async {
  // Drift 2.16.x Lock.synchronized retains its last completed Future without
  // clearing _last when idle. When setup runs in tester.runAsync (Zone.root)
  // and a subsequent UI save runs in FakeAsync, awaiting a Drift query
  // directly inside tester.runAsync deadlocks: Zone.root waits on the FakeAsync
  // write lock Completer while the write continuation stays on paused
  // FakeAsync. Yielding Zone.root without acquiring the lock then pumping
  // FakeAsync lets the in-flight write finish before Zone.root reads/disposes.
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await settleAppFlowyUi(tester);
  }
}

Future<void> pumpAppFlowyUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String reason,
}) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > const Duration(seconds: 10)) {
      fail(reason);
    }
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await settleAppFlowyUi(tester);
}

Future<void> waitForPersistedMarkdown(
  WidgetTester tester,
  NotesController ctrl,
  String id,
  String expectedMarkdown,
) async {
  final watch = Stopwatch()..start();
  String? last;
  while (true) {
    final note = await tester.runAsync(() async {
      await ctrl.loadNotes();
      return ctrl.state.findById(id);
    });
    last = NoteDocumentCodec.toMarkdown(note?.content);
    if (last == expectedMarkdown) {
      return;
    }
    if (watch.elapsed > const Duration(seconds: 10)) {
      fail('dispose() flush did not persist. Last seen: $last');
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void resumeAppLifecycle(WidgetTester tester) {
  final current = tester.binding.lifecycleState;
  if (current == null || current == AppLifecycleState.resumed) {
    return;
  }
  if (current == AppLifecycleState.paused) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  }
  if (current == AppLifecycleState.paused ||
      current == AppLifecycleState.hidden) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  }
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
}
