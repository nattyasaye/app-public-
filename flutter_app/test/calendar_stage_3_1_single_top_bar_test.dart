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
import 'package:personal_management_app/ui/widgets/calendar/calendar_header_controls.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_density_widgets.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_grid.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_week_view.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

class _InMemoryCalendarRepository implements ICalendarRepository {
  final List<CalendarEventEntity> _events;
  final bool failLoad;

  _InMemoryCalendarRepository([
    List<CalendarEventEntity>? seed,
    this.failLoad = false,
  ]) : _events = List<CalendarEventEntity>.from(seed ?? const []);

  @override
  Future<List<CalendarEventEntity>> getEvents({
    String? dateIso,
    String? category,
  }) async {
    if (failLoad) {
      throw StateError('Simulated repository error');
    }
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
  group('Calendar Stage 3.1 — Single Top Bar & Options Consolidation', () {
    testWidgets(
      '1. Loaded Calendar renders one unified top bar across Month, Week, Day, and Agenda with no competing AppBar or duplicate density selector',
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

        for (final mode in const <String>['month', 'week', 'day', 'agenda']) {
          ctrl.setViewMode(mode);
          await tester.pumpAndSettle();

          expect(
            find.byType(AppBar),
            findsNothing,
            reason: 'Expected no competing Scaffold.appBar in $mode mode',
          );
          expect(find.byType(CalendarMonthHeaderBar), findsOneWidget);
          expect(
            find.byKey(CalendarMonthHeaderBar.addEventButtonKey),
            findsOneWidget,
          );
          expect(
            find.byKey(CalendarMonthHeaderBar.optionsButtonKey),
            findsOneWidget,
          );
          // Distinct icon avoids duplicating global More & Settings tune icon.
          expect(find.byIcon(DaywellIcons.moreActions), findsOneWidget);
          expect(find.byIcon(Icons.tune_rounded), findsNothing);
          // On <600dp phone widths workspace shortcuts live inside Options.
          expect(
            find.byKey(CalendarMonthHeaderBar.quickCaptureButtonKey),
            findsNothing,
          );
          expect(
            find.byKey(CalendarMonthHeaderBar.moreButtonKey),
            findsNothing,
          );
          // Inline density selector is removed so density has one source.
          expect(
            find.byKey(CalendarMonthDensitySelector.controlKey),
            findsNothing,
          );
        }
      },
    );

    testWidgets(
      '2. Options sheet consolidates system, density, category filter, and phone-only workspace shortcuts',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var quickCaptureOpened = 0;
        var moreOpened = 0;
        final today = CalendarDate.today();
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            CalendarEventEntity(
              id: 'evt-work',
              title: 'Sprint Review',
              dateIso: today.toIsoString(),
              category: 'work',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: today,
            primaryCalendarSystem: CalendarSystem.gregorian,
            monthDensityMode: CalendarMonthDensityMode.compact,
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: ctrl,
              onOpenQuickCapture: () => quickCaptureOpened += 1,
              onOpenMore: () => moreOpened += 1,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();

        expect(find.text('Calendar Options'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('calendar_options_system_control')),
          findsOneWidget,
        );
        expect(
          find.byKey(
            const ValueKey<String>('calendar_options_density_control'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('calendar_options_category_all')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('calendar_options_category_work')),
          findsOneWidget,
        );

        final quickCaptureRow = find.byKey(
          const ValueKey<String>('calendar_options_quick_capture'),
        );
        await tester.ensureVisible(quickCaptureRow);
        await tester.pumpAndSettle();
        await tester.tap(quickCaptureRow);
        await tester.pumpAndSettle();
        expect(quickCaptureOpened, 1);
        expect(find.text('Calendar Options'), findsNothing);

        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();
        final moreRow = find.byKey(
          const ValueKey<String>('calendar_options_more_settings'),
        );
        await tester.ensureVisible(moreRow);
        await tester.pumpAndSettle();
        await tester.tap(moreRow);
        await tester.pumpAndSettle();
        expect(moreOpened, 1);
        expect(find.text('Calendar Options'), findsNothing);
      },
    );

    testWidgets(
      '3. Wide layout (>=600dp) displays inline workspace shortcuts without duplicating them in Options sheet',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var quickCaptureOpened = 0;
        var moreOpened = 0;
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: ctrl,
              onOpenQuickCapture: () => quickCaptureOpened += 1,
              onOpenMore: () => moreOpened += 1,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppBar), findsNothing);
        expect(
          find.byKey(CalendarMonthHeaderBar.quickCaptureButtonKey),
          findsOneWidget,
        );
        expect(
          find.byKey(CalendarMonthHeaderBar.moreButtonKey),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(CalendarMonthHeaderBar.quickCaptureButtonKey),
        );
        await tester.pumpAndSettle();
        expect(quickCaptureOpened, 1);

        await tester.tap(find.byKey(CalendarMonthHeaderBar.moreButtonKey));
        await tester.pumpAndSettle();
        expect(moreOpened, 1);

        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('calendar_options_quick_capture')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('calendar_options_more_settings')),
          findsNothing,
        );
        await tester.tap(find.byTooltip('Close options'));
        await tester.pumpAndSettle();

