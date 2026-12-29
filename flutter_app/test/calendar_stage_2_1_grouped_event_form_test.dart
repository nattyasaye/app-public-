import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/calendar_repository.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_event_form_sheet.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

class _FakeCalendarRepository implements ICalendarRepository {
  final List<CalendarEventEntity> events;
  Future<CalendarEventEntity> Function(CalendarEventEntity event)? onCreate;
  Future<CalendarEventEntity> Function(CalendarEventEntity event)? onUpdate;

  _FakeCalendarRepository([List<CalendarEventEntity>? seed])
      : events = List<CalendarEventEntity>.from(seed ?? const []);

  @override
  Future<List<CalendarEventEntity>> getEvents({
    String? dateIso,
    String? category,
  }) async {
    return List<CalendarEventEntity>.from(events);
  }

  @override
  Future<CalendarEventEntity?> getEventById(String id) async {
    for (final evt in events) {
      if (evt.id == id) return evt;
    }
    return null;
  }

  @override
  Future<CalendarEventEntity> createEvent(CalendarEventEntity event) async {
    if (onCreate != null) return onCreate!(event);
    if (events.any((e) => e.id == event.id)) {
      throw StateError('UNIQUE constraint failed: calendar_events.id');
    }
    events.add(event);
    return event;
  }

  @override
  Future<CalendarEventEntity> updateEvent(CalendarEventEntity event) async {
    if (onUpdate != null) return onUpdate!(event);
    final idx = events.indexWhere((e) => e.id == event.id);
    if (idx < 0) {
      throw StateError('Calendar event not found: ${event.id}');
    }
    events[idx] = event;
    return event;
  }

  @override
  Future<void> deleteEvent(String id) async {
    events.removeWhere((e) => e.id == id);
  }
}

Widget _buildHost({
  required CalendarController controller,
  CalendarEventEntity? existing,
  CalendarDate? initialDate,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    builder: (context, child) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      );
    },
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

Finder _fieldByLabel(String label) {
  return find.descendant(
    of: find.widgetWithText(DaywellTextField, label),
    matching: find.byType(TextField),
  );
}

Finder _recurrenceDropdown() {
  return find.descendant(
    of: find.widgetWithText(DaywellDropdownField<String>, 'Recurrence'),
    matching: find.byType(DropdownButtonFormField<String>),
  );
}

Future<void> _selectRecurrence(
  WidgetTester tester,
  String optionLabel,
) async {
  await tester.pumpAndSettle();
  final dropdown = _recurrenceDropdown();
  await tester.ensureVisible(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(optionLabel).last);
  await tester.pumpAndSettle();
}

