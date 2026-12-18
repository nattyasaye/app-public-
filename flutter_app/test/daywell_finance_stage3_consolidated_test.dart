import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/ui/widgets/daywell_theme_showcase.dart';
import 'package:personal_management_app/ui/widgets/finance/daywell_finance_showcase.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

Widget _wrapApp(
  Widget home, {
  ThemeMode themeMode = ThemeMode.light,
  Size surfaceSize = const Size(412, 915),
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    home: MediaQuery(
      data: MediaQueryData(size: surfaceSize),
      child: home,
    ),
  );
}

Future<void> _pumpShowcaseFrames(
  WidgetTester tester, {
  Duration duration = const Duration(milliseconds: 350),
}) async {
  await tester.pump();
  await tester.pump(duration);
}

Future<void> _scrollShowcaseTo(
  WidgetTester tester,
  Finder target, {
  double delta = 320.0,
}) async {
  final Finder scrollable = find
      .descendant(
        of: find.byType(DaywellFinanceShowcase),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(
    target,
    delta,
    scrollable: scrollable,
    maxScrolls: 150,
  );
  await _pumpShowcaseFrames(
    tester,
    duration: const Duration(milliseconds: 200),
  );
}

void main() {
  group('Stage 3.8 — Finance Component Showcase & Preview Controls', () {
    testWidgets(
      'renders all Stage 3.1-3.7 showcase sections across themes cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(_wrapApp(const DaywellFinanceShowcase()));
        await tester.pumpAndSettle();

        expect(find.text('Finance Component Showcase'), findsOneWidget);
        expect(find.text('Developer Preview Controls'), findsOneWidget);
        expect(find.text('1. Grouped Lists & Cards'), findsOneWidget);

        await _scrollShowcaseTo(
          tester,
          find.text('2. Finance Buttons & Icon Buttons'),
        );
        expect(find.text('Filled'), findsOneWidget);
        expect(find.text('Destructive'), findsOneWidget);

        await _scrollShowcaseTo(
          tester,
          find.text('3. Text Fields & Selection Controls'),
        );
        expect(find.text('Payee / Merchant *'), findsOneWidget);
        expect(find.byType(DaywellStepper), findsOneWidget);

        await _scrollShowcaseTo(
          tester,
          find.text('4. Date, Time & Option Pickers'),
        );
        expect(find.byType(DaywellCalendarMonthSelector), findsOneWidget);

        await _scrollShowcaseTo(
          tester,
          find.text('5. Dialogs, Menus & Feedback'),
        );
        expect(find.byType(DaywellFinanceFeedbackToast), findsOneWidget);
        expect(find.byType(DaywellStatusBanner), findsAtLeastNWidgets(1));

        await _scrollShowcaseTo(
          tester,
          find.text('6. Loading, Empty & Error States'),
        );
        expect(find.byType(DaywellLoadingIndicator), findsAtLeastNWidgets(3));
        expect(find.byType(DaywellProgressBar), findsAtLeastNWidgets(2));
        expect(find.byType(DaywellEmptyState), findsAtLeastNWidgets(2));
        expect(find.byType(DaywellErrorState), findsAtLeastNWidgets(2));

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'supports Dark theme, 2.0x text scale, and 320dp narrow preview',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(_wrapApp(const DaywellFinanceShowcase()));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();

        final Scaffold showcaseScaffold = tester.widget<Scaffold>(
          find.byType(Scaffold).last,
        );
        final ThemeData scopedDark = DaywellFinanceTheme.dark();
        expect(
          showcaseScaffold.backgroundColor,
          scopedDark.extension<DaywellSemanticColors>()!.groupedBackground,
        );

        await tester.tap(find.text('2.0x'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('320dp'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('320dp'));
        await tester.pumpAndSettle();

        await _scrollShowcaseTo(
          tester,
          find.text('6. Loading, Empty & Error States'),
          delta: 280.0,
        );
        expect(
          find.text('Interactive DaywellContentState.finance'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'demonstrates Ethiopian Pagume & Gregorian calendar + interactive states',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(_wrapApp(const DaywellFinanceShowcase()));
        await tester.pumpAndSettle();

        await _scrollShowcaseTo(
          tester,
          find.text('4. Date, Time & Option Pickers'),
        );
        await tester.ensureVisible(find.text('Pagume'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pagume'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Active month metadata: ethiopian 2019-13 (6 days, leap year)',
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Gregorian'));
        await tester.pumpAndSettle();
        expect(find.text('September 2026'), findsOneWidget);

        await _scrollShowcaseTo(
          tester,
          find.text('6. Loading, Empty & Error States'),
        );
        await _scrollShowcaseTo(tester, find.text('Empty'));
        await tester.tap(find.text('Empty'));
        await _pumpShowcaseFrames(tester);
        expect(find.text('Preview list is empty'), findsOneWidget);

        await tester.ensureVisible(find.text('Load Sample'));
        await _pumpShowcaseFrames(
          tester,
          duration: const Duration(milliseconds: 200),
        );
        await tester.tap(find.text('Load Sample'));
        await _pumpShowcaseFrames(tester);
        expect(find.text('Loaded Showcase Row'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'opens Finance option picker empty state, dialogs, menus, and toasts',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(_wrapApp(const DaywellFinanceShowcase()));
        await tester.pumpAndSettle();

        await _scrollShowcaseTo(tester, find.text('Open Sheet'));
        await tester.tap(find.text('Open Sheet'));
        await _pumpShowcaseFrames(tester);

        expect(find.text('Choose Account'), findsOneWidget);
        await tester.enterText(find.byType(TextField).last, 'nonexistent');
        await _pumpShowcaseFrames(tester);

        expect(find.text('No matching options'), findsOneWidget);
        expect(find.text('Clear search'), findsOneWidget);

        await tester.tap(find.text('Clear search'));
        await _pumpShowcaseFrames(tester);
        expect(find.text('Telebirr Wallet'), findsOneWidget);

        await tester.tap(find.text('Telebirr Wallet'));
        await _pumpShowcaseFrames(tester);

        await _scrollShowcaseTo(tester, find.text('Confirm Dialog'));
        await tester.tap(find.text('Confirm Dialog'));
        await _pumpShowcaseFrames(tester);
        expect(find.text('Approve Sample Draft?'), findsOneWidget);
        await tester.tap(find.text('Approve'));
        await _pumpShowcaseFrames(tester);

        await tester.ensureVisible(find.text('Success Toast'));
        await _pumpShowcaseFrames(
          tester,
          duration: const Duration(milliseconds: 200),
        );
        await tester.tap(find.text('Success Toast'));
        await _pumpShowcaseFrames(tester);
        expect(find.text('Sample entry saved locally.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Stage 3.8 — Cross-Stage Compatibility & Isolation', () {
    testWidgets(
      'DaywellThemeShowcase opens DaywellFinanceShowcase without breaking host',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(_wrapApp(const DaywellThemeShowcase()));
        await tester.pumpAndSettle();

        final Finder navButton = find.byKey(
          DaywellThemeShowcase.financeShowcaseButtonKey,
        );
        expect(navButton, findsOneWidget);

        await tester.tap(navButton);
        await tester.pumpAndSettle();

        expect(find.byType(DaywellFinanceShowcase), findsOneWidget);
        expect(find.text('Finance Component Showcase'), findsOneWidget);

        final Finder showcase = find.byType(DaywellFinanceShowcase);
        Navigator.of(tester.element(showcase)).pop();
        await tester.pumpAndSettle();
        expect(find.byType(DaywellThemeShowcase), findsOneWidget);
      },
    );

    testWidgets(
      'shared_ui_widgets.dart exports Finance & non-Finance controls',
      (WidgetTester tester) async {
        bool nonFinanceScopeDetected = true;
        bool loadingTapped = false;

        await tester.pumpWidget(
          _wrapApp(
            Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
                children: <Widget>[
                  Builder(
                    builder: (BuildContext ctx) {
                      nonFinanceScopeDetected = DaywellFinanceTheme.isActive(
                        ctx,
                      );
                      return DaywellButton(
                        label: 'Standard Non-Finance',
                        onPressed: () {},
                      );
                    },
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  DaywellButton.finance(
                    label: 'Busy Finance CTA',
                    isLoading: true,
                    onPressed: () => loadingTapped = true,
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  const DaywellLoadingIndicator(label: 'Standard Loading'),
                  const DaywellProgressBar(
                    label: 'Standard Progress',
                    value: 0.4,
                  ),
                  const DaywellEmptyState(
                    icon: DaywellIcons.inbox,
                    message: 'Standard Empty',
                  ),
                  DaywellErrorState(
                    message: 'SqliteException(1): leak check',
                    onRetry: () {},
                  ),
                  DaywellCalendarMonthSelector(
                    system: CalendarSystem.ethiopian,
                    year: 2019,
                    month: 1,
                    onChanged: (int _, int __) {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(nonFinanceScopeDetected, isFalse);
        expect(find.text('Standard Non-Finance'), findsOneWidget);
        expect(find.text('Busy Finance CTA'), findsOneWidget);
        expect(find.text('Standard Loading'), findsOneWidget);
        expect(find.text('Standard Empty'), findsOneWidget);
        expect(
          find.text(DaywellErrorState.defaultUserSafeMessage),
          findsOneWidget,
        );

        await tester.tap(find.text('Busy Finance CTA'));
        await tester.pump();
        expect(loadingTapped, isFalse);
      },
    );
  });
}