        // Exact 600dp boundary keeps workspace shortcuts inline; 599dp moves
        // them cleanly into the Options sheet.
        await tester.binding.setSurfaceSize(const Size(600, 800));
        await tester.pumpAndSettle();
        expect(
          find.byKey(CalendarMonthHeaderBar.quickCaptureButtonKey),
          findsOneWidget,
        );
        expect(
          find.byKey(CalendarMonthHeaderBar.moreButtonKey),
          findsOneWidget,
        );

        await tester.binding.setSurfaceSize(const Size(599, 800));
        await tester.pumpAndSettle();
        expect(
          find.byKey(CalendarMonthHeaderBar.quickCaptureButtonKey),
          findsNothing,
        );
        expect(
          find.byKey(CalendarMonthHeaderBar.moreButtonKey),
          findsNothing,
        );
        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('calendar_options_quick_capture')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('calendar_options_more_settings')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '4. View-mode switching, Month/Year navigation, and Ethiopian preference persistence work through the consolidated UI',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final pagume5 = CalendarDate.fromEthiopian(2018, 13, 5);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: pagume5,
            primaryCalendarSystem: CalendarSystem.gregorian,
            monthDensityMode: CalendarMonthDensityMode.compact,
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

        // Switch to Ethiopian and Stacked density via Options sheet.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byKey(
              const ValueKey<String>('calendar_options_system_control'),
            ),
            matching: find.text('Ethiopian'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byKey(
              const ValueKey<String>('calendar_options_density_control'),
            ),
            matching: find.text('Stacked'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close options'));
        await tester.pumpAndSettle();

        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        expect(
          ctrl.state.monthDensityMode,
          CalendarMonthDensityMode.stacked,
        );
        expect(find.text('Pagume 2018 E.C.'), findsOneWidget);

        // Month/Year jump dialog opens directly from unified top bar title.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.monthJumpButtonKey));
        await tester.pumpAndSettle();
        expect(find.text('Ethiopian Month & Year'), findsOneWidget);
        await tester.tap(find.text('Close').first);
        await tester.pumpAndSettle();

        // Switch across views and back: preferences remain intact.
        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarWeekView), findsOneWidget);

        await tester.tap(find.text('Agenda'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarAgendaView), findsOneWidget);

        await tester.tap(find.text('Month'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarMonthGridCard), findsOneWidget);
        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        expect(
          ctrl.state.monthDensityMode,
          CalendarMonthDensityMode.stacked,
        );
        expect(find.byType(CalendarStackedMonthCell), findsWidgets);

        // Today jump button returns to Africa/Addis_Ababa today.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.todayButtonKey));
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, CalendarDate.today());
      },
    );

    testWidgets(
      '5. Search reveal supports reduced motion, full-repository filtering, and Android Back priority over nav history',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            CalendarEventEntity(
              id: 'evt-alpha',
              title: 'Morning Standup',
              dateIso: today.toIsoString(),
              category: 'work',
            ),
            CalendarEventEntity(
              id: 'evt-distant',
              title: 'Annual Summit',
              dateIso: today.addDays(45).toIsoString(),
              category: 'work',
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
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(412, 900),
                disableAnimations: true,
              ),
              child: CalendarView(
                calendarController: ctrl,
                shellController: shell,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();
        expect(ctrl.state.viewMode, 'week');

        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarSearchBar), findsOneWidget);

        await tester.enterText(find.byType(TextField).first, 'Summit');
        await tester.pumpAndSettle();
        expect(find.text('Annual Summit'), findsOneWidget);
        expect(find.text('Morning Standup'), findsNothing);

        // First Back cancels active search without leaving Week view.
        final searchBack = await shell.handleSystemBack();
        await tester.pumpAndSettle();
        expect(searchBack, DaywellShellBackOutcome.handledByModule);
        expect(find.byType(CalendarSearchBar), findsNothing);
        expect(ctrl.state.viewMode, 'week');

        // Second Back pops Week -> Month history.
        final viewBack = await shell.handleSystemBack();
        await tester.pumpAndSettle();
        expect(viewBack, DaywellShellBackOutcome.handledByModule);
        expect(ctrl.state.viewMode, 'month');

        // Root Back yields to shell, which pops Calendar -> Today tab history.
        final rootBack = await shell.handleSystemBack();
        expect(rootBack, DaywellShellBackOutcome.handledTabHistory);
      },
    );

    testWidgets(
      '6. Unified top bar meets >=48dp touch targets, semantic labels, and renders cleanly at 320dp + 2.0x text scale across Light and Dark themes',
      (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        addTearDown(() => tester.binding.setSurfaceSize(null));
        try {
          for (final theme in <ThemeData>[
            DaywellTheme.light,
            DaywellTheme.dark,
          ]) {
            await tester.binding.setSurfaceSize(const Size(320, 760));

            final ctrl = CalendarController(
              repository: _InMemoryCalendarRepository([
                CalendarEventEntity(
                  id: 'evt-sem',
                  title: 'Review',
                  dateIso: CalendarDate.today().toIsoString(),
                  category: 'work',
                ),
              ]),
              initialState: CalendarModuleState(
                selectedCalendarDate: CalendarDate.today(),
              ),
            );
            await ctrl.loadAll();
            addTearDown(ctrl.dispose);

            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(320, 760),
                    textScaler: TextScaler.linear(2.0),
                  ),
                  child: CalendarView(
                    calendarController: ctrl,
                    onOpenQuickCapture: () {},
                    onOpenMore: () {},
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            expect(find.byIcon(Icons.today_outlined), findsOneWidget);

            for (final key in <Key>[
              CalendarMonthHeaderBar.monthJumpButtonKey,
              CalendarMonthHeaderBar.todayButtonKey,
              CalendarMonthHeaderBar.searchButtonKey,
              CalendarMonthHeaderBar.addEventButtonKey,
              CalendarMonthHeaderBar.optionsButtonKey,
            ]) {
              final size = tester.getSize(find.byKey(key));
              expect(
                size.height,
                greaterThanOrEqualTo(48.0),
                reason: '$key height (${size.height}) must be >= 48dp',
              );
              expect(
                size.width,
                greaterThanOrEqualTo(48.0),
                reason: '$key width (${size.width}) must be >= 48dp',
              );
            }

            expect(
              tester
                  .getSemantics(
                    find.byKey(CalendarMonthHeaderBar.addEventButtonKey),
                  )
                  .label,
              contains('Add Calendar Event'),
            );
            expect(
              tester
                  .getSemantics(
                    find.byKey(CalendarMonthHeaderBar.optionsButtonKey),
                  )
                  .label,
              contains('Calendar options and filters'),
            );
          }

          // Standard 360dp width at 1.0x text scale renders text Today button.
          await tester.binding.setSurfaceSize(const Size(360, 780));
          final ctrl360 = CalendarController(
            repository: _InMemoryCalendarRepository(),
            initialState: CalendarModuleState(
              selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
            ),
          );
          addTearDown(ctrl360.dispose);
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(360, 780),
                  textScaler: TextScaler.linear(1.0),
                ),
                child: CalendarView(calendarController: ctrl360),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Today'), findsOneWidget);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      '7. Add Event opens from unified top bar and error state retains minimal Calendar AppBar with workspace actions',
      (WidgetTester tester) async {
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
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

        await tester.tap(find.byKey(CalendarMonthHeaderBar.addEventButtonKey));
        await tester.pumpAndSettle();
        expect(find.text('Event details'), findsOneWidget);
        await tester.ensureVisible(find.text('Cancel'));
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Error state keeps minimal fallback AppBar so users are not stranded.
        final errorCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(const [], true),
        );
        await errorCtrl.loadAll();
        addTearDown(errorCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: errorCtrl,
              onOpenQuickCapture: () {},
              onOpenMore: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppBar), findsOneWidget);
        expect(find.text('Unable to load calendar events'), findsOneWidget);
        expect(find.byTooltip('Quick Capture'), findsOneWidget);
        expect(find.byTooltip('More & Settings'), findsOneWidget);

        // Loading state likewise retains minimal fallback AppBar.
        final loadingCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(isLoading: true),
        );
        addTearDown(loadingCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: loadingCtrl,
              onOpenQuickCapture: () {},
              onOpenMore: () {},
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(AppBar), findsOneWidget);
        expect(find.text('Loading calendar events...'), findsOneWidget);
        expect(find.byTooltip('Quick Capture'), findsOneWidget);
        expect(find.byTooltip('More & Settings'), findsOneWidget);
      },
    );
  });
}
