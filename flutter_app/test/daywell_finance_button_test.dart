import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

Widget _wrapFinanceButtonHost(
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
  group('Stage 3.2 — DaywellButton.finance variants & tokens', () {
    testWidgets(
      'Renders all 5 variants across light and dark Finance themes with >=48dp touch targets',
      (WidgetTester tester) async {
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          final isDark = mode == ThemeMode.dark;
          final financeTheme =
              isDark ? DaywellFinanceTheme.dark() : DaywellFinanceTheme.light();
          final semantic = financeTheme.extension<DaywellSemanticColors>()!;
          final tapped = <DaywellFinanceButtonVariant>[];

          await tester.pumpWidget(
            _wrapFinanceButtonHost(
              themeMode: mode,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final variant in DaywellFinanceButtonVariant.values)
                    Padding(
                      padding: const EdgeInsets.only(
                        bottom: SharedDesignTokens.spacingSm,
                      ),
                      child: DaywellButton.finance(
                        key: ValueKey<String>('btn_${variant.name}'),
                        label: 'Action ${variant.name}',
                        variant: variant,
                        onPressed: () => tapped.add(variant),
                      ),
                    ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();

          for (final variant in DaywellFinanceButtonVariant.values) {
            final finder = find.byKey(ValueKey<String>('btn_${variant.name}'));
            expect(finder, findsOneWidget);

            final size = tester.getSize(finder);
            expect(size.width, greaterThanOrEqualTo(48.0));
            expect(size.height, greaterThanOrEqualTo(48.0));

            if (variant == DaywellFinanceButtonVariant.plain) {
              final textBtn = tester.widget<TextButton>(
                find.descendant(of: finder, matching: find.byType(TextButton)),
              );
              expect(
                textBtn.style?.backgroundColor?.resolve(<WidgetState>{}),
                Colors.transparent,
              );
              expect(
                textBtn.style?.foregroundColor?.resolve(<WidgetState>{}),
                semantic.tint,
              );
            } else {
              final filledBtn = tester.widget<FilledButton>(
                find.descendant(
                  of: finder,
                  matching: find.byType(FilledButton),
                ),
              );
              final bg =
                  filledBtn.style?.backgroundColor?.resolve(<WidgetState>{});
              final fg =
                  filledBtn.style?.foregroundColor?.resolve(<WidgetState>{});
              switch (variant) {
                case DaywellFinanceButtonVariant.filled:
                  expect(bg, semantic.tint);
                  expect(fg, financeTheme.colorScheme.onPrimary);
                case DaywellFinanceButtonVariant.tinted:
                  expect(bg, financeTheme.colorScheme.primaryContainer);
                  expect(fg, semantic.tint);
                case DaywellFinanceButtonVariant.gray:
                  expect(
                    bg,
                    isDark
                        ? semantic.fillSecondary
                        : semantic.fillSecondary.withValues(alpha: 0.78),
                  );
                  expect(fg, semantic.labelPrimary);
                case DaywellFinanceButtonVariant.destructive:
                  expect(bg, semantic.errorContainer);
                  expect(fg, semantic.onErrorContainer);
                case DaywellFinanceButtonVariant.plain:
                  break;
              }
            }

            await tester.tap(finder);
            await tester.pump();
          }

          expect(tapped, DaywellFinanceButtonVariant.values);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'Supports large, medium, small sizes, leading/trailing icons, and fullWidth',
      (WidgetTester tester) async {
        var smallTapped = 0;

        await tester.pumpWidget(
          _wrapFinanceButtonHost(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DaywellButton.finance(
                  key: const ValueKey<String>('size_large'),
                  label: 'Record Entry',
                  size: DaywellFinanceButtonSize.large,
                  leadingIcon: DaywellIcons.add,
                  trailingIcon: DaywellIcons.chevronRight,
                  fullWidth: true,
                  onPressed: () {},
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellButton.finance(
                  key: const ValueKey<String>('size_medium'),
                  label: 'Review Draft',
                  size: DaywellFinanceButtonSize.medium,
                  leadingIcon: DaywellIcons.sms,
                  onPressed: () {},
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellButton.finance(
                  key: const ValueKey<String>('size_small'),
                  label: 'Filter',
                  size: DaywellFinanceButtonSize.small,
                  variant: DaywellFinanceButtonVariant.tinted,
                  trailingIcon: DaywellIcons.chevronRight,
                  onPressed: () => smallTapped++,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final largeMaterialSize = tester.getSize(
          find.descendant(
            of: find.byKey(const ValueKey<String>('size_large')),
            matching: find.byType(Material),
          ),
        );
        final mediumMaterialSize = tester.getSize(
          find.descendant(
            of: find.byKey(const ValueKey<String>('size_medium')),
            matching: find.byType(Material),
          ),
        );
        final smallMaterialSize = tester.getSize(
          find.descendant(
            of: find.byKey(const ValueKey<String>('size_small')),
            matching: find.byType(Material),
          ),
        );
        final smallTapSize =
            tester.getSize(find.byKey(const ValueKey<String>('size_small')));

        expect(largeMaterialSize.height, greaterThanOrEqualTo(52.0));
        expect(mediumMaterialSize.height, greaterThanOrEqualTo(48.0));
        expect(smallMaterialSize.height, lessThan(48.0));
        expect(smallTapSize.height, greaterThanOrEqualTo(48.0));
        expect(smallTapSize.width, greaterThanOrEqualTo(48.0));

        // Full-width spans scaffold body width minus 16dp horizontal padding x2.
        expect(largeMaterialSize.width, greaterThan(smallMaterialSize.width));

        expect(find.byIcon(DaywellIcons.add), findsOneWidget);
        expect(find.byIcon(DaywellIcons.sms), findsOneWidget);
        expect(find.byIcon(DaywellIcons.chevronRight), findsNWidgets(2));

        await tester.tap(find.byKey(const ValueKey<String>('size_small')));
        await tester.pump();
        expect(smallTapped, 1);
      },
    );
  });

  group('Stage 3.2 — Disabled, loading, semantics & tooltip states', () {
    testWidgets(
      'Handles disabled (onPressed: null and enabled: false) and suppresses loading callbacks',
      (WidgetTester tester) async {
        var disabledCount = 0;
        var loadingCount = 0;
        const lightSemantic = DaywellSemanticColors.light();
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapFinanceButtonHost(
              Column(
                children: [
                  const DaywellButton.finance(
                    key: ValueKey<String>('null_callback'),
                    label: 'Null Callback',
                    onPressed: null,
                  ),
                  DaywellButton.finance(
                    key: const ValueKey<String>('enabled_false'),
                    label: 'Disabled Flag',
                    enabled: false,
                    variant: DaywellFinanceButtonVariant.destructive,
                    onPressed: () => disabledCount++,
                  ),
                  const DaywellButton.finance(
                    key: ValueKey<String>('plain_disabled'),
                    label: 'Plain Disabled',
                    variant: DaywellFinanceButtonVariant.plain,
                    enabled: false,
                  ),
                  DaywellButton.finance(
                    key: const ValueKey<String>('loading_btn'),
                    label: 'Saving Transfer',
                    isLoading: true,
                    leadingIcon: DaywellIcons.transfer,
                    trailingIcon: DaywellIcons.chevronRight,
                    onPressed: () => loadingCount++,
                  ),
                  DaywellButton.finance(
                    key: const ValueKey<String>('tooltip_btn'),
                    label: 'Inspect',
                    semanticLabel: 'Inspect ledger entry',
                    tooltip: 'Open transaction details',
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          );
          await tester.pump();

          final enabledFalseWidget = tester.widget<FilledButton>(
            find.descendant(
              of: find.byKey(const ValueKey<String>('enabled_false')),
              matching: find.byType(FilledButton),
            ),
          );
          expect(
            enabledFalseWidget.style?.backgroundColor?.resolve(<WidgetState>{}),
            lightSemantic.fillTertiary,
          );
          expect(
            enabledFalseWidget.style?.foregroundColor?.resolve(<WidgetState>{}),
            lightSemantic.labelQuaternary,
          );

          final plainDisabledWidget = tester.widget<TextButton>(
            find.descendant(
              of: find.byKey(const ValueKey<String>('plain_disabled')),
              matching: find.byType(TextButton),
            ),
          );
          expect(
            plainDisabledWidget.style?.backgroundColor
                ?.resolve(<WidgetState>{}),
            Colors.transparent,
          );
          expect(
            plainDisabledWidget.style?.foregroundColor
                ?.resolve(<WidgetState>{}),
            lightSemantic.labelQuaternary,
          );

          // Loading keeps enabled primary surface and hides icons for spinner.
          final loadingBtnWidget = tester.widget<FilledButton>(
            find.descendant(
              of: find.byKey(const ValueKey<String>('loading_btn')),
              matching: find.byType(FilledButton),
            ),
          );
          expect(
            loadingBtnWidget.style?.backgroundColor?.resolve(<WidgetState>{}),
            lightSemantic.tint,
          );
          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          expect(find.byIcon(DaywellIcons.transfer), findsNothing);
          expect(find.byIcon(DaywellIcons.chevronRight), findsNothing);

          await tester.tap(find.byKey(const ValueKey<String>('enabled_false')));
          await tester.tap(find.byKey(const ValueKey<String>('loading_btn')));
          await tester.pump();
          expect(disabledCount, 0);
          expect(loadingCount, 0);

          final loadingSemantics = tester
              .getSemantics(find.byKey(const ValueKey<String>('loading_btn')))
              .getSemanticsData();
          expect(loadingSemantics.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(loadingSemantics.hasFlag(SemanticsFlag.isEnabled), isFalse);
          expect(loadingSemantics.label, 'Saving Transfer, loading');

          final tooltipNode = tester.getSemantics(
            find.byKey(const ValueKey<String>('tooltip_btn')),
          );
          final tooltipData = tooltipNode.getSemanticsData();
          expect(tooltipData.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(tooltipData.hasAction(SemanticsAction.tap), isTrue);
          expect(tooltipData.label, 'Inspect ledger entry');
          expect(find.byType(Tooltip), findsOneWidget);
          final tooltipWidget = tester.widget<Tooltip>(find.byType(Tooltip));
          expect(tooltipWidget.message, 'Open transaction details');
        } finally {
          handle.dispose();
        }
      },
    );
  });

  group('Stage 3.2 — Narrow viewport, text scaling & isolation', () {
    testWidgets(
      'Handles 320dp width and 2.0x text scale across variants without overflow',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _wrapFinanceButtonHost(
            surfaceSize: const Size(320, 640),
            textScale: 2.0,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final variant in DaywellFinanceButtonVariant.values)
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: SharedDesignTokens.spacingSm,
                    ),
                    child: DaywellButton.finance(
                      label: 'Confirm Ethiopian Birr Settlement Action',
                      variant: variant,
                      size: DaywellFinanceButtonSize.large,
                      fullWidth: true,
                      leadingIcon: DaywellIcons.checkCircle,
                      onPressed: () {},
                    ),
                  ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Supports AnimatedTheme transitions and keeps non-Finance DaywellButton & DaywellTheme unchanged',
      (WidgetTester tester) async {
        ThemeData activeTheme = DaywellTheme.light;
        late StateSetter setHostState;
        String? nonFinanceTitleFont;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return Theme(
                  data: activeTheme,
                  child: Scaffold(
                    body: Column(
                      children: [
                        Builder(
                          builder: (innerCtx) {
                            nonFinanceTitleFont = Theme.of(innerCtx)
                                .textTheme
                                .titleLarge
                                ?.fontFamily;
                            return const DaywellButton(
                              key: ValueKey<String>('standard_btn'),
                              label: 'Standard Non-Finance',
                              onPressed: null,
                            );
                          },
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingSm),
                        FinanceThemeScope(
                          child: DaywellButton.finance(
                            key: const ValueKey<String>('finance_btn'),
                            label: 'Finance Action',
                            variant: DaywellFinanceButtonVariant.tinted,
                            onPressed: () {},
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(nonFinanceTitleFont, 'serif');

        // Animate theme transition from DaywellTheme.light to dark.
        setHostState(() {
          activeTheme = DaywellTheme.dark;
        });
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        expect(nonFinanceTitleFont, 'serif');
        expect(
          find.byKey(const ValueKey<String>('standard_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('finance_btn')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Preserves DaywellButton legacy constructor compatibility with enabled: false',
      (WidgetTester tester) async {
        var tapped = 0;

        await tester.pumpWidget(
          _wrapFinanceButtonHost(
            wrapInFinanceScope: false,
            DaywellButton(
              key: const ValueKey<String>('legacy_disabled'),
              label: 'Legacy Disabled',
              variant: DaywellButtonVariant.secondary,
              enabled: false,
              onPressed: () => tapped++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('legacy_disabled')));
        await tester.pump();
        expect(tapped, 0);
      },
    );
  });
}
