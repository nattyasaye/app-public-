import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

Widget _wrapFinanceInputHost(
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
  group('Stage 3.3 — DaywellTextField.finance', () {
    testWidgets(
      'Renders borderless inside grouped section and filled standalone styles',
      (WidgetTester tester) async {
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          final isDark = mode == ThemeMode.dark;
          final financeTheme =
              isDark ? DaywellFinanceTheme.dark() : DaywellFinanceTheme.light();
          final semantic = financeTheme.extension<DaywellSemanticColors>()!;
          final metrics = financeTheme.extension<DaywellLayoutMetrics>()!;

          await tester.pumpWidget(
            _wrapFinanceInputHost(
              themeMode: mode,
              const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DaywellGroupedSection(
                    title: 'Entry Details',
                    children: [
                      DaywellTextField.finance(
                        key: ValueKey<String>('tf_borderless'),
                        label: 'Merchant',
                        hintText: 'e.g. Kaldi Coffee',
                        style: DaywellFinanceTextFieldStyle.borderless,
                      ),
                    ],
                  ),
                  SizedBox(height: SharedDesignTokens.spacingMd),
                  DaywellTextField.finance(
                    key: ValueKey<String>('tf_filled'),
                    label: 'Amount',
                    hintText: '0.00',
                    style: DaywellFinanceTextFieldStyle.filled,
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();

          final borderlessFinder = find.byKey(
            const ValueKey<String>('tf_borderless'),
          );
          final filledFinder = find.byKey(
            const ValueKey<String>('tf_filled'),
          );
          expect(
            tester.getSize(borderlessFinder).height,
            greaterThanOrEqualTo(48),
          );
          expect(
            tester.getSize(filledFinder).height,
            greaterThanOrEqualTo(48),
          );

          final borderlessDecorator = tester.widget<InputDecorator>(
            find.descendant(
              of: borderlessFinder,
              matching: find.byType(InputDecorator),
            ),
          );
          expect(borderlessDecorator.decoration.filled, isFalse);
          expect(borderlessDecorator.decoration.border, InputBorder.none);
          expect(
            borderlessDecorator.decoration.enabledBorder,
            InputBorder.none,
          );
          expect(
            borderlessDecorator.decoration.focusedBorder,
            InputBorder.none,
          );

          final filledDecorator = tester.widget<InputDecorator>(
            find.descendant(
              of: filledFinder,
              matching: find.byType(InputDecorator),
            ),
          );
          expect(filledDecorator.decoration.filled, isTrue);
          expect(filledDecorator.decoration.fillColor, semantic.fillTertiary);
          final enabledBorder =
              filledDecorator.decoration.enabledBorder! as OutlineInputBorder;
          expect(
            enabledBorder.borderRadius,
            BorderRadius.circular(metrics.cardRadius),
          );
          expect(enabledBorder.borderSide.color, semantic.separator);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'Preserves controller, formatters, maxLength, obscureText, and submit',
      (WidgetTester tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        final changed = <String>[];
        String? submitted;

        await tester.pumpWidget(
          _wrapFinanceInputHost(
            Column(
              children: [
                DaywellTextField.finance(
                  key: const ValueKey<String>('tf_digits'),
                  controller: controller,
                  label: 'Reference Code',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 5,
                  textInputAction: TextInputAction.done,
                  onChanged: changed.add,
                  onFieldSubmitted: (value) => submitted = value,
                ),
                const SizedBox(height: SharedDesignTokens.spacingMd),
                const DaywellTextField.finance(
                  key: ValueKey<String>('tf_secret'),
                  label: 'PIN',
                  obscureText: true,
                  initialValue: '1234',
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final digitsField = find.descendant(
          of: find.byKey(const ValueKey<String>('tf_digits')),
          matching: find.byType(TextField),
        );
        await tester.enterText(digitsField, '12ab3456');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();

        expect(controller.text, '12345');
        expect(changed, contains('12345'));
        expect(submitted, '12345');

        final secretField = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('tf_secret')),
            matching: find.byType(TextField),
          ),
        );
        expect(secretField.obscureText, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Supports Form validator, onSaved, errorText, prefix, and suffix widgets',
      (WidgetTester tester) async {
        final formKey = GlobalKey<FormState>();
        String? savedAmount;

        await tester.pumpWidget(
          _wrapFinanceInputHost(
            Form(
              key: formKey,
              child: Column(
                children: [
                  DaywellTextField.finance(
                    key: const ValueKey<String>('tf_form'),
                    label: 'Amount',
                    isRequired: true,
                    prefix: const Text('ETB '),
                    suffix: const Text('.00'),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Amount is required';
                      }
                      return null;
                    },
                    onSaved: (value) => savedAmount = value,
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingMd),
                  const DaywellTextField.finance(
                    key: ValueKey<String>('tf_manual_error'),
                    label: 'Account',
                    errorText: 'Select an active ETB account',
                    style: DaywellFinanceTextFieldStyle.filled,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(formKey.currentState!.validate(), isFalse);
        await tester.pump();
        expect(find.text('Amount is required'), findsOneWidget);
        expect(find.text('Amount *'), findsOneWidget);
        expect(find.text('ETB '), findsOneWidget);
        expect(find.text('.00'), findsOneWidget);

        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey<String>('tf_form')),
            matching: find.byType(TextField),
          ),
          '450',
        );
        await tester.pump();
        expect(formKey.currentState!.validate(), isTrue);
        formKey.currentState!.save();
        expect(savedAmount, '450');

        final errorDecorator = tester.widget<InputDecorator>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('tf_manual_error')),
            matching: find.byType(InputDecorator),
          ),
        );
        expect(
          errorDecorator.decoration.errorText,
          'Select an active ETB account',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Handles focus tint, readOnly focusability, disabled, and semantics',
      (WidgetTester tester) async {
        final financeTheme = DaywellFinanceTheme.light();
        final semantic = financeTheme.extension<DaywellSemanticColors>()!;
        final borderlessFocus = FocusNode();
        final readOnlyFocus = FocusNode();
        final disabledFocus = FocusNode();
        addTearDown(() {
          borderlessFocus.dispose();
          readOnlyFocus.dispose();
          disabledFocus.dispose();
        });

        final semanticsHandle = tester.ensureSemantics();
        await tester.pumpWidget(
          _wrapFinanceInputHost(
            Column(
              children: [
                DaywellTextField.finance(
                  key: const ValueKey<String>('tf_focus'),
                  label: 'Payee',
                  focusNode: borderlessFocus,
                  style: DaywellFinanceTextFieldStyle.borderless,
                  semanticLabel: 'Payee name input',
                  semanticHint: 'Enter merchant or person name',
                ),
                const SizedBox(height: SharedDesignTokens.spacingMd),
                DaywellTextField.finance(
                  key: const ValueKey<String>('tf_readonly'),
                  label: 'Currency',
                  initialValue: 'ETB',
                  readOnly: true,
                  focusNode: readOnlyFocus,
                  style: DaywellFinanceTextFieldStyle.filled,
                ),
                const SizedBox(height: SharedDesignTokens.spacingMd),
                DaywellTextField.finance(
                  key: const ValueKey<String>('tf_disabled'),
                  label: 'Locked Reference',
                  initialValue: 'FT-100',
                  enabled: false,
                  focusNode: disabledFocus,
                  style: DaywellFinanceTextFieldStyle.filled,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        borderlessFocus.requestFocus();
        await tester.pump();
        await tester.pump();
        final payeeLabel = tester.widget<Text>(find.text('Payee'));
        expect(payeeLabel.style?.color, semantic.tint);

        readOnlyFocus.requestFocus();
        await tester.pump();
        await tester.pump();
        expect(readOnlyFocus.hasFocus, isTrue);
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey<String>('tf_readonly')),
            matching: find.byType(TextField),
          ),
          'USD',
        );
        await tester.pump();
        expect(find.text('ETB'), findsOneWidget);
        expect(find.text('USD'), findsNothing);

        final readOnlyDecorator = tester.widget<InputDecorator>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('tf_readonly')),
            matching: find.byType(InputDecorator),
          ),
        );
        final readOnlyFocusedBorder =
            readOnlyDecorator.decoration.focusedBorder! as OutlineInputBorder;
        expect(readOnlyFocusedBorder.borderSide.color, semantic.separator);

        expect(disabledFocus.canRequestFocus, isFalse);
        final disabledField = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('tf_disabled')),
            matching: find.byType(TextField),
          ),
        );
        expect(disabledField.enabled, isFalse);

        final semanticsNode = tester.getSemantics(
          find.bySemanticsLabel(RegExp('Payee name input')),
        );
        expect(semanticsNode.label, contains('Payee name input'));
        expect(
          semanticsNode.hint,
          contains('Enter merchant or person name'),
        );
        semanticsHandle.dispose();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Stage 3.3 — DaywellSearchField.finance', () {
    testWidgets(
      'Renders Finance search styling, clear button, and Cancel isolation',
      (WidgetTester tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        final changes = <String>[];
        var clearedCount = 0;
        var cancelledCount = 0;
        String? submittedQuery;

        await tester.pumpWidget(
          _wrapFinanceInputHost(
            Builder(
              builder: (context) => DaywellSearchField.finance(
                key: const ValueKey<String>('finance_search'),
                controller: controller,
                hintText: 'Search transactions...',
                semanticLabel: 'Search finance transactions',
                semanticHint: 'Filter by title, merchant, or note',
                showCancelButton: true,
                onChanged: changes.add,
                onSubmitted: (value) => submittedQuery = value,
                onCleared: () => clearedCount++,
                onCancelled: () => cancelledCount++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(DaywellIcons.search), findsOneWidget);
        expect(find.byIcon(DaywellIcons.clear), findsNothing);

        final searchFinder =
            find.byKey(const ValueKey<String>('finance_search'));
        expect(
          tester.getSize(searchFinder).height,
          greaterThanOrEqualTo(48.0),
        );

        final textFieldFinder = find.descendant(
          of: searchFinder,
          matching: find.byType(TextField),
        );

        await tester.enterText(textFieldFinder, 'Groceries');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pump();
        expect(controller.text, 'Groceries');
        expect(changes, ['Groceries']);
        expect(submittedQuery, 'Groceries');
        expect(find.byIcon(DaywellIcons.clear), findsOneWidget);

        final cancelFinder = find.widgetWithText(DaywellButton, 'Cancel');
        expect(cancelFinder, findsOneWidget);
        expect(tester.getSize(cancelFinder).height, greaterThanOrEqualTo(48.0));

        // Cancel strictly invokes onCancelled without mutating text/callbacks.
        await tester.tap(cancelFinder);
        await tester.pump();
        expect(cancelledCount, 1);
        expect(controller.text, 'Groceries');
        expect(changes, ['Groceries']);
        expect(clearedCount, 0);

        // Clear icon clears controller and fires onChanged('') and
        // onCleared once.
        final clearFinder = find.byTooltip('Clear search');
        expect(tester.getSize(clearFinder).height, greaterThanOrEqualTo(48.0));
        await tester.tap(clearFinder);
        await tester.pump();
        expect(controller.text, isEmpty);
        expect(changes, ['Groceries', '']);
        expect(clearedCount, 1);
        expect(find.byIcon(DaywellIcons.clear), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Respects Navigator route preservation on Cancel and disabled state',
      (WidgetTester tester) async {
        final controller = TextEditingController(text: 'Rent');
        addTearDown(controller.dispose);
        var cancelledCount = 0;
        var rootRouteStillPresent = true;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceThemeScope(
              child: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: DaywellButton.finance(
                      label: 'Open Search Page',
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FinanceThemeScope(
                              child: Scaffold(
                                body: SafeArea(
                                  child: Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: DaywellSearchField.finance(
                                      controller: controller,
                                      showCancelButton: true,
                                      onCancelled: () {
                                        cancelledCount++;
                                        rootRouteStillPresent = true;
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Search Page'));
        await tester.pumpAndSettle();
        expect(find.text('Cancel'), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(cancelledCount, 1);
        expect(rootRouteStillPresent, isTrue);
        expect(find.text('Cancel'), findsOneWidget);
        expect(controller.text, 'Rent');

        // Verify disabled search suppresses clear button and Cancel callback.
        // Unmount the pushed-route MaterialApp first so the Navigator stack
        // does not preserve the earlier enabled DaywellSearchField route.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          _wrapFinanceInputHost(
            DaywellSearchField.finance(
              controller: controller,
              enabled: false,
              showCancelButton: true,
              onCancelled: () => cancelledCount++,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(DaywellIcons.clear), findsNothing);
        await tester.tap(find.text('Cancel'));
        await tester.pump();
        expect(cancelledCount, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Swaps controllers safely without disposing external controller',
      (WidgetTester tester) async {
        final first = TextEditingController(text: 'First');
        final second = TextEditingController(text: 'Second');
        addTearDown(() {
          first.dispose();
          second.dispose();
        });

        await tester.pumpWidget(
          _wrapFinanceInputHost(DaywellSearchField.finance(controller: first)),
        );
        await tester.pumpAndSettle();
        expect(find.text('First'), findsOneWidget);

        await tester.pumpWidget(
          _wrapFinanceInputHost(DaywellSearchField.finance(controller: second)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Second'), findsOneWidget);
        expect(() => first.text = 'Still usable', returnsNormally);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Stage 3.3 — DaywellDropdownField.finance', () {
    testWidgets(
      'Supports onTap picker mode: select, cancel preservation, and clear',
      (WidgetTester tester) async {
        String? selectedAccount;
        var openCount = 0;
        var clearedCount = 0;

        await tester.pumpWidget(
          _wrapFinanceInputHost(
            StatefulBuilder(
              builder: (context, setState) {
                return DaywellDropdownField<String>.finance(
                  key: const ValueKey<String>('dd_picker'),
                  label: 'Account',
                  isRequired: true,
                  hintText: 'Choose account',
                  value: selectedAccount,
                  selectedLabel: selectedAccount,
                  leadingIcon: DaywellIcons.wallet,
                  allowClear: true,
                  helperText: 'Optional account helper',
                  style: DaywellFinanceDropdownStyle.filled,
                  semanticLabel: 'Account selector',
                  semanticHint: 'Opens account list',
                  onCleared: () {
                    setState(() {
                      clearedCount++;
                      selectedAccount = null;
                    });
                  },
                  onTap: () async {
                    openCount++;
                    final picked = await showDialog<String>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: const Text('Pick Account'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(dialogContext).pop(),
                            child: const Text('Dismiss'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(dialogContext).pop(
                              'CBE Checking',
                            ),
                            child: const Text('CBE Checking'),
                          ),
                        ],
                      ),
                    );
                    if (picked != null) {
                      setState(() => selectedAccount = picked);
                    }
                  },
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ddFinder = find.byKey(const ValueKey<String>('dd_picker'));
        expect(tester.getSize(ddFinder).height, greaterThanOrEqualTo(48.0));
        expect(find.text('Account *'), findsOneWidget);
        expect(find.text('Choose account'), findsOneWidget);
        expect(find.text('Optional account helper'), findsOneWidget);
        expect(find.byIcon(DaywellIcons.wallet), findsOneWidget);
        expect(find.byIcon(DaywellIcons.chevronRight), findsOneWidget);
        expect(find.byIcon(DaywellIcons.clear), findsNothing);

        final semanticsHandle = tester.ensureSemantics();
        expect(
          tester
              .getSemantics(find.bySemanticsLabel(RegExp('Account selector')))
              .value,
          'Choose account',
        );

        // Select an option via caller-supplied picker.
        await tester.tap(find.text('Choose account'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('CBE Checking'));
        await tester.pumpAndSettle();

        expect(openCount, 1);
        expect(selectedAccount, 'CBE Checking');
        expect(find.text('CBE Checking'), findsOneWidget);
        expect(find.byIcon(DaywellIcons.clear), findsOneWidget);
        expect(
          tester
              .getSemantics(find.bySemanticsLabel(RegExp('Account selector')))
              .value,
          'CBE Checking',
        );

        // Cancelling the picker leaves selection intact.
        await tester.tap(find.text('CBE Checking'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dismiss'));
        await tester.pumpAndSettle();
        expect(openCount, 2);
        expect(selectedAccount, 'CBE Checking');

        // Clear button clears without invoking onTap.
        final clearButton = find.byTooltip('Clear selection');
        expect(tester.getSize(clearButton).height, greaterThanOrEqualTo(48.0));
        await tester.tap(clearButton);
        await tester.pumpAndSettle();
        expect(clearedCount, 1);
        expect(openCount, 2);
        expect(selectedAccount, isNull);
        expect(find.text('Choose account'), findsOneWidget);
        semanticsHandle.dispose();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Supports native items dropdown: select, cancel menu, clear, and disable',
      (WidgetTester tester) async {
        String? category;
        var changedCount = 0;

        await tester.pumpWidget(
          _wrapFinanceInputHost(
            StatefulBuilder(
              builder: (context, setState) {
                return DaywellDropdownField<String>.finance(
                  key: const ValueKey<String>('dd_items'),
                  label: 'Category',
                  hintText: 'Any category',
                  value: category,
                  allowClear: true,
                  style: DaywellFinanceDropdownStyle.filled,
                  items: const [
                    DropdownMenuItem<String>(
                      value: 'food',
                      child: Text('Food'),
                    ),
                    DropdownMenuItem<String>(
                      value: 'rent',
                      child: Text('Rent'),
                    ),
                  ],
                  onChanged: (next) {
                    changedCount++;
                    setState(() => category = next);
                  },
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(DaywellIcons.expandMore), findsOneWidget);

        // Open menu and select Food.
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Food').last);
        await tester.pumpAndSettle();
        expect(category, 'food');
        expect(changedCount, 1);
        expect(find.byIcon(DaywellIcons.clear), findsOneWidget);

        // Open menu and dismiss barrier -> cancels without invoking onChanged.
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(category, 'food');
        expect(changedCount, 1);

        // Explicit clear calls onChanged(null) when onCleared is omitted.
        await tester.tap(find.byTooltip('Clear selection'));
        await tester.pumpAndSettle();
        expect(category, isNull);
        expect(changedCount, 2);

        // Disabled mode hides clear button and prevents opening menu.
        await tester.pumpWidget(
          _wrapFinanceInputHost(
            DaywellDropdownField<String>.finance(
              label: 'Category',
              value: 'food',
              enabled: false,
              allowClear: true,
              items: const [
                DropdownMenuItem<String>(value: 'food', child: Text('Food')),
              ],
              onChanged: (_) => changedCount++,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(DaywellIcons.clear), findsNothing);
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        expect(changedCount, 2);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Stage 3.3 — Accessibility, layout & non-Finance isolation', () {
    testWidgets(
      'Renders cleanly across light/dark Finance modes at 320dp and 2.0x scale',
      (WidgetTester tester) async {
        final searchController = TextEditingController(text: 'Telebirr');
        addTearDown(searchController.dispose);

        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapFinanceInputHost(
              themeMode: mode,
              textScale: 2.0,
              surfaceSize: const Size(320, 680),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DaywellSearchField.finance(
                    controller: searchController,
                    showCancelButton: true,
                    onCancelled: () {},
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingMd),
                  DaywellGroupedSection(
                    title: 'Payment Form',
                    children: [
                      const DaywellTextField.finance(
                        label: 'Title',
                        hintText: 'Lunch with team',
                        style: DaywellFinanceTextFieldStyle.borderless,
                      ),
                      DaywellDropdownField<String>.finance(
                        label: 'Account',
                        value: 'cash',
                        selectedLabel: 'Cash Wallet',
                        allowClear: true,
                        onCleared: () {},
                        onTap: () {},
                        style: DaywellFinanceDropdownStyle.borderless,
                      ),
                    ],
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingMd),
                  const DaywellTextField.finance(
                    label: 'Reference Note',
                    errorText: 'Must be at least 3 characters',
                    style: DaywellFinanceTextFieldStyle.filled,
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
      'Preserves legacy non-Finance defaults for text, search, and dropdown',
      (WidgetTester tester) async {
        String? selectedPriority = 'medium';
        final searchController = TextEditingController(text: 'Inbox');
        addTearDown(searchController.dispose);

        await tester.pumpWidget(
          _wrapFinanceInputHost(
            wrapInFinanceScope: false,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const DaywellTextField(
                  key: ValueKey<String>('std_tf'),
                  label: 'Task Title',
                  isRequired: true,
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellSearchField(
                  key: const ValueKey<String>('std_search'),
                  controller: searchController,
                  showCancelButton: true,
                  onCancelled: () {},
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellDropdownField<String>(
                  key: const ValueKey<String>('std_dd'),
                  label: 'Priority',
                  value: selectedPriority,
                  items: const [
                    DropdownMenuItem<String>(
                      value: 'medium',
                      child: Text('Medium'),
                    ),
                    DropdownMenuItem<String>(
                      value: 'high',
                      child: Text('High'),
                    ),
                  ],
                  onChanged: (value) => selectedPriority = value,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
            DaywellFinanceTheme.isActive(
              tester.element(find.byKey(const ValueKey<String>('std_tf'))),
            ),
            isFalse);
        expect(find.text('Task Title *'), findsOneWidget);
        expect(find.byIcon(Icons.search), findsOneWidget);
        expect(find.byIcon(Icons.clear), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.text('Medium'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
