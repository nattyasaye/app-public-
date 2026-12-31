import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/calendar/calendar_contracts.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_header_controls.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_year_jump_dialog.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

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

Widget _buildJumpDialogHost({
  required CalendarDate displayedMonth,
  required CalendarDate selectedDate,
  required CalendarSystem system,
  CalendarDate? minDate,
  CalendarDate? maxDate,
  required VoidCallback onJumpToToday,
  required void Function(CalendarDate date) onSelectDate,
  ThemeData? theme,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: theme ?? DaywellTheme.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: child ?? const SizedBox.shrink(),
    ),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => showCalendarMonthYearJumpDialog(
              context: context,
              displayedMonth: displayedMonth,
              selectedDate: selectedDate,
              system: system,
              minDate: minDate,
              maxDate: maxDate,
              onJumpToToday: onJumpToToday,
              onSelectDate: onSelectDate,
            ),
            child: const Text('Open Jump Dialog'),
          ),
        ),
      ),
    ),
  );
}

void _expectRenderedTextMeetsFloor(WidgetTester tester, String contextLabel) {
  final minFloor = SharedDesignTokens.typeCaption2.fontSize;
  for (final widget in tester.widgetList<Text>(find.byType(Text))) {
    final resolvedSize = widget.style?.fontSize;
    if (resolvedSize != null) {
      expect(
        resolvedSize,
        greaterThanOrEqualTo(minFloor),
        reason: '$contextLabel text "${widget.data}" used '
            '${resolvedSize}dp (< ${minFloor}dp floor)',
      );
    }
  }
}

void _expectMinTouchTarget(
  WidgetTester tester,
  Finder finder,
  String label,
) {
  final rect = tester.getRect(finder);
  expect(
    rect.width,
    greaterThanOrEqualTo(48.0),
    reason: '$label width ${rect.width}dp < 48dp',
  );
  expect(
    rect.height,
    greaterThanOrEqualTo(48.0),
    reason: '$label height ${rect.height}dp < 48dp',
  );
}

