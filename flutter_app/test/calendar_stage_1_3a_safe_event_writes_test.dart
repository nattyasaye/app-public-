import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/calendar_repository.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_event_form_sheet.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

class _ControllableCalendarRepository implements ICalendarRepository {
  final List<CalendarEventEntity> events;
  int createCalls = 0;
  int updateCalls = 0;
  int deleteCalls = 0;
  Future<CalendarEventEntity> Function(CalendarEventEntity event)? onCreate;
  Future<CalendarEventEntity> Function(CalendarEventEntity event)? onUpdate;
  Future<void> Function(String id)? onDelete;
  Future<List<CalendarEventEntity>> Function()? onGetEvents;
  Future<CalendarEventEntity?> Function(String id)? onGetEventById;

  _ControllableCalendarRepository([List<CalendarEventEntity>? seed])
      : events = List<CalendarEventEntity>.from(seed ?? const []);

  @override
  Future<List<CalendarEventEntity>> getEvents({
    String? dateIso,
    String? category,
  }) async {
    if (onGetEvents != null) return onGetEvents!();
    return List<CalendarEventEntity>.from(events);
  }

  @override
  Future<CalendarEventEntity?> getEventById(String id) async {
    if (onGetEventById != null) return onGetEventById!(id);
    for (final evt in events) {
      if (evt.id == id) return evt;
    }
    return null;
  }

  @override
  Future<CalendarEventEntity> createEvent(CalendarEventEntity event) async {
    createCalls++;
    if (onCreate != null) {
      return onCreate!(event);
    }
    events.add(event);
    return event;
  }

  @override
  Future<CalendarEventEntity> updateEvent(CalendarEventEntity event) async {
    updateCalls++;
    if (onUpdate != null) {
      return onUpdate!(event);
    }
    final idx = events.indexWhere((e) => e.id == event.id);
    if (idx < 0) {
      throw StateError('Calendar event not found: ${event.id}');
    }
    events[idx] = event;
    return event;
  }

  @override
  Future<void> deleteEvent(String id) async {
    deleteCalls++;
    if (onDelete != null) {
      await onDelete!(id);
      return;
    }
    events.removeWhere((e) => e.id == id);
  }
}

class _FailingNotificationService implements INotificationService {
  @override
  Future<void> initialize() async {
    throw Exception('Notification plugin unavailable');
  }

  @override
  Future<bool> requestPermissions() async {
    throw Exception('Permission prompt failed');
  }

  @override
  Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {
    throw Exception('Schedule failed');
  }

  @override
  Future<void> cancelReminder(String id) async {
    throw Exception('Cancel failed');
  }

  @override
  Future<void> cancelAllReminders() async {
    throw Exception('Cancel all failed');
  }
}

