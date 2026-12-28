import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/app_settings_policy.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/repositories/calendar_repository.dart';
import 'package:personal_management_app/domain/calendar/calendar_contracts.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_grid.dart';

import 'support/sqlite_test_helper.dart';

class _InMemoryCalendarRepository implements ICalendarRepository {
  final List<CalendarEventEntity> _events;

  _InMemoryCalendarRepository([List<CalendarEventEntity>? seed])
      : _events = List<CalendarEventEntity>.from(seed ?? const []);

  @override
  Future<List<CalendarEventEntity>> getEvents({
    String? dateIso,
    String? category,
  }) async =>
      List<CalendarEventEntity>.from(_events);

  @override
  Future<CalendarEventEntity?> getEventById(String id) async {
    for (final event in _events) {
      if (event.id == id) return event;
    }
    return null;
  }

  @override
  Future<CalendarEventEntity> createEvent(CalendarEventEntity event) async {
    _events.add(event);
    return event;
  }

  @override
  Future<CalendarEventEntity> updateEvent(CalendarEventEntity event) async {
    final index = _events.indexWhere((e) => e.id == event.id);
    if (index >= 0) {
      _events[index] = event;
    } else {
      _events.add(event);
    }
    return event;
  }

  @override
  Future<void> deleteEvent(String id) async {
    _events.removeWhere((e) => e.id == id);
  }
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Calendar Stage 1.2 — Preferences Persistence (N6)', () {
    test('1. First-time defaults are Gregorian, Compact, and Month view',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      addTearDown(db.close);

      final ctrl = CalendarController(
        repository: DriftCalendarRepository(db),
        readAppSetting: db.readAppSetting,
        writeAppSetting: db.writeAppSetting,
      );
      addTearDown(ctrl.dispose);

      await ctrl.loadAll();

      expect(ctrl.state.primaryCalendarSystem, CalendarSystem.gregorian);
      expect(ctrl.state.monthDensityMode, CalendarMonthDensityMode.compact);
      expect(ctrl.state.viewMode, 'month');
      expect(
        await db.readAppSetting(CalendarController.preferencesSettingKey),
        isNull,
      );
    });

    test(
      '2. Saving and restoring both preferences persists across a fresh controller while viewMode resets to month',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        addTearDown(db.close);

        final first = CalendarController(
          repository: DriftCalendarRepository(db),
          readAppSetting: db.readAppSetting,
          writeAppSetting: db.writeAppSetting,
        );
        await first.loadAll();
        first.setPrimaryCalendarSystem(CalendarSystem.ethiopian);
        first.setMonthDensityMode(CalendarMonthDensityMode.stacked);
        first.setViewMode('agenda');
        await first.flushPreferenceWrites();
        first.dispose();

        final raw =
            await db.readAppSetting(CalendarController.preferencesSettingKey);
        expect(raw, isNotNull);
        final decoded = jsonDecode(raw!) as Map<String, dynamic>;
        expect(decoded['primaryCalendarSystem'], 'ethiopian');
        expect(decoded['monthDensityMode'], 'stacked');
        expect(decoded.containsKey('viewMode'), isFalse);

        final restarted = CalendarController(
          repository: DriftCalendarRepository(db),
          readAppSetting: db.readAppSetting,
          writeAppSetting: db.writeAppSetting,
        );
        addTearDown(restarted.dispose);
        await restarted.loadAll();

        expect(restarted.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        expect(
          restarted.state.monthDensityMode,
          CalendarMonthDensityMode.stacked,
        );
        expect(restarted.state.viewMode, 'month');
      },
    );

    test(
      '3. Invalid or missing JSON fields fall back independently and preserve valid sibling fields without overwriting storage',
      () async {
        final store = <String, String>{};
        var writes = 0;

        Future<String?> readFn(String key) async => store[key];
        Future<void> writeFn(String key, String value) async {
          writes++;
          store[key] = value;
        }

        // Valid primaryCalendarSystem, invalid monthDensityMode
        const partialBadDensity =
            '{"primaryCalendarSystem":"ethiopian","monthDensityMode":"invalid"}';
        store[CalendarController.preferencesSettingKey] = partialBadDensity;

        final ctrl1 = CalendarController(
          repository: _InMemoryCalendarRepository(),
          readAppSetting: readFn,
          writeAppSetting: writeFn,
        );
        addTearDown(ctrl1.dispose);
        await ctrl1.loadAll();

        expect(ctrl1.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        expect(ctrl1.state.monthDensityMode, CalendarMonthDensityMode.compact);
        expect(writes, 0);
        expect(
          store[CalendarController.preferencesSettingKey],
          partialBadDensity,
        );

        // Missing primaryCalendarSystem, valid monthDensityMode
        const partialMissingSystem = '{"monthDensityMode":"list"}';
        store[CalendarController.preferencesSettingKey] = partialMissingSystem;

        final ctrl2 = CalendarController(
          repository: _InMemoryCalendarRepository(),
          readAppSetting: readFn,
          writeAppSetting: writeFn,
        );
        addTearDown(ctrl2.dispose);
        await ctrl2.loadAll();

        expect(ctrl2.state.primaryCalendarSystem, CalendarSystem.gregorian);
        expect(ctrl2.state.monthDensityMode, CalendarMonthDensityMode.list);
        expect(writes, 0);
        expect(
          store[CalendarController.preferencesSettingKey],
          partialMissingSystem,
        );
      },
    );

    test(
      '4. Malformed JSON, non-object JSON, and unexpected value types fall back safely without overwriting stored data',
      () async {
        const samples = <String>[
          '',
          '   ',
          '{not-valid-json',
          '[]',
          '"ethiopian"',
          '42',
          'true',
          'null',
          '{"primaryCalendarSystem":123,"monthDensityMode":true}',
          '{"primaryCalendarSystem":["ethiopian"],"monthDensityMode":{}}',
          '{"primaryCalendarSystem":"ETHIOPIAN","monthDensityMode":"STACKED"}',
          '{"primaryCalendarSystem":"dual","monthDensityMode":"grid"}',
        ];

        for (final raw in samples) {
          var writes = 0;
          final ctrl = CalendarController(
            repository: _InMemoryCalendarRepository(),
            readAppSetting: (_) async => raw,
            writeAppSetting: (_, __) async {
              writes++;
            },
          );
          await ctrl.loadAll();
          expect(
            ctrl.state.primaryCalendarSystem,
            CalendarSystem.gregorian,
            reason: 'sample: $raw',
          );
          expect(
            ctrl.state.monthDensityMode,
            CalendarMonthDensityMode.compact,
            reason: 'sample: $raw',
          );
          expect(writes, 0, reason: 'must not overwrite sample: $raw');
          ctrl.dispose();
        }
      },
    );

    test('5. Unknown JSON fields are ignored safely for forward compatibility',
        () async {
      const futureJson = '{"primaryCalendarSystem":"ethiopian",'
          '"monthDensityMode":"list",'
          '"futureToggle":true,'
          '"nested":{"a":1}}';

      final ctrl = CalendarController(
        repository: _InMemoryCalendarRepository(),
        readAppSetting: (_) async => futureJson,
      );
      addTearDown(ctrl.dispose);

      await ctrl.loadAll();

      expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
      expect(ctrl.state.monthDensityMode, CalendarMonthDensityMode.list);
    });

    test(
      '6. Rapid consecutive preference changes serialize in FIFO order and preserve the latest value',
      () async {
        final writtenPayloads = <String>[];
        final firstWriteStarted = Completer<void>();
        final releaseFirstWrite = Completer<void>();
        var callCount = 0;

        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          writeAppSetting: (key, value) async {
            expect(key, CalendarController.preferencesSettingKey);
            final current = ++callCount;
            if (current == 1) {
              firstWriteStarted.complete();
              await releaseFirstWrite.future;
            }
            writtenPayloads.add(value);
          },
        );
        addTearDown(ctrl.dispose);

        ctrl.setPrimaryCalendarSystem(CalendarSystem.ethiopian);
        await firstWriteStarted.future;
        ctrl.setMonthDensityMode(CalendarMonthDensityMode.stacked);
        ctrl.setMonthDensityMode(CalendarMonthDensityMode.list);

        // Second and third writes must not start until the first completes.
        expect(callCount, 1);

        releaseFirstWrite.complete();
        await ctrl.flushPreferenceWrites();

        expect(callCount, 3);
        expect(writtenPayloads.length, 3);
        final last = jsonDecode(writtenPayloads.last) as Map<String, dynamic>;
        expect(last['primaryCalendarSystem'], 'ethiopian');
        expect(last['monthDensityMode'], 'list');
      },
    );

    test(
      '7. User change made during an in-flight loadAll is not overwritten by stale DB data',
      () async {
        final readCompleter = Completer<String?>();

        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          readAppSetting: (_) => readCompleter.future,
          writeAppSetting: (_, __) async {},
        );
        addTearDown(ctrl.dispose);

        final loadFuture = ctrl.loadAll();
        // Wait a microtask so loadAll is awaiting readAppSetting.
        await Future<void>.delayed(Duration.zero);

        ctrl.setPrimaryCalendarSystem(CalendarSystem.ethiopian);

        // Complete the stale read with gregorian + list.
        readCompleter.complete(
          '{"primaryCalendarSystem":"gregorian","monthDensityMode":"list"}',
        );
        await loadFuture;

        // User's newer primaryCalendarSystem wins; untouched monthDensityMode loads.
        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        expect(ctrl.state.monthDensityMode, CalendarMonthDensityMode.list);
      },
    );

    testWidgets(
      '8. Explicit backup restoration (fromRestore: true) reloads restored preferences immediately even when CalendarView is mounted',
      (WidgetTester tester) async {
        final pagume2019 = CalendarDate.fromEthiopian(2019, 13, 3);
        final store = <String, String>{
          CalendarController.preferencesSettingKey:
              '{"primaryCalendarSystem":"gregorian","monthDensityMode":"compact"}',
        };
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          readAppSetting: (key) async => store[key],
          writeAppSetting: (key, value) async {
            store[key] = value;
          },
          initialState: CalendarModuleState(
            selectedCalendarDate: pagume2019,
            primaryCalendarSystem: CalendarSystem.gregorian,
            monthDensityMode: CalendarMonthDensityMode.compact,
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.binding.setSurfaceSize(const Size(800, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.gregorian);
        expect(ctrl.state.monthDensityMode, CalendarMonthDensityMode.compact);

        // Simulate backup restore replacing app_settings with Ethiopian + List.
        store[CalendarController.preferencesSettingKey] =
            '{"primaryCalendarSystem":"ethiopian","monthDensityMode":"list"}';
        await ctrl.loadAll(fromRestore: true);
        await tester.pumpAndSettle();

        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        expect(ctrl.state.monthDensityMode, CalendarMonthDensityMode.list);
        expect(
          find.descendant(
            of: find.byType(CalendarMonthGridCard),
            matching: find.textContaining('Pagume 2019 E.C.'),
          ),
          findsOneWidget,
        );

        // Simulate restoring a backup that omits calendar_preferences_v1.
        store.remove(CalendarController.preferencesSettingKey);
        await ctrl.loadAll(fromRestore: true);
        await tester.pumpAndSettle();

        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.gregorian);
        expect(ctrl.state.monthDensityMode, CalendarMonthDensityMode.compact);
      },
    );

    test(
      '9. Persistence write and read failures do not crash the controller or drop in-memory state',
      () async {
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          readAppSetting: (_) async => throw Exception('read failure'),
          writeAppSetting: (_, __) async => throw Exception('write failure'),
        );
        addTearDown(ctrl.dispose);

        await ctrl.loadAll();
        expect(ctrl.state.errorMessage, isNull);

        ctrl.setPrimaryCalendarSystem(CalendarSystem.ethiopian);
        ctrl.setMonthDensityMode(CalendarMonthDensityMode.list);
        await ctrl.flushPreferenceWrites();

        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        expect(ctrl.state.monthDensityMode, CalendarMonthDensityMode.list);
        expect(ctrl.state.errorMessage, isNull);
      },
    );

    test(
      '10 & 11. Backup export/import preserves calendar_preferences_v1 and leaves legacy keys untouched',
      () async {
        expect(
          AppSettingsBackupPolicy.documentedUserOwnedKeys,
          contains(CalendarController.preferencesSettingKey),
        );
        expect(
          AppSettingsBackupPolicy.isExportableUserSetting(
            CalendarController.preferencesSettingKey,
          ),
          isTrue,
        );

        final sourceDb = AppDatabase(NativeDatabase.memory());
        await sourceDb.ensureInitialized();
        addTearDown(sourceDb.close);

        // Verify legacy keys remain as seeded/untouched.
        expect(
          await sourceDb.readAppSetting('calendar_display_mode'),
          'dual',
        );
        expect(await sourceDb.readAppSetting('calendar_preference'), isNull);

        final sourceCtrl = CalendarController(
          repository: DriftCalendarRepository(sourceDb),
          readAppSetting: sourceDb.readAppSetting,
          writeAppSetting: sourceDb.writeAppSetting,
        );
        addTearDown(sourceCtrl.dispose);

        await sourceCtrl.loadAll();
        sourceCtrl.setPrimaryCalendarSystem(CalendarSystem.ethiopian);
        sourceCtrl.setMonthDensityMode(CalendarMonthDensityMode.stacked);
        await sourceCtrl.flushPreferenceWrites();

        // Legacy keys unchanged after updating Stage 1.2 preferences.
        expect(
          await sourceDb.readAppSetting('calendar_display_mode'),
          'dual',
        );
        expect(await sourceDb.readAppSetting('calendar_preference'), isNull);

        final snapshot =
            await DatabasePersistenceCoordinator(sourceDb).exportSnapshot();
        final exportedSettings = (snapshot['appSettings'] as List)
            .cast<Map<String, dynamic>>()
            .fold<Map<String, String>>(
          <String, String>{},
          (acc, entry) =>
              acc..[entry['key'] as String] = entry['value'] as String,
        );
        expect(
          exportedSettings[CalendarController.preferencesSettingKey],
          isNotNull,
        );
        expect(exportedSettings['calendar_display_mode'], 'dual');

        final targetDb = AppDatabase(NativeDatabase.memory());
        await targetDb.ensureInitialized();
        addTearDown(targetDb.close);

        await DatabasePersistenceCoordinator(targetDb)
            .importSnapshotDetailed(snapshot);

        final targetCtrl = CalendarController(
          repository: DriftCalendarRepository(targetDb),
          readAppSetting: targetDb.readAppSetting,
          writeAppSetting: targetDb.writeAppSetting,
        );
        addTearDown(targetCtrl.dispose);

        await targetCtrl.loadAll(fromRestore: true);

        expect(
            targetCtrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        expect(
          targetCtrl.state.monthDensityMode,
          CalendarMonthDensityMode.stacked,
        );
        expect(
          await targetDb.readAppSetting('calendar_display_mode'),
          'dual',
        );
        expect(await targetDb.readAppSetting('calendar_preference'), isNull);
      },
    );

    test(
      '12. Changing calendar system does not mutate selected dates or event dateIso values (incl. Pagume)',
      () async {
        final pagumeLeapDay = CalendarDate.fromEthiopian(2019, 13, 6);
        final expectedIso = pagumeLeapDay.toIsoString();
        final event = CalendarEventEntity(
          id: 'evt-pagume-6',
          title: 'Pagume Leap Check',
          dateIso: expectedIso,
        );

        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        addTearDown(db.close);

        final repo = DriftCalendarRepository(db);
        await repo.createEvent(event);

        final ctrl = CalendarController(
          repository: repo,
          readAppSetting: db.readAppSetting,
          writeAppSetting: db.writeAppSetting,
          initialState: CalendarModuleState(
            selectedCalendarDate: pagumeLeapDay,
          ),
        );
        addTearDown(ctrl.dispose);

        await ctrl.loadAll();
        ctrl.setPrimaryCalendarSystem(CalendarSystem.ethiopian);
        await ctrl.flushPreferenceWrites();

        expect(ctrl.state.selectedCalendarDate, pagumeLeapDay);
        expect(ctrl.state.selectedCalendarDate.toIsoString(), expectedIso);
        expect(ctrl.state.events.single.dateIso, expectedIso);

        ctrl.setPrimaryCalendarSystem(CalendarSystem.gregorian);
        await ctrl.flushPreferenceWrites();

        expect(ctrl.state.selectedCalendarDate, pagumeLeapDay);
        expect(ctrl.state.selectedCalendarDate.toIsoString(), expectedIso);
        expect(ctrl.state.events.single.dateIso, expectedIso);
        expect((await repo.getEventById('evt-pagume-6'))?.dateIso, expectedIso);
      },
    );
  });
}
