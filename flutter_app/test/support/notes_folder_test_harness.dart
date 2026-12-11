import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';

class NotesFolderTestFixture {
  final AppDatabase db;
  final DriftNotesRepository repo;
  final NotesController controller;
  final DateTime fakeNow;

  NotesFolderTestFixture({
    required this.db,
    required this.repo,
    required this.controller,
    required this.fakeNow,
  });

  Future<void> pumpNotesView(
    WidgetTester tester, {
    NotesController? customController,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: DaywellTheme.light,
        home: NotesView(controller: customController ?? controller),
      ),
    );
    await settleNotesUi(tester);
  }
}

Future<void> setNotesViewport(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> settleNotesUi(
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

Future<NotesFolderTestFixture> _createNotesFixture() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.ensureInitialized().timeout(const Duration(seconds: 15));
  final repo = DriftNotesRepository(db);
  final fakeNow = DateTime.utc(2026, 12, 8, 12, 0);
  final controller = NotesController(
    repository: repo,
    folderRepository: repo,
    loadRecentOpenedIds: () async {
      final raw = await db.readAppSetting(
        NotesController.recentOpenedIdsCacheKey,
      );
      if (raw == null || raw.trim().isEmpty) return const <String>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <String>[];
      return decoded.whereType<String>().toList(growable: false);
    },
    saveRecentOpenedIds: (ids) async {
      await db.writeAppSetting(
        NotesController.recentOpenedIdsCacheKey,
        jsonEncode(ids),
      );
    },
    loadPinnedFolderIds: () async {
      final raw = await db.readAppSetting(
        NotesController.pinnedFolderIdsCacheKey,
      );
      if (raw == null || raw.trim().isEmpty) return const <String>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <String>[];
      return decoded.whereType<String>().toList(growable: false);
    },
    savePinnedFolderIds: (ids) async {
      await db.writeAppSetting(
        NotesController.pinnedFolderIdsCacheKey,
        jsonEncode(ids),
      );
    },
    nowUtcProvider: () => fakeNow,
  );
  return NotesFolderTestFixture(
    db: db,
    repo: repo,
    controller: controller,
    fakeNow: fakeNow,
  );
}

Future<void> unmountNotesTree(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 120));
}

Future<void> closeNotesDbSafely(
  WidgetTester tester,
  AppDatabase db,
) async {
  var closed = false;
  final closeFuture = db.close().whenComplete(() {
    closed = true;
  });
  final closeWatch = Stopwatch()..start();
  while (!closed && closeWatch.elapsed < const Duration(seconds: 5)) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  if (closed) {
    await closeFuture;
  } else {
    await tester.runAsync(
      () => closeFuture.timeout(const Duration(seconds: 5)),
    );
  }
}

Future<void> withNotesWidgetFixture(
  WidgetTester tester,
  Future<void> Function(NotesFolderTestFixture fixture) body,
) async {
  final fixture = await _createNotesFixture();
  try {
    await body(fixture);
  } finally {
    await unmountNotesTree(tester);
    fixture.controller.dispose();
    await closeNotesDbSafely(tester, fixture.db);
  }
}

Future<void> withNotesUnitFixture(
  Future<void> Function(NotesFolderTestFixture fixture) body,
) async {
  final fixture = await _createNotesFixture();
  try {
    await body(fixture);
  } finally {
    fixture.controller.dispose();
    await fixture.db.close().timeout(const Duration(seconds: 10));
  }
}
