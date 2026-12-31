import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/calendar/calendar_contracts.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_agenda_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_day_ticker.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_header_controls.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_grid.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_year_jump_dialog.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_swipe_pager.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_week_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_workspace_content.dart';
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
  Widget wrapApp({
    required CalendarController controller,
    DaywellShellController? shellController,
    bool disableAnimations = false,
    Size viewport = const Size(412, 900),
  }) {
    return MaterialApp(
      theme: DaywellTheme.light,
      home: MediaQuery(
        data: MediaQueryData(
          size: viewport,
          disableAnimations: disableAnimations,
        ),
        child: CalendarView(
          calendarController: controller,
          shellController: shellController,
        ),
      ),
    );
  }

  group('Stage 3.4 — Group A: Swipe paging & gesture safety', () {
    testWidgets(
      '1. Horizontal swipe pages Month, Week, and Day while keeping selectedDate and header buttons synchronized',
      (WidgetTester tester) async {
        final startDate = CalendarDate(year: 2026, month: 6, day: 15);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: startDate,
            viewMode: 'month',
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(wrapApp(controller: ctrl));
        await tester.pumpAndSettle();

        // Month: swipe left advances to July 15, swipe right returns to June 15.
        final pager = find.byKey(CalendarWorkspaceContent.bodySwipePagerKey);
        expect(pager, findsOneWidget);
        await tester.fling(pager, const Offset(-280, 0), 900);
        await tester.pumpAndSettle();
        expect(
          ctrl.state.selectedCalendarDate,
          CalendarDate(year: 2026, month: 7, day: 15),
        );
        expect(find.text('July 2026'), findsOneWidget);

        await tester.fling(pager, const Offset(280, 0), 900);
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, startDate);
        expect(find.text('June 2026'), findsOneWidget);

        // Existing chevron controls remain synchronized with selectedDate.
        await tester.tap(find.byTooltip('Next Month'));
        await tester.pumpAndSettle();
        expect(
          ctrl.state.selectedCalendarDate,
          CalendarDate(year: 2026, month: 7, day: 15),
        );
        await tester.tap(find.byTooltip('Previous Month'));
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, startDate);

        // Week: swipe left advances +7 days, swipe right steps -7 days.
        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();
        await tester.fling(pager, const Offset(-280, 0), 900);
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, startDate.addDays(7));

        await tester.fling(pager, const Offset(280, 0), 900);
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, startDate);

        // Day: swipe left advances +1 day, swipe right steps -1 day.
        await tester.tap(find.text('Day'));
        await tester.pumpAndSettle();
        await tester.fling(pager, const Offset(-280, 0), 900);
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, startDate.addDays(1));

        await tester.fling(pager, const Offset(280, 0), 900);
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, startDate);
      },
    );

    testWidgets(
      '2. Vertical scrolling and short horizontal jitter do not trigger accidental paging',
      (WidgetTester tester) async {
        final startDate = CalendarDate(year: 2026, month: 6, day: 15);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            for (var i = 0; i < 8; i++)
              CalendarEventEntity(
                id: 'evt-vert-$i',
                title: 'Meeting $i',
                dateIso: startDate.toIsoString(),
                startTime: '${(8 + i).toString().padLeft(2, '0')}:00',
                endTime: '${(9 + i).toString().padLeft(2, '0')}:00',
                category: 'work',
              ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: startDate,
            viewMode: 'month',
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(wrapApp(controller: ctrl));
        await tester.pumpAndSettle();

        final scrollable = find.byType(Scrollable).first;
        await tester.drag(scrollable, const Offset(0, -320));
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, startDate);

        // Small horizontal drag below minSwipeDistancePx (48dp) cancels cleanly.
        final pager = find.byKey(CalendarWorkspaceContent.bodySwipePagerKey);
        await tester.drag(pager, const Offset(-24, 0));
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, startDate);
      },
    );

    testWidgets(
      '3. Respects reduced motion and keeps Agenda vertical scroll + DayTicker paging separate',
      (WidgetTester tester) async {
        final startDate = CalendarDate(year: 2026, month: 6, day: 15);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: startDate,
            viewMode: 'month',
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        // Reduced motion disables AnimatedSwitcher inside CalendarSwipePager.
        await tester.pumpWidget(
          wrapApp(controller: ctrl, disableAnimations: true),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(CalendarSwipePager),
            matching: find.byType(AnimatedSwitcher),
          ),
          findsNothing,
        );

        await tester.fling(
          find.byKey(CalendarWorkspaceContent.bodySwipePagerKey),
          const Offset(-280, 0),
          900,
        );
        await tester.pump();
        expect(
          ctrl.state.selectedCalendarDate,
          CalendarDate(year: 2026, month: 7, day: 15),
        );

        // Standard motion enables AnimatedSwitcher inside CalendarSwipePager.
        await tester.pumpWidget(
          wrapApp(controller: ctrl, disableAnimations: false),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(CalendarSwipePager),
            matching: find.byType(AnimatedSwitcher),
          ),
          findsOneWidget,
        );

        // Agenda mode preserves vertical feed without wrapping in body swipe pager,
        // while DayTicker retains horizontal swipe stepping.
        await tester.tap(find.text('Agenda'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarAgendaView), findsOneWidget);
        expect(
          find.byKey(CalendarWorkspaceContent.bodySwipePagerKey),
          findsNothing,
        );
        expect(find.byType(CalendarDayTicker), findsOneWidget);
      },
    );
  });

  group('Stage 3.4 — Group B: Date & view-mode synchronization', () {
    testWidgets(
      '4. Synchronizes date across month jump, Today, mode switching, and search return',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final distantDate = CalendarDate(year: 2027, month: 3, day: 18);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            CalendarEventEntity(
              id: 'evt-distant-sync',
              title: 'Board Retreat',
              dateIso: distantDate.toIsoString(),
              category: 'work',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
            viewMode: 'month',
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(wrapApp(controller: ctrl));
        await tester.pumpAndSettle();

        // Jump to November 2026 using Month/Year Jump dialog.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.monthJumpButtonKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(calendarJumpDialogMonthTileKey(11)));
        await tester.pumpAndSettle();
        expect(
          ctrl.state.selectedCalendarDate,
          CalendarDate(year: 2026, month: 11, day: 15),
        );

        // Switch Week -> Day -> Agenda -> Month: selected date never drifts.
        for (final label in <String>['Week', 'Day', 'Agenda', 'Month']) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
          expect(
            ctrl.state.selectedCalendarDate,
            CalendarDate(year: 2026, month: 11, day: 15),
          );
        }

        // Jump to Today synchronizes selectedDate and month header.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.todayButtonKey));
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, today);

        // Search and open event on distantDate -> cancels search and syncs date.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'Retreat');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Board Retreat'));
        await tester.pumpAndSettle();

        expect(find.byType(CalendarSearchBar), findsNothing);
        expect(ctrl.state.selectedCalendarDate, distantDate);
      },
    );

    testWidgets(
      '5. Clamps month paging accurately for Gregorian Feb 28/29 and Ethiopian Pagume 5/6',
      (WidgetTester tester) async {
        // Gregorian non-leap: Jan 31, 2026 -> Feb 28, 2026.
        final nonLeapCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 1, day: 31),
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'month',
          ),
        );
        await nonLeapCtrl.loadAll();
        addTearDown(nonLeapCtrl.dispose);

        await tester.pumpWidget(wrapApp(controller: nonLeapCtrl));
        await tester.pumpAndSettle();
        await tester.fling(
          find.byKey(CalendarWorkspaceContent.bodySwipePagerKey),
          const Offset(-280, 0),
          900,
        );
        await tester.pumpAndSettle();
        expect(
          nonLeapCtrl.state.selectedCalendarDate,
          CalendarDate(year: 2026, month: 2, day: 28),
        );

        // Gregorian leap: Jan 31, 2024 -> Feb 29, 2024.
        final leapCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2024, month: 1, day: 31),
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'month',
          ),
        );
        await leapCtrl.loadAll();
        addTearDown(leapCtrl.dispose);

        await tester.pumpWidget(
          wrapApp(controller: leapCtrl, disableAnimations: true),
        );
        await tester.pumpAndSettle();
        await tester.fling(
          find.byKey(CalendarWorkspaceContent.bodySwipePagerKey),
          const Offset(-280, 0),
          900,
        );
        await tester.pumpAndSettle();
        expect(
          leapCtrl.state.selectedCalendarDate,
          CalendarDate(year: 2024, month: 2, day: 29),
        );

        // Ethiopian non-leap 2018 E.C.: Nehase 30 -> Pagume 5.
        final ethNonLeap = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate.fromEthiopian(2018, 12, 30),
            primaryCalendarSystem: CalendarSystem.ethiopian,
            viewMode: 'month',
          ),
        );
        await ethNonLeap.loadAll();
        addTearDown(ethNonLeap.dispose);

        await tester.pumpWidget(
          wrapApp(controller: ethNonLeap, disableAnimations: true),
        );
        await tester.pumpAndSettle();
        await tester.fling(
          find.byKey(CalendarWorkspaceContent.bodySwipePagerKey),
          const Offset(-280, 0),
          900,
        );
        await tester.pumpAndSettle();
        final ethNonLeapDate =
            ethNonLeap.state.selectedCalendarDate.toEthiopian();
        expect(ethNonLeapDate.year, 2018);
        expect(ethNonLeapDate.month, 13);
        expect(ethNonLeapDate.day, 5);

        // Ethiopian leap 2019 E.C. (2019 % 4 == 3): Nehase 30 -> Pagume 6.
        final ethLeap = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate.fromEthiopian(2019, 12, 30),
            primaryCalendarSystem: CalendarSystem.ethiopian,
            viewMode: 'month',
          ),
        );
        await ethLeap.loadAll();
        addTearDown(ethLeap.dispose);

        await tester.pumpWidget(
          wrapApp(controller: ethLeap, disableAnimations: true),
        );
        await tester.pumpAndSettle();
        await tester.fling(
          find.byKey(CalendarWorkspaceContent.bodySwipePagerKey),
          const Offset(-280, 0),
          900,
        );
        await tester.pumpAndSettle();
        final ethLeapDate = ethLeap.state.selectedCalendarDate.toEthiopian();
        expect(ethLeapDate.year, 2019);
        expect(ethLeapDate.month, 13);
        expect(ethLeapDate.day, 6);
      },
    );
  });

  group('Stage 3.4 — Group C: Back-stack synchronization & protection', () {
    testWidgets(
      '6. Restores full navigation history cleanly, prioritizes search dismissal, deduplicates no-ops, and respects shell routes',
      (WidgetTester tester) async {
        final startDate = CalendarDate(year: 2026, month: 6, day: 15);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: startDate,
            viewMode: 'month',
          ),
        );
        final shell = DaywellShellController(
          initialTab: DaywellTabId.calendar,
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          wrapApp(
            controller: ctrl,
            shellController: shell,
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        // Month (Jun 15) -> Month swipe (Jul 15) -> Week (Jul 15) -> Next Week (Jul 22) -> Agenda (Jul 22).
        await tester.fling(
          find.byKey(CalendarWorkspaceContent.bodySwipePagerKey),
          const Offset(-280, 0),
          900,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Next Week'));
        await tester.pumpAndSettle();
        // Repeat identical viewMode tap (no-op duplicate should not be pushed).
        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Agenda'));
        await tester.pumpAndSettle();

        // Pushed secondary route preempts Calendar module back handler.
        shell.openSecondaryRoute(DaywellSecondaryRoute.more);
        final secondaryOutcome = await shell.handleSystemBack();
        expect(secondaryOutcome, DaywellShellBackOutcome.handledSecondaryRoute);
        expect(ctrl.state.viewMode, 'agenda');

        // Active search dismissal preempts Calendar history pop.
        // Agenda keeps its inline CalendarSearchBar visible, so dismissal is
        // verified via the header toggle reverting from Close search.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarSearchBar), findsOneWidget);
        expect(find.byTooltip('Close search'), findsOneWidget);
        final searchBack = await shell.handleSystemBack();
        await tester.pumpAndSettle();
        expect(searchBack, DaywellShellBackOutcome.handledByModule);
        expect(find.byTooltip('Close search'), findsNothing);
        expect(find.byTooltip('Search Calendar'), findsOneWidget);
        expect(find.byType(CalendarSearchBar), findsOneWidget);
        expect(ctrl.state.viewMode, 'agenda');

        // Unwind Agenda(Jul 22) -> Week(Jul 22) -> Week(Jul 15) -> Month(Jul 15) -> Month(Jun 15).
        expect(
          await shell.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(ctrl.state.viewMode, 'week');
        expect(
          ctrl.state.selectedCalendarDate,
          CalendarDate(year: 2026, month: 7, day: 22),
        );
        expect(find.byType(CalendarWeekView), findsOneWidget);

        expect(
          await shell.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(ctrl.state.viewMode, 'week');
        expect(
          ctrl.state.selectedCalendarDate,
          CalendarDate(year: 2026, month: 7, day: 15),
        );

        expect(
          await shell.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(ctrl.state.viewMode, 'month');
        expect(
          ctrl.state.selectedCalendarDate,
          CalendarDate(year: 2026, month: 7, day: 15),
        );
        expect(find.byType(CalendarMonthGridCard), findsOneWidget);
        expect(find.text('July 2026'), findsOneWidget);

        expect(
          await shell.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(ctrl.state.viewMode, 'month');
        expect(ctrl.state.selectedCalendarDate, startDate);
        expect(find.text('June 2026'), findsOneWidget);

        // At root Calendar history, module yields back to shell tab history.
        expect(
          await shell.handleSystemBack(),
          DaywellShellBackOutcome.handledTabHistory,
        );
      },
    );

    testWidgets(
      '7. Protects dirty event edits via PopScope unsaved-changes dialog and keeps history bounded at 30',
      (WidgetTester tester) async {
        final startDate = CalendarDate(year: 2026, month: 6, day: 1);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: startDate,
            viewMode: 'day',
          ),
        );
        final shell = DaywellShellController(
          initialTab: DaywellTabId.calendar,
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          wrapApp(
            controller: ctrl,
            shellController: shell,
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        // Exceed history cap (30 entries) with 35 day steps.
        for (var i = 0; i < 35; i++) {
          await tester.tap(find.byTooltip('Next Day'));
          await tester.pump();
        }
        await tester.pumpAndSettle();

        var pops = 0;
        while (await shell.handleSystemBack() ==
            DaywellShellBackOutcome.handledByModule) {
          pops += 1;
          await tester.pump();
        }
        // Bounded to 30 states => at most 29 back pops before reaching root.
        expect(pops, 29);

        // Dirty event edit triggers DaywellUnsavedChangesDialog on Navigator pop.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.addEventButtonKey));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).first,
          'Draft Meeting',
        );
        await tester.pumpAndSettle();

        final navigator = tester.state<NavigatorState>(find.byType(Navigator));
        await navigator.maybePop();
        await tester.pumpAndSettle();
        expect(find.byType(DaywellUnsavedChangesDialog), findsOneWidget);

        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellUnsavedChangesDialog), findsNothing);
      },
    );
  });

  group('Stage 3.4 — Group D: Preservation & regressions', () {
    testWidgets(
      '8. Preserves Ethiopian calendar system, Stacked density, multi-day/recurring events, and JDN identity across swipes and Back',
      (WidgetTester tester) async {
        final ethStart = CalendarDate.fromEthiopian(2018, 9, 15);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            CalendarEventEntity(
              id: 'evt-multi',
              title: 'Annual Workshop',
              dateIso: ethStart.toIsoString(),
              endDateIso: ethStart.addDays(2).toIsoString(),
              category: 'work',
              isAllDay: true,
            ),
            CalendarEventEntity(
              id: 'evt-rec',
              title: 'Weekly Check-in',
              dateIso: ethStart.toIsoString(),
              startTime: '09:00',
              endTime: '10:00',
              category: 'personal',
              recurrence: 'weekly',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: ethStart,
            primaryCalendarSystem: CalendarSystem.ethiopian,
            monthDensityMode: CalendarMonthDensityMode.stacked,
            viewMode: 'month',
          ),
        );
        final shell = DaywellShellController(
          initialTab: DaywellTabId.calendar,
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          wrapApp(
            controller: ctrl,
            shellController: shell,
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        final startJdn = ethStart.jdn;
        await tester.fling(
          find.byKey(CalendarWorkspaceContent.bodySwipePagerKey),
          const Offset(-280, 0),
          900,
        );
        await tester.pumpAndSettle();

        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        expect(ctrl.state.monthDensityMode, CalendarMonthDensityMode.stacked);
        expect(ctrl.state.selectedCalendarDate.toEthiopian().month, 10);

        // Back restores exact JDN and preferences.
        expect(
          await shell.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate.jdn, startJdn);
        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        expect(ctrl.state.monthDensityMode, CalendarMonthDensityMode.stacked);
        expect(find.text('Annual Workshop'), findsWidgets);
        expect(find.text('Weekly Check-in'), findsWidgets);
      },
    );
  });
}
