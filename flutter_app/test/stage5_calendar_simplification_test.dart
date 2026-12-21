import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/application/daily_rhythm/daily_rhythm_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/calendar/calendar_contracts.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_contracts.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/widgets/daily_rhythm_dashboard_widgets.dart';

class _InMemoryCalendarRepo implements ICalendarRepository {
  final List<CalendarEventEntity> events;

  _InMemoryCalendarRepo([List<CalendarEventEntity>? initialEvents])
      : events = List<CalendarEventEntity>.from(initialEvents ?? const []);

  @override
  Future<List<CalendarEventEntity>> getEvents({
    String? dateIso,
    String? category,
  }) async {
    return events.where((e) {
      if (category != null && category != 'all' && e.category != category) {
        return false;
      }
      if (dateIso != null) {
        final day = CalendarDate.parse(dateIso);
        return e.occursOn(day);
      }
      return true;
    }).toList();
  }

  @override
  Future<CalendarEventEntity?> getEventById(String id) async {
    for (final ev in events) {
      if (ev.id == id) return ev;
    }
    return null;
  }

  @override
  Future<CalendarEventEntity> createEvent(CalendarEventEntity event) async {
    events.add(event);
    return event;
  }

  @override
  Future<CalendarEventEntity> updateEvent(CalendarEventEntity event) async {
    final idx = events.indexWhere((e) => e.id == event.id);
    if (idx >= 0) {
      events[idx] = event;
    } else {
      events.add(event);
    }
    return event;
  }

  @override
  Future<void> deleteEvent(String id) async {
    events.removeWhere((e) => e.id == id);
  }
}

class _InMemoryDailyRhythmRepo implements IDailyRhythmRepository {
  final Map<String, DailyRhythmDayEntity> _store =
      <String, DailyRhythmDayEntity>{};

  _InMemoryDailyRhythmRepo([List<DailyRhythmDayEntity> seed = const []]) {
    for (final item in seed) {
      _store[item.dateIso] = item;
    }
  }

  @override
  Future<DailyRhythmDayEntity?> getByDate(String dateIso) async =>
      _store[dateIso];

  @override
  Future<List<DailyRhythmDayEntity>> listDays({
    String? fromDateIso,
    String? toDateIso,
  }) async {
    return _store.values.where((d) {
      if (fromDateIso != null && d.dateIso.compareTo(fromDateIso) < 0) {
        return false;
      }
      if (toDateIso != null && d.dateIso.compareTo(toDateIso) > 0) {
        return false;
      }
      return true;
    }).toList(growable: false);
  }

  @override
  Future<DailyRhythmDayEntity> upsertDay(DailyRhythmDayEntity day) async {
    _store[day.dateIso] = day;
    return day;
  }

  @override
  Future<void> deleteByDate(String dateIso) async {
    _store.remove(dateIso);
  }
}

void main() {
  group('Stage 5A — Flutter Calendar UI Simplification', () {
    testWidgets(
      '1. Renders compact header without hero card bloat, keeps Schedule above Daily Rhythm, and supports 320dp + 1.5x textScale cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final calendarRepo = _InMemoryCalendarRepo([
          CalendarEventEntity(
            id: 'ev-1',
            title: 'Sprint Sync',
            dateIso: '2026-05-15',
            startTime: '09:30',
            endTime: '10:30',
            category: 'work',
            notes: 'Carryover from earlier draft',
          ),
        ]);
        final rhythmRepo = _InMemoryDailyRhythmRepo(const [
          DailyRhythmDayEntity(
            dateIso: '2026-05-15',
            bibleStudyDone: true,
            prayerDone: true,
            taskReviewConfirmed: true,
            financeCloseStatus:
                DailyRhythmFinanceCloseStatuses.closedNoTransactions,
            updatedAt: '2026-05-15T20:00:00.000Z',
          ),
        ]);

        final calendarCtrl = CalendarController(
          repository: calendarRepo,
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate.parse('2026-05-15'),
            primaryCalendarSystem: CalendarSystem.gregorian,
          ),
        );
        final rhythmCtrl = DailyRhythmController(repository: rhythmRepo);
        await calendarCtrl.loadAll();
        await rhythmCtrl.loadAll(today: CalendarDate.parse('2026-05-15'));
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
        expect(find.text('All Categories'), findsNothing);
        expect(find.byTooltip('Calendar options & filters'), findsOneWidget);
        expect(find.byTooltip('Search Calendar'), findsOneWidget);
        expect(find.byTooltip('Today'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.textContaining('Schedule for '),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final scrollPos = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        final scheduleY = scrollPos.pixels +
            tester.getTopLeft(find.textContaining('Schedule for ')).dy;

        await tester.scrollUntilVisible(
          find.text('Sprint Sync'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Sprint Sync'), findsOneWidget);

        // Scroll to verify Daily Rhythm card sits below Schedule for ...
        await tester.scrollUntilVisible(
          find.byType(DailyRhythmCalendarDetailCard),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        final rhythmY = scrollPos.pixels +
            tester.getTopLeft(find.byType(DailyRhythmCalendarDetailCard)).dy;
        expect(scheduleY, lessThan(rhythmY));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Event modal progressively discloses Multi-day End and Notes under More details and auto-expands on populated edit',
      (WidgetTester tester) async {
        final calendarRepo = _InMemoryCalendarRepo([
          CalendarEventEntity(
            id: 'ev-edit',
            title: 'Architecture Workshop',
            dateIso: '2026-05-15',
            startTime: '14:00',
            endTime: '15:00',
            category: 'work',
            notes: 'Agenda attached',
          ),
        ]);
        final calendarCtrl = CalendarController(
          repository: calendarRepo,
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate.parse('2026-05-15'),
          ),
        );
        await calendarCtrl.loadAll();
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
        await tester.tap(find.byTooltip('Add Event'));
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

        await tester.ensureVisible(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Edit modal with existing notes auto-expands optional details
        await tester.scrollUntilVisible(
          find.text('Architecture Workshop'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Architecture Workshop'));
        await tester.pumpAndSettle();

        expect(find.text('Multi-day End'), findsOneWidget);
        expect(find.text('Notes (optional)'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Agenda attached'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Compact Week view simplifies empty unselected days into hairline Free rows while keeping populated & selected days crisp',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final calendarRepo = _InMemoryCalendarRepo([
          CalendarEventEntity(
            id: 'ev-week',
            title: 'Weekly Team Review',
            dateIso: '2026-05-15',
            startTime: '11:00',
            endTime: '12:00',
            category: 'work',
          ),
        ]);
        final calendarCtrl = CalendarController(
          repository: calendarRepo,
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate.parse('2026-05-15'),
            primaryCalendarSystem: CalendarSystem.gregorian,
          ),
        );
        await calendarCtrl.loadAll();
        addTearDown(calendarCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: CalendarView(calendarController: calendarCtrl),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();

        expect(find.text('OTHER DAYS THIS WEEK'), findsOneWidget);
        expect(find.text('Weekly Team Review'), findsOneWidget);
        expect(find.text('Free'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
