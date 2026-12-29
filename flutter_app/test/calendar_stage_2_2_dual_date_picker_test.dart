import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/calendar/calendar_contracts.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_dual_date_picker.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_event_form_sheet.dart';

class _InMemoryCalendarRepository implements ICalendarRepository {
  final List<CalendarEventEntity> events;

  _InMemoryCalendarRepository([List<CalendarEventEntity>? seed])
      : events = List<CalendarEventEntity>.from(seed ?? const []);

  @override
  Future<List<CalendarEventEntity>> getEvents({
    String? dateIso,
    String? category,
  }) async =>
      List<CalendarEventEntity>.from(events);

  @override
  Future<CalendarEventEntity?> getEventById(String id) async {
    for (final evt in events) {
      if (evt.id == id) return evt;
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
    if (idx < 0) throw StateError('Not found: ${event.id}');
    events[idx] = event;
    return event;
  }

  @override
  Future<void> deleteEvent(String id) async {
    events.removeWhere((e) => e.id == id);
  }
}

Finder _dayCell(String isoDate) =>
    find.bySemanticsLabel(RegExp('^$isoDate,'));

Widget _buildPickerHost({
  required CalendarDate initialDate,
  required CalendarSystem primarySystem,
  required ValueChanged<CalendarDate?> onResult,
  CalendarDate? firstDate,
  CalendarDate? lastDate,
  String? title,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    builder: (context, child) {
      final media = MediaQuery.of(context);
      return MediaQuery(
        data: media.copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      );
    },
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: FilledButton(
            onPressed: () async {
              final picked = await showCalendarDualDatePicker(
                context: context,
                initialDate: initialDate,
                primarySystem: primarySystem,
                firstDate: firstDate,
                lastDate: lastDate,
                title: title,
              );
              onResult(picked);
            },
            child: const Text('Open Picker'),
          ),
        ),
      ),
    ),
  );
}

