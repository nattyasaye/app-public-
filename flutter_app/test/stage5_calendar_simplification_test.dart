import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:daywell/application/calendar/calendar_controller.dart';
import 'package:daywell/application/daily_rhythm/daily_rhythm_controller.dart';
import 'package:daywell/core/theme/daywell_theme.dart';
import 'package:daywell/data/repositories/calendar_repository.dart';
import 'package:daywell/data/repositories/daily_rhythm_repository.dart';
import 'package:daywell/domain/calendar/calendar_models.dart';
import 'package:daywell/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:daywell/ui/screens/calendar_view.dart';
import 'package:daywell/ui/widgets/daily_rhythm_dashboard_widgets.dart';

class _InMemoryCalendarRepo implements CalendarRepository {
  final List<CalendarEventEntity> events;
  CalendarSettingsEntity settings;

  _InMemoryCalendarRepo({
    List<CalendarEventEntity>? initialEvents,
    CalendarSettingsEntity? initialSettings,
  })  : events = List<CalendarEventEntity>.from(initialEvents ?? const []),
        settings = initialSettings ?? const CalendarSettingsEntity();

  @override
  Future<void> clearAll() async {
    events.clear();
  }

  @override
  Future<void> deleteEvent(String id) async {
    events.removeWhere((e) => e.id == id);
  }

  @override
  Future<List<CalendarEventEntity>> loadEvents() async =>
      List<CalendarEventEntity>.from(events);

  @override
  Future<CalendarSettingsEntity> loadSettings() async => settings;

  @override
  Future<void> saveSettings(CalendarSettingsEntity next) async {
    settings = next;
  }

  @override
  Future<void> upsertEvent(CalendarEventEntity event) async {
    final idx = events.indexWhere((e) => e.id == event.id);
    if (idx >= 0) {
      events[idx] = event;
    } else {
      events.add(event);
    }
  }
}

class _InMemoryDailyRhythmRepo implements DailyRhythmRepository {
  final Map<String, DailyRhythmRecordEntity> _store =
      <String, DailyRhythmRecordEntity>{};

  _InMemoryDailyRhythmRepo([List<DailyRhythmRecordEntity> seed = const []]) {
    for (final item in seed) {
      _store[item.dateIso] = item;
    }
  }

  @override
  Future<void> clearAll() async => _store.clear();

  @override
  Future<List<DailyRhythmRecordEntity>> loadAllRecords() async =>
      _store.values.toList(growable: false);

  @override
  Future<void> upsertRecord(DailyRhythmRecordEntity record) async {
    _store[record.dateIso] = record;
  }
}

void main() {
  group('Stage 5A — Flutter Calendar UI Simplification', () {
    testWidgets(
      '1. Renders compact header without hero card bloat, keeps Schedule above Daily Rhythm, and supports 320dp + 1.5x textScale cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final calendarRepo = _InMemoryCalendarRepo(
          initialEvents: const [
            CalendarEventEntity(
              id: 'ev-1',
              title: 'Sprint Sync',
              dateIso: '2026-05-15',
              startTime: '09:30',
              endTime: '10:30',
              category: 'work',
              notes: 'Carryover from earlier draft',
            ),
          ],
          initialSettings: const CalendarSettingsEntity(
            selectedDateIso: '2026-05-15',
            primarySystem: CalendarSystem.gregorian,
          ),
        );
        final rhythmRepo = _InMemoryDailyRhythmRepo([
          DailyRhythmRecordEntity(
            dateIso: '2026-05-15',
            moodId: 'calm',
            morningGratitudeOrFocus: 'Clear roadmap review',
            eveningWinOrLesson: 'Wrapped Stage 5A edits',
            updatedAt: DateTime.utc(2026, 5, 15, 20),
          ),
        ]);

        final calendarCtrl = CalendarController(calendarRepo);
        final rhythmCtrl = DailyRhythmController(rhythmRepo);
        await calendarCtrl.loadCalendarData();
        await rhythmCtrl.loadRecords();
        addTearDown(() {
          calendarCtrl.dispose();
          rhythmCtrl.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: CalendarView(
                  calendarController: calendarCtrl,
                  dailyRhythmController: rhythmCtrl,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Dual Ethiopian-Gregorian Calendar'), findsNothing);
        expect(find.text('Month & Year Jump'), findsNothing);
        expect(find.textContaining('Selected: '), findsOneWidget);
        expect(find.text('All Categories'), findsOneWidget);
        expect(find.text('Sprint Sync'), findsOneWidget);

        // Scroll to verify Daily Rhythm card sits below Schedule for ...
        await tester.scrollUntilVisible(
          find.byType(DailyRhythmCalendarDetailCard),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        final scheduleY =
            tester.getTopLeft(find.textContaining('Schedule for ')).dy;
        final rhythmY = tester
            .getTopLeft(find.byType(DailyRhythmCalendarDetailCard))
            .dy;
        expect(scheduleY, lessThan(rhythmY));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Event modal progressively discloses Multi-day End and Notes under More details and auto-expands on populated edit',
      (WidgetTester tester) async {
        final calendarRepo = _InMemoryCalendarRepo(
          initialEvents: const [
            CalendarEventEntity(
              id: 'ev-edit',
              title: 'Architecture Workshop',
              dateIso: '2026-05-15',
              startTime: '14:00',
              endTime: '15:00',
              category: 'work',
              notes: 'Agenda attached',
            ),
          ],
          initialSettings: const CalendarSettingsEntity(
            selectedDateIso: '2026-05-15',
          ),
        );
        final calendarCtrl = CalendarController(calendarRepo);
        await calendarCtrl.loadCalendarData();
        addTearDown(calendarCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.dark,
            home: Scaffold(
              body: CalendarView(calendarController: calendarCtrl),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Create modal: optional Multi-day & Notes hidden until toggled
        await tester.ensureVisible(find.text('Add Event').first);
        await tester.tap(find.text('Add Event').first);
        await tester.pumpAndSettle();

        expect(find.text('More details (Multi-day, Notes)'), findsOneWidget);
        expect(find.text('Multi-day End'), findsNothing);
        expect(find.text('Notes (optional)'), findsNothing);

        await tester.ensureVisible(
          find.text('More details (Multi-day, Notes)'),
        );
        await tester.tap(find.text('More details (Multi-day, Notes)'));
        await tester.pumpAndSettle();

        expect(find.text('Multi-day End'), findsOneWidget);
        expect(find.text('Notes (optional)'), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Edit modal with existing notes auto-expands optional details
        await tester.ensureVisible(find.text('Architecture Workshop'));
        await tester.tap(find.text('Architecture Workshop'));
        await tester.pumpAndSettle();

        expect(find.text('Multi-day End'), findsOneWidget);
        expect(find.text('Notes (optional)'), findsOneWidget);
        expect(find.text('Agenda attached'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
