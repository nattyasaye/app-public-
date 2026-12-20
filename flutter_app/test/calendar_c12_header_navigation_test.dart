import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/calendar/calendar_contracts.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/domain/calendar/calendar_view_helpers.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_agenda_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_header_controls.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_grid.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_week_view.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

class _InMemoryCalendarRepository implements ICalendarRepository {
  final List<CalendarEventEntity> _events;

  _InMemoryCalendarRepository([List<CalendarEventEntity>? seed])
      : _events = List<CalendarEventEntity>.from(seed ?? const []);

  @override
  Future<List<CalendarEventEntity>> getEvents({
    String? dateIso,
    String? category,
  }) async {
    return List<CalendarEventEntity>.from(_events);
  }

  @override
  Future<CalendarEventEntity?> getEventById(String id) async {
    for (final evt in _events) {
      if (evt.id == id) return evt;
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
    final idx = _events.indexWhere((e) => e.id == event.id);
    if (idx >= 0) {
      _events[idx] = event;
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
  group('Calendar C1.2 — Navigation and Header Redesign', () {
    testWidgets(
      '1. Header displays Month/Year jump title, active Ethiopian/Gregorian cue, and opens jump dialog',
      (WidgetTester tester) async {
        final pagume5 = CalendarDate.fromEthiopian(2018, 13, 5);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: pagume5,
            primaryCalendarSystem: CalendarSystem.gregorian,
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('September 2026'), findsOneWidget);
        expect(find.textContaining('E.C. ·'), findsNothing);

        // Tap Month/Year title to open Gregorian Month & Year jump dialog
        await tester.tap(find.byKey(CalendarMonthHeaderBar.monthJumpButtonKey));
        await tester.pumpAndSettle();
        expect(find.text('Gregorian Month & Year'), findsOneWidget);
        await tester.tap(find.text('Close').first);
        await tester.pumpAndSettle();

        // Switch to Ethiopian via Options sheet and verify E.C. cue
        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ethiopian'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close options'));
        await tester.pumpAndSettle();

        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        expect(find.text('Pagume 2018 E.C.'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(CalendarMonthHeaderBar),
            matching: find.textContaining('E.C. ·'),
          ),
          findsOneWidget,
        );

        // Tap Month/Year title to open Ethiopian Month & Year jump dialog
        await tester.tap(find.byKey(CalendarMonthHeaderBar.monthJumpButtonKey));
        await tester.pumpAndSettle();
        expect(find.text('Ethiopian Month & Year'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Today button jumps to Africa/Addis_Ababa today and respects active calendar system',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final distantDate = CalendarDate(year: 2024, month: 2, day: 10);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: distantDate,
            primaryCalendarSystem: CalendarSystem.ethiopian,
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(ctrl.state.selectedCalendarDate, distantDate);

        await tester.tap(find.byKey(CalendarMonthHeaderBar.todayButtonKey));
        await tester.pumpAndSettle();

        expect(ctrl.state.selectedCalendarDate, today);
        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        final todayGrid = CalendarViewHelpers.buildCalendarMonthGrid(
          today,
          CalendarSystem.ethiopian,
        );
        expect(
          find.text(CalendarViewHelpers.formatMonthHeaderPrimary(todayGrid)),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '3. Category filter in Options sheet shows active filter strip and clears cleanly',
      (WidgetTester tester) async {
        // C2.2 added the density selector and activity legend inside the Month
        // card, pushing selected-day cards below Flutter's default 800x600
        // ListView viewport.
        await tester.binding.setSurfaceSize(const Size(800, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final today = CalendarDate.today();
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            CalendarEventEntity(
              id: 'evt-work',
              title: 'Quarterly Sync',
              dateIso: today.toIsoString(),
              category: 'work',
            ),
            CalendarEventEntity(
              id: 'evt-health',
              title: 'Morning Run',
              dateIso: today.toIsoString(),
              category: 'health',
            ),
          ]),
          initialState: CalendarModuleState(selectedCalendarDate: today),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CalendarActiveFilterStrip), findsNothing);
        expect(find.text('Quarterly Sync'), findsOneWidget);
        expect(find.text('Morning Run'), findsOneWidget);

        // Open options and select Work filter (auto-closes sheet)
        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('calendar_options_category_work')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CalendarActiveFilterStrip), findsOneWidget);
        expect(find.text('Category: Work'), findsOneWidget);
        expect(find.text('Quarterly Sync'), findsOneWidget);
        expect(find.text('Morning Run'), findsNothing);

        // Clear via inline strip action
        await tester.tap(
          find.descendant(
            of: find.byType(CalendarActiveFilterStrip),
            matching: find.text('Clear'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CalendarActiveFilterStrip), findsNothing);
        expect(find.text('Morning Run'), findsOneWidget);
      },
    );

    testWidgets(
      '4. Search is collapsed by default on Month/Week/Day, works across all views, opens event sheet, and handles Back',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            CalendarEventEntity(
              id: 'evt-alpha',
              title: 'Alpha Briefing',
              dateIso: today.toIsoString(),
              startTime: '09:00',
              endTime: '10:00',
              category: 'work',
            ),
            CalendarEventEntity(
              id: 'evt-beta',
              title: 'Beta Workshop',
              dateIso: today.addDays(2).toIsoString(),
              startTime: '14:00',
              endTime: '15:00',
              category: 'personal',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: today,
            viewMode: 'month',
          ),
        );
        await ctrl.loadAll();
        final shell = DaywellShellController(
          initialTab: DaywellTabId.calendar,
        );
        addTearDown(ctrl.dispose);
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: ctrl,
              shellController: shell,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Collapsed when inactive on Month, Week, and Day
        expect(find.byType(CalendarSearchBar), findsNothing);
        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarSearchBar), findsNothing);
        await tester.tap(find.text('Day'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarSearchBar), findsNothing);

        // Single search input on Agenda (no duplicate inside Agenda body)
        await tester.tap(find.text('Agenda'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarSearchBar), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);

        // Return to Month and open Search from header
        await tester.tap(find.text('Month'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarSearchBar), findsNothing);

        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarSearchBar), findsOneWidget);

        await tester.enterText(find.byType(TextField).first, 'Beta');
        await tester.pumpAndSettle();

        expect(find.byType(CalendarAgendaView), findsOneWidget);
        expect(find.text('Beta Workshop'), findsOneWidget);
        expect(find.text('Alpha Briefing'), findsNothing);

        // Tapping search result opens existing Edit Event sheet
        await tester.tap(find.text('Beta Workshop'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Event'), findsOneWidget);
        await tester.tap(find.text('Cancel').last);
        await tester.pumpAndSettle();

        // System Back dismisses active search before unwinding view history
        final handled = await shell.handleSystemBack();
        await tester.pumpAndSettle();
        expect(handled, DaywellShellBackOutcome.handledByModule);
        expect(find.byType(CalendarSearchBar), findsNothing);
        expect(ctrl.state.viewMode, 'month');
        expect(find.byType(CalendarMonthGridCard), findsOneWidget);
      },
    );

    testWidgets(
      '5. Slim view-mode switcher uses DaywellSegmentedControl and stays synced with controller',
      (WidgetTester tester) async {
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
            viewMode: 'month',
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        final switcherFinder = find.descendant(
          of: find.byType(CalendarViewModeSwitcher),
          matching: find.byType(DaywellSegmentedControl<String>),
        );
        expect(switcherFinder, findsOneWidget);

        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();
        expect(ctrl.state.viewMode, 'week');
        expect(find.byType(CalendarWeekView), findsOneWidget);

        ctrl.setViewMode('day');
        await tester.pumpAndSettle();
        expect(find.byType(CalendarDayBanner), findsOneWidget);

        ctrl.setViewMode('agenda');
        await tester.pumpAndSettle();
        expect(find.byType(CalendarAgendaView), findsOneWidget);
      },
    );

    testWidgets(
      '6. Dark theme and narrow phone widths (320dp + 1.5x textScale, 360dp) render cleanly with icon Today below 340dp',
      (WidgetTester tester) async {
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
            viewMode: 'month',
          ),
        );
        addTearDown(ctrl.dispose);

        // Narrow 320dp with 1.5x textScale in dark theme
        await tester.binding.setSurfaceSize(const Size(320, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.dark,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
              ),
              child: CalendarView(calendarController: ctrl),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byIcon(Icons.today_outlined), findsOneWidget);
        expect(
          tester
              .getSize(find.byKey(CalendarMonthHeaderBar.todayButtonKey))
              .height,
          greaterThanOrEqualTo(48),
        );
        expect(
          tester
              .getSize(find.byKey(CalendarMonthHeaderBar.searchButtonKey))
              .height,
          greaterThanOrEqualTo(48),
        );
        expect(
          tester
              .getSize(find.byKey(CalendarMonthHeaderBar.optionsButtonKey))
              .height,
          greaterThanOrEqualTo(48),
        );

        // 360dp standard text scale shows text Today button cleanly
        await tester.binding.setSurfaceSize(const Size(360, 780));
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.dark,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 780),
                textScaler: TextScaler.linear(1.0),
              ),
              child: CalendarView(calendarController: ctrl),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Today'), findsOneWidget);
      },
    );
  });
}
