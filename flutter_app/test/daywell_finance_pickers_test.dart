import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/ui/screens/finance/finance_formatters.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

Widget _wrapPickersHost(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  bool wrapInFinanceScope = true,
  double textScale = 1.0,
  double devicePixelRatio = 2.0,
  Size? surfaceSize,
}) {
  Widget body = Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
        child: child,
      ),
    ),
  );

  if (wrapInFinanceScope) {
    body = FinanceThemeScope(child: body);
  }

  if (surfaceSize != null) {
    body = Center(
      child: SizedBox(
        width: surfaceSize.width,
        height: surfaceSize.height,
        child: body,
      ),
    );
  }

  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    builder: (context, widget) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        devicePixelRatio: devicePixelRatio,
      ),
      child: widget!,
    ),
    home: body,
  );
}

void main() {
  group('Stage 3.5 — Native Date & Time Picker Scoping & UTC+3 Anchoring', () {
    tearDown(() => EthiopiaClock.setClockForTesting(null));

    testWidgets(
      'pickCalendarDate anchors currentDate to Ethiopia UTC+3 and preserves cancel behavior',
      (WidgetTester tester) async {
        // 2026-09-10 22:30 UTC == 2026-09-11 01:30 EAT (Meskerem 1, 2019).
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 9, 10, 22, 30),
        );

        late BuildContext financeCtx;
        await tester.pumpWidget(
          _wrapPickersHost(
            Builder(
              builder: (context) {
                financeCtx = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        final initial = CalendarDate(year: 2026, month: 9, day: 15);
        final cancelFuture = FinanceUiFormatters.pickCalendarDate(
          financeCtx,
          initialDate: initial,
        );
        await tester.pumpAndSettle();

        final calendarPicker = tester.widget<CalendarDatePicker>(
          find.byType(CalendarDatePicker),
        );
        expect(
          calendarPicker.currentDate,
          equals(DateTime(2026, 9, 11)),
        );

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(await cancelFuture, isNull);

        final selectFuture = FinanceUiFormatters.pickCalendarDate(
          financeCtx,
          initialDate: initial,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('20'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        final picked = await selectFuture;
        expect(picked, isNotNull);
        expect(picked!.toIsoString(), equals('2026-09-20'));
        expect(picked.toEthiopian().toIsoString(), equals('2019-01-10'));
      },
    );

    testWidgets(
      'pickTimeOfDay scopes to DaywellFinanceTheme inside FinanceThemeScope and retains DaywellTheme outside',
      (WidgetTester tester) async {
        late BuildContext financeCtx;
        late BuildContext globalCtx;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Column(
                children: [
                  Builder(
                    builder: (context) {
                      globalCtx = context;
                      return const Text('Non-Finance Host');
                    },
                  ),
                  FinanceThemeScope(
                    child: Builder(
                      builder: (context) {
                        financeCtx = context;
                        return const Text('Finance Host');
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        final initial = DayTimeOfDay(hour: 20, minute: 15);

        final financeConfirmFuture = FinanceUiFormatters.pickTimeOfDay(
          financeCtx,
          initialTime: initial,
          use24HourFormat: true,
        );
        await tester.pumpAndSettle();
        final financeDialogCtx = tester.element(find.byType(TimePickerDialog));
        expect(DaywellFinanceTheme.isActive(financeDialogCtx), isTrue);
        expect(
          Theme.of(financeDialogCtx).timePickerTheme.dialHandColor,
          equals(DaywellFinanceTheme.light().timePickerTheme.dialHandColor),
        );
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(await financeConfirmFuture, equals(initial));

        final globalCancelFuture = FinanceUiFormatters.pickTimeOfDay(
          globalCtx,
          initialTime: initial,
        );
        await tester.pumpAndSettle();
        final globalDialogCtx = tester.element(find.byType(TimePickerDialog));
        expect(DaywellFinanceTheme.isActive(globalDialogCtx), isFalse);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(await globalCancelFuture, isNull);
      },
    );
  });

  group('Stage 3.5 — DaywellDatePickerField & DaywellTimePickerField', () {
    testWidgets(
      'DaywellDatePickerField.finance formats dual dates, selects/cancels cleanly, clears, and enforces >=48dp',
      (WidgetTester tester) async {
        CalendarDate? selectedDate = CalendarDate(
          year: 2026,
          month: 9,
          day: 11,
        );
        var disabledTapped = 0;

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapPickersHost(
              StatefulBuilder(
                builder: (context, setState) {
                  return DaywellGroupedSection(
                    children: [
                      DaywellDatePickerField.finance(
                        key: const ValueKey<String>('fin_date_field'),
                        label: 'Due Date',
                        isRequired: true,
                        value: selectedDate,
                        allowClear: true,
                        semanticHint: 'Opens calendar picker',
                        onChanged: (next) => setState(
                          () => selectedDate = next,
                        ),
                      ),
                      DaywellDatePickerField.finance(
                        key: const ValueKey<String>('fin_date_disabled'),
                        label: 'Locked Date',
                        value: CalendarDate(year: 2026, month: 1, day: 1),
                        enabled: false,
                        onTap: () => disabledTapped++,
                      ),
                    ],
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          final expectedDual = SharedDateFormatter.formatDual(selectedDate!);
          expect(find.text('Due Date *'), findsOneWidget);
          expect(find.text(expectedDual), findsOneWidget);

          final fieldSize = tester.getSize(
            find.byKey(const ValueKey<String>('fin_date_field')),
          );
          expect(fieldSize.height, greaterThanOrEqualTo(48.0));

          final fieldSemantics = tester
              .getSemantics(
                find.byKey(const ValueKey<String>('fin_date_field')),
              )
              .getSemanticsData();
          expect(fieldSemantics.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(fieldSemantics.value, equals(expectedDual));

          // Open native picker and cancel -> value unchanged.
          await tester.tap(find.text(expectedDual));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(selectedDate!.toIsoString(), equals('2026-09-11'));

          // Open native picker and select 2026-09-25 -> updates YYYY-MM-DD.
          await tester.tap(find.text(expectedDual));
          await tester.pumpAndSettle();
          await tester.tap(find.text('25'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('OK'));
          await tester.pumpAndSettle();
          expect(selectedDate!.toIsoString(), equals('2026-09-25'));

          // Clear button resets date to null cleanly.
          await tester.tap(find.byTooltip('Clear date'));
          await tester.pumpAndSettle();
          expect(selectedDate, isNull);
          expect(find.text('Select date'), findsOneWidget);

          // Disabled field ignores taps.
          await tester.tap(
            find.byKey(const ValueKey<String>('fin_date_disabled')),
          );
          await tester.pumpAndSettle();
          expect(disabledTapped, 0);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'DaywellTimePickerField.finance displays 12h/24h formats, preserves cancel, and enforces >=48dp',
      (WidgetTester tester) async {
        DayTimeOfDay? reminderTime = DayTimeOfDay(hour: 20, minute: 15);
        var disabledTapped = 0;

        await tester.pumpWidget(
          _wrapPickersHost(
            StatefulBuilder(
              builder: (context, setState) {
                return DaywellGroupedSection(
                  children: [
                    DaywellTimePickerField.finance(
                      key: const ValueKey<String>('fin_time_12h'),
                      label: 'Reminder',
                      value: reminderTime,
                      allowClear: true,
                      onChanged: (next) => setState(() => reminderTime = next),
                    ),
                    DaywellTimePickerField.finance(
                      key: const ValueKey<String>('fin_time_24h'),
                      label: 'Ledger Cutoff',
                      value: DayTimeOfDay(hour: 20, minute: 15),
                      use24HourFormat: true,
                      showEthiopiaTimeZone: true,
                      enabled: false,
                      onTap: () => disabledTapped++,
                    ),
                  ],
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('08:15 PM'), findsOneWidget);
        expect(find.text('20:15 (UTC+3)'), findsOneWidget);

        final size = tester.getSize(
          find.byKey(const ValueKey<String>('fin_time_12h')),
        );
        expect(size.height, greaterThanOrEqualTo(48.0));

        // Cancel leaves time unchanged.
        await tester.tap(find.text('08:15 PM'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(reminderTime, equals(DayTimeOfDay(hour: 20, minute: 15)));

        // Disabled field ignores taps.
        await tester.tap(find.text('20:15 (UTC+3)'));
        await tester.pumpAndSettle();
        expect(disabledTapped, 0);

        // Clear resets time.
        await tester.tap(find.byTooltip('Clear time'));
        await tester.pumpAndSettle();
        expect(reminderTime, isNull);
        expect(find.text('Select time'), findsOneWidget);
      },
    );
  });

  group('Stage 3.5 — Ethiopian 13-Month & Gregorian Calendar Invariants', () {
    testWidgets(
      'DaywellCalendarMonthSelector navigates 13 Ethiopian months, Pagume 5/6 leap years, and month jump picker',
      (WidgetTester tester) async {
        // 2019 E.C. (2019 % 4 == 3) is an Ethiopian leap year -> Pagume has 6d.
        var ethYear = 2019;
        var ethMonth = 13;

        await tester.pumpWidget(
          _wrapPickersHost(
            StatefulBuilder(
              builder: (context, setState) {
                return DaywellCalendarMonthSelector.finance(
                  system: CalendarSystem.ethiopian,
                  year: ethYear,
                  month: ethMonth,
                  showYearControls: true,
                  onChanged: (nextYear, nextMonth) {
                    setState(() {
                      ethYear = nextYear;
                      ethMonth = nextMonth;
                    });
                  },
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Pagume 2019'), findsOneWidget);
        expect(find.textContaining('6 days · Leap'), findsOneWidget);

        // Stepping forward wraps Pagume 2019 -> Meskerem 2020.
        await tester.tap(find.byTooltip('Next month'));
        await tester.pumpAndSettle();
        expect(ethYear, 2020);
        expect(ethMonth, 1);
        expect(find.text('Meskerem 2020'), findsOneWidget);
        expect(find.textContaining('30 days'), findsOneWidget);

        // Stepping back returns to Pagume 2019.
        await tester.tap(find.byTooltip('Previous month'));
        await tester.pumpAndSettle();
        expect(ethYear, 2019);
        expect(ethMonth, 13);

        // Previous year moves to Pagume 2018 (ordinary 5-day Pagume).
        await tester.tap(find.byTooltip('Previous year'));
        await tester.pumpAndSettle();
        expect(ethYear, 2018);
        expect(ethMonth, 13);
        expect(find.text('Pagume 2018'), findsOneWidget);
        expect(find.textContaining('5 days'), findsOneWidget);
        expect(find.textContaining('Leap'), findsNothing);

        // Tap center label -> opens 13-month option picker sheet.
        await tester.tap(find.text('Pagume 2018'));
        await tester.pumpAndSettle();
        expect(find.text('Select Ethiopian Month (2018)'), findsOneWidget);
        expect(find.textContaining('Meskerem'), findsOneWidget);
        await tester.tap(find.textContaining('Tikimt'));
        await tester.pumpAndSettle();
        expect(ethYear, 2018);
        expect(ethMonth, 2);

        final ethToGreg = CalendarDate.fromEthiopian(2019, 13, 6);
        expect(ethToGreg.toIsoString(), equals('2027-09-11'));
        expect(ethToGreg.toEthiopian().toIsoString(), equals('2019-13-06'));
      },
    );

    testWidgets(
      'DaywellCalendarMonthSelector preserves Gregorian Feb 28/29 4/100/400 leap rules',
      (WidgetTester tester) async {
        var gregYear = 2024;
        var gregMonth = 2;

        await tester.pumpWidget(
          _wrapPickersHost(
            StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  children: [
                    DaywellCalendarMonthSelector.finance(
                      key: const ValueKey<String>('greg_2024_selector'),
                      system: CalendarSystem.gregorian,
                      year: gregYear,
                      month: gregMonth,
                      showYearControls: true,
                      onChanged: (y, m) {
                        setState(() {
                          gregYear = y;
                          gregMonth = m;
                        });
                      },
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    DaywellCalendarMonthSelector.finance(
                      key: const ValueKey<String>('greg_2100_selector'),
                      system: CalendarSystem.gregorian,
                      year: 2100,
                      month: 2,
                      onChanged: (_, __) {},
                    ),
                  ],
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('February 2024'), findsOneWidget);
        expect(find.textContaining('29 days · Leap'), findsOneWidget);
        expect(find.text('February 2100'), findsOneWidget);
        expect(find.textContaining('28 days'), findsOneWidget);

        // Next year -> February 2025 (28 days).
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('greg_2024_selector')),
            matching: find.byTooltip('Next year'),
          ),
        );
        await tester.pumpAndSettle();
        expect(gregYear, 2025);
        expect(find.text('February 2025'), findsOneWidget);
      },
    );
  });

  group('Stage 3.5 — DaywellOptionPicker & showDaywellOptionPicker', () {
    testWidgets(
      'Inline DaywellOptionPicker.finance renders selected state, semantics, disabled suppression, and search filtering',
      (WidgetTester tester) async {
        String? selected = 'cbe';
        final tapped = <String>[];
        var clearedCount = 0;
        final searchController = TextEditingController();
        addTearDown(searchController.dispose);

        final options = <DaywellOptionItem<String>>[
          const DaywellOptionItem<String>(
            key: ValueKey<String>('opt_cbe'),
            value: 'cbe',
            title: 'Commercial Bank',
            subtitle: 'Checking account',
            trailingText: '12,500 ETB',
            leadingIcon: DaywellIcons.bank,
            searchTerms: ['cbe', 'bank'],
          ),
          const DaywellOptionItem<String>(
            key: ValueKey<String>('opt_telebirr'),
            value: 'telebirr',
            title: 'Telebirr Wallet',
            subtitle: 'Mobile money',
            trailingText: '3,200 ETB',
            leadingIcon: DaywellIcons.smartphone,
          ),
          const DaywellOptionItem<String>(
            key: ValueKey<String>('opt_archived'),
            value: 'archived',
            title: 'Legacy Cash Box',
            subtitle: 'Archived account',
            leadingIcon: DaywellIcons.archive,
            enabled: false,
          ),
        ];

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapPickersHost(
              StatefulBuilder(
                builder: (context, setState) {
                  return DaywellOptionPicker<String>.finance(
                    title: 'Select Account',
                    subtitle: 'ETB active accounts',
                    sectionTitle: 'Accounts',
                    options: options,
                    selectedValue: selected,
                    enableSearch: true,
                    searchController: searchController,
                    allowClear: true,
                    onCleared: () {
                      clearedCount++;
                      setState(() => selected = null);
                    },
                    onSelected: (value) {
                      tapped.add(value);
                      setState(() => selected = value);
                    },
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Selected row exposes checkmark + isSelected semantics + >=48dp.
          expect(find.byIcon(DaywellIcons.check), findsOneWidget);
          final cbeSize = tester.getSize(
            find.byKey(const ValueKey<String>('opt_cbe')),
          );
          expect(cbeSize.height, greaterThanOrEqualTo(48.0));

          final cbeSemantics = tester
              .getSemantics(find.byKey(const ValueKey<String>('opt_cbe')))
              .getSemanticsData();
          expect(cbeSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);
          expect(cbeSemantics.hasFlag(SemanticsFlag.isButton), isTrue);

          // Disabled row ignores tap and reports disabled semantics.
          final archivedSemantics = tester
              .getSemantics(find.byKey(const ValueKey<String>('opt_archived')))
              .getSemanticsData();
          expect(archivedSemantics.hasFlag(SemanticsFlag.isEnabled), isFalse);
          await tester.tap(find.text('Legacy Cash Box'));
          await tester.pumpAndSettle();
          expect(tapped, isEmpty);

          // Tap enabled option updates selection.
          await tester.tap(find.text('Telebirr Wallet'));
          await tester.pumpAndSettle();
          expect(tapped, ['telebirr']);
          expect(selected, 'telebirr');

          // Search filters cleanly and handles zero matches + clear search.
          await tester.enterText(find.byType(TextField), 'Checking');
          await tester.pumpAndSettle();
          expect(find.text('Commercial Bank'), findsOneWidget);
          expect(find.text('Telebirr Wallet'), findsNothing);

          await tester.enterText(find.byType(TextField), 'zzz-missing');
          await tester.pumpAndSettle();
          expect(find.text('No matching options'), findsOneWidget);

          await tester.tap(find.text('Clear search'));
          await tester.pumpAndSettle();
          expect(find.text('Telebirr Wallet'), findsOneWidget);

          // Explicit clear button clears selected value without firing onSelected.
          await tester.tap(find.text('Clear selection'));
          await tester.pumpAndSettle();
          expect(clearedCount, 1);
          expect(selected, isNull);
          expect(find.byIcon(DaywellIcons.check), findsNothing);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'showDaywellOptionPicker selects option vs returns null on cancel, barrier dismiss, and explicit clear',
      (WidgetTester tester) async {
        late BuildContext hostCtx;
        var clearedCount = 0;

        await tester.pumpWidget(
          _wrapPickersHost(
            Builder(
              builder: (context) {
                hostCtx = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        const options = <DaywellOptionItem<String>>[
          DaywellOptionItem<String>(value: 'food', title: 'Food & Coffee'),
          DaywellOptionItem<String>(value: 'rent', title: 'Rent & Housing'),
        ];

        // 1. Selecting an option returns the selected value.
        final selectFuture = showDaywellOptionPicker<String>(
          context: hostCtx,
          title: 'Category',
          options: options,
          selectedValue: 'food',
        );
        await tester.pumpAndSettle();
        final sheetCtx = tester.element(find.text('Category'));
        expect(DaywellFinanceTheme.isActive(sheetCtx), isTrue);
        await tester.tap(find.text('Rent & Housing'));
        await tester.pumpAndSettle();
        expect(await selectFuture, equals('rent'));

        // 2. Cancel button dismisses with null and does NOT invoke onCleared.
        final cancelFuture = showDaywellOptionPicker<String>(
          context: hostCtx,
          title: 'Category',
          options: options,
          selectedValue: 'food',
          allowClear: true,
          onCleared: () => clearedCount++,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(await cancelFuture, isNull);
        expect(clearedCount, 0);

        // 3. Barrier tap dismisses with null and does NOT invoke onCleared.
        final barrierFuture = showDaywellOptionPicker<String>(
          context: hostCtx,
          title: 'Category',
          options: options,
          selectedValue: 'food',
          allowClear: true,
          onCleared: () => clearedCount++,
        );
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(10.0, 10.0));
        await tester.pumpAndSettle();
        expect(await barrierFuture, isNull);
        expect(clearedCount, 0);

        // 4. Explicit Clear action invokes onCleared and returns null.
        final clearFuture = showDaywellOptionPicker<String>(
          context: hostCtx,
          title: 'Category',
          options: options,
          selectedValue: 'food',
          allowClear: true,
          onCleared: () => clearedCount++,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Clear selection'));
        await tester.pumpAndSettle();
        expect(await clearFuture, isNull);
        expect(clearedCount, 1);
      },
    );
  });

  group('Stage 3.5 — Theme Isolation, Dark Mode & 320dp + 2.0x Accessibility',
      () {
    testWidgets(
      'Renders cleanly across Light/Dark themes at 320dp width, 2.0x text scale, and unbounded rows',
      (WidgetTester tester) async {
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapPickersHost(
              themeMode: mode,
              textScale: 2.0,
              surfaceSize: const Size(320.0, 640.0),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DaywellDatePickerField.finance(
                    label: 'Transaction Occurrence Date',
                    value: CalendarDate(year: 2026, month: 9, day: 11),
                    allowClear: true,
                    onChanged: (_) {},
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  DaywellTimePickerField.finance(
                    label: 'Daily Finance Reminder Time',
                    value: DayTimeOfDay(hour: 20, minute: 0),
                    showEthiopiaTimeZone: true,
                    allowClear: true,
                    onChanged: (_) {},
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  DaywellCalendarMonthSelector.finance(
                    system: CalendarSystem.ethiopian,
                    year: 2019,
                    month: 13,
                    showYearControls: true,
                    onChanged: (_, __) {},
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  DaywellOptionPicker<String>.finance(
                    title: 'Account Filter',
                    options: const [
                      DaywellOptionItem<String>(
                        value: 'all',
                        title: 'All Active ETB Accounts',
                        subtitle: 'Combined wallet and bank ledger balances',
                        trailingText: '15,700 ETB',
                      ),
                    ],
                    selectedValue: 'all',
                    enableSearch: true,
                    allowClear: true,
                    onCleared: () {},
                    onSelected: (_) {},
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        // Unbounded horizontal row safety check.
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceThemeScope(
              child: Scaffold(
                body: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      DaywellDatePickerField.finance(
                        label: 'Date',
                        value: CalendarDate(year: 2026, month: 9, day: 11),
                        onChanged: (_) {},
                      ),
                      const SizedBox(width: SharedDesignTokens.spacingSm),
                      DaywellTimePickerField.finance(
                        label: 'Time',
                        value: DayTimeOfDay(hour: 8, minute: 30),
                        onChanged: (_) {},
                      ),
                      const SizedBox(width: SharedDesignTokens.spacingSm),
                      DaywellCalendarMonthSelector.finance(
                        year: 2019,
                        month: 1,
                        onChanged: (_, __) {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Non-Finance global DaywellTheme retains standard DatePicker & OptionPicker without FinanceThemeMarker',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _wrapPickersHost(
            wrapInFinanceScope: false,
            Column(
              children: [
                DaywellDatePickerField(
                  label: 'Task Due',
                  value: CalendarDate(year: 2026, month: 5, day: 10),
                  onChanged: (_) {},
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellOptionPicker<String>(
                  title: 'Priority',
                  options: const [
                    DaywellOptionItem<String>(value: 'high', title: 'High'),
                  ],
                  selectedValue: 'high',
                  onSelected: (_) {},
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ctx = tester.element(find.byType(DaywellOptionPicker<String>));
        expect(DaywellFinanceTheme.isActive(ctx), isFalse);
      },
    );
  });
}