Widget _buildFormHost({
  required CalendarController controller,
  CalendarEventEntity? existing,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: FilledButton(
            onPressed: () => unawaited(
              showCalendarEventFormSheet(
                context: context,
                calendarController: controller,
                existing: existing,
              ),
            ),
            child: const Text('Open Form'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('Calendar Stage 2.2 — Dual Ethiopian/Gregorian Date Picker', () {
    testWidgets(
      '1 & 3. Gregorian-primary shows Gregorian prominently with exact Ethiopian secondary conversion',
      (WidgetTester tester) async {
        final initial = CalendarDate(year: 2026, month: 12, day: 15);
        CalendarDate? result;

        await tester.pumpWidget(
          _buildPickerHost(
            initialDate: initial,
            primarySystem: CalendarSystem.gregorian,
            onResult: (d) => result = d,
          ),
        );
        await tester.tap(find.text('Open Picker'));
        await tester.pumpAndSettle();

        expect(find.text('December 15, 2026'), findsOneWidget);
        expect(find.text('Tahsas 6, 2019 E.C.'), findsOneWidget);
        expect(find.text('December 2026'), findsOneWidget);

        await tester.tap(_dayCell('2026-12-20'));
        await tester.pumpAndSettle();
        expect(find.text('December 20, 2026'), findsOneWidget);
        expect(find.text('Tahsas 11, 2019 E.C.'), findsOneWidget);

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(result, CalendarDate(year: 2026, month: 12, day: 20));
      },
    );

    testWidgets(
      '2 & 3. Ethiopian-primary shows Ethiopian prominently with exact Gregorian secondary conversion',
      (WidgetTester tester) async {
        final initial = CalendarDate(year: 2026, month: 12, day: 15);
        CalendarDate? result;

        await tester.pumpWidget(
          _buildPickerHost(
            initialDate: initial,
            primarySystem: CalendarSystem.ethiopian,
            onResult: (d) => result = d,
          ),
        );
        await tester.tap(find.text('Open Picker'));
        await tester.pumpAndSettle();

        expect(find.text('Tahsas 6, 2019 E.C.'), findsOneWidget);
        expect(find.text('December 15, 2026'), findsOneWidget);
        expect(find.text('Tahsas 2019 E.C.'), findsOneWidget);

        await tester.tap(_dayCell('2026-12-22'));
        await tester.pumpAndSettle();
        expect(find.text('Tahsas 13, 2019 E.C.'), findsOneWidget);
        expect(find.text('December 22, 2026'), findsOneWidget);

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(result, CalendarDate(year: 2026, month: 12, day: 22));
      },
    );

    testWidgets(
      '4 & 10. Gregorian month navigation crosses year boundary cleanly and keeps Ethiopian dates accurate',
      (WidgetTester tester) async {
        CalendarDate? result;
        await tester.pumpWidget(
          _buildPickerHost(
            initialDate: CalendarDate(year: 2026, month: 12, day: 31),
            primarySystem: CalendarSystem.gregorian,
            onResult: (d) => result = d,
          ),
        );
        await tester.tap(find.text('Open Picker'));
        await tester.pumpAndSettle();

        expect(find.text('December 2026'), findsOneWidget);
        expect(find.text('Tahsas 22, 2019 E.C.'), findsOneWidget);

        await tester.tap(find.byTooltip('Next Month'));
        await tester.pumpAndSettle();
        expect(find.text('January 2027'), findsOneWidget);

        await tester.tap(_dayCell('2027-01-01'));
        await tester.pumpAndSettle();
        expect(find.text('January 1, 2027'), findsOneWidget);
        expect(find.text('Tahsas 23, 2019 E.C.'), findsOneWidget);

        await tester.tap(find.byTooltip('Previous Month'));
        await tester.pumpAndSettle();
        expect(find.text('December 2026'), findsOneWidget);

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(result, CalendarDate(year: 2027, month: 1, day: 1));
      },
    );

    testWidgets(
      '5, 6, 7 & 9. Ethiopian ordinary year Pagume 5 transitions cleanly into Meskerem 1 New Year',
      (WidgetTester tester) async {
        // 2018 E.C. is ordinary (2018 % 4 == 2): Pagume has 5 days.
        final pagume5 = CalendarDate.fromEthiopian(2018, 13, 5);
        expect(pagume5, CalendarDate(year: 2026, month: 9, day: 10));
        expect(CalendarEngine.isEthiopianLeapYear(2018), isFalse);

        CalendarDate? result;
        await tester.pumpWidget(
          _buildPickerHost(
            initialDate: pagume5,
            primarySystem: CalendarSystem.ethiopian,
            onResult: (d) => result = d,
          ),
        );
        await tester.tap(find.text('Open Picker'));
        await tester.pumpAndSettle();

        expect(find.text('Pagume 2018 E.C.'), findsOneWidget);
        expect(find.text('Pagume 5, 2018 E.C.'), findsOneWidget);
        expect(
          find.text('Pagume 2018 E.C. · 13th month (5 days)'),
          findsOneWidget,
        );
        expect(_dayCell('2026-09-10'), findsOneWidget);

        // Next month from 13th month (Pagume 2018) is Meskerem 2019 New Year.
        await tester.tap(find.byTooltip('Next Month'));
        await tester.pumpAndSettle();
        expect(find.text('Meskerem 2019 E.C.'), findsOneWidget);

        await tester.tap(_dayCell('2026-09-11'));
        await tester.pumpAndSettle();
        expect(find.text('Meskerem 1, 2019 E.C.'), findsOneWidget);
        expect(find.text('September 11, 2026'), findsOneWidget);

        // Previous month returns to Pagume 2018, then Nehase 2018.
        await tester.tap(find.byTooltip('Previous Month'));
        await tester.pumpAndSettle();
        expect(find.text('Pagume 2018 E.C.'), findsOneWidget);
        await tester.tap(find.byTooltip('Previous Month'));
        await tester.pumpAndSettle();
        expect(find.text('Nehase 2018 E.C.'), findsOneWidget);

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(result, CalendarDate(year: 2026, month: 9, day: 11));
      },
    );

    testWidgets(
      '6, 8 & 9. Ethiopian leap year 2019 E.C. supports Pagume 6 and transitions to Meskerem 1, 2020 E.C.',
      (WidgetTester tester) async {
        // 2019 E.C. is leap year (2019 % 4 == 3): Pagume has 6 days.
        final pagume6 = CalendarDate.fromEthiopian(2019, 13, 6);
        expect(pagume6, CalendarDate(year: 2027, month: 9, day: 11));
        expect(CalendarEngine.isEthiopianLeapYear(2019), isTrue);

        CalendarDate? result;
        await tester.pumpWidget(
          _buildPickerHost(
            initialDate: pagume6,
            primarySystem: CalendarSystem.ethiopian,
            onResult: (d) => result = d,
          ),
        );
        await tester.tap(find.text('Open Picker'));
        await tester.pumpAndSettle();

        expect(find.text('Pagume 2019 E.C.'), findsOneWidget);
        expect(find.text('Pagume 6, 2019 E.C.'), findsOneWidget);
        expect(
          find.text(
            'Pagume 2019 E.C. · 13th month (6 days, Ethiopian leap year)',
          ),
          findsOneWidget,
        );
        expect(find.text('September 11, 2027'), findsOneWidget);

        await tester.tap(find.byTooltip('Next Month'));
        await tester.pumpAndSettle();
        expect(find.text('Meskerem 2020 E.C.'), findsOneWidget);
        expect(_dayCell('2027-09-12'), findsOneWidget);

        await tester.tap(find.byTooltip('Previous Month'));
        await tester.pumpAndSettle();
        await tester.tap(_dayCell('2027-09-11'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(result, pagume6);
      },
    );

    testWidgets(
      '11, 12, 13 & 15. Event Form integrates dual picker without changing times, preference, or cancelled drafts',
      (WidgetTester tester) async {
        final multiDay = CalendarEventEntity(
          id: 'evt-dual-form',
          title: 'Budget Review',
          dateIso: '2026-12-10',
          endDateIso: '2026-12-14',
          startTime: '09:15',
          endTime: '10:45',
          isAllDay: false,
          location: 'HQ',
          recurrence: 'weekly',
          hasReminder: true,
        );
        final repo = _InMemoryCalendarRepository([multiDay]);
        final ctrl = CalendarController(
          repository: repo,
          initialState: CalendarModuleState(
            primaryCalendarSystem: CalendarSystem.ethiopian,
            selectedCalendarDate: CalendarDate(year: 2026, month: 12, day: 10),
          ),
        );
        addTearDown(ctrl.dispose);
        await ctrl.loadAll();

        await tester.pumpWidget(
          _buildFormHost(controller: ctrl, existing: multiDay),
        );
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        // Open start-date picker in Ethiopian-primary mode and Cancel
        final startBtn = find.text('Date: 2026-12-10');
        await tester.ensureVisible(startBtn);
        await tester.pumpAndSettle();
        await tester.tap(startBtn);
        await tester.pumpAndSettle();
        expect(find.text('Tahsas 1, 2019 E.C.'), findsOneWidget);
        expect(find.text('December 10, 2026'), findsOneWidget);
        await tester.tap(_dayCell('2026-12-12'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.text('Cancel'),
          ),
        );
        await tester.pumpAndSettle();

        // Draft unchanged after Cancel; preference untouched
        expect(find.text('Date: 2026-12-10'), findsOneWidget);
        expect(find.text('End: 2026-12-14'), findsOneWidget);
        expect(find.text('Start: 09:15'), findsOneWidget);
        expect(find.text('End: 10:45'), findsOneWidget);
        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);

        // Confirm new start date inside span -> keeps end date & times
        await tester.tap(startBtn);
        await tester.pumpAndSettle();
        await tester.tap(_dayCell('2026-12-11'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.text('Date: 2026-12-11'), findsOneWidget);
        expect(find.text('End: 2026-12-14'), findsOneWidget);
        expect(find.text('Start: 09:15'), findsOneWidget);
        expect(find.text('End: 10:45'), findsOneWidget);

        // End-date picker enforces firstDate == startDate (2026-12-11)
        final endBtn = find.text('End: 2026-12-14');
        await tester.ensureVisible(endBtn);
        await tester.pumpAndSettle();
        await tester.tap(endBtn);
        await tester.pumpAndSettle();
        expect(
          find.bySemanticsLabel(RegExp(r'^2026-12-10,.*Unavailable')),
          findsOneWidget,
        );
        await tester.tap(_dayCell('2026-12-16'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        final saveButton = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(saveButton);
        await tester.pumpAndSettle();
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        final saved = repo.events.single;
        expect(saved.dateIso, '2026-12-11');
        expect(saved.endDateIso, '2026-12-16');
        expect(saved.startTime, '09:15');
        expect(saved.endTime, '10:45');
        expect(saved.location, 'HQ');
        expect(saved.recurrence, 'weekly');
        expect(saved.hasReminder, isTrue);
        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
      },
    );

    testWidgets(
      '14. Minimum and maximum bounds disable out-of-range dates and month navigation',
      (WidgetTester tester) async {
        final minDate = CalendarDate(year: 2026, month: 12, day: 10);
        final maxDate = CalendarDate(year: 2026, month: 12, day: 20);
        CalendarDate? result;

        await tester.pumpWidget(
          _buildPickerHost(
            initialDate: CalendarDate(year: 2026, month: 12, day: 15),
            primarySystem: CalendarSystem.gregorian,
            firstDate: minDate,
            lastDate: maxDate,
            onResult: (d) => result = d,
          ),
        );
        await tester.tap(find.text('Open Picker'));
        await tester.pumpAndSettle();

        final prevBtn = tester.widget<IconButton>(
          find.ancestor(
            of: find.byIcon(Icons.chevron_left),
            matching: find.byType(IconButton),
          ),
        );
        final nextBtn = tester.widget<IconButton>(
          find.ancestor(
            of: find.byIcon(Icons.chevron_right),
            matching: find.byType(IconButton),
          ),
        );
        expect(prevBtn.onPressed, isNull);
        expect(nextBtn.onPressed, isNull);

        expect(
          find.bySemanticsLabel(RegExp(r'^2026-12-09,.*Unavailable')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp(r'^2026-12-21,.*Unavailable')),
          findsOneWidget,
        );

        // Tapping unavailable cell leaves selection unchanged
        await tester.tap(_dayCell('2026-12-09'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(result, CalendarDate(year: 2026, month: 12, day: 15));
      },
    );

    testWidgets(
      '16 & 17. Picker renders without overflow at 320dp @ 1.5x text scale and enforces >=48dp touch targets',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildPickerHost(
            initialDate: CalendarDate.fromEthiopian(2019, 13, 6),
            primarySystem: CalendarSystem.ethiopian,
            textScale: 1.5,
            onResult: (_) {},
          ),
        );
        await tester.tap(find.text('Open Picker'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        for (final finder in <Finder>[
          find.byTooltip('Previous Month'),
          find.byTooltip('Next Month'),
          _dayCell('2027-09-11'),
          find.widgetWithText(TextButton, 'Cancel'),
          find.widgetWithText(FilledButton, 'OK'),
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
