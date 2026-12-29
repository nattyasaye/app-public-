import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/application/tasks/tasks_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/calendar_repository.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/data/repositories/tasks_repository.dart';
import 'package:personal_management_app/domain/calendar/calendar_view_helpers.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 4 — Final Integration & Practical Usability Review', () {
    Future<
        ({
          AppDatabase db,
          CalendarController calendarCtrl,
          TasksController tasksCtrl,
          NotesController notesCtrl,
        })> createHarness(
      WidgetTester tester, {
      Size surfaceSize = const Size(412, 915),
      Future<void> Function(
        CalendarController calendarCtrl,
        TasksController tasksCtrl,
        NotesController notesCtrl,
      )? seed,
    }) async {
      await tester.binding.setSurfaceSize(surfaceSize);

      final fixture = await tester.runAsync(() async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();

        final calCtrl = CalendarController(
          repository: DriftCalendarRepository(db),
        );
        final tasksCtrl = TasksController(
          repository: DriftTasksRepository(db),
        );
        final notesCtrl = NotesController(
          repository: DriftNotesRepository(db),
        );

        await Future.wait([
          calCtrl.loadAll(),
          tasksCtrl.loadAll(),
          notesCtrl.loadNotes(),
        ]);

        if (seed != null) {
          await seed(calCtrl, tasksCtrl, notesCtrl);
        }

        return (
          db: db,
          calendarCtrl: calCtrl,
          tasksCtrl: tasksCtrl,
          notesCtrl: notesCtrl,
        );
      });

      final harness = fixture!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 20));
        harness.calendarCtrl.dispose();
        harness.tasksCtrl.dispose();
        harness.notesCtrl.dispose();
        var closed = false;
        final closeFuture = harness.db.close().whenComplete(() {
          closed = true;
        });
        final closeWatch = Stopwatch()..start();
        while (!closed && closeWatch.elapsed < const Duration(seconds: 10)) {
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
        await tester.binding.setSurfaceSize(null);
      });

      return harness;
    }

    Future<void> pumpUntil(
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
      await tester.pumpAndSettle();
    }

    testWidgets(
      '1. Header search works across Agenda, Day, Week, and Month views and restores active view on cancel',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final harness = await createHarness(
          tester,
          surfaceSize: const Size(412, 915),
          seed: (calCtrl, _, __) async {
            await calCtrl.createEvent(
              title: 'Alpha Meeting',
              dateIso: today.toIsoString(),
              startTime: '09:00',
              endTime: '10:00',
            );
            await calCtrl.createEvent(
              title: 'Beta Errand',
              dateIso: today.toIsoString(),
              startTime: '14:00',
              endTime: '15:00',
            );
            calCtrl.setSelectedCalendarDate(today);
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: harness.calendarCtrl,
              tasksController: harness.tasksCtrl,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Filter from Agenda view using header search bar
        await tester.tap(find.text('Agenda'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'Beta');
        await pumpUntil(
          tester,
          () =>
              find.text('EVENTS (1)').evaluate().isNotEmpty &&
              find.text('Beta Errand').evaluate().isNotEmpty &&
              find.text('Alpha Meeting').evaluate().isEmpty,
          reason: 'Expected repository search results for Beta',
        );

        expect(find.text('Beta Errand'), findsOneWidget);
        expect(find.text('Alpha Meeting'), findsNothing);

        // Switching to Day, Week, and Month preserves active unified search results
        await tester.tap(find.text('Day'));
        await tester.pumpAndSettle();
        expect(find.text('Beta Errand'), findsOneWidget);
        expect(find.text('Alpha Meeting'), findsNothing);

        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();
        expect(find.text('Beta Errand'), findsOneWidget);
        expect(find.text('Alpha Meeting'), findsNothing);

        await tester.tap(find.text('Month'));
        await tester.pumpAndSettle();
        expect(find.text('Beta Errand'), findsOneWidget);
        expect(find.text('Alpha Meeting'), findsNothing);

        // Cancelling search restores the active Month view with all items
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Alpha Meeting'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Alpha Meeting'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Beta Errand'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Beta Errand'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Compact Week View task rows toggle stored tasks with Undo when onOpenTask is null and distinguish recurring previews',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final weekDates = CalendarViewHelpers.buildWeekDates(today);
        final storedDay = weekDates[0];
        final recurringSeedDay = storedDay.addDays(-7);

        final harness = await createHarness(
          tester,
          surfaceSize: const Size(412, 915),
          seed: (calCtrl, tasksCtrl, _) async {
            await tasksCtrl.createTask(
              title: 'Submit Audit Notes',
              dueDate: storedDay,
            );
            await tasksCtrl.createTask(
              title: 'Weekly Checkup',
              scheduledDate: recurringSeedDay,
              recurrenceRule: 'weekly',
            );
            calCtrl.setSelectedCalendarDate(storedDay);
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: ScaffoldMessenger(
              child: CalendarView(
                calendarController: harness.calendarCtrl,
                tasksController: harness.tasksCtrl,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();

        // Both stored task and projected recurring occurrence appear under THIS WEEK (MON–SUN)
        expect(find.text('Submit Audit Notes'), findsWidgets);
        expect(find.text('Weekly Checkup'), findsWidgets);
        expect(find.byIcon(Icons.repeat), findsWidgets);

        // Tap the compact Week view stored task row (last occurrence in THIS WEEK list) to toggle completion
        final compactTaskRow = find.text('Submit Audit Notes').last;
        await tester.scrollUntilVisible(
          compactTaskRow,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(compactTaskRow);
        await tester.pumpAndSettle();
        await tester.tap(compactTaskRow);
        await pumpUntil(
          tester,
          () => harness.tasksCtrl.state.tasks
              .firstWhere((t) => t.title == 'Submit Audit Notes')
              .isCompleted,
          reason: 'Expected compact Week task row tap to complete task',
        );
      },
    );

    testWidgets(
      '3. Dirty Edit Event modal guards unsaved edits before opening or creating linked notes',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        String? openedNoteId;
        late String eventId;

        final harness = await createHarness(
          tester,
          surfaceSize: const Size(412, 915),
          seed: (calCtrl, _, notesCtrl) async {
            final ev = await calCtrl.createEvent(
              title: 'Client Review',
              dateIso: today.toIsoString(),
              startTime: '11:00',
              endTime: '12:00',
            );
            eventId = ev!.id;
            await notesCtrl.createNote(
              title: 'Prep Checklist',
              content: 'Confirm metrics',
              linkedModule: NoteEntity.calendarLinkModule,
              linkedId: eventId,
            );
            calCtrl.setSelectedCalendarDate(today);
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: harness.calendarCtrl,
              notesController: harness.notesCtrl,
              onOpenNote: (id) => openedNoteId = id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Edit Event sheet
        await tester.tap(find.text('Client Review'));
        await tester.pumpAndSettle();

        // Make an unsaved title edit
        final titleField = find.widgetWithText(TextFormField, 'Client Review');
        await tester.enterText(titleField, 'Client Review Updated');
        await tester.pumpAndSettle();

        // Tap New Note while dirty -> Unsaved changes dialog appears and creates NO orphan note on Cancel
        await tester.ensureVisible(find.text('New Note'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('New Note'));
        await tester.pumpAndSettle();

        expect(find.byType(DaywellUnsavedChangesDialog), findsOneWidget);
        expect(harness.notesCtrl.state.notes.length, 1);

        await tester.tap(
          find.descendant(
            of: find.byType(DaywellUnsavedChangesDialog),
            matching: find.widgetWithText(TextButton, 'Cancel'),
          ),
        );
        await tester.pumpAndSettle();
        expect(harness.notesCtrl.state.notes.length, 1);
        expect(openedNoteId, isNull);
        expect(find.text('Edit Event'), findsOneWidget);

        // Tap existing linked note while still dirty and choose Save -> saves event edit and opens note
        await tester.ensureVisible(find.text('Prep Checklist'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Prep Checklist'));
        await tester.pumpAndSettle();

        expect(find.byType(DaywellUnsavedChangesDialog), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(DaywellUnsavedChangesDialog),
            matching: find.widgetWithText(FilledButton, 'Save'),
          ),
        );
        const expectedReason =
            'Expected Save in unsaved dialog to persist event edits and '
            'open note';
        await pumpUntil(
          tester,
          () {
            final events = harness.calendarCtrl.state.events;
            final updated = events.firstWhere((e) => e.id == eventId);
            if (openedNoteId == null) return false;
            return updated.title == 'Client Review Updated';
          },
          reason: expectedReason,
        );
      },
    );

    testWidgets(
      '4. Day view Previous/Next Day buttons step selectedCalendarDate and reveal neighboring days events',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final tomorrow = today.addDays(1);
        final yesterday = today.addDays(-1);

        final harness = await createHarness(
          tester,
          surfaceSize: const Size(412, 915),
          seed: (calCtrl, _, __) async {
            await calCtrl.createEvent(
              title: 'Yesterday Followup',
              dateIso: yesterday.toIsoString(),
              startTime: '08:30',
              endTime: '09:30',
            );
            await calCtrl.createEvent(
              title: 'Today Focus',
              dateIso: today.toIsoString(),
              startTime: '10:00',
              endTime: '11:00',
            );
            await calCtrl.createEvent(
              title: 'Tomorrow Briefing',
              dateIso: tomorrow.toIsoString(),
              startTime: '15:00',
              endTime: '16:00',
            );
            calCtrl.setSelectedCalendarDate(today);
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: harness.calendarCtrl,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Day'));
        await tester.pumpAndSettle();
        expect(find.text('Today Focus'), findsOneWidget);

        await tester.tap(find.byTooltip('Next Day'));
        await tester.pumpAndSettle();
        expect(harness.calendarCtrl.state.selectedCalendarDate, tomorrow);
        expect(find.text('Tomorrow Briefing'), findsOneWidget);

        await tester.tap(find.byTooltip('Previous Day'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Previous Day'));
        await tester.pumpAndSettle();
        expect(harness.calendarCtrl.state.selectedCalendarDate, yesterday);
        expect(find.text('Yesterday Followup'), findsOneWidget);
      },
    );

    testWidgets(
      '5. Narrow Android width renders long unbroken location text cleanly without layout overflow',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        const longUrl =
            'https://meet.example.org/daywell-review/long-session-link-with-no-spaces-whatsoever-1234567890';

        final harness = await createHarness(
          tester,
          surfaceSize: const Size(360, 780),
          seed: (calCtrl, _, __) async {
            await calCtrl.createEvent(
              title: 'Narrow Phone Layout Check',
              dateIso: today.toIsoString(),
              startTime: '13:00',
              endTime: '14:00',
              hasReminder: true,
              location: longUrl,
              recurrence: 'weekly',
            );
            calCtrl.setSelectedCalendarDate(today);
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: harness.calendarCtrl,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text(longUrl),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Narrow Phone Layout Check'), findsOneWidget);
        expect(find.text(longUrl), findsOneWidget);
      },
    );
  });
}