Widget _buildHost({
  required CalendarController controller,
  CalendarEventEntity? existing,
  CalendarDate? initialDate,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: FilledButton(
            onPressed: () {
              unawaited(
                showCalendarEventFormSheet(
                  context: context,
                  calendarController: controller,
                  existing: existing,
                  initialDate: initialDate,
                ),
              );
            },
            child: const Text('Open Form'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Calendar Stage 1.3A — Safe Event Writes', () {
    testWidgets(
      '1. Failed create reuses exact pendingCreateId, preserves all fields, shows top error banner, and Retry succeeds',
      (WidgetTester tester) async {
        var shouldFail = true;
        final attemptedIds = <String>[];
        final initialDate = CalendarDate(year: 2026, month: 12, day: 15);
        final expectedDate = CalendarDate(year: 2026, month: 12, day: 17);
        final expectedEndDate = CalendarDate(year: 2026, month: 12, day: 19);
        final repo = _ControllableCalendarRepository();
        repo.onCreate = (event) async {
          attemptedIds.add(event.id);
          if (shouldFail) {
            throw Exception('SQLite write busy');
          }
          repo.events.add(event);
          return event;
        };

        final ctrl = CalendarController(
          repository: repo,
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 12, day: 1),
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          _buildHost(controller: ctrl, initialDate: initialDate),
        );
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        // Fill title, date, category, all-day, reminder, multi-day end, notes.
        await tester.enterText(
          find.byType(TextField).first,
          'Clinic Follow-Up',
        );
        final dateButton = find.text('Date: 2026-12-15');
        await tester.ensureVisible(dateButton);
        await tester.pumpAndSettle();
        await tester.tap(dateButton);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel(RegExp(r'^2026-12-17,')));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Personal'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Health').last);
        await tester.pumpAndSettle();

        final notesField = find.descendant(
          of: find.widgetWithText(DaywellTextField, 'Notes (optional)'),
          matching: find.byType(TextField),
        );
        await tester.ensureVisible(notesField);
        await tester.enterText(notesField, 'Bring lab results and ID');

        final allDaySwitch = find.widgetWithText(SwitchListTile, 'All Day');
        await tester.ensureVisible(allDaySwitch);
        await tester.tap(allDaySwitch);
        await tester.pumpAndSettle();

        final multiDayButton = find.text('Multi-day End');
        await tester.ensureVisible(multiDayButton);
        await tester.tap(multiDayButton);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel(RegExp(r'^2026-12-19,')));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        final reminderSwitch = find.widgetWithText(SwitchListTile, 'Reminder');
        await tester.ensureVisible(reminderSwitch);
        await tester.tap(reminderSwitch);
        await tester.pumpAndSettle();

        final addEventButton = find.widgetWithText(FilledButton, 'Add Event');
        await tester.ensureVisible(addEventButton);
        await tester.pumpAndSettle();
        await tester.tap(addEventButton);
        await tester.pumpAndSettle();

        // Error banner renders above the title field with entered data intact.
        expect(find.text('Could not add event'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Could not add event')).dy <
              tester.getTopLeft(find.byType(TextField).first).dy,
          isTrue,
        );
        expect(find.text('Clinic Follow-Up'), findsOneWidget);
        expect(find.text('Bring lab results and ID'), findsOneWidget);
        expect(find.text('Date: 2026-12-17'), findsOneWidget);
        expect(find.text('End: 2026-12-19'), findsOneWidget);
        expect(find.text('Health'), findsOneWidget);
        expect(repo.events, isEmpty);
        expect(ctrl.state.errorMessage, isNull);
        expect(ctrl.lastWriteErrorMessage, isNotNull);
        expect(
          ctrl.state.selectedCalendarDate,
          CalendarDate(year: 2026, month: 12, day: 1),
        );

        // Retry after clearing failure reuses the exact same pendingCreateId.
        shouldFail = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(attemptedIds.length, 2);
        expect(attemptedIds[0], attemptedIds[1]);
        expect(find.text('Could not add event'), findsNothing);
        expect(repo.events.length, 1);
        final saved = repo.events.single;
        expect(saved.id, attemptedIds[0]);
        expect(saved.title, 'Clinic Follow-Up');
        expect(saved.notes, 'Bring lab results and ID');
        expect(saved.dateIso, expectedDate.toIsoString());
        expect(saved.endDateIso, expectedEndDate.toIsoString());
        expect(saved.category, 'health');
        expect(saved.isAllDay, isTrue);
        expect(saved.startTime, isNull);
        expect(saved.endTime, isNull);
        expect(saved.hasReminder, isTrue);
        expect(ctrl.lastWriteErrorMessage, isNull);
        expect(ctrl.state.selectedCalendarDate, expectedDate);
      },
    );

    testWidgets(
      '2 & 3. Failed edit preserves all fields (including times) and Retry succeeds cleanly',
      (WidgetTester tester) async {
        var shouldFail = true;
        final original = CalendarEventEntity(
          id: 'evt-edit-safe-1',
          title: 'Original Meeting',
          dateIso: '2026-12-18',
          endDateIso: '2026-12-20',
          isAllDay: false,
          startTime: '08:30',
          endTime: '09:45',
          category: 'finance',
          hasReminder: true,
          notes: 'Original notes',
        );
        final repo = _ControllableCalendarRepository(<CalendarEventEntity>[
          original,
        ]);
        repo.onUpdate = (event) async {
          if (shouldFail) {
            throw Exception('Disk full');
          }
          final idx = repo.events.indexWhere((e) => e.id == event.id);
          repo.events[idx] = event;
          return event;
        };
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);
        await ctrl.loadAll();

        await tester.pumpWidget(
          _buildHost(controller: ctrl, existing: original),
        );
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextField).first,
          'Updated Meeting Title',
        );
        await tester.tap(find.text('Finance'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Work').last);
        await tester.pumpAndSettle();
        final notesField = find.descendant(
          of: find.widgetWithText(DaywellTextField, 'Notes (optional)'),
          matching: find.byType(TextField),
        );
        await tester.ensureVisible(notesField);
        await tester.enterText(notesField, 'Updated notes draft');
        final reminderSwitch = find.widgetWithText(SwitchListTile, 'Reminder');
        await tester.ensureVisible(reminderSwitch);
        await tester.tap(reminderSwitch);
        await tester.pumpAndSettle();

        final saveButton = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(saveButton);
        await tester.pumpAndSettle();
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        // Form stays open with error banner at top and edits preserved.
        expect(find.text('Could not save changes'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Could not save changes')).dy <
              tester.getTopLeft(find.byType(TextField).first).dy,
          isTrue,
        );
        expect(find.text('Updated Meeting Title'), findsOneWidget);
        expect(find.text('Updated notes draft'), findsOneWidget);
        expect(find.text('Start: 08:30'), findsOneWidget);
        expect(find.text('End: 09:45'), findsOneWidget);
        expect(find.text('End: 2026-12-20'), findsOneWidget);
        expect(find.text('Work'), findsOneWidget);

        // Stored event remains unchanged in both repo and controller.
        expect(repo.events.single.title, 'Original Meeting');
        expect(repo.events.single.notes, 'Original notes');
        expect(repo.events.single.category, 'finance');
        expect(repo.events.single.hasReminder, isTrue);
        expect(ctrl.state.events.single.title, 'Original Meeting');
        expect(ctrl.state.errorMessage, isNull);

        // Retry succeeds and persists every preserved field.
        shouldFail = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Edit Event'), findsNothing);
        final updated = repo.events.single;
        expect(updated.title, 'Updated Meeting Title');
        expect(updated.notes, 'Updated notes draft');
        expect(updated.dateIso, '2026-12-18');
        expect(updated.endDateIso, '2026-12-20');
        expect(updated.isAllDay, isFalse);
        expect(updated.startTime, '08:30');
        expect(updated.endTime, '09:45');
        expect(updated.category, 'work');
        expect(updated.hasReminder, isFalse);
        expect(ctrl.lastWriteErrorMessage, isNull);
      },
    );

    testWidgets(
      '4a. Repeated submission while a save is in progress cannot create duplicate events',
      (WidgetTester tester) async {
        final saveCompleter = Completer<CalendarEventEntity>();
        final repo = _ControllableCalendarRepository();
        repo.onCreate = (event) async {
          await saveCompleter.future;
          repo.events.add(event);
          return event;
        };
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(_buildHost(controller: ctrl));
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'Once Only');
        await tester.pumpAndSettle();

        final addButton = find.widgetWithText(FilledButton, 'Add Event');
        await tester.ensureVisible(addButton);
        await tester.pumpAndSettle();
        await tester.tap(addButton);
        await tester.pump();
        await tester.tap(addButton, warnIfMissed: false);
        await tester.pump();

        expect(repo.createCalls, 1);

        saveCompleter.complete(
          CalendarEventEntity(
            id: 'ignored',
            title: 'Once Only',
            dateIso: '2026-12-18',
          ),
        );
        await tester.pumpAndSettle();

        expect(repo.createCalls, 1);
        expect(repo.events.length, 1);
        expect(repo.events.single.title, 'Once Only');
      },
    );

    test(
      '4b. Concurrent controller-level createEvent and updateEvent for same ID execute only once',
      () async {
        final createCompleter = Completer<void>();
        final updateCompleter = Completer<void>();
        final existing = CalendarEventEntity(
          id: 'evt-existing-conc',
          title: 'Initial',
          dateIso: '2026-12-20',
        );
        final repo = _ControllableCalendarRepository(<CalendarEventEntity>[
          existing,
        ]);
        repo.onCreate = (event) async {
          await createCompleter.future;
          repo.events.add(event);
          return event;
        };
        repo.onUpdate = (event) async {
          await updateCompleter.future;
          final idx = repo.events.indexWhere((e) => e.id == event.id);
          repo.events[idx] = event;
          return event;
        };
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);
        await ctrl.loadAll();

        final c1 = ctrl.createEvent(
          id: 'evt-conc-new',
          title: 'First Create',
          dateIso: '2026-12-21',
        );
        final c2 = ctrl.createEvent(
          id: 'evt-conc-new',
          title: 'Second Create',
          dateIso: '2026-12-21',
        );
        expect(await c2, isNull);
        expect(repo.createCalls, 1);
        createCompleter.complete();
        expect((await c1)?.id, 'evt-conc-new');
        expect(repo.createCalls, 1);

        final u1 = ctrl.updateEvent(existing.copyWith(title: 'First Edit'));
        final u2 = ctrl.updateEvent(existing.copyWith(title: 'Second Edit'));
        expect(await u2, isFalse);
        expect(repo.updateCalls, 1);
        updateCompleter.complete();
        expect(await u1, isTrue);
        expect(repo.updateCalls, 1);
        expect(
          repo.events.firstWhere((e) => e.id == existing.id).title,
          'First Edit',
        );
      },
    );

    test(
      '5a. Update and delete are mutually exclusive for same ID, and stale refresh never reintroduces deleted event',
      () async {
        final updateCompleter = Completer<void>();
        final deleteCompleter = Completer<void>();
        final target = CalendarEventEntity(
          id: 'evt-race-1',
          title: 'Race Target',
          dateIso: '2026-12-22',
        );
        final other = CalendarEventEntity(
          id: 'evt-other-1',
          title: 'Keep Me',
          dateIso: '2026-12-23',
        );
        final repo = _ControllableCalendarRepository(<CalendarEventEntity>[
          target,
          other,
        ]);
        repo.onUpdate = (event) async {
          await updateCompleter.future;
          final idx = repo.events.indexWhere((e) => e.id == event.id);
          if (idx >= 0) repo.events[idx] = event;
          return event;
        };
        repo.onDelete = (id) async {
          await deleteCompleter.future;
          repo.events.removeWhere((e) => e.id == id);
        };
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);
        await ctrl.loadAll();

        // Update in flight blocks concurrent deleteEvent for the same ID.
        final updateFuture = ctrl.updateEvent(target.copyWith(title: 'Edited'));
        expect(await ctrl.deleteEvent(target.id), isFalse);
        expect(repo.deleteCalls, 0);
        updateCompleter.complete();
        expect(await updateFuture, isTrue);

        // Delete in flight blocks concurrent updateEvent for the same ID.
        final deleteFuture = ctrl.deleteEvent(target.id);
        expect(
          await ctrl.updateEvent(target.copyWith(title: 'Late Edit')),
          isFalse,
        );
        expect(repo.updateCalls, 1);
        deleteCompleter.complete();
        expect(await deleteFuture, isTrue);
        expect(ctrl.state.events.map((e) => e.id), ['evt-other-1']);

        // Stale getEvents() returning the deleted ID must not reintroduce it.
        repo.onGetEvents = () async => <CalendarEventEntity>[target, other];
        await ctrl.loadAll();
        expect(ctrl.state.events.map((e) => e.id), ['evt-other-1']);

        // Stale save fallback merge must not reintroduce the deleted ID.
        repo.onGetEvents = () async => throw Exception('Reload failed');
        final savedOther = await ctrl.updateEvent(
          other.copyWith(title: 'Keep Me Updated'),
        );
        expect(savedOther, isTrue);
        expect(ctrl.state.events.map((e) => e.id), ['evt-other-1']);
      },
    );

    testWidgets(
      '6. Commit-then-error with read-back failure and edited Retry reports conflict without overwriting Draft A',
      (WidgetTester tester) async {
        var createAttempt = 0;
        var readBackFail = true;
        final repo = _ControllableCalendarRepository();
        repo.onCreate = (event) async {
          createAttempt++;
          if (createAttempt == 1) {
            // Draft A committed in DB, then acknowledgement threw.
            repo.events.add(event);
            throw Exception('Lost write acknowledgement');
          }
          // Subsequent attempt with same ID hits primary key conflict.
          throw Exception('UNIQUE constraint failed: calendar_events.id');
        };
        repo.onGetEventById = (id) async {
          if (readBackFail) {
            throw Exception('Read-back unavailable');
          }
          for (final evt in repo.events) {
            if (evt.id == id) return evt;
          }
          return null;
        };

        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(_buildHost(controller: ctrl));
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        // Attempt 1: Draft A commits, response + read-back both fail.
        await tester.enterText(find.byType(TextField).first, 'Draft A');
        await tester.pumpAndSettle();
        final firstAddButton = find.widgetWithText(FilledButton, 'Add Event');
        await tester.ensureVisible(firstAddButton);
        await tester.pumpAndSettle();
        await tester.tap(firstAddButton);
        await tester.pumpAndSettle();

        expect(find.text('Could not add event'), findsOneWidget);
        expect(repo.events.length, 1);
        expect(repo.events.single.title, 'Draft A');

        // User edits form to Draft B and retries while read-back now works.
        readBackFail = false;
        await tester.enterText(find.byType(TextField).first, 'Draft B');
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        // Must NOT report success or overwrite Draft A; must show conflict UI.
        expect(find.text('Earlier version already saved'), findsOneWidget);
        expect(find.text('Retry'), findsNothing);
        expect(find.text('Draft B'), findsOneWidget);
        expect(repo.events.length, 1);
        expect(repo.events.single.title, 'Draft A');
        expect(ctrl.lastCreateConflictEvent?.title, 'Draft A');
        expect(ctrl.state.events.length, 1);
        expect(ctrl.state.events.single.title, 'Draft A');
        expect(ctrl.lastWriteErrorMessage, isNotNull);

        // Reverting to exact Draft A payload recovers idempotently with 1 row.
        await tester.enterText(find.byType(TextField).first, 'Draft A');
        await tester.pumpAndSettle();
        final addEventButton = find.widgetWithText(FilledButton, 'Add Event');
        await tester.ensureVisible(addEventButton);
        await tester.pumpAndSettle();
        await tester.tap(addEventButton);
        await tester.pumpAndSettle();

        expect(find.text('Add Event'), findsNothing);
        expect(repo.events.length, 1);
        expect(repo.events.single.title, 'Draft A');
        expect(ctrl.lastCreateConflictEvent, isNull);
        expect(ctrl.lastWriteErrorMessage, isNull);
      },
    );

    test(
      '7. updateEvent recovers via fallback merge when post-write getEvents() fails',
      () async {
        final original = CalendarEventEntity(
          id: 'evt-upd-reload-fail',
          title: 'Before Edit',
          dateIso: '2026-12-21',
        );
        final repo = _ControllableCalendarRepository(<CalendarEventEntity>[
          original,
        ])
          ..onGetEvents = () async => throw Exception('Reload failed');
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);

        final ok = await ctrl.updateEvent(
          original.copyWith(title: 'After Edit'),
        );
        expect(ok, isTrue);
        expect(ctrl.lastWriteErrorMessage, isNull);
        expect(ctrl.state.events.length, 1);
        expect(ctrl.state.events.single.id, 'evt-upd-reload-fail');
        expect(ctrl.state.events.single.title, 'After Edit');
      },
    );

    test(
      '8. Post-write notification and permission failures never report confirmed DB writes as failed',
      () async {
        final repo = _ControllableCalendarRepository();
        final ctrl = CalendarController(
          repository: repo,
          notificationService: _FailingNotificationService(),
        );
        addTearDown(ctrl.dispose);

        final created = await ctrl.createEvent(
          id: 'evt-notif-fail-1',
          title: 'Reminder Event',
          dateIso: '2026-12-29',
          hasReminder: true,
        );
        expect(created, isNotNull);
        expect(repo.events.length, 1);
        expect(ctrl.lastWriteErrorMessage, isNull);

        final updated = await ctrl.updateEvent(
          created!.copyWith(title: 'Reminder Event Updated'),
        );
        expect(updated, isTrue);
        expect(repo.events.single.title, 'Reminder Event Updated');
        expect(ctrl.lastWriteErrorMessage, isNull);

        final deleted = await ctrl.deleteEvent(created.id);
        expect(deleted, isTrue);
        expect(repo.events, isEmpty);
        expect(ctrl.lastWriteErrorMessage, isNull);
      },
    );

    test(
      '9. In-flight write guards are released after exceptions for create, update, and delete',
      () async {
        var failCreate = true;
        var failUpdate = true;
        var failDelete = true;
        final repo = _ControllableCalendarRepository();
        repo.onCreate = (event) async {
          if (failCreate) throw Exception('Create failed');
          repo.events.add(event);
          return event;
        };
        repo.onUpdate = (event) async {
          if (failUpdate) throw Exception('Update failed');
          final idx = repo.events.indexWhere((e) => e.id == event.id);
          repo.events[idx] = event;
          return event;
        };
        repo.onDelete = (id) async {
          if (failDelete) throw Exception('Delete failed');
          repo.events.removeWhere((e) => e.id == id);
        };
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);

        const id = 'evt-guard-release';
        expect(
          await ctrl.createEvent(
              id: id, title: 'Retry Me', dateIso: '2026-12-20'),
          isNull,
        );
        failCreate = false;
        final created = await ctrl.createEvent(
          id: id,
          title: 'Retry Me',
          dateIso: '2026-12-20',
        );
        expect(created, isNotNull);

        expect(
          await ctrl.updateEvent(created!.copyWith(title: 'Edited')),
          isFalse,
        );
        failUpdate = false;
        expect(
          await ctrl.updateEvent(created.copyWith(title: 'Edited')),
          isTrue,
        );

        expect(await ctrl.deleteEvent(id), isFalse);
        expect(ctrl.state.events.map((e) => e.id), [id]);
        failDelete = false;
        expect(await ctrl.deleteEvent(id), isTrue);
        expect(ctrl.state.events, isEmpty);
      },
    );

    test(
      '10. Real SQLite AppDatabase handles duplicate-ID create retry/conflict and missing-row update safely',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        addTearDown(db.close);

        final repo = DriftCalendarRepository(db);
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);

        final existing = await repo.createEvent(
          CalendarEventEntity(
            id: 'evt-sqlite-1',
            title: 'Stored Event',
            dateIso: '2026-12-22',
            notes: 'Keep intact',
          ),
        );
        await ctrl.loadAll();

        // Missing-row update fails and preserves existing SQLite row.
        final missingOk = await ctrl.updateEvent(
          CalendarEventEntity(
            id: 'evt-missing-id',
            title: 'Ghost Edit',
            dateIso: existing.dateIso,
            notes: existing.notes,
          ),
        );
        expect(missingOk, isFalse);
        expect(ctrl.lastWriteErrorMessage, isNotNull);
        expect(
            (await repo.getEventById('evt-sqlite-1'))?.title, 'Stored Event');
        expect((await repo.getEventById('evt-sqlite-1'))?.notes, 'Keep intact');

        // Duplicate-ID create with matching payload recovers cleanly with 1 row.
        final matching = await ctrl.createEvent(
          id: 'evt-sqlite-1',
          title: 'Stored Event',
          dateIso: '2026-12-22',
          notes: 'Keep intact',
        );
        expect(matching, isNotNull);
        expect((await repo.getEvents()).length, 1);

        // Duplicate-ID create with differing payload reports conflict without overwrite.
        final conflicting = await ctrl.createEvent(
          id: 'evt-sqlite-1',
          title: 'Different Draft',
          dateIso: '2026-12-22',
          notes: 'Keep intact',
        );
        expect(conflicting, isNull);
        expect(ctrl.lastCreateConflictEvent?.title, 'Stored Event');
        expect((await repo.getEvents()).length, 1);
        expect(
            (await repo.getEventById('evt-sqlite-1'))?.title, 'Stored Event');
      },
    );

    testWidgets(
      'Validation failure clears stale save error banner',
      (WidgetTester tester) async {
        final repo = _ControllableCalendarRepository()
          ..onCreate = (_) async => throw Exception('Write failed');
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(_buildHost(controller: ctrl));
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'Transient Title');
        await tester.pumpAndSettle();
        final initialAddButton = find.widgetWithText(FilledButton, 'Add Event');
        await tester.ensureVisible(initialAddButton);
        await tester.pumpAndSettle();
        await tester.tap(initialAddButton);
        await tester.pumpAndSettle();
        expect(find.text('Could not add event'), findsOneWidget);

        // Clear title and submit -> validation error replaces stale save error.
        await tester.enterText(find.byType(TextField).first, '');
        await tester.pumpAndSettle();
        final addEventButton = find.widgetWithText(FilledButton, 'Add Event');
        await tester.ensureVisible(addEventButton);
        await tester.pumpAndSettle();
        await tester.tap(addEventButton);
        await tester.pumpAndSettle();

        expect(find.text('Could not add event'), findsNothing);
        expect(find.text('Event title is required'), findsOneWidget);
        expect(ctrl.lastWriteErrorMessage, isNull);
      },
    );

    testWidgets(
      'Delete failure locks buttons while pending, shows error banner, keeps sheet open, and releases lock',
      (WidgetTester tester) async {
        final deleteCompleter = Completer<void>();
        final existing = CalendarEventEntity(
          id: 'evt-del-lock-1',
          title: 'Protected Event',
          dateIso: '2026-12-24',
        );
        final repo = _ControllableCalendarRepository(<CalendarEventEntity>[
          existing,
        ])
          ..onDelete = (_) async {
            await deleteCompleter.future;
            throw Exception('Delete failed');
          };
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);
        await ctrl.loadAll();

        await tester.pumpWidget(
          _buildHost(controller: ctrl, existing: existing),
        );
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        final deleteButton = find.text('Delete');
        await tester.ensureVisible(deleteButton);
        await tester.pumpAndSettle();
        await tester.tap(deleteButton);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Delete'),
          ),
        );
        await tester.pump();
        // Let the confirmation dialog finish popping without pumpAndSettle
        // (the Save button renders an active CircularProgressIndicator).
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();

        // While deletion is pending, Save/Cancel/Delete cannot fire again.
        await tester.tap(find.widgetWithText(FilledButton, 'Save'),
            warnIfMissed: false);
        await tester.tap(find.widgetWithText(TextButton, 'Cancel'),
            warnIfMissed: false);
        await tester.tap(find.text('Delete'), warnIfMissed: false);
        await tester.pump();
        expect(repo.deleteCalls, 1);
        expect(repo.updateCalls, 0);
        expect(find.text('Edit Event'), findsOneWidget);

        // Complete with error -> banner shown, no save Retry button, sheet stays open, lock released.
        deleteCompleter.complete();
        await tester.pumpAndSettle();
        expect(find.text('Could not delete event'), findsOneWidget);
        expect(find.text('Retry'), findsNothing);
        expect(find.text('Edit Event'), findsOneWidget);
        expect(repo.events.length, 1);
        expect(ctrl.state.errorMessage, isNull);
        expect(ctrl.lastWriteErrorMessage, isNotNull);

        // After lock release, Cancel can close the clean form.
        final cancelButton = find.widgetWithText(TextButton, 'Cancel');
        await tester.ensureVisible(cancelButton);
        await tester.pumpAndSettle();
        await tester.tap(cancelButton);
        await tester.pumpAndSettle();
        expect(find.text('Edit Event'), findsNothing);
      },
    );

    testWidgets(
      'Unsaved-edit navigation protection stays active after a failed save',
      (WidgetTester tester) async {
        final original = CalendarEventEntity(
          id: 'evt-pop-protect',
          title: 'Initial Title',
          dateIso: '2026-12-25',
        );
        final repo = _ControllableCalendarRepository(<CalendarEventEntity>[
          original,
        ])
          ..onUpdate = (_) async => throw Exception('Save failed');
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);
        await ctrl.loadAll();

        await tester.pumpWidget(
          _buildHost(controller: ctrl, existing: original),
        );
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'Edited Draft');
        await tester.pumpAndSettle();
        final saveButton = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(saveButton);
        await tester.pumpAndSettle();
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        expect(find.text('Could not save changes'), findsOneWidget);

        final cancelButton = find.widgetWithText(TextButton, 'Cancel');
        await tester.ensureVisible(cancelButton);
        await tester.pumpAndSettle();
        await tester.tap(cancelButton);
        await tester.pumpAndSettle();
        expect(find.text('Unsaved Changes'), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Save'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Edit Event'), findsOneWidget);
        expect(find.text('Edited Draft'), findsOneWidget);
        expect(repo.events.single.title, 'Initial Title');

        await tester.ensureVisible(cancelButton);
        await tester.pumpAndSettle();
        await tester.tap(cancelButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Event'), findsNothing);
        expect(repo.events.single.title, 'Initial Title');
      },
    );
  });
}