void main() {
  group('Calendar Stage 3.2 — Month/Year Jump & Typography Floor', () {
    testWidgets(
      '1. Gregorian jump dialog shows current summary, year cue, '
      'prev/next year nav, and resolves selection',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        CalendarDate? selected;
        var todayTapped = false;
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);

        await tester.pumpWidget(
          _buildJumpDialogHost(
            displayedMonth: anchor,
            selectedDate: anchor,
            system: CalendarSystem.gregorian,
            onJumpToToday: () => todayTapped = true,
            onSelectDate: (d) => selected = d,
          ),
        );
        await tester.tap(find.text('Open Jump Dialog'));
        await tester.pumpAndSettle();

        expect(find.byKey(calendarJumpDialogTitleKey), findsOneWidget);
        expect(find.text('Gregorian Month & Year'), findsOneWidget);
        expect(find.text('Current: June 2026'), findsOneWidget);
        expect(find.text('2026'), findsOneWidget);
        expect(find.byKey(calendarJumpDialogYearCueKey), findsOneWidget);
        expect(find.text('Current year'), findsOneWidget);
        expect(find.byKey(calendarJumpDialogBoundsHintKey), findsNothing);
        _expectRenderedTextMeetsFloor(tester, 'Gregorian jump dialog');

        // Moving to another year hides the Current year cue.
        await tester.tap(find.byTooltip('Next Year'));
        await tester.pumpAndSettle();
        expect(find.text('2027'), findsOneWidget);
        expect(find.byKey(calendarJumpDialogYearCueKey), findsNothing);

        await tester.tap(find.byTooltip('Previous Year'));
        await tester.pumpAndSettle();
        expect(find.text('2026'), findsOneWidget);
        expect(find.byKey(calendarJumpDialogYearCueKey), findsOneWidget);

        await tester.tap(find.byKey(calendarJumpDialogMonthTileKey(10)));
        await tester.pumpAndSettle();
        expect(selected, CalendarDate(year: 2026, month: 10, day: 15));
        expect(todayTapped, isFalse);

        // Today action invokes callback and closes dialog.
        await tester.tap(find.text('Open Jump Dialog'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(calendarJumpDialogTodayKey));
        await tester.pumpAndSettle();
        expect(todayTapped, isTrue);
      },
    );

    testWidgets(
      '2. Ethiopian jump dialog preserves all 13 months and Pagume 5/6 '
      'leap-year transitions',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        CalendarDate? selected;
        final ordinaryPagume = CalendarDate.fromEthiopian(2018, 13, 3);

        await tester.pumpWidget(
          _buildJumpDialogHost(
            displayedMonth: ordinaryPagume,
            selectedDate: ordinaryPagume,
            system: CalendarSystem.ethiopian,
            onJumpToToday: () {},
            onSelectDate: (d) => selected = d,
          ),
        );
        await tester.tap(find.text('Open Jump Dialog'));
        await tester.pumpAndSettle();

        expect(find.text('Ethiopian Month & Year'), findsOneWidget);
        expect(find.text('Current: Pagume 2018 E.C.'), findsOneWidget);
        expect(find.text('2018 E.C.'), findsOneWidget);
        expect(find.text('Ordinary year (Pagume 5d)'), findsOneWidget);
        expect(find.text('13th · 5d'), findsOneWidget);
        expect(find.text('Current year'), findsOneWidget);
        for (var m = 1; m <= 13; m++) {
          expect(
            find.byKey(calendarJumpDialogMonthTileKey(m)),
            findsOneWidget,
          );
        }
        _expectRenderedTextMeetsFloor(tester, 'Ethiopian jump dialog 2018');

        // Advance to Ethiopian leap year 2019 E.C. (Pagume has 6 days).
        await tester.tap(find.byTooltip('Next Year'));
        await tester.pumpAndSettle();
        expect(find.text('2019 E.C.'), findsOneWidget);
        expect(find.text('Leap year (Pagume 6d)'), findsOneWidget);
        expect(find.text('13th · 6d'), findsOneWidget);
        expect(find.byKey(calendarJumpDialogYearCueKey), findsNothing);
        _expectRenderedTextMeetsFloor(tester, 'Ethiopian jump dialog 2019');

        await tester.tap(find.byKey(calendarJumpDialogMonthTileKey(13)));
        await tester.pumpAndSettle();
        expect(selected, CalendarDate.fromEthiopian(2019, 13, 3));
      },
    );

    testWidgets(
      '3. Bounds enforce disabled nav arrows, disabled months, disabled '
      'Today, visible range hint, and clear accessibility semantics',
      (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        addTearDown(() => tester.binding.setSurfaceSize(null));
        try {
          await tester.binding.setSurfaceSize(const Size(360, 800));

          final minDate = CalendarDate.fromEthiopian(2019, 13, 1);
          final maxDate = CalendarDate.fromEthiopian(2020, 1, 10);
          CalendarDate? selected;

          await tester.pumpWidget(
            _buildJumpDialogHost(
              displayedMonth: minDate,
              selectedDate: minDate,
              system: CalendarSystem.ethiopian,
              minDate: minDate,
              maxDate: maxDate,
              onJumpToToday: () {},
              onSelectDate: (d) => selected = d,
            ),
          );
          await tester.tap(find.text('Open Jump Dialog'));
          await tester.pumpAndSettle();

          expect(find.byKey(calendarJumpDialogBoundsHintKey), findsOneWidget);
          expect(find.textContaining('Range:'), findsOneWidget);

          final prevBtn = tester.widget<IconButton>(
            find.ancestor(
              of: find.byIcon(Icons.chevron_left),
              matching: find.byType(IconButton),
            ),
          );
          expect(prevBtn.onPressed, isNull);

          final todayBtn = tester.widget<DaywellButton>(
            find.byKey(calendarJumpDialogTodayKey),
          );
          expect(todayBtn.onPressed, isNull);

          expect(
            find.bySemanticsLabel(RegExp(r'Nehase 2019 E\.C\., out of range')),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(
              RegExp(
                r'Pagume 2019 E\.C\., 13th month, 6 days, current selection',
              ),
            ),
            findsOneWidget,
          );

          await tester.tap(find.byTooltip('Next Year'));
          await tester.pumpAndSettle();

          final nextBtn = tester.widget<IconButton>(
            find.ancestor(
              of: find.byIcon(Icons.chevron_right),
              matching: find.byType(IconButton),
            ),
          );
          expect(nextBtn.onPressed, isNull);

          await tester.tap(find.byKey(calendarJumpDialogMonthTileKey(1)));
          await tester.pumpAndSettle();
          expect(selected, CalendarDate.fromEthiopian(2020, 1, 1));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      '4. Jump dialog has zero overflow, >=48dp touch targets, and >=11dp '
      'typography across 320/360/600/1024dp, 2.0x scale, Light & Dark',
      (WidgetTester tester) async {
        final anchor = CalendarDate.fromEthiopian(2019, 13, 2);
        const widths = <double>[320, 360, 600, 1024];
        final themes = <String, ThemeData>{
          'light': DaywellTheme.light,
          'dark': DaywellTheme.dark,
        };

        for (final entry in themes.entries) {
          for (final width in widths) {
            for (final scale in const <double>[1.0, 2.0]) {
              await tester.binding.setSurfaceSize(Size(width, 720));
              await tester.pumpWidget(
                _buildJumpDialogHost(
                  displayedMonth: anchor,
                  selectedDate: anchor,
                  system: CalendarSystem.ethiopian,
                  theme: entry.value,
                  textScale: scale,
                  onJumpToToday: () {},
                  onSelectDate: (_) {},
                ),
              );
              await tester.tap(find.text('Open Jump Dialog'));
              await tester.pumpAndSettle();

              expect(
                tester.takeException(),
                isNull,
                reason: 'Overflow in ${entry.key} ${width}dp @ ${scale}x',
              );
              _expectRenderedTextMeetsFloor(
                tester,
                '${entry.key} ${width}dp @ ${scale}x',
              );

              final prevFinder = find.byKey(calendarJumpDialogPrevYearKey);
              final nextFinder = find.byKey(calendarJumpDialogNextYearKey);
              final todayFinder = find.byKey(calendarJumpDialogTodayKey);
              final closeFinder = find.byKey(calendarJumpDialogCloseKey);
              final pagumeFinder =
                  find.byKey(calendarJumpDialogMonthTileKey(13));
              await tester.ensureVisible(pagumeFinder);
              await tester.pumpAndSettle();
              _expectMinTouchTarget(tester, pagumeFinder, 'pagume $width');
              await tester.ensureVisible(closeFinder);
              await tester.pumpAndSettle();
              _expectMinTouchTarget(tester, closeFinder, 'close $width');
              await tester.ensureVisible(prevFinder);
              await tester.pumpAndSettle();
              _expectMinTouchTarget(tester, prevFinder, 'prev $width');
              _expectMinTouchTarget(tester, nextFinder, 'next $width');
              _expectMinTouchTarget(tester, todayFinder, 'today $width');

              await tester.ensureVisible(closeFinder);
              await tester.tap(closeFinder);
              await tester.pumpAndSettle();
            }
          }
        }
        addTearDown(() => tester.binding.setSurfaceSize(null));
      },
    );

    testWidgets(
      '5. Calendar views enforce >=11dp typography floor across Month '
      '(Compact/Stacked/List) and Week modes without overflow at 320dp',
      (WidgetTester tester) async {
        final date = CalendarDate(year: 2026, month: 6, day: 15);
        final seedEvents = <CalendarEventEntity>[
          CalendarEventEntity(
            id: 'evt-multi',
            title: 'Quarterly Planning',
            dateIso: '2026-06-15',
            endDateIso: '2026-06-17',
            startTime: '09:00',
            endTime: '11:00',
            category: 'work',
          ),
          CalendarEventEntity(
            id: 'evt-all-day',
            title: 'Community Day',
            dateIso: '2026-06-15',
            isAllDay: true,
            category: 'personal',
          ),
        ];
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(seedEvents),
          initialState: CalendarModuleState(
            events: seedEvents,
            selectedCalendarDate: date,
            viewMode: 'month',
          ),
        );
        addTearDown(ctrl.dispose);

        for (final width in const <double>[320, 1024]) {
          await tester.binding.setSurfaceSize(Size(width, 844));
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: CalendarView(calendarController: ctrl),
            ),
          );
          await tester.pumpAndSettle();

          for (final density in CalendarMonthDensityMode.values) {
            ctrl.setViewMode('month');
            ctrl.setMonthDensityMode(density);
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'Exception in month/${density.name} @ ${width}dp',
            );
            _expectRenderedTextMeetsFloor(
              tester,
              'month/${density.name} @ ${width}dp',
            );
          }

          ctrl.setViewMode('week');
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Exception in week @ ${width}dp',
          );
          _expectRenderedTextMeetsFloor(tester, 'week @ ${width}dp');
        }
        addTearDown(() => tester.binding.setSurfaceSize(null));
      },
    );

    testWidgets(
      '6. Stage 3.1 unified top bar launches refined jump dialog and '
      'preserves single top bar and canonical date across jumps',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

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
            home: CalendarView(
              calendarController: ctrl,
              onOpenQuickCapture: () {},
              onOpenMore: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppBar), findsNothing);
        expect(find.byType(CalendarMonthHeaderBar), findsOneWidget);

        await tester.tap(find.text('June 2026'));
        await tester.pumpAndSettle();
        expect(find.byKey(calendarJumpDialogTitleKey), findsOneWidget);
        expect(find.text('Current: June 2026'), findsOneWidget);

        await tester.tap(find.byTooltip('Next Year'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(calendarJumpDialogMonthTileKey(9)));
        await tester.pumpAndSettle();

        expect(
          ctrl.state.selectedCalendarDate,
          CalendarDate(year: 2027, month: 9, day: 15),
        );
        expect(find.text('September 2027'), findsOneWidget);
        expect(find.byType(AppBar), findsNothing);
        expect(find.byType(CalendarMonthHeaderBar), findsOneWidget);
      },
    );
  });
}
