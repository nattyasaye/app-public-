import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

Widget _wrapPanel(
  Widget child, {
  double width = FinanceWorkspaceNavPanel.sidebarWidth,
  double height = 1400.0,
}) {
  return MaterialApp(
    theme: DaywellTheme.forBrightness(Brightness.light),
    home: Scaffold(
      body: SizedBox(
        width: width,
        height: height,
        child: child,
      ),
    ),
  );
}

DaywellWorkspaceNavRow _rowFor(
  WidgetTester tester,
  FinanceDestination destination,
) {
  return tester.widget<DaywellWorkspaceNavRow>(
    find
        .ancestor(
          of: find.byKey(FinanceWorkspaceNavPanel.itemKey(destination)),
          matching: find.byType(DaywellWorkspaceNavRow),
        )
        .first,
  );
}

void main() {
  group('Stage F5 — FinanceWorkspaceNavPanel', () {
    testWidgets('1. renders all 15 visible destinations', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _wrapPanel(
          FinanceWorkspaceNavPanel(
            selectedDestination: FinanceDestination.overview,
            onDestinationSelected: (_) {},
          ),
        ),
      );

      expect(find.byKey(FinanceWorkspaceNavPanel.panelKey), findsOneWidget);
      expect(find.byType(DaywellWorkspaceNavRow), findsNWidgets(15));
      expect(
        find.byType(DaywellWorkspaceNavSectionHeader),
        findsNWidgets(FinanceNavGroup.values.length),
      );

      for (final spec in kFinanceVisibleDestinations) {
        expect(
          find.byKey(FinanceWorkspaceNavPanel.itemKey(spec.destination)),
          findsOneWidget,
        );
        expect(find.text(spec.label), findsOneWidget);
      }
    });

    testWidgets('2. places destinations in the expected groups and order', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _wrapPanel(
          FinanceWorkspaceNavPanel(
            selectedDestination: FinanceDestination.overview,
            onDestinationSelected: (_) {},
          ),
        ),
      );

      double previousSectionY = -1.0;
      for (final group in FinanceNavGroup.values) {
        final sectionFinder = find.byKey(
          FinanceWorkspaceNavPanel.sectionKey(group),
        );
        expect(sectionFinder, findsOneWidget);

        final headerFinder = find.descendant(
          of: sectionFinder,
          matching: find.text(group.label.toUpperCase()),
        );
        expect(headerFinder, findsOneWidget);

        final sectionY = tester.getTopLeft(sectionFinder).dy;
        expect(sectionY, greaterThan(previousSectionY));
        previousSectionY = sectionY;

        double previousRowY = tester.getTopLeft(headerFinder).dy;
        final expectedItems = financeDestinationsForGroup(group);
        for (final spec in expectedItems) {
          final rowFinder = find.descendant(
            of: sectionFinder,
            matching: find.byKey(
              FinanceWorkspaceNavPanel.itemKey(spec.destination),
            ),
          );
          expect(rowFinder, findsOneWidget);
          final rowY = tester.getTopLeft(rowFinder).dy;
          expect(rowY, greaterThan(previousRowY));
          previousRowY = rowY;
        }
      }
    });

    testWidgets(
      '3. never renders legacyMore even when selected or given a count',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _wrapPanel(
            FinanceWorkspaceNavPanel(
              selectedDestination: FinanceDestination.legacyMore,
              counts: const <FinanceDestination, int>{
                FinanceDestination.legacyMore: 9,
              },
              onDestinationSelected: (_) {},
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(DaywellWorkspaceNavRow), findsNWidgets(15));
        expect(
          find.byKey(
            FinanceWorkspaceNavPanel.itemKey(FinanceDestination.legacyMore),
          ),
          findsNothing,
        );
        expect(find.text('legacy_more'), findsNothing);
        expect(find.text('9'), findsNothing);

        for (final spec in kFinanceVisibleDestinations) {
          expect(_rowFor(tester, spec.destination).isSelected, isFalse);
        }
      },
    );

    testWidgets('4. marks only the selected destination as selected', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _wrapPanel(
          FinanceWorkspaceNavPanel(
            selectedDestination: FinanceDestination.balanceCheck,
            onDestinationSelected: (_) {},
          ),
        ),
      );

      for (final spec in kFinanceVisibleDestinations) {
        expect(
          _rowFor(tester, spec.destination).isSelected,
          spec.destination == FinanceDestination.balanceCheck,
        );
      }
    });

    testWidgets(
      '5. invokes onDestinationSelected with the tapped destination enum',
      (WidgetTester tester) async {
        final selected = <FinanceDestination>[];

        await tester.pumpWidget(
          _wrapPanel(
            FinanceWorkspaceNavPanel(
              selectedDestination: FinanceDestination.overview,
              onDestinationSelected: selected.add,
            ),
          ),
        );

        const targets = <FinanceDestination>[
          FinanceDestination.allTransactions,
          FinanceDestination.smsDrafts,
          FinanceDestination.savingsGoals,
          FinanceDestination.auditExports,
        ];
        for (final target in targets) {
          final finder = find.byKey(FinanceWorkspaceNavPanel.itemKey(target));
          await tester.ensureVisible(finder);
          await tester.tap(finder);
        }

        expect(selected, targets);
      },
    );

    testWidgets('6. displays supplied destination counts on matching rows', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _wrapPanel(
          FinanceWorkspaceNavPanel(
            selectedDestination: FinanceDestination.overview,
            counts: const <FinanceDestination, int>{
              FinanceDestination.accounts: 4,
              FinanceDestination.billsCommitments: 2,
              FinanceDestination.voidedEntries: 12,
            },
            onDestinationSelected: (_) {},
          ),
        ),
      );

      expect(
        find.descendant(
          of: find.byKey(
            FinanceWorkspaceNavPanel.itemKey(FinanceDestination.accounts),
          ),
          matching: find.text('4'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(
            FinanceWorkspaceNavPanel.itemKey(
              FinanceDestination.billsCommitments,
            ),
          ),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(
            FinanceWorkspaceNavPanel.itemKey(FinanceDestination.voidedEntries),
          ),
          matching: find.text('12'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      '7. defaults missing and zero counts to 0 without displaying a badge',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _wrapPanel(
            FinanceWorkspaceNavPanel(
              selectedDestination: FinanceDestination.overview,
              counts: const <FinanceDestination, int>{
                FinanceDestination.accounts: 0,
                FinanceDestination.budgets: -3,
              },
              onDestinationSelected: (_) {},
            ),
          ),
        );

        for (final spec in kFinanceVisibleDestinations) {
          expect(_rowFor(tester, spec.destination).count, 0);
        }
        expect(find.text('0'), findsNothing);
        expect(find.text('-3'), findsNothing);
      },
    );

    testWidgets('8. shows supplied SMS Drafts pending count on the SMS row', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _wrapPanel(
          FinanceWorkspaceNavPanel(
            selectedDestination: FinanceDestination.overview,
            counts: const <FinanceDestination, int>{
              FinanceDestination.smsDrafts: 7,
            },
            onDestinationSelected: (_) {},
          ),
        ),
      );

      expect(_rowFor(tester, FinanceDestination.smsDrafts).count, 7);
      expect(
        find.descendant(
          of: find.byKey(
            FinanceWorkspaceNavPanel.itemKey(FinanceDestination.smsDrafts),
          ),
          matching: find.text('7'),
        ),
        findsOneWidget,
      );
      expect(_rowFor(tester, FinanceDestination.overview).count, 0);
    });

    testWidgets(
      '9. truncates long labels cleanly without overflow at narrow widths',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _wrapPanel(
            FinanceWorkspaceNavPanel(
              selectedDestination: FinanceDestination.reportsStatements,
              counts: const <FinanceDestination, int>{
                FinanceDestination.billsCommitments: 14,
                FinanceDestination.reportsStatements: 99,
              },
              onDestinationSelected: (_) {},
            ),
            width: 168.0,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        for (final label in const <String>[
          'Bills & Commitments',
          'Reports & Statements',
          'REVIEW & RECONCILIATION',
        ]) {
          final text = tester.widget<Text>(find.text(label));
          expect(text.maxLines, 1);
          expect(text.overflow, TextOverflow.ellipsis);
        }
      },
    );

    testWidgets('10. scrolls vertically when available height is constrained', (
      WidgetTester tester,
    ) async {
      FinanceDestination? tapped;

      await tester.pumpWidget(
        _wrapPanel(
          FinanceWorkspaceNavPanel(
            selectedDestination: FinanceDestination.overview,
            onDestinationSelected: (destination) => tapped = destination,
          ),
          height: 280.0,
        ),
      );

      final scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byKey(FinanceWorkspaceNavPanel.scrollViewKey),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0.0));
      expect(scrollable.position.pixels, 0.0);

      await tester.drag(
        find.byKey(FinanceWorkspaceNavPanel.scrollViewKey),
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, greaterThan(0.0));

      final lastItemFinder = find.byKey(
        FinanceWorkspaceNavPanel.itemKey(FinanceDestination.auditExports),
      );
      await tester.ensureVisible(lastItemFinder);
      await tester.pumpAndSettle();
      await tester.tap(lastItemFinder);

      expect(tapped, FinanceDestination.auditExports);
      expect(tester.takeException(), isNull);
    });
  });
}
