import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

Widget _wrapSelectionHost(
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
  group('Stage 3.4 — Finance Switches, Checkboxes & Radios', () {
    testWidgets(
      'DaywellSwitchTile.finance toggles, honors disabled state, and semantics',
      (WidgetTester tester) async {
        var enabledValue = false;
        var disabledTapped = 0;

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapSelectionHost(
              StatefulBuilder(
                builder: (context, setState) {
                  return DaywellGroupedSection(
                    children: [
                      DaywellSwitchTile.finance(
                        key: const ValueKey<String>('fin_switch_active'),
                        title: 'Daily background scan',
                        subtitle: 'Runs once daily on-device',
                        leadingIcon: DaywellIcons.sms,
                        value: enabledValue,
                        semanticHint: 'Toggles automatic daily SMS scanning',
                        onChanged: (next) {
                          setState(() => enabledValue = next);
                        },
                      ),
                      DaywellSwitchTile.finance(
                        key: const ValueKey<String>('fin_switch_disabled'),
                        title: 'Locked toggle',
                        value: true,
                        enabled: false,
                        onChanged: (_) => disabledTapped++,
                      ),
                    ],
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          final activeFinder = find.byKey(
            const ValueKey<String>('fin_switch_active'),
          );
          expect(find.byType(SwitchListTile), findsNothing);
          expect(find.byIcon(DaywellIcons.sms), findsOneWidget);
          expect(
            tester.getSize(activeFinder).height,
            greaterThanOrEqualTo(48.0),
          );

          final initialSemantics =
              tester.getSemantics(activeFinder).getSemanticsData();
          expect(
            initialSemantics.hasFlag(SemanticsFlag.hasToggledState),
            isTrue,
          );
          expect(initialSemantics.hasFlag(SemanticsFlag.isToggled), isFalse);
          expect(initialSemantics.hasFlag(SemanticsFlag.isEnabled), isTrue);

          await tester.tap(find.text('Daily background scan'));
          await tester.pumpAndSettle();
          expect(enabledValue, isTrue);

          final toggledSemantics =
              tester.getSemantics(activeFinder).getSemanticsData();
          expect(toggledSemantics.hasFlag(SemanticsFlag.isToggled), isTrue);

          await tester.tap(find.text('Locked toggle'));
          await tester.pumpAndSettle();
          expect(disabledTapped, 0);

          final disabledSemantics = tester
              .getSemantics(
                find.byKey(const ValueKey<String>('fin_switch_disabled')),
              )
              .getSemanticsData();
          expect(disabledSemantics.hasFlag(SemanticsFlag.isEnabled), isFalse);
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'DaywellCheckboxTile.finance supports checked, tristate, and semantics',
      (WidgetTester tester) async {
        bool? singleChecked = false;
        bool? triValue = false;
        var disabledTapped = 0;

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapSelectionHost(
              StatefulBuilder(
                builder: (context, setState) {
                  return DaywellGroupedSection(
                    children: [
                      DaywellCheckboxTile.finance(
                        key: const ValueKey<String>('fin_cb_single'),
                        title: 'Fee included in SMS amount',
                        subtitle: 'Always recorded as personal expense',
                        value: singleChecked,
                        onChanged: (next) =>
                            setState(() => singleChecked = next),
                      ),
                      DaywellCheckboxTile.finance(
                        key: const ValueKey<String>('fin_cb_tristate'),
                        title: 'Include pending accounts',
                        tristate: true,
                        value: triValue,
                        controlAffinity: ListTileControlAffinity.trailing,
                        onChanged: (next) => setState(() => triValue = next),
                      ),
                      DaywellCheckboxTile.finance(
                        key: const ValueKey<String>('fin_cb_disabled'),
                        title: 'Disabled checkbox',
                        value: true,
                        enabled: false,
                        onChanged: (_) => disabledTapped++,
                      ),
                    ],
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(CheckboxListTile), findsNothing);
          final singleFinder = find.byKey(
            const ValueKey<String>('fin_cb_single'),
          );
          expect(
            tester.getSize(singleFinder).height,
            greaterThanOrEqualTo(48.0),
          );

          await tester.tap(find.text('Fee included in SMS amount'));
          await tester.pumpAndSettle();
          expect(singleChecked, isTrue);

          final checkedSemantics =
              tester.getSemantics(singleFinder).getSemanticsData();
          expect(
            checkedSemantics.hasFlag(SemanticsFlag.hasCheckedState),
            isTrue,
          );
          expect(checkedSemantics.hasFlag(SemanticsFlag.isChecked), isTrue);

          final triFinder = find.byKey(
            const ValueKey<String>('fin_cb_tristate'),
          );
          await tester.tap(find.text('Include pending accounts'));
          await tester.pumpAndSettle();
          expect(triValue, isTrue);

          await tester.tap(find.text('Include pending accounts'));
          await tester.pumpAndSettle();
          expect(triValue, isNull);
          expect(
            tester
                .getSemantics(triFinder)
                .getSemanticsData()
                .hasFlag(SemanticsFlag.isCheckStateMixed),
            isTrue,
          );

          await tester.tap(find.text('Include pending accounts'));
          await tester.pumpAndSettle();
          expect(triValue, isFalse);

          await tester.tap(find.text('Disabled checkbox'));
          await tester.pumpAndSettle();
          expect(disabledTapped, 0);
          expect(
            tester
                .getSemantics(
                  find.byKey(const ValueKey<String>('fin_cb_disabled')),
                )
                .getSemanticsData()
                .hasFlag(SemanticsFlag.isEnabled),
            isFalse,
          );
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'DaywellRadioTile.finance respects parent groupValue and semantics',
      (WidgetTester tester) async {
        String selectedFeeMode = 'user';
        var disabledRadioTapped = 0;

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapSelectionHost(
              StatefulBuilder(
                builder: (context, setState) {
                  return DaywellGroupedSection(
                    children: [
                      DaywellRadioTile<String>.finance(
                        key: const ValueKey<String>('fin_radio_user'),
                        title: 'Record as personal expense',
                        value: 'user',
                        groupValue: selectedFeeMode,
                        onChanged: (next) {
                          if (next != null) {
                            setState(() => selectedFeeMode = next);
                          }
                        },
                      ),
                      DaywellRadioTile<String>.finance(
                        key: const ValueKey<String>('fin_radio_split'),
                        title: 'Split fee into separate line',
                        value: 'split',
                        groupValue: selectedFeeMode,
                        onChanged: (next) {
                          if (next != null) {
                            setState(() => selectedFeeMode = next);
                          }
                        },
                      ),
                      DaywellRadioTile<String>.finance(
                        key: const ValueKey<String>('fin_radio_disabled'),
                        title: 'Unavailable policy',
                        value: 'locked',
                        groupValue: selectedFeeMode,
                        enabled: false,
                        onChanged: (_) => disabledRadioTapped++,
                      ),
                    ],
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(RadioListTile<String>), findsNothing);
          final userFinder = find.byKey(
            const ValueKey<String>('fin_radio_user'),
          );
          final splitFinder = find.byKey(
            const ValueKey<String>('fin_radio_split'),
          );
          expect(
            tester.getSize(userFinder).height,
            greaterThanOrEqualTo(48.0),
          );

          final userInitialSem =
              tester.getSemantics(userFinder).getSemanticsData();
          expect(
            userInitialSem.hasFlag(SemanticsFlag.isInMutuallyExclusiveGroup),
            isTrue,
          );
          expect(userInitialSem.hasFlag(SemanticsFlag.isChecked), isTrue);
          expect(
            tester
                .getSemantics(splitFinder)
                .getSemanticsData()
                .hasFlag(SemanticsFlag.isChecked),
            isFalse,
          );

          await tester.tap(find.text('Split fee into separate line'));
          await tester.pumpAndSettle();
          expect(selectedFeeMode, 'split');
          expect(
            tester
                .getSemantics(userFinder)
                .getSemanticsData()
                .hasFlag(SemanticsFlag.isChecked),
            isFalse,
          );
          expect(
            tester
                .getSemantics(splitFinder)
                .getSemanticsData()
                .hasFlag(SemanticsFlag.isChecked),
            isTrue,
          );

          await tester.tap(find.text('Unavailable policy'));
          await tester.pumpAndSettle();
          expect(disabledRadioTapped, 0);
          expect(selectedFeeMode, 'split');
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });

  group('Stage 3.4 — DaywellSegmentedControl', () {
    testWidgets(
      'Renders all options, selection callback, disabled items, and semantics',
      (WidgetTester tester) async {
        String selected = 'all';
        var disabledOptionTapped = 0;
        var disabledGroupTapped = 0;

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapSelectionHost(
              StatefulBuilder(
                builder: (context, setState) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DaywellSegmentedControl<String>.finance(
                        key: const ValueKey<String>('seg_main'),
                        semanticLabel: 'Transaction type filter',
                        selectedValue: selected,
                        options: const [
                          DaywellSegmentOption<String>(
                            key: ValueKey<String>('seg_opt_all'),
                            value: 'all',
                            label: 'All',
                            icon: DaywellIcons.filter,
                          ),
                          DaywellSegmentOption<String>(
                            key: ValueKey<String>('seg_opt_exp'),
                            value: 'expense',
                            label: 'Expense',
                            icon: DaywellIcons.expenseArrow,
                          ),
                          DaywellSegmentOption<String>(
                            key: ValueKey<String>('seg_opt_inc'),
                            value: 'income',
                            label: 'Income',
                            enabled: false,
                          ),
                        ],
                        onChanged: (next) {
                          if (next == 'income') {
                            disabledOptionTapped++;
                          }
                          setState(() => selected = next);
                        },
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingMd),
                      DaywellSegmentedControl<String>.finance(
                        key: const ValueKey<String>('seg_disabled'),
                        selectedValue: 'etb',
                        enabled: false,
                        options: const [
                          DaywellSegmentOption<String>(
                            value: 'etb',
                            label: 'ETB',
                          ),
                          DaywellSegmentOption<String>(
                            value: 'other',
                            label: 'Archive',
                          ),
                        ],
                        onChanged: (_) => disabledGroupTapped++,
                      ),
                    ],
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('All'), findsOneWidget);
          expect(find.text('Expense'), findsOneWidget);
          expect(find.text('Income'), findsOneWidget);

          final allOpt = find.byKey(const ValueKey<String>('seg_opt_all'));
          final expOpt = find.byKey(const ValueKey<String>('seg_opt_exp'));
          expect(tester.getSize(allOpt).height, greaterThanOrEqualTo(48.0));

          final allSemantics = tester
              .getSemantics(find.bySemanticsLabel(RegExp('^All\$')))
              .getSemanticsData();
          expect(allSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);
          expect(allSemantics.hasFlag(SemanticsFlag.isEnabled), isTrue);

          final disabledSemantics = tester
              .getSemantics(find.bySemanticsLabel(RegExp('^Income\$')))
              .getSemanticsData();
          expect(disabledSemantics.hasFlag(SemanticsFlag.isEnabled), isFalse);

          await tester.tap(expOpt);
          await tester.pumpAndSettle();
          expect(selected, 'expense');
          expect(
            tester
                .getSemantics(find.bySemanticsLabel(RegExp('^Expense\$')))
                .getSemanticsData()
                .hasFlag(SemanticsFlag.isSelected),
            isTrue,
          );

          await tester.tap(find.text('Income'));
          await tester.pumpAndSettle();
          expect(disabledOptionTapped, 0);
          expect(selected, 'expense');

          await tester.tap(find.text('Archive'));
          await tester.pumpAndSettle();
          expect(disabledGroupTapped, 0);
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'Adapts to narrow width and 2.0x text scaling without clipping',
      (WidgetTester tester) async {
        String selected = 'monthly';

        await tester.pumpWidget(
          _wrapSelectionHost(
            surfaceSize: const Size(250, 520),
            textScale: 2.0,
            StatefulBuilder(
              builder: (context, setState) {
                return DaywellSegmentedControl<String>.finance(
                  key: const ValueKey<String>('seg_responsive'),
                  selectedValue: selected,
                  options: const [
                    DaywellSegmentOption<String>(
                      value: 'weekly',
                      label: 'Weekly Cycle',
                    ),
                    DaywellSegmentOption<String>(
                      value: 'monthly',
                      label: 'Monthly Budget',
                    ),
                    DaywellSegmentOption<String>(
                      value: 'yearly',
                      label: 'Annual Summary',
                    ),
                  ],
                  onChanged: (next) => setState(() => selected = next),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('seg_responsive')),
            matching: find.byType(Column),
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Annual Summary'));
        await tester.pumpAndSettle();
        expect(selected, 'yearly');
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Stage 3.4 — DaywellStepper', () {
    testWidgets(
      'Increments, decrements, enforces min/max bounds, and custom step',
      (WidgetTester tester) async {
        int current = 4;

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapSelectionHost(
              StatefulBuilder(
                builder: (context, setState) {
                  return DaywellStepper.finance(
                    key: const ValueKey<String>('stepper_cycles'),
                    label: 'Repeat interval',
                    supportingText: 'Cycles between postings',
                    value: current,
                    min: 1,
                    max: 10,
                    step: 3,
                    valueFormatter: (v) => '$v cycles',
                    semanticHint: 'Adjust interval between 1 and 10 cycles',
                    onChanged: (next) => setState(() => current = next),
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          final decFinder = find.byTooltip('Decrease');
          final incFinder = find.byTooltip('Increase');
          expect(
            tester.getSize(decFinder).width,
            greaterThanOrEqualTo(48.0),
          );
          expect(
            tester.getSize(decFinder).height,
            greaterThanOrEqualTo(48.0),
          );
          expect(
            tester.getSize(incFinder).width,
            greaterThanOrEqualTo(48.0),
          );
          expect(find.text('4 cycles'), findsOneWidget);

          final readoutSem = tester
              .getSemantics(
                find.bySemanticsLabel(RegExp('^Repeat interval\$')),
              )
              .getSemanticsData();
          expect(readoutSem.value, '4 cycles');

          // Decrement by step 3 -> 1 (min reached, decrement disabled).
          await tester.tap(decFinder);
          await tester.pumpAndSettle();
          expect(current, 1);
          expect(find.text('1 cycles'), findsOneWidget);
          expect(
            tester
                .getSemantics(find.bySemanticsLabel(RegExp('^Decrease')))
                .getSemanticsData()
                .hasFlag(SemanticsFlag.isEnabled),
            isFalse,
          );

          await tester.tap(decFinder);
          await tester.pumpAndSettle();
          expect(current, 1);

          // Increment repeatedly with clamping at max 10 (1 -> 4 -> 7 -> 10).
          await tester.tap(incFinder);
          await tester.pumpAndSettle();
          expect(current, 4);
          await tester.tap(incFinder);
          await tester.pumpAndSettle();
          expect(current, 7);
          await tester.tap(incFinder);
          await tester.pumpAndSettle();
          expect(current, 10);

          expect(
            tester
                .getSemantics(find.bySemanticsLabel(RegExp('^Increase')))
                .getSemanticsData()
                .hasFlag(SemanticsFlag.isEnabled),
            isFalse,
          );
          await tester.tap(incFinder);
          await tester.pumpAndSettle();
          expect(current, 10);
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'Safely handles invalid bounds, non-positive steps, and disabled state',
      (WidgetTester tester) async {
        var callbackCount = 0;

        await tester.pumpWidget(
          _wrapSelectionHost(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DaywellStepper.finance(
                  key: const ValueKey<String>('stepper_bad_bounds'),
                  label: 'Invalid bounds',
                  value: 5,
                  min: 10,
                  max: 2,
                  onChanged: (_) => callbackCount++,
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellStepper.finance(
                  key: const ValueKey<String>('stepper_bad_step'),
                  label: 'Invalid step',
                  value: 5,
                  min: 0,
                  max: 10,
                  step: 0,
                  onChanged: (_) => callbackCount++,
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellStepper.finance(
                  key: const ValueKey<String>('stepper_disabled'),
                  label: 'Disabled stepper',
                  value: 5,
                  min: 0,
                  max: 10,
                  enabled: false,
                  onChanged: (_) => callbackCount++,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        for (final keyName in [
          'stepper_bad_bounds',
          'stepper_bad_step',
          'stepper_disabled',
        ]) {
          final scope = find.byKey(ValueKey<String>(keyName));
          await tester.tap(
            find.descendant(of: scope, matching: find.byTooltip('Decrease')),
          );
          await tester.tap(
            find.descendant(of: scope, matching: find.byTooltip('Increase')),
          );
        }
        await tester.pumpAndSettle();

        expect(callbackCount, 0);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Stage 3.4 — Light/dark 2.0x scale & non-Finance isolation', () {
    testWidgets(
      'Renders all Stage 3.4 controls across light/dark at 320dp & 2.0x scale',
      (WidgetTester tester) async {
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapSelectionHost(
              themeMode: mode,
              surfaceSize: const Size(320, 760),
              textScale: 2.0,
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DaywellSegmentedControl<String>.finance(
                    selectedValue: 'a',
                    options: const [
                      DaywellSegmentOption<String>(
                        value: 'a',
                        label: 'Personal',
                      ),
                      DaywellSegmentOption<String>(
                        value: 'b',
                        label: 'Shared Split',
                      ),
                    ],
                    onChanged: (_) {},
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingMd),
                  DaywellGroupedSection(
                    children: [
                      DaywellSwitchTile.finance(
                        title: 'Auto-post recurring rule',
                        subtitle: 'Writes directly to ledger',
                        value: true,
                        onChanged: (_) {},
                      ),
                      DaywellCheckboxTile.finance(
                        title: 'Include fee in total',
                        value: false,
                        onChanged: (_) {},
                      ),
                      DaywellRadioTile<String>.finance(
                        title: 'Ethiopian calendar',
                        value: 'et',
                        groupValue: 'et',
                        onChanged: (_) {},
                      ),
                      Padding(
                        padding: const EdgeInsets.all(
                          SharedDesignTokens.spacingMd,
                        ),
                        child: DaywellStepper.finance(
                          label: 'Installments',
                          value: 3,
                          min: 1,
                          max: 12,
                          onChanged: (_) {},
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'Preserves legacy non-Finance Switch/Checkbox/RadioListTile defaults',
      (WidgetTester tester) async {
        var sw = false;
        var cb = false;
        var rad = 'a';

        await tester.pumpWidget(
          _wrapSelectionHost(
            wrapInFinanceScope: false,
            StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  children: [
                    DaywellSwitchTile(
                      key: const ValueKey<String>('std_sw'),
                      title: 'Standard Switch',
                      value: sw,
                      onChanged: (v) => setState(() => sw = v),
                    ),
                    DaywellCheckboxTile(
                      key: const ValueKey<String>('std_cb'),
                      title: 'Standard Checkbox',
                      value: cb,
                      onChanged: (v) => setState(() => cb = v ?? false),
                    ),
                    DaywellRadioTile<String>(
                      key: const ValueKey<String>('std_rad'),
                      title: 'Standard Radio',
                      value: 'a',
                      groupValue: rad,
                      onChanged: (v) {
                        if (v != null) setState(() => rad = v);
                      },
                    ),
                  ],
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          DaywellFinanceTheme.isActive(
            tester.element(find.byKey(const ValueKey<String>('std_sw'))),
          ),
          isFalse,
        );
        expect(find.byType(SwitchListTile), findsOneWidget);
        expect(find.byType(CheckboxListTile), findsOneWidget);
        expect(find.byType(RadioListTile<String>), findsOneWidget);

        await tester.tap(find.text('Standard Switch'));
        await tester.tap(find.text('Standard Checkbox'));
        await tester.pumpAndSettle();
        expect(sw, isTrue);
        expect(cb, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
