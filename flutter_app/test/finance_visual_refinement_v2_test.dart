import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_workflows.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/widgets/daily_rhythm_workflow_widgets.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_phone_navigation.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

Widget _wrapFinance(
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  double width = 390.0,
}) {
  final base =
      brightness == Brightness.dark ? DaywellTheme.dark : DaywellTheme.light;
  return MaterialApp(
    key: ValueKey<Brightness>(brightness),
    theme: base,
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 844.0),
        textScaler: TextScaler.linear(textScale),
      ),
      child: FinanceThemeScope(
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
}

Widget _wrapStandard(
  Widget child, {
  Brightness brightness = Brightness.light,
}) {
  final theme =
      brightness == Brightness.dark ? DaywellTheme.dark : DaywellTheme.light;
  return MaterialApp(
    key: ValueKey<Brightness>(brightness),
    theme: theme,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

DailyRhythmDayEntity _drRecord({
  String closeStatus = DailyRhythmFinanceCloseStatuses.open,
  String? closedAt,
}) {
  return DailyRhythmDayEntity(
    dateIso: '2026-12-19',
    financeCloseStatus: closeStatus,
    financeClosedAt: closedAt,
    updatedAt: '2026-12-19T12:00:00Z',
  );
}

DailyRhythmFinanceDaySummary _drSummary({int txCount = 2}) {
  final hasTx = txCount > 0;
  return DailyRhythmFinanceDaySummary(
    targetDateIso: '2026-12-19',
    transactionCount: txCount,
    todayEntries: const [],
    hasTransactions: hasTx,
    confirmActionLabel: hasTx
        ? "Confirm today's transactions"
        : 'Confirm no transactions today',
  );
}

void main() {
  group('Visual Refinement V2 — Quiet Ledger Shared Foundation', () {
    testWidgets(
      'DaywellCard.finance is borderless in light mode, subtle hairline in '
      'dark mode, and leaves default DaywellCard bordered outside Finance',
      (tester) async {
        // Light mode Finance card -> borderless (BorderSide.none)
        await tester.pumpWidget(
          _wrapFinance(
            const DaywellCard.finance(child: Text('Light Finance Card')),
          ),
        );
        final lightMat = tester.widget<Material>(
          find.descendant(
            of: find.byType(DaywellCard),
            matching: find.byType(Material),
          ),
        );
        final lightShape = lightMat.shape! as RoundedRectangleBorder;
        expect(lightShape.side, BorderSide.none);

        // Opt-in bordered: true Finance card retains hairline
        await tester.pumpWidget(
          _wrapFinance(
            const DaywellCard.finance(
              bordered: true,
              child: Text('Bordered Finance Card'),
            ),
          ),
        );
        final borderedMat = tester.widget<Material>(
          find.descendant(
            of: find.byType(DaywellCard),
            matching: find.byType(Material),
          ),
        );
        final borderedShape = borderedMat.shape! as RoundedRectangleBorder;
        expect(borderedShape.side.width, greaterThan(0.0));

        // Dark mode Finance card -> subtle hairline edge
        await tester.pumpWidget(
          _wrapFinance(
            const DaywellCard.finance(child: Text('Dark Finance Card')),
            brightness: Brightness.dark,
          ),
        );
        final darkMat = tester.widget<Material>(
          find.descendant(
            of: find.byType(DaywellCard),
            matching: find.byType(Material),
          ),
        );
        final darkShape = darkMat.shape! as RoundedRectangleBorder;
        expect(darkShape.side.width, greaterThan(0.0));

        // Non-Finance default DaywellCard remains 1.0dp bordered
        await tester.pumpWidget(
          _wrapStandard(const DaywellCard(child: Text('Standard Card'))),
        );
        final stdMat = tester.widget<Material>(
          find.descendant(
            of: find.byType(DaywellCard),
            matching: find.byType(Material),
          ),
        );
        final stdShape = stdMat.shape! as RoundedRectangleBorder;
        expect(stdShape.side.width, 1.0);
      },
    );

    testWidgets(
      'DaywellGroupedSection.finance renders borderless light surface and '
      'quiet w500 header while preserving default DaywellGroupedSection',
      (tester) async {
        await tester.pumpWidget(
          _wrapFinance(
            const DaywellGroupedSection.finance(
              title: 'Accounts',
              children: [DaywellListRow(title: 'Cash')],
            ),
          ),
        );
        final titleText = tester.widget<Text>(find.text('Accounts'));
        expect(titleText.style?.fontWeight, FontWeight.w500);

        final groupContainer = tester.widget<Container>(
          find.descendant(
            of: find.byType(DaywellGroupedSection),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).borderRadius != null,
            ),
          ),
        );
        expect((groupContainer.decoration! as BoxDecoration).border, isNull);

        await tester.pumpWidget(
          _wrapStandard(
            const DaywellGroupedSection(
              title: 'Default Section',
              children: [DaywellListRow(title: 'Item')],
            ),
          ),
        );
        final stdTitle = tester.widget<Text>(find.text('Default Section'));
        expect(stdTitle.style?.fontWeight, FontWeight.w600);
        final stdContainer = tester.widget<Container>(
          find.descendant(
            of: find.byType(DaywellGroupedSection),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).borderRadius != null,
            ),
          ),
        );
        expect((stdContainer.decoration! as BoxDecoration).border, isNotNull);
      },
    );

    testWidgets(
      'DaywellStatusBadge.finance removes borders on neutral/quiet badges, '
      'keeps exception borders, and isolates non-Finance badges',
      (tester) async {
        await tester.pumpWidget(
          _wrapFinance(
            Column(
              children: [
                DaywellStatusBadge.financeStatus(
                  kind: DaywellFinanceStatusKind.neutral,
                  label: 'Routine',
                ),
                const DaywellStatusBadge.finance(
                  label: 'Unboxed',
                  quiet: true,
                ),
                DaywellStatusBadge.financeStatus(
                  kind: DaywellFinanceStatusKind.warning,
                  label: 'SMS differs',
                ),
              ],
            ),
          ),
        );

        Container badgeBox(String text) => tester.widget<Container>(
              find
                  .ancestor(
                    of: find.text(text),
                    matching: find.byWidgetPredicate(
                      (w) => w is Container && w.decoration is BoxDecoration,
                    ),
                  )
                  .first,
            );

        expect(
          (badgeBox('Routine').decoration! as BoxDecoration).border,
          isNull,
        );
        final quietDec = badgeBox('Unboxed').decoration! as BoxDecoration;
        expect(quietDec.border, isNull);
        expect(quietDec.color, Colors.transparent);
        expect(
          (badgeBox('SMS differs').decoration! as BoxDecoration).border,
          isNotNull,
        );

        await tester.pumpWidget(
          _wrapStandard(
            const DaywellStatusBadge(label: 'Standard Badge'),
          ),
        );
        final stdDec = badgeBox('Standard Badge').decoration! as BoxDecoration;
        expect(stdDec.border, isNotNull);
      },
    );

    testWidgets(
      'DaywellStatusBanner.financeCompact renders inline action, handles '
      'callbacks and 320dp + 2.0x text scaling without overflow',
      (tester) async {
        var actionCount = 0;
        var dismissCount = 0;

        await tester.pumpWidget(
          _wrapFinance(
            DaywellStatusBanner.financeCompact(
              tone: DaywellStatusTone.warning,
              title: 'SMS differs',
              message: '1 account differs from latest SMS.',
              actionLabel: 'Review',
              onActionPressed: () => actionCount += 1,
              onDismiss: () => dismissCount += 1,
              liveRegion: true,
            ),
            width: 390.0,
          ),
        );

        final bannerSize = tester.getSize(find.byType(DaywellStatusBanner));
        expect(bannerSize.height, lessThanOrEqualTo(80.0));
        await tester.tap(find.text('Review'));
        await tester.tap(find.byTooltip('Dismiss'));
        expect(actionCount, 1);
        expect(dismissCount, 1);

        // 320dp + 2.0x text scaling wraps cleanly with zero exception
        await tester.pumpWidget(
          _wrapFinance(
            SizedBox(
              width: 320.0,
              child: DaywellStatusBanner.financeCompact(
                tone: DaywellStatusTone.error,
                title: 'Shortfall',
                message: 'Upcoming bills exceed available cash.',
                actionLabel: 'Breakdown',
                onActionPressed: () {},
              ),
            ),
            width: 320.0,
            textScale: 2.0,
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DaywellSegmentedControl.finance renders borderless track with >=48dp '
      'hit targets and preserves non-Finance bordered track',
      (tester) async {
        var selected = 'all';
        await tester.pumpWidget(
          _wrapFinance(
            StatefulBuilder(
              builder: (context, setState) {
                return DaywellSegmentedControl<String>.finance(
                  selectedValue: selected,
                  onChanged: (next) => setState(() => selected = next),
                  options: const [
                    DaywellSegmentOption(value: 'all', label: 'All'),
                    DaywellSegmentOption(value: 'exp', label: 'Expense'),
                    DaywellSegmentOption(value: 'inc', label: 'Income'),
                  ],
                );
              },
            ),
          ),
        );

        final tileSize = tester.getSize(
          find.ancestor(of: find.text('All'), matching: find.byType(InkWell)),
        );
        expect(tileSize.height, greaterThanOrEqualTo(48.0));

        await tester.tap(find.text('Income'));
        await tester.pump();
        expect(selected, 'inc');

        final finTrack = tester.widget<DecoratedBox>(
          find
              .descendant(
                of: find.byType(DaywellSegmentedControl<String>),
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        expect((finTrack.decoration as BoxDecoration).border, isNull);

        await tester.pumpWidget(
          _wrapStandard(
            DaywellSegmentedControl<String>(
              selectedValue: 'a',
              onChanged: (_) {},
              options: const [
                DaywellSegmentOption(value: 'a', label: 'A'),
                DaywellSegmentOption(value: 'b', label: 'B'),
              ],
            ),
          ),
        );
        final stdTrack = tester.widget<Container>(
          find
              .descendant(
                of: find.byType(DaywellSegmentedControl<String>),
                matching: find.byWidgetPredicate(
                  (w) => w is Container && w.decoration is BoxDecoration,
                ),
              )
              .first,
        );
        expect((stdTrack.decoration! as BoxDecoration).border, isNotNull);
      },
    );

    testWidgets(
      'DaywellButton.finance small and DaywellSearchField.finance preserve '
      '>=48dp hit targets and calm borderless light-mode styling',
      (tester) async {
        var tapped = 0;
        var query = '';
        await tester.pumpWidget(
          _wrapFinance(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DaywellButton.finance(
                  label: 'Filter',
                  variant: DaywellFinanceButtonVariant.gray,
                  size: DaywellFinanceButtonSize.small,
                  onPressed: () => tapped += 1,
                ),
                DaywellSearchField.finance(
                  hintText: 'Search ledger...',
                  onChanged: (v) => query = v,
                ),
              ],
            ),
          ),
        );

        final btnSize = tester.getSize(find.byType(FilledButton));
        expect(btnSize.height, greaterThanOrEqualTo(48.0));
        await tester.tap(find.text('Filter'));
        expect(tapped, 1);

        final searchSize = tester.getSize(find.byType(DaywellSearchField));
        expect(searchSize.height, greaterThanOrEqualTo(48.0));
        await tester.enterText(find.byType(TextField), 'coffee');
        await tester.pump();
        expect(query, 'coffee');
        expect(find.byTooltip('Clear search'), findsOneWidget);
      },
    );

    testWidgets(
      'FinanceSectionBar, FinanceCollapsibleCard, and FinanceAmountText follow '
      'Quiet Ledger typography hierarchy with tabular figures',
      (tester) async {
        var expanded = false;
        await tester.pumpWidget(
          _wrapFinance(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const FinanceSectionBar(title: 'Recent', count: 4),
                const FinanceAmountText(text: 'ETB 1,000.00', isHero: true),
                const FinanceAmountText(
                  text: 'ETB 500.00',
                  isSectionTotal: true,
                ),
                const FinanceAmountText(text: 'ETB 25.00'),
                StatefulBuilder(
                  builder: (context, setState) {
                    return FinanceCollapsibleCard(
                      title: 'Archives',
                      isExpanded: expanded,
                      onToggle: () => setState(() => expanded = !expanded),
                      child: const Text('Archive body'),
                    );
                  },
                ),
              ],
            ),
          ),
        );

        expect(find.text('· 4'), findsOneWidget);
        final sectionText = tester.widget<Text>(find.text('Recent'));
        expect(sectionText.style?.fontWeight, FontWeight.w500);

        final heroText = tester.widget<Text>(find.text('ETB 1,000.00'));
        final totalText = tester.widget<Text>(find.text('ETB 500.00'));
        final rowText = tester.widget<Text>(find.text('ETB 25.00'));
        expect(
          heroText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );
        expect(heroText.style?.fontWeight, FontWeight.w700);
        expect(totalText.style?.fontWeight, FontWeight.w600);
        expect(rowText.style?.fontWeight, FontWeight.w500);

        expect(find.text('Archive body'), findsNothing);
        await tester.tap(find.text('Archives'));
        await tester.pump();
        expect(find.text('Archive body'), findsOneWidget);
      },
    );

    testWidgets(
      'DailyFinanceCloseCard.finance renders compact strip across states '
      'without altering default DailyFinanceCloseCard outside Finance',
      (tester) async {
        var confirmCalls = 0;
        var todayCalls = 0;

        await tester.pumpWidget(
          _wrapFinance(
            DailyFinanceCloseCard.finance(
              summary: _drSummary(txCount: 2),
              record: _drRecord(),
              onConfirmClose: () => confirmCalls += 1,
              onFilterToday: () => todayCalls += 1,
            ),
          ),
        );

        expect(find.text('Daily Finance review'), findsOneWidget);
        expect(
          tester.getSize(find.byType(DailyFinanceCloseCard)).height,
          lessThanOrEqualTo(68.0),
        );
        await tester.tap(find.text('Today'));
        await tester.tap(find.text('Confirm'));
        expect(todayCalls, 1);
        expect(confirmCalls, 1);

        // Reconfirmation & error states remain clearly visible
        await tester.pumpWidget(
          _wrapFinance(
            DailyFinanceCloseCard.finance(
              summary: _drSummary(txCount: 1),
              record: _drRecord(
                closeStatus:
                    DailyRhythmFinanceCloseStatuses.needsReconfirmation,
              ),
              errorMessage: 'Could not save review.',
              onConfirmClose: () {},
            ),
          ),
        );
        expect(find.text('Ledger changed today'), findsOneWidget);
        expect(find.text('Could not save review.'), findsOneWidget);

        // Non-Finance DailyFinanceCloseCard preserves full layout & badge copy
        await tester.pumpWidget(
          _wrapStandard(
            DailyFinanceCloseCard(
              summary: _drSummary(txCount: 1),
              record: _drRecord(),
              onConfirmClose: () {},
            ),
          ),
        );
        expect(find.text('Unreviewed today'), findsOneWidget);
      },
    );

    testWidgets(
      'DaywellNavBar.finance and FinancePhoneSectionControl preserve '
      'navigation behavior and accessible fallback while isolating non-Finance',
      (tester) async {
        FinancePrimarySection current = FinancePrimarySection.overview;
        await tester.pumpWidget(
          _wrapFinance(
            StatefulBuilder(
              builder: (context, setState) {
                return DaywellNavBar.finance(
                  largeTitle: true,
                  title: 'Finance',
                  bottom: FinancePhoneSectionControl(
                    selectedSection: current,
                    onSectionSelected: (next) => setState(() => current = next),
                  ),
                );
              },
            ),
          ),
        );

        final finTitle = tester.widget<Text>(find.text('Finance'));
        expect(finTitle.style?.fontSize, 28.0);
        await tester.tap(find.text('Accounts'));
        await tester.pump();
        expect(current, FinancePrimarySection.accounts);

        // Non-Finance DaywellNavBar retains 34dp largeTitle scale
        await tester.pumpWidget(
          _wrapStandard(
            const DaywellNavBar(largeTitle: true, title: 'Tasks'),
          ),
        );
        final stdTitle = tester.widget<Text>(find.text('Tasks'));
        expect(stdTitle.style?.fontSize, 34.0);
      },
    );
  });
}