Future<void> _pumpUntil(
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
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Calendar Stage 2.1 — Grouped Event Form, Location & Recurrence', () {
    testWidgets(
      '1. New event defaults to reminder OFF and recurrence None (null)',
      (WidgetTester tester) async {
        final repo = _FakeCalendarRepository();
        final ctrl = CalendarController(
          repository: repo,
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 12, day: 15),
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(_buildHost(controller: ctrl));
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        expect(find.text('Event details'), findsOneWidget);
        expect(find.text('Date and time'), findsOneWidget);
        expect(find.text('Additional details'), findsOneWidget);
        expect(find.text('More details (Multi-day, Notes)'), findsNothing);

        final reminderTile = tester.widget<SwitchListTile>(
          find.widgetWithText(SwitchListTile, 'Reminder'),
        );
        expect(reminderTile.value, isFalse);

        expect(
          find.descendant(
            of: _recurrenceDropdown(),
            matching: find.text('None'),
          ),
          findsOneWidget,
        );

        await tester.enterText(_fieldByLabel('Event Title *'), 'Quick Errand');
        await tester.pumpAndSettle();
        final addButton = find.widgetWithText(FilledButton, 'Add Event');
        await tester.ensureVisible(addButton);
        await tester.pumpAndSettle();
        await tester.tap(addButton);
        await tester.pumpAndSettle();

        final saved = repo.events.single;
        expect(saved.hasReminder, isFalse);
        expect(saved.recurrence, isNull);
        expect(saved.location, isNull);
      },
    );

    testWidgets(
      '2 & 3. Existing reminder ON and OFF states are preserved on edit',
      (WidgetTester tester) async {
        final onEvent = CalendarEventEntity(
          id: 'evt-rem-on',
          title: 'Morning Standup',
          dateIso: '2026-12-15',
          hasReminder: true,
        );
        final offEvent = CalendarEventEntity(
          id: 'evt-rem-off',
          title: 'Quiet Reading',
          dateIso: '2026-12-16',
          hasReminder: false,
        );
        final repo = _FakeCalendarRepository([onEvent, offEvent]);
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);
        await ctrl.loadAll();

        // Reminder ON preserved
        await tester.pumpWidget(
          _buildHost(controller: ctrl, existing: onEvent),
        );
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();
        final onTile = tester.widget<SwitchListTile>(
          find.widgetWithText(SwitchListTile, 'Reminder'),
        );
        expect(onTile.value, isTrue);
        final saveOn = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(saveOn);
        await tester.pumpAndSettle();
        await tester.tap(saveOn);
        await tester.pumpAndSettle();
        expect(
          repo.events.firstWhere((e) => e.id == 'evt-rem-on').hasReminder,
          isTrue,
        );

        // Reminder OFF preserved
        await tester.pumpWidget(
          _buildHost(controller: ctrl, existing: offEvent),
        );
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();
        final offTile = tester.widget<SwitchListTile>(
          find.widgetWithText(SwitchListTile, 'Reminder'),
        );
        expect(offTile.value, isFalse);
        final saveOff = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(saveOff);
        await tester.pumpAndSettle();
        await tester.tap(saveOff);
        await tester.pumpAndSettle();
        expect(
          repo.events.firstWhere((e) => e.id == 'evt-rem-off').hasReminder,
          isFalse,
        );
      },
    );

    testWidgets(
      '4 & 5. Every supported recurrence option can be selected and saved',
      (WidgetTester tester) async {
        final cases = <(String, String?)>[
          ('None', null),
          ('Daily', 'daily'),
          ('Weekly', 'weekly'),
          ('Monthly', 'monthly'),
          ('Yearly', 'yearly'),
        ];
        final repo = _FakeCalendarRepository();
        final ctrl = CalendarController(
          repository: repo,
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 12, day: 15),
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(_buildHost(controller: ctrl));
        for (final (label, expected) in cases) {
          await tester.tap(find.text('Open Form'));
          await tester.pumpAndSettle();

          await tester.enterText(
            _fieldByLabel('Event Title *'),
            'Recurrence $label',
          );
          await _selectRecurrence(tester, label);

          final addButton = find.widgetWithText(FilledButton, 'Add Event');
          await tester.ensureVisible(addButton);
          await tester.pumpAndSettle();
          await tester.tap(addButton);
          await tester.pumpAndSettle();

          final saved = repo.events.last;
          expect(saved.title, 'Recurrence $label');
          expect(saved.recurrence, expected);
        }
      },
    );

    testWidgets(
      '6, 7 & 8. Location and recurrence round-trip through SQLite and clear cleanly when empty or None',
      (WidgetTester tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        final repo = DriftCalendarRepository(db);
        final ctrl = CalendarController(
          repository: repo,
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 12, day: 15),
          ),
        );
        addTearDown(() async {
          ctrl.dispose();
          await tester.runAsync(
            () => db.close().timeout(const Duration(seconds: 10)),
          );
        });
        await tester.runAsync(db.ensureInitialized);

        // Create with location & weekly recurrence
        await tester.pumpWidget(_buildHost(controller: ctrl));
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        await tester.enterText(_fieldByLabel('Event Title *'), 'Clinic Visit');
        final locationField = _fieldByLabel('Location (optional)');
        await tester.ensureVisible(locationField);
        await tester.enterText(locationField, '  Bole Medical Center  ');
        await _selectRecurrence(tester, 'Weekly');

        final addButton = find.widgetWithText(FilledButton, 'Add Event');
        await tester.ensureVisible(addButton);
        await tester.pumpAndSettle();
        await tester.tap(addButton);
        await _pumpUntil(
          tester,
          () =>
              (ctrl.state.events.length == 1 &&
                  find.text('Event details').evaluate().isEmpty) ||
              ctrl.lastWriteErrorMessage != null,
          reason: 'Creating calendar event in SQLite did not finish.',
        );
        expect(ctrl.lastWriteErrorMessage, isNull);

        final stored = (await tester.runAsync(repo.getEvents))!.single;
        expect(stored.location, 'Bole Medical Center');
        expect(stored.recurrence, 'weekly');

        // Reopen existing -> verify populated, then clear location & recurrence
        await tester.pumpWidget(
          _buildHost(controller: ctrl, existing: stored),
        );
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        expect(find.text('Bole Medical Center'), findsOneWidget);
        expect(
          find.descendant(
            of: _recurrenceDropdown(),
            matching: find.text('Weekly'),
          ),
          findsOneWidget,
        );

        final editLocation = _fieldByLabel('Location (optional)');
        await tester.ensureVisible(editLocation);
        await tester.enterText(editLocation, '   ');
        await _selectRecurrence(tester, 'None');

        final saveButton = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(saveButton);
        await tester.pumpAndSettle();
        await tester.tap(saveButton);
        await _pumpUntil(
          tester,
          () =>
              (ctrl.state.events.any(
                    (e) =>
                        e.id == stored.id &&
                        e.location == null &&
                        e.recurrence == null,
                  ) &&
                  find.text('Event details').evaluate().isEmpty) ||
              ctrl.lastWriteErrorMessage != null,
          reason: 'Updating calendar event in SQLite did not finish.',
        );
        expect(ctrl.lastWriteErrorMessage, isNull);

        final cleared = await tester.runAsync(
          () => repo.getEventById(stored.id),
        );
        expect(cleared, isNotNull);
        expect(cleared!.location, isNull);
        expect(cleared.recurrence, isNull);
      },
    );

    testWidgets(
      '9 & 10. Multi-day event start and end dates stay preserved when editing details or recurrence',
      (WidgetTester tester) async {
        final multiDay = CalendarEventEntity(
          id: 'evt-multi-day',
          title: 'Regional Retreat',
          dateIso: '2026-12-10',
          endDateIso: '2026-12-13',
          isAllDay: true,
          category: 'work',
          location: 'Hawassa',
          recurrence: 'none',
          hasReminder: false,
        );
        final repo = _FakeCalendarRepository([multiDay]);
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);
        await ctrl.loadAll();

        await tester.pumpWidget(
          _buildHost(controller: ctrl, existing: multiDay),
        );
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        await tester.enterText(
          _fieldByLabel('Event Title *'),
          'Annual Regional Retreat',
        );
        final notesField = _fieldByLabel('Notes (optional)');
        await tester.ensureVisible(notesField);
        await tester.enterText(notesField, 'Updated schedule');

        final locationField = _fieldByLabel('Location (optional)');
        await tester.ensureVisible(locationField);
        await tester.enterText(locationField, 'Bahir Dar');
        await _selectRecurrence(tester, 'Yearly');

        final reminderSwitch = find.widgetWithText(SwitchListTile, 'Reminder');
        await tester.ensureVisible(reminderSwitch);
        await tester.tap(reminderSwitch);
        await tester.pumpAndSettle();

        final saveButton = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(saveButton);
        await tester.pumpAndSettle();
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        final updated = repo.events.single;
        expect(updated.dateIso, '2026-12-10');
        expect(updated.endDateIso, '2026-12-13');
        expect(updated.spanInDays, 4);
        expect(updated.title, 'Annual Regional Retreat');
        expect(updated.notes, 'Updated schedule');
        expect(updated.location, 'Bahir Dar');
        expect(updated.recurrence, 'yearly');
        expect(updated.hasReminder, isTrue);
      },
    );

    testWidgets(
      '11. Failed create/update preserve location and recurrence and Retry persists them',
      (WidgetTester tester) async {
        var shouldFailCreate = true;
        var shouldFailUpdate = true;
        final repo = _FakeCalendarRepository();
        repo.onCreate = (event) async {
          if (shouldFailCreate) throw Exception('Write error');
          repo.events.add(event);
          return event;
        };
        repo.onUpdate = (event) async {
          if (shouldFailUpdate) throw Exception('Update error');
          final idx = repo.events.indexWhere((e) => e.id == event.id);
          repo.events[idx] = event;
          return event;
        };
        final ctrl = CalendarController(
          repository: repo,
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 12, day: 15),
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(_buildHost(controller: ctrl));
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        await tester.enterText(_fieldByLabel('Event Title *'), 'Team Sync');
        final locField = _fieldByLabel('Location (optional)');
        await tester.ensureVisible(locField);
        await tester.enterText(locField, 'Room 4B');
        await _selectRecurrence(tester, 'Monthly');

        final addButton = find.widgetWithText(FilledButton, 'Add Event');
        await tester.ensureVisible(addButton);
        await tester.pumpAndSettle();
        await tester.tap(addButton);
        await tester.pumpAndSettle();

        expect(find.text('Could not add event'), findsOneWidget);
        expect(find.text('Room 4B'), findsOneWidget);

        shouldFailCreate = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        final created = repo.events.single;
        expect(created.location, 'Room 4B');
        expect(created.recurrence, 'monthly');

        // Edit location & recurrence, fail update, verify draft preserved
        await tester.pumpWidget(
          _buildHost(controller: ctrl, existing: created),
        );
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        final editLoc = _fieldByLabel('Location (optional)');
        await tester.ensureVisible(editLoc);
        await tester.enterText(editLoc, 'Main Hall');
        await _selectRecurrence(tester, 'Daily');

        final saveButton = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(saveButton);
        await tester.pumpAndSettle();
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        expect(find.text('Could not save changes'), findsOneWidget);
        expect(find.text('Main Hall'), findsOneWidget);
        expect(repo.events.single.location, 'Room 4B');
        expect(repo.events.single.recurrence, 'monthly');

        // Unsaved-changes guard recognizes dirty location/recurrence edits
        final cancelButton = find.widgetWithText(TextButton, 'Cancel');
        await tester.ensureVisible(cancelButton);
        await tester.pumpAndSettle();
        await tester.tap(cancelButton);
        await tester.pumpAndSettle();
        expect(find.text('Unsaved Changes'), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Cancel'),
          ),
        );
        await tester.pumpAndSettle();

        // Retry update succeeds
        shouldFailUpdate = false;
        final retryButton = find.text('Retry');
        await tester.ensureVisible(retryButton);
        await tester.pumpAndSettle();
        await tester.tap(retryButton);
        await tester.pumpAndSettle();

        expect(repo.events.single.location, 'Main Hall');
        expect(repo.events.single.recurrence, 'daily');
      },
    );

    testWidgets(
      '12. Validation still blocks empty title and detects create conflict on differing location or recurrence',
      (WidgetTester tester) async {
        final existing = CalendarEventEntity(
          id: 'evt-conflict-loc',
          title: 'Sync',
          dateIso: '2026-12-15',
          location: 'Office',
          recurrence: 'weekly',
        );
        final repo = _FakeCalendarRepository([existing]);
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(_buildHost(controller: ctrl));
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        final addButton = find.widgetWithText(FilledButton, 'Add Event');
        await tester.ensureVisible(addButton);
        await tester.pumpAndSettle();
        await tester.tap(addButton);
        await tester.pumpAndSettle();
        expect(find.text('Event title is required'), findsOneWidget);

        // Same ID with differing location must report conflict without overwrite
        final locConflict = await ctrl.createEvent(
          id: existing.id,
          title: existing.title,
          dateIso: existing.dateIso,
          location: 'Remote',
          recurrence: existing.recurrence,
        );
        expect(locConflict, isNull);
        expect(ctrl.lastCreateConflictEvent?.location, 'Office');

        // Same ID with differing recurrence must report conflict
        final recConflict = await ctrl.createEvent(
          id: existing.id,
          title: existing.title,
          dateIso: existing.dateIso,
          location: existing.location,
          recurrence: 'monthly',
        );
        expect(recConflict, isNull);
        expect(ctrl.lastCreateConflictEvent?.recurrence, 'weekly');
      },
    );

    testWidgets(
      '13. Grouped controls keep >=48dp touch targets and render without overflow at 320dp and 1.5x text scale',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final multiDay = CalendarEventEntity(
          id: 'evt-narrow-1',
          title: 'Narrow Phone Check',
          dateIso: '2026-12-15',
          endDateIso: '2026-12-18',
          startTime: '09:00',
          endTime: '10:30',
          location: 'Addis Ababa',
          recurrence: 'weekly',
        );
        final repo = _FakeCalendarRepository([multiDay]);
        final ctrl = CalendarController(repository: repo);
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          _buildHost(
            controller: ctrl,
            existing: multiDay,
            textScale: 1.5,
          ),
        );
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        for (final finder in <Finder>[
          _fieldByLabel('Location (optional)'),
          _recurrenceDropdown(),
          find.widgetWithText(OutlinedButton, 'Date: 2026-12-15'),
          find.widgetWithText(OutlinedButton, 'End: 2026-12-18'),
          find.byTooltip('Clear end date'),
          find.widgetWithText(OutlinedButton, 'Start: 09:00'),
          find.widgetWithText(OutlinedButton, 'End: 10:30'),
          find.widgetWithText(SwitchListTile, 'Reminder'),
          find.widgetWithText(FilledButton, 'Save'),
          find.widgetWithText(TextButton, 'Cancel'),
          find.widgetWithText(FilledButton, 'Delete'),
        ]) {
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          expect(tester.getSize(finder).height, greaterThanOrEqualTo(48));
        }
        expect(tester.takeException(), isNull);
      },
    );
  });
}
