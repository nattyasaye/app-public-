import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_formatters.dart';
import 'package:personal_management_app/ui/screens/finance/finance_more_tab.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  Future<({AppDatabase db, FinanceController controller})> createFixture(
    WidgetTester tester,
  ) async {
    final result = await tester.runAsync(() async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      final repo = DriftFinanceRepository(db);
      final controller = FinanceController(repository: repo);
      await controller.completeSetup([
        AccountModel(
          id: 'acc-cbe',
          name: 'CBE Bank',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 200000,
          openingBalanceDate: '2026-11-01',
        ),
      ]);
      await controller.addCategory(
        TransactionCategoryModel(
          id: 'cat-existing',
          name: 'Existing Custom',
          type: 'expense',
          colorHex: '#0D9488',
        ),
      );
      return (db: db, controller: controller);
    }).timeout(const Duration(seconds: 15));
    final fixture = result!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 20));
      fixture.controller.dispose();
      var closed = false;
      final closeFuture = fixture.db.close().whenComplete(() {
        closed = true;
      });
      final closeWatch = Stopwatch()..start();
      while (!closed && closeWatch.elapsed < const Duration(seconds: 10)) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
      }
      if (closed) {
        await closeFuture;
      } else {
        await tester.runAsync(
          () => closeFuture.timeout(const Duration(seconds: 5)),
        );
      }
    });
    return fixture;
  }

  Widget wrapFinanceHost({
    required Widget child,
    double bottomInset = 0.0,
    double pixelHeight = 840.0,
  }) {
    return MaterialApp(
      theme: DaywellTheme.light,
      builder: (context, appChild) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
            viewInsets: mq.viewInsets.copyWith(bottom: bottomInset),
            size: Size(mq.size.width, pixelHeight),
          ),
          child: appChild!,
        );
      },
      home: Scaffold(
        body: FinanceThemeScope(
          child: child,
        ),
      ),
    );
  }

  group('Finance New Category — Keyboard Inset & Focus Regression', () {
    testWidgets(
      '1. showDaywellSheet preserves subtree and FinanceModalDisposeScope '
      'controller when keyboard viewInsets transition 0 -> >0 -> 0',
      (WidgetTester tester) async {
        var bottomInset = 0.0;
        late StateSetter setHostState;
        final ctrl = TextEditingController();
        final focus = FocusNode();
        var disposeCount = 0;

        addTearDown(() {
          if (disposeCount == 0) {
            ctrl.dispose();
            focus.dispose();
          }
        });

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (ctx, setState) {
              setHostState = setState;
              return wrapFinanceHost(
                bottomInset: bottomInset,
                child: Builder(
                  builder: (innerCtx) => ElevatedButton(
                    onPressed: () {
                      showDaywellSheet<void>(
                        context: innerCtx,
                        useFinanceTheme: true,
                        detent: DaywellSheetDetent.fit,
                        handleKeyboardInsets: true,
                        hasUnsavedChanges: () => ctrl.text.isNotEmpty,
                        builder: (_) => FinanceModalDisposeScope(
                          disposables: [ctrl, focus],
                          child: _DisposeCounter(
                            onDispose: () => disposeCount++,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: DaywellTextField.finance(
                                controller: ctrl,
                                focusNode: focus,
                                label: 'Name',
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextField));
        await tester.pump();
        expect(focus.hasFocus, isTrue);

        // Simulate Android keyboard opening animation (0 -> 18 -> 260).
        setHostState(() => bottomInset = 18.0);
        await tester.pump();
        expect(disposeCount, 0);
        expect(focus.hasFocus, isTrue);

        setHostState(() => bottomInset = 260.0);
        await tester.pump();
        expect(disposeCount, 0);
        expect(focus.hasFocus, isTrue);

        await tester.enterText(find.byType(TextField), 'Kept Text');
        await tester.pump();
        expect(ctrl.text, 'Kept Text');

        // Simulate keyboard closing (260 -> 0).
        setHostState(() => bottomInset = 0.0);
        await tester.pump();
        expect(disposeCount, 0);
        expect(ctrl.text, 'Kept Text');
        expect(focus.hasFocus, isTrue);
      },
    );

    testWidgets(
      '2. Add Category input keeps focus, controller identity, and typed text '
      'across keyboard inset changes and parent rebuilds, then saves cleanly',
      (WidgetTester tester) async {
        final fixture = await createFixture(tester);
        var bottomInset = 0.0;
        var parentNonce = 0;
        late StateSetter setHostState;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (ctx, setState) {
              setHostState = setState;
              return wrapFinanceHost(
                bottomInset: bottomInset,
                pixelHeight: 680,
                child: Column(
                  children: [
                    Text('Host $parentNonce'),
                    Expanded(
                      child: FinanceMoreTab(
                        controller: fixture.controller,
                        viewMode: FinanceMoreViewMode.categoriesOnly,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        // Open New Category sheet.
        await tester.tap(find.text('+ Add Category'));
        await tester.pumpAndSettle();
        expect(find.text('New Category'), findsOneWidget);

        final nameInputFinder = find.descendant(
          of: find.byKey(const ValueKey<String>('finance_category_name_field')),
          matching: find.byType(TextField),
        );
        expect(nameInputFinder, findsOneWidget);

        // Tap field to request focus and capture controller/focus references.
        await tester.tap(nameInputFinder);
        await tester.pump();
        final fieldBefore = tester.widget<TextField>(nameInputFinder);
        final ctrlBefore = fieldBefore.controller!;
        final focusBefore = fieldBefore.focusNode!;
        expect(focusBefore.hasFocus, isTrue);

        // Simulate soft keyboard opening in stages (reproduces original bug).
        setHostState(() => bottomInset = 24.0);
        await tester.pump();
        expect(focusBefore.hasFocus, isTrue);
        expect(tester.takeException(), isNull);

        setHostState(() => bottomInset = 280.0);
        await tester.pump();
        expect(focusBefore.hasFocus, isTrue);
        expect(tester.takeException(), isNull);

        // Verify exact same TextEditingController & FocusNode stayed mounted.
        final fieldMid = tester.widget<TextField>(nameInputFinder);
        expect(identical(fieldMid.controller, ctrlBefore), isTrue);
        expect(identical(fieldMid.focusNode, focusBefore), isTrue);

        // Type complete name continuously across parent rebuild.
        await tester.enterText(nameInputFinder, 'Streaming');
        await tester.pump();
        setHostState(() => parentNonce = 1);
        await tester.pump();
        expect(ctrlBefore.text, 'Streaming');
        expect(focusBefore.hasFocus, isTrue);

        await tester.enterText(nameInputFinder, 'Streaming Services');
        await tester.pump();
        setHostState(() => bottomInset = 320.0);
        await tester.pump();
        expect(ctrlBefore.text, 'Streaming Services');
        expect(focusBefore.hasFocus, isTrue);

        // Ensure Create Category button is scrollable and saves cleanly.
        final createBtn = find.text('Create Category');
        await tester.ensureVisible(createBtn);
        await tester.pumpAndSettle();
        await tester.tap(createBtn);
        await tester.pump();
        for (var i = 0; i < 40; i++) {
          if (fixture.controller.state.categories
              .any((c) => c.name == 'Streaming Services')) {
            break;
          }
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        await tester.pumpAndSettle();

        expect(find.text('New Category'), findsNothing);
        expect(find.text('Streaming Services'), findsOneWidget);
        expect(
          fixture.controller.state.categories
              .any((c) => c.name == 'Streaming Services'),
          isTrue,
        );
      },
    );

    testWidgets(
      '3. Cancel discards draft without saving, reopen starts empty, and '
      'editing an existing category stays intact across keyboard insets',
      (WidgetTester tester) async {
        final fixture = await createFixture(tester);
        var bottomInset = 0.0;
        late StateSetter setHostState;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (ctx, setState) {
              setHostState = setState;
              return wrapFinanceHost(
                bottomInset: bottomInset,
                child: FinanceMoreTab(
                  controller: fixture.controller,
                  viewMode: FinanceMoreViewMode.categoriesOnly,
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        // Open, type draft while keyboard opens, cancel & discard.
        await tester.tap(find.text('+ Add Category'));
        await tester.pumpAndSettle();
        final nameInputFinder = find.descendant(
          of: find.byKey(const ValueKey<String>('finance_category_name_field')),
          matching: find.byType(TextField),
        );
        await tester.tap(nameInputFinder);
        await tester.pump();
        setHostState(() => bottomInset = 260.0);
        await tester.pump();
        await tester.enterText(nameInputFinder, 'Temp Draft');
        await tester.pump();

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Discard Category?'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(find.text('New Category'), findsNothing);
        expect(find.text('Temp Draft'), findsNothing);

        // Reopen starts with an empty input field.
        setHostState(() => bottomInset = 0.0);
        await tester.pump();
        await tester.tap(find.text('+ Add Category'));
        await tester.pumpAndSettle();
        final reopenedField = tester.widget<TextField>(nameInputFinder);
        expect(reopenedField.controller?.text, isEmpty);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        // Edit existing category across keyboard inset transition.
        final row = find.ancestor(
          of: find.text('Existing Custom'),
          matching: find.byType(DaywellListRow),
        );
        await tester.tap(
          find.descendant(of: row, matching: find.byTooltip('Edit category')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Edit Category'), findsOneWidget);

        await tester.tap(nameInputFinder);
        await tester.pump();
        setHostState(() => bottomInset = 280.0);
        await tester.pump();
        await tester.enterText(nameInputFinder, 'Existing Updated');
        await tester.pump();
        final saveBtn = find.text('Save Changes');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pump();
        for (var i = 0; i < 40; i++) {
          if (fixture.controller.state.categories
              .any((c) => c.name == 'Existing Updated')) {
            break;
          }
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        await tester.pumpAndSettle();

        expect(find.text('Existing Updated'), findsOneWidget);
      },
    );
  });
}

class _DisposeCounter extends StatefulWidget {
  final VoidCallback onDispose;
  final Widget child;

  const _DisposeCounter({
    required this.onDispose,
    required this.child,
  });

  @override
  State<_DisposeCounter> createState() => _DisposeCounterState();
}

class _DisposeCounterState extends State<_DisposeCounter> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
