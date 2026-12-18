import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

Widget _wrapTestApp(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  bool useFinanceScope = true,
  double textScale = 1.0,
  double devicePixelRatio = 1.0,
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

  if (useFinanceScope) {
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
  group('Stage 3.1 — DaywellGroupedSection', () {
    testWidgets(
      'Renders title, subtitle, action, hairline separators, and footer across light & dark Finance themes',
      (WidgetTester tester) async {
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          var actionCalls = 0;
          const actionKey = ValueKey<String>('grouped_action');
          const dpr = 3.0;
          final expectedSemantic = mode == ThemeMode.dark
              ? const DaywellSemanticColors.dark()
              : const DaywellSemanticColors.light();

          await tester.pumpWidget(
            _wrapTestApp(
              themeMode: mode,
              devicePixelRatio: dpr,
              DaywellGroupedSection(
                title: 'Recent Accounts',
                subtitle: 'Updated from local offline ledger',
                actionLabel: 'See All',
                actionKey: actionKey,
                onActionPressed: () => actionCalls++,
                footerText: 'Balances reflect ETB accounts only.',
                children: const [
                  DaywellListRow(
                    leadingIcon: DaywellIcons.bank,
                    title: 'CBE Checking',
                    trailingValue: '12,450.00 ETB',
                    showChevron: true,
                  ),
                  DaywellListRow(
                    leadingIcon: DaywellIcons.payments,
                    title: 'Cash Wallet',
                    trailingValue: '850.00 ETB',
                    showChevron: true,
                  ),
                  DaywellListRow(
                    leadingIcon: DaywellIcons.savings,
                    title: 'Emergency Vault',
                    trailingValue: '25,000.00 ETB',
                    showChevron: true,
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Recent Accounts'), findsOneWidget);
          expect(
            find.text('Updated from local offline ledger'),
            findsOneWidget,
          );
          expect(find.text('See All'), findsOneWidget);
          expect(
            find.text('Balances reflect ETB accounts only.'),
            findsOneWidget,
          );
          expect(find.byType(Divider), findsNWidgets(2));

          final titleWidget = tester.widget<Text>(find.text('Recent Accounts'));
          expect(titleWidget.style?.color, expectedSemantic.labelSecondary);

          final subtitleWidget = tester.widget<Text>(
            find.text('Updated from local offline ledger'),
          );
          expect(subtitleWidget.style?.color, expectedSemantic.labelSecondary);

          final dividerWidget = tester.widget<Divider>(
            find.byType(Divider).first,
          );
          expect(dividerWidget.thickness, closeTo(1.0 / dpr, 1e-6));
          expect(dividerWidget.color, expectedSemantic.separator);

          final sectionContainers = tester.widgetList<Container>(
            find.descendant(
              of: find.byType(DaywellGroupedSection),
              matching: find.byType(Container),
            ),
          );
          final sectionContainer = sectionContainers.firstWhere((c) {
            final dec = c.decoration;
            return dec is BoxDecoration && dec.borderRadius != null;
          });
          final boxDec = sectionContainer.decoration! as BoxDecoration;
          expect(boxDec.color, expectedSemantic.groupedSecondaryBackground);
          expect(
            boxDec.borderRadius,
            BorderRadius.circular(SharedDesignTokens.radiusMd),
          );

          final actionSize = tester.getSize(find.byKey(actionKey));
          expect(actionSize.height, greaterThanOrEqualTo(48.0));
          expect(actionSize.width, greaterThanOrEqualTo(48.0));

          await tester.tap(find.byKey(actionKey));
          await tester.pump();
          expect(actionCalls, 1);
        }
      },
    );

    testWidgets(
      'Handles single row, empty children, showSeparators=false, and header semantics',
      (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapTestApp(
              const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DaywellGroupedSection(
                    title: 'Single Item',
                    children: [
                      DaywellListRow(title: 'Only Row'),
                    ],
                  ),
                  SizedBox(height: SharedDesignTokens.spacingMd),
                  DaywellGroupedSection(
                    title: 'No Separators',
                    showSeparators: false,
                    children: [
                      DaywellListRow(title: 'Row A'),
                      DaywellListRow(title: 'Row B'),
                    ],
                  ),
                  SizedBox(height: SharedDesignTokens.spacingMd),
                  DaywellGroupedSection(
                    title: 'Empty Group',
                    footerText: 'Nothing in this section yet.',
                    children: [],
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(Divider), findsNothing);
          expect(find.text('Only Row'), findsOneWidget);
          expect(find.text('Row A'), findsOneWidget);
          expect(find.text('Row B'), findsOneWidget);
          expect(find.text('Nothing in this section yet.'), findsOneWidget);

          final headerSemantics = tester.getSemantics(find.text('Single Item'));
          expect(headerSemantics.hasFlag(SemanticsFlag.isHeader), isTrue);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'Survives 2.0x text scaling on 320dp width and unbounded constraints in light & dark themes',
      (WidgetTester tester) async {
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapTestApp(
              themeMode: mode,
              textScale: 2.0,
              surfaceSize: const Size(320, 640),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DaywellGroupedSection(
                    title: 'Pending Activity & Daily Review',
                    subtitle: 'Long supporting description for mobile width',
                    actionLabel: 'Review All',
                    onActionPressed: () {},
                    children: [
                      DaywellListRow(
                        leadingIcon: DaywellIcons.receipt,
                        title: 'Monthly Electricity Utility Bill',
                        subtitle: 'Utilities · CBE Checking',
                        trailingValue: '-1,420.50 ETB',
                        showChevron: true,
                        onTap: () {},
                      ),
                    ],
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingMd),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DaywellGroupedSection(
                      title: 'Unbounded Header',
                      actionLabel: 'Action',
                      onActionPressed: () {},
                      children: const [
                        DaywellListRow(
                          title: 'Inline Item',
                          trailingValue: '100.00 ETB',
                        ),
                      ],
                    ),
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
  });

  group('Stage 3.1 — DaywellListRow', () {
    testWidgets(
      'Supports leading, title, subtitle, metadata, tabular trailing value, status indicator, chevron, and tap',
      (WidgetTester tester) async {
        var tapped = 0;
        const rowKey = ValueKey<String>('generic_finance_row');
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapTestApp(
              Builder(
                builder: (context) {
                  final semantic = context.daywellColors;
                  return DaywellGroupedSection(
                    separatorIndent:
                        DaywellGroupedSection.leadingIconSeparatorIndent(
                      context,
                    ),
                    children: [
                      DaywellListRow(
                        key: rowKey,
                        leadingIcon: DaywellIcons.personSearch,
                        title: 'Abebe Bikila',
                        subtitle: 'CBE Checking · Transport',
                        supportingText: 'Today · Pending confirmation',
                        trailingValue: '-350.00 ETB',
                        trailingValueColor: semantic.expense,
                        trailingSubtitle: 'Fee 5.00 ETB',
                        statusIndicator: const DaywellStatusBadge(
                          label: 'Needs Review',
                          tone: DaywellStatusTone.warning,
                          compact: true,
                          showIcon: false,
                        ),
                        showChevron: true,
                        onTap: () => tapped++,
                      ),
                    ],
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Abebe Bikila'), findsOneWidget);
          expect(find.text('CBE Checking · Transport'), findsOneWidget);
          expect(find.text('Today · Pending confirmation'), findsOneWidget);
          expect(find.text('-350.00 ETB'), findsOneWidget);
          expect(find.text('Fee 5.00 ETB'), findsOneWidget);
          expect(find.text('Needs Review'), findsOneWidget);
          expect(find.byIcon(DaywellIcons.personSearch), findsOneWidget);
          expect(find.byIcon(DaywellIcons.chevronRight), findsOneWidget);

          final valueText = tester.widget<Text>(find.text('-350.00 ETB'));
          expect(
            valueText.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );

          final rowSize = tester.getSize(find.byKey(rowKey));
          expect(rowSize.height, greaterThanOrEqualTo(48.0));

          final rowSemantics = tester.getSemantics(find.byKey(rowKey));
          expect(rowSemantics.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(rowSemantics.hasFlag(SemanticsFlag.isEnabled), isTrue);

          await tester.tap(find.byKey(rowKey));
          await tester.pump();
          expect(tapped, 1);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'Disabled DaywellListRow blocks taps, attenuates colors, and exposes disabled semantics',
      (WidgetTester tester) async {
        var tapped = 0;
        var longPressed = 0;
        const disabledKey = ValueKey<String>('disabled_row');
        const expectedLight = DaywellSemanticColors.light();
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapTestApp(
              DaywellGroupedSection(
                children: [
                  DaywellListRow(
                    key: disabledKey,
                    leadingIcon: DaywellIcons.lock,
                    title: 'Archived Vault Account',
                    subtitle: 'Locked for editing',
                    trailingValue: '0.00 ETB',
                    showChevron: true,
                    enabled: false,
                    onTap: () => tapped++,
                    onLongPress: () => longPressed++,
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(disabledKey));
          await tester.longPress(find.byKey(disabledKey));
          await tester.pump();
          expect(tapped, 0);
          expect(longPressed, 0);

          final titleText = tester.widget<Text>(
            find.text('Archived Vault Account'),
          );
          expect(titleText.style?.color, expectedLight.labelQuaternary);

          final valueText = tester.widget<Text>(find.text('0.00 ETB'));
          expect(valueText.style?.color, expectedLight.labelQuaternary);

          final iconWidget = tester.widget<Icon>(
            find.byIcon(DaywellIcons.lock),
          );
          expect(iconWidget.color, expectedLight.labelQuaternary);

          final semantics = tester.getSemantics(find.byKey(disabledKey));
          expect(semantics.hasFlag(SemanticsFlag.isEnabled), isFalse);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'Renders custom leading/trailing/accessory widgets and handles 2.0x scale on 320dp without overflow',
      (WidgetTester tester) async {
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapTestApp(
              themeMode: mode,
              textScale: 2.0,
              surfaceSize: const Size(320, 640),
              DaywellGroupedSection(
                children: [
                  DaywellListRow(
                    leading: const Icon(DaywellIcons.transfer),
                    title: 'Transfer Between Accounts',
                    subtitle: 'CBE Checking → Telebirr Wallet',
                    supportingText: 'Includes 5.00 ETB bank service fee',
                    trailingValue: '4,250.00 ETB',
                    statusIndicator: const DaywellStatusBadge(
                      label: 'Matched',
                      tone: DaywellStatusTone.success,
                      compact: true,
                      showIcon: false,
                    ),
                    trailingAccessory: const Icon(DaywellIcons.verified),
                    onTap: () {},
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byIcon(DaywellIcons.verified), findsOneWidget);
        }
      },
    );
  });

  group(
      'Stage 3.1 — Existing Card/Section Compatibility & Non-Finance Isolation',
      () {
    testWidgets(
      'DaywellCard, DaywellSectionHeader, and DaywellSectionContainer preserve non-Finance defaults and support additive options',
      (WidgetTester tester) async {
        var longPressed = 0;
        var containerActionCount = 0;
        const containerActionKey = ValueKey<String>('container_action');

        await tester.pumpWidget(
          _wrapTestApp(
            useFinanceScope: false,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DaywellSectionHeader(
                  title: 'Default Non-Finance Header',
                  subtitle: 'Additive subtitle support',
                  count: 4,
                  actionLabel: 'Edit',
                  onActionPressed: () {},
                  trailing: const Icon(DaywellIcons.info),
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellCard(
                  padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
                  onLongPress: () => longPressed++,
                  semanticLabel: 'Default Card',
                  child: const Text('Standard Card Body'),
                ),
                const SizedBox(height: SharedDesignTokens.spacingMd),
                DaywellSectionContainer(
                  title: 'Container Section',
                  actionLabel: 'Manage',
                  actionKey: containerActionKey,
                  onActionPressed: () => containerActionCount++,
                  headerTrailing: const Icon(DaywellIcons.tune),
                  useCard: true,
                  cardBorderWidth: 0.5,
                  child: const Text('Container Content'),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Default Non-Finance Header'), findsOneWidget);
        expect(find.text('Additive subtitle support'), findsOneWidget);
        expect(find.byIcon(DaywellIcons.info), findsOneWidget);
        expect(find.text('Standard Card Body'), findsOneWidget);
        expect(find.byIcon(DaywellIcons.tune), findsOneWidget);
        expect(find.text('Container Content'), findsOneWidget);

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(
          Theme.of(tester.element(find.byType(DaywellCard).first))
              .scaffoldBackgroundColor,
          SharedDesignTokens.canvasLight,
        );
        expect(scaffold.backgroundColor, isNull);

        final cardMaterials = tester.widgetList<Material>(
          find.descendant(
            of: find.byType(DaywellCard).first,
            matching: find.byType(Material),
          ),
        );
        final cardMat = cardMaterials.first;
        expect(cardMat.color, SharedDesignTokens.cardLight);
        final cardShape = cardMat.shape! as RoundedRectangleBorder;
        expect(cardShape.side.width, 1.0);
        expect(cardShape.side.color, SharedDesignTokens.borderLight);

        await tester.longPress(find.text('Standard Card Body'));
        await tester.tap(find.byKey(containerActionKey));
        await tester.pump();
        expect(longPressed, 1);
        expect(containerActionCount, 1);
      },
    );

    test(
      'Global DaywellTheme remains untouched for non-Finance modules',
      () {
        expect(
          DaywellTheme.light.scaffoldBackgroundColor,
          SharedDesignTokens.canvasLight,
        );
        expect(
          DaywellTheme.dark.scaffoldBackgroundColor,
          SharedDesignTokens.canvasDark,
        );
        expect(
          DaywellTheme.light.textTheme.displaySmall?.fontFamily,
          'serif',
        );
        expect(
          DaywellTheme.light.extension<DaywellFinanceThemeMarker>(),
          isNull,
        );
        expect(
          DaywellTheme.dark.extension<DaywellFinanceThemeMarker>(),
          isNull,
        );
      },
    );
  });
}
