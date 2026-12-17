import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/ui/widgets/daywell_theme_showcase.dart';

double _relativeLuminance(Color color) {
  double linearize(int channel) {
    final c = channel / 255.0;
    return c <= 0.03928
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * linearize((color.r * 255.0).round() & 0xff) +
      0.7152 * linearize((color.g * 255.0).round() & 0xff) +
      0.0722 * linearize((color.b * 255.0).round() & 0xff);
}

double _contrastRatio(Color fg, Color bg) {
  final l1 = _relativeLuminance(fg);
  final l2 = _relativeLuminance(bg);
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

void main() {
  group('DaywellTheme & ThemeMode Construction', () {
    test('Light and Dark ThemeData use Material 3 and canonical design tokens',
        () {
      final light = DaywellTheme.light;
      final dark = DaywellTheme.dark;

      expect(light.useMaterial3, isTrue);
      expect(dark.useMaterial3, isTrue);
      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);

      expect(light.colorScheme.primary, SharedDesignTokens.primaryEmerald);
      expect(light.colorScheme.onPrimary, SharedDesignTokens.onPrimaryLight);
      expect(
        light.colorScheme.primaryContainer,
        SharedDesignTokens.secondaryMint,
      );
      expect(light.scaffoldBackgroundColor, SharedDesignTokens.canvasLight);
      expect(light.cardColor, SharedDesignTokens.cardLight);

      expect(dark.colorScheme.primary, SharedDesignTokens.primaryDarkMode);
      expect(dark.colorScheme.onPrimary, SharedDesignTokens.onPrimaryDark);
      expect(
        dark.colorScheme.primaryContainer,
        SharedDesignTokens.secondaryMintDark,
      );
      expect(dark.scaffoldBackgroundColor, SharedDesignTokens.canvasDark);
      expect(dark.cardColor, SharedDesignTokens.cardDark);

      expect(DaywellTheme.forBrightness(Brightness.light), same(light));
      expect(DaywellTheme.forBrightness(Brightness.dark), same(dark));

      expect(
        DaywellTheme.resolve(
          ThemeMode.system,
          platformBrightness: Brightness.dark,
        ),
        same(dark),
      );
      expect(
        DaywellTheme.resolve(
          ThemeMode.light,
          platformBrightness: Brightness.dark,
        ),
        same(light),
      );
      expect(
        DaywellTheme.resolve(
          ThemeMode.dark,
          platformBrightness: Brightness.light,
        ),
        same(dark),
      );
    });

    test('DaywellApp defaults to ThemeMode.system and accepts custom ThemeMode',
        () {
      const defaultApp = DaywellApp();
      const darkApp = DaywellApp(themeMode: ThemeMode.dark);
      const lightApp = DaywellApp(themeMode: ThemeMode.light);

      expect(defaultApp.themeMode, ThemeMode.system);
      expect(darkApp.themeMode, ThemeMode.dark);
      expect(lightApp.themeMode, ThemeMode.light);
    });
  });

  group('DaywellSemanticColors ThemeExtension', () {
    test('Both themes register DaywellSemanticColors with canonical values',
        () {
      final lightExt = DaywellTheme.light.extension<DaywellSemanticColors>();
      final darkExt = DaywellTheme.dark.extension<DaywellSemanticColors>();

      expect(lightExt, isNotNull);
      expect(darkExt, isNotNull);

      expect(lightExt!.income, SharedDesignTokens.semanticIncome);
      expect(
        lightExt.incomeContainer,
        SharedDesignTokens.semanticIncomeContainerLight,
      );
      expect(
        lightExt.onIncomeContainer,
        SharedDesignTokens.onSemanticIncomeContainerLight,
      );
      expect(lightExt.expense, SharedDesignTokens.semanticExpense);
      expect(lightExt.transfer, SharedDesignTokens.semanticTransfer);
      expect(lightExt.success, SharedDesignTokens.semanticSuccess);
      expect(lightExt.error, SharedDesignTokens.semanticError);
      expect(lightExt.warning, SharedDesignTokens.semanticWarning);
      expect(lightExt.info, SharedDesignTokens.semanticInfo);
      expect(lightExt.canvas, SharedDesignTokens.canvasLight);

      expect(
        darkExt!.incomeContainer,
        SharedDesignTokens.semanticIncomeContainerDark,
      );
      expect(
        darkExt.onIncomeContainer,
        SharedDesignTokens.onSemanticIncomeContainerDark,
      );
      expect(
        darkExt.expenseContainer,
        SharedDesignTokens.semanticExpenseContainerDark,
      );
      expect(
        darkExt.onExpenseContainer,
        SharedDesignTokens.onSemanticExpenseContainerDark,
      );
      expect(darkExt.canvas, SharedDesignTokens.canvasDark);

      expect(
        lightExt.groupedBackground,
        SharedDesignTokens.groupedBackgroundLight,
      );
      expect(
        lightExt.groupedSecondaryBackground,
        SharedDesignTokens.groupedSecondaryBackgroundLight,
      );
      expect(
        lightExt.groupedElevatedBackground,
        SharedDesignTokens.groupedElevatedBackgroundLight,
      );
      expect(lightExt.separator, SharedDesignTokens.separatorLight);
      expect(lightExt.opaqueSeparator, SharedDesignTokens.opaqueSeparatorLight);
      expect(lightExt.fillPrimary, SharedDesignTokens.fillPrimaryLight);
      expect(lightExt.fillSecondary, SharedDesignTokens.fillSecondaryLight);
      expect(lightExt.fillTertiary, SharedDesignTokens.fillTertiaryLight);
      expect(lightExt.labelPrimary, SharedDesignTokens.labelPrimaryLight);
      expect(lightExt.labelSecondary, SharedDesignTokens.labelSecondaryLight);
      expect(lightExt.labelTertiary, SharedDesignTokens.labelTertiaryLight);
      expect(lightExt.labelQuaternary, SharedDesignTokens.labelQuaternaryLight);
      expect(lightExt.tint, SharedDesignTokens.tintLight);
      expect(lightExt.destructive, SharedDesignTokens.destructiveLight);

      expect(
        darkExt.groupedBackground,
        SharedDesignTokens.groupedBackgroundDark,
      );
      expect(
        darkExt.groupedSecondaryBackground,
        SharedDesignTokens.groupedSecondaryBackgroundDark,
      );
      expect(
        darkExt.groupedElevatedBackground,
        SharedDesignTokens.groupedElevatedBackgroundDark,
      );
      expect(darkExt.separator, SharedDesignTokens.separatorDark);
      expect(darkExt.opaqueSeparator, SharedDesignTokens.opaqueSeparatorDark);
      expect(darkExt.fillPrimary, SharedDesignTokens.fillPrimaryDark);
      expect(darkExt.fillSecondary, SharedDesignTokens.fillSecondaryDark);
      expect(darkExt.fillTertiary, SharedDesignTokens.fillTertiaryDark);
      expect(darkExt.labelPrimary, SharedDesignTokens.labelPrimaryDark);
      expect(darkExt.labelSecondary, SharedDesignTokens.labelSecondaryDark);
      expect(darkExt.labelTertiary, SharedDesignTokens.labelTertiaryDark);
      expect(darkExt.labelQuaternary, SharedDesignTokens.labelQuaternaryDark);
      expect(darkExt.tint, SharedDesignTokens.tintDark);
      expect(darkExt.destructive, SharedDesignTokens.destructiveDark);
    });

    test(
        'Legacy 38-argument DaywellSemanticColors constructor remains backward compatible',
        () {
      const legacy = DaywellSemanticColors(
        income: SharedDesignTokens.semanticIncome,
        onIncome: SharedDesignTokens.onSemanticIncome,
        incomeContainer: SharedDesignTokens.semanticIncomeContainerLight,
        onIncomeContainer: SharedDesignTokens.onSemanticIncomeContainerLight,
        expense: SharedDesignTokens.semanticExpense,
        onExpense: SharedDesignTokens.onSemanticExpense,
        expenseContainer: SharedDesignTokens.semanticExpenseContainerLight,
        onExpenseContainer: SharedDesignTokens.onSemanticExpenseContainerLight,
        transfer: SharedDesignTokens.semanticTransfer,
        onTransfer: SharedDesignTokens.onSemanticTransfer,
        transferContainer: SharedDesignTokens.semanticTransferContainerLight,
        onTransferContainer:
            SharedDesignTokens.onSemanticTransferContainerLight,
        success: SharedDesignTokens.semanticSuccess,
        onSuccess: SharedDesignTokens.onSemanticSuccess,
        successContainer: SharedDesignTokens.semanticSuccessContainerLight,
        onSuccessContainer: SharedDesignTokens.onSemanticSuccessContainerLight,
        error: SharedDesignTokens.semanticError,
        onError: SharedDesignTokens.onSemanticError,
        errorContainer: SharedDesignTokens.semanticErrorContainerLight,
        onErrorContainer: SharedDesignTokens.onSemanticErrorContainerLight,
        warning: SharedDesignTokens.semanticWarning,
        onWarning: SharedDesignTokens.onSemanticWarning,
        warningContainer: SharedDesignTokens.semanticWarningContainerLight,
        onWarningContainer: SharedDesignTokens.onSemanticWarningContainerLight,
        info: SharedDesignTokens.semanticInfo,
        onInfo: SharedDesignTokens.onSemanticInfo,
        infoContainer: SharedDesignTokens.semanticInfoContainerLight,
        onInfoContainer: SharedDesignTokens.onSemanticInfoContainerLight,
        canvas: SharedDesignTokens.canvasLight,
        surfaceSubtle: SharedDesignTokens.surfaceSubtleLight,
        card: SharedDesignTokens.cardLight,
        elevated: SharedDesignTokens.elevatedLight,
        border: SharedDesignTokens.borderLight,
        divider: SharedDesignTokens.dividerLight,
        textPrimary: SharedDesignTokens.textPrimaryLight,
        textSecondary: SharedDesignTokens.textSecondaryLight,
        textMuted: SharedDesignTokens.textMutedLight,
        textDisabled: SharedDesignTokens.textDisabledLight,
      );

      expect(legacy.groupedBackground, legacy.surfaceSubtle);
      expect(legacy.groupedSecondaryBackground, legacy.card);
      expect(legacy.groupedElevatedBackground, legacy.elevated);
      expect(legacy.separator, legacy.divider);
      expect(legacy.opaqueSeparator, legacy.border);
      expect(legacy.fillPrimary, SharedDesignTokens.fillPrimaryLight);
      expect(legacy.fillSecondary, SharedDesignTokens.fillSecondaryLight);
      expect(legacy.fillTertiary, SharedDesignTokens.fillTertiaryLight);
      expect(legacy.labelPrimary, legacy.textPrimary);
      expect(legacy.labelSecondary, legacy.textSecondary);
      expect(legacy.labelTertiary, legacy.textMuted);
      expect(legacy.labelQuaternary, legacy.textDisabled);
      expect(legacy.tint, SharedDesignTokens.tintLight);
      expect(legacy.destructive, legacy.error);
    });

    test('copyWith and lerp behave accurately', () {
      const light = DaywellSemanticColors.light();
      const dark = DaywellSemanticColors.dark();

      final copied = light.copyWith(
        income: SharedDesignTokens.primaryEmerald,
        canvas: SharedDesignTokens.cardLight,
        groupedBackground: SharedDesignTokens.canvasLight,
        tint: SharedDesignTokens.primaryEmeraldDark,
        destructive: SharedDesignTokens.semanticExpense,
      );
      expect(copied.income, SharedDesignTokens.primaryEmerald);
      expect(copied.canvas, SharedDesignTokens.cardLight);
      expect(copied.groupedBackground, SharedDesignTokens.canvasLight);
      expect(copied.tint, SharedDesignTokens.primaryEmeraldDark);
      expect(copied.destructive, SharedDesignTokens.semanticExpense);
      expect(copied.expense, light.expense);
      expect(copied.separator, light.separator);

      final lerpedStart = light.lerp(dark, 0.0);
      final lerpedMid = light.lerp(dark, 0.5);
      final lerpedEnd = light.lerp(dark, 1.0);

      expect(lerpedStart.canvas, light.canvas);
      expect(lerpedEnd.canvas, dark.canvas);
      expect(
        lerpedMid.canvas,
        Color.lerp(light.canvas, dark.canvas, 0.5),
      );
      expect(
        lerpedMid.incomeContainer,
        Color.lerp(light.incomeContainer, dark.incomeContainer, 0.5),
      );
      expect(lerpedStart.groupedBackground, light.groupedBackground);
      expect(lerpedEnd.groupedBackground, dark.groupedBackground);
      expect(
        lerpedMid.groupedBackground,
        Color.lerp(light.groupedBackground, dark.groupedBackground, 0.5),
      );
      expect(
        lerpedMid.separator,
        Color.lerp(light.separator, dark.separator, 0.5),
      );
      expect(
        lerpedMid.fillPrimary,
        Color.lerp(light.fillPrimary, dark.fillPrimary, 0.5),
      );
      expect(
        lerpedMid.labelPrimary,
        Color.lerp(light.labelPrimary, dark.labelPrimary, 0.5),
      );
      expect(
        lerpedMid.tint,
        Color.lerp(light.tint, dark.tint, 0.5),
      );
      expect(
        lerpedMid.destructive,
        Color.lerp(light.destructive, dark.destructive, 0.5),
      );
      expect(light.lerp(null, 0.5), same(light));
    });

    testWidgets('BuildContext.daywellColors resolves registered extension',
        (tester) async {
      late DaywellSemanticColors captured;

      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          darkTheme: DaywellTheme.dark,
          themeMode: ThemeMode.dark,
          home: Builder(
            builder: (context) {
              captured = context.daywellColors;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(captured.canvas, SharedDesignTokens.canvasDark);
      expect(
        captured.errorContainer,
        SharedDesignTokens.semanticErrorContainerDark,
      );
      expect(
        captured.groupedBackground,
        SharedDesignTokens.groupedBackgroundDark,
      );
      expect(captured.tint, SharedDesignTokens.tintDark);
      expect(captured.destructive, SharedDesignTokens.destructiveDark);
    });
  });

  group('DaywellLayoutMetrics ThemeExtension & Physical Hairlines', () {
    test('Both themes register DaywellLayoutMetrics with canonical values', () {
      final lightExt = DaywellTheme.light.extension<DaywellLayoutMetrics>();
      final darkExt = DaywellTheme.dark.extension<DaywellLayoutMetrics>();

      expect(lightExt, isNotNull);
      expect(darkExt, isNotNull);

      for (final metrics in [lightExt!, darkExt!]) {
        expect(metrics.spacingXxs, 2.0);
        expect(metrics.spacingXs, 4.0);
        expect(metrics.spacingSm, 8.0);
        expect(metrics.spacingCompact, 12.0);
        expect(metrics.spacingMd, 16.0);
        expect(metrics.spacingComfortable, 20.0);
        expect(metrics.spacingLg, 24.0);
        expect(metrics.spacingXl, 32.0);
        expect(metrics.spacingXxl, 40.0);

        expect(metrics.screenMarginHorizontal, 16.0);
        expect(metrics.groupedListHorizontalInset, 16.0);
        expect(
          metrics.screenHorizontalPadding,
          const EdgeInsets.symmetric(horizontal: 16.0),
        );
        expect(
          metrics.groupedListHorizontalPadding,
          const EdgeInsets.symmetric(horizontal: 16.0),
        );

        expect(metrics.smallRadius, 8.0);
        expect(metrics.groupedSectionRadius, 12.0);
        expect(metrics.cardRadius, 12.0);
        expect(metrics.sheetTopRadius, 20.0);
        expect(metrics.pillRadius, 9999.0);

        expect(metrics.minTouchTarget, 48.0);
        expect(metrics.standardRowMinHeight, 44.0);
        expect(metrics.twoLineRowMinHeight, 56.0);

        expect(metrics.elevationNone, 0.0);
        expect(metrics.elevationLow, 1.0);
        expect(metrics.elevationMedium, 3.0);
        expect(metrics.elevationHigh, 6.0);
        expect(metrics.flatShadow, isEmpty);
      }

      expect(lightExt.floatingShadow, hasLength(1));
      expect(
        lightExt.floatingShadow.first.color,
        SharedDesignTokens.shadowFloatingColorLight,
      );
      expect(lightExt.floatingShadow.first.offset, const Offset(0.0, 4.0));
      expect(lightExt.floatingShadow.first.blurRadius, 12.0);

      expect(darkExt.floatingShadow, hasLength(1));
      expect(
        darkExt.floatingShadow.first.color,
        SharedDesignTokens.shadowFloatingColorDark,
      );
    });

    test('copyWith and lerp behave accurately on DaywellLayoutMetrics', () {
      const light = DaywellLayoutMetrics.light();
      const dark = DaywellLayoutMetrics.dark();

      final copied = light.copyWith(
        screenMarginHorizontal: 20.0,
        cardRadius: 16.0,
        floatingShadow: const <BoxShadow>[],
      );
      expect(copied.screenMarginHorizontal, 20.0);
      expect(copied.cardRadius, 16.0);
      expect(copied.floatingShadow, isEmpty);
      expect(copied.groupedSectionRadius, light.groupedSectionRadius);

      final lerpedStart = light.lerp(dark, 0.0);
      final lerpedMid = light.lerp(copied, 0.5);
      final lerpedEnd = light.lerp(dark, 1.0);

      expect(
        lerpedStart.floatingShadow.first.color,
        light.floatingShadow.first.color,
      );
      expect(
        lerpedEnd.floatingShadow.first.color,
        dark.floatingShadow.first.color,
      );
      expect(lerpedMid.screenMarginHorizontal, closeTo(18.0, 1e-9));
      expect(lerpedMid.cardRadius, closeTo(14.0, 1e-9));
      expect(light.lerp(null, 0.5), same(light));
    });

    test('DaywellHairline converts devicePixelRatio to 1 physical pixel safely',
        () {
      const dprCases = <(double, double)>[
        (1.0, 1.0),
        (1.5, 1.0 / 1.5),
        (2.0, 0.5),
        (2.625, 1.0 / 2.625),
        (3.0, 1.0 / 3.0),
        (4.0, 0.25),
      ];

      for (final (dpr, expectedThickness) in dprCases) {
        final computed = DaywellHairline.forDevicePixelRatio(dpr);
        expect(
          computed,
          closeTo(expectedThickness, 1e-12),
          reason: 'Expected 1 physical pixel at DPR $dpr',
        );
        expect(
          computed * dpr,
          closeTo(1.0, 1e-12),
          reason: 'Expected 1px * DPR == 1.0 physical pixel at DPR $dpr',
        );
      }

      expect(DaywellHairline.forDevicePixelRatio(0.0), 1.0);
      expect(DaywellHairline.forDevicePixelRatio(-2.0), 1.0);
      expect(DaywellHairline.forDevicePixelRatio(double.nan), 1.0);
      expect(DaywellHairline.forDevicePixelRatio(double.infinity), 1.0);
    });

    testWidgets(
        'BuildContext.daywellMetrics and daywellHairline resolve across brightness and DPR',
        (tester) async {
      late DaywellLayoutMetrics lightMetrics;
      late DaywellLayoutMetrics darkMetrics;
      final measuredHairlines = <double, double>{};

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('metrics-light'),
          theme: DaywellTheme.light,
          darkTheme: DaywellTheme.dark,
          themeMode: ThemeMode.light,
          home: Builder(
            builder: (context) {
              lightMetrics = context.daywellMetrics;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(
        lightMetrics.floatingShadow.first.color,
        SharedDesignTokens.shadowFloatingColorLight,
      );

      for (final dpr in [1.0, 1.5, 2.0, 2.625, 3.0, 4.0]) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('metrics-dark-$dpr'),
            theme: DaywellTheme.light,
            darkTheme: DaywellTheme.dark,
            themeMode: ThemeMode.dark,
            home: MediaQuery(
              data: MediaQueryData(devicePixelRatio: dpr),
              child: Builder(
                builder: (context) {
                  darkMetrics = context.daywellMetrics;
                  measuredHairlines[dpr] = context.daywellHairline;
                  expect(
                    context.daywellMetrics.hairlineThickness(context),
                    closeTo(1.0 / dpr, 1e-12),
                  );
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );

        expect(measuredHairlines[dpr], closeTo(1.0 / dpr, 1e-12));
        expect(
          darkMetrics.floatingShadow.first.color,
          SharedDesignTokens.shadowFloatingColorDark,
        );
      }

      // Global component themes remain preserved for non-Finance screens
      expect(DaywellTheme.light.dividerTheme.thickness, 1.0);
      final bottomSheetShape =
          DaywellTheme.light.bottomSheetTheme.shape as RoundedRectangleBorder;
      expect(
        bottomSheetShape.borderRadius,
        const BorderRadius.vertical(
          top: Radius.circular(SharedDesignTokens.radiusSheet),
        ),
      );
    });
  });

  group('DaywellTypography & Ethiopic Font Fallback', () {
    test('Maps canonical typography tokens and Ethiopic fallbacks cleanly', () {
      final lightText = DaywellTheme.light.textTheme;
      final darkText = DaywellTheme.dark.textTheme;

      expect(
        lightText.displaySmall!.fontSize,
        SharedDesignTokens.typeDisplay.fontSize,
      );
      expect(
        lightText.headlineMedium!.fontSize,
        SharedDesignTokens.typeHeading.fontSize,
      );
      expect(
        lightText.titleMedium!.fontSize,
        SharedDesignTokens.typeTitle.fontSize,
      );
      expect(
        lightText.bodyMedium!.fontSize,
        SharedDesignTokens.typeBody.fontSize,
      );
      expect(
        lightText.bodySmall!.fontSize,
        SharedDesignTokens.typeBodyCompact.fontSize,
      );
      expect(
        lightText.labelMedium!.fontSize,
        SharedDesignTokens.typeLabel.fontSize,
      );
      expect(
        lightText.labelSmall!.fontSize,
        SharedDesignTokens.typeCaption.fontSize,
      );

      expect(lightText.bodyMedium!.color, SharedDesignTokens.textPrimaryLight);
      expect(darkText.bodyMedium!.color, SharedDesignTokens.textPrimaryDark);
      expect(lightText.bodySmall!.color, SharedDesignTokens.textSecondaryLight);
      expect(darkText.bodySmall!.color, SharedDesignTokens.textSecondaryDark);

      // Ethiopic fallback present without forcing Ethiopic-only primary font
      final rawTextTheme = DaywellTypography.buildTextTheme(Brightness.light);
      expect(rawTextTheme.bodyMedium!.fontFamily, isNull);
      expect(
        lightText.bodyMedium!.fontFamily,
        anyOf(isNull, equals('Roboto')),
      );
      expect(
        lightText.bodyMedium!.fontFamilyFallback,
        contains('Noto Sans Ethiopic'),
      );
      expect(
        lightText.displaySmall!.fontFamilyFallback,
        contains('Noto Serif Ethiopic'),
      );

      final hero = DaywellTypography.numericHero();
      expect(hero.fontSize, SharedDesignTokens.typeNumericHero.fontSize);
      expect(hero.fontFeatures, const [FontFeature.tabularFigures()]);

      final bodyNum = DaywellTypography.numericBody();
      expect(bodyNum.fontSize, SharedDesignTokens.typeNumericBody.fontSize);
      expect(bodyNum.fontFeatures, const [FontFeature.tabularFigures()]);

      final mono = DaywellTypography.mono();
      expect(mono.fontSize, SharedDesignTokens.typeMono.fontSize);
      expect(mono.fontFamilyFallback, contains('Noto Sans Ethiopic'));
    });

    test(
        'Stage 1.2 exposes 11 system-sans semantic roles and tabular monetary styles without altering serif roles',
        () {
      // Serif tokens and existing buildTextTheme remain untouched
      expect(SharedDesignTokens.typeDisplay.fontFamilyRole, 'serif');
      expect(SharedDesignTokens.typeHeading.fontFamilyRole, 'serif');
      final textTheme = DaywellTypography.buildTextTheme(Brightness.light);
      expect(textTheme.displaySmall!.fontFamily, 'serif');
      expect(textTheme.headlineMedium!.fontFamily, 'serif');
      expect(textTheme.bodyMedium!.fontSize, 14.0);
      expect(textTheme.labelSmall!.fontSize, 11.0);

      final roles = <(String, TextStyle, double, FontWeight)>[
        ('Large title', DaywellTypography.largeTitle(), 34.0, FontWeight.w400),
        ('Title 1', DaywellTypography.title1(), 28.0, FontWeight.w400),
        ('Title 2', DaywellTypography.title2(), 22.0, FontWeight.w400),
        ('Title 3', DaywellTypography.title3(), 20.0, FontWeight.w400),
        ('Headline', DaywellTypography.headline(), 17.0, FontWeight.w600),
        ('Body', DaywellTypography.semanticBody(), 17.0, FontWeight.w400),
        ('Callout', DaywellTypography.callout(), 16.0, FontWeight.w400),
        ('Subhead', DaywellTypography.subhead(), 15.0, FontWeight.w400),
        ('Footnote', DaywellTypography.footnote(), 13.0, FontWeight.w400),
        ('Caption', DaywellTypography.caption1(), 12.0, FontWeight.w400),
        ('Caption 2', DaywellTypography.caption2(), 11.0, FontWeight.w400),
      ];

      for (final (name, style, expectedSize, expectedWeight) in roles) {
        expect(style.fontSize, expectedSize, reason: '$name fontSize mismatch');
        expect(
          style.fontWeight,
          expectedWeight,
          reason: '$name fontWeight mismatch',
        );
        expect(
          style.fontFamily,
          isNull,
          reason: '$name must use system sans (no bundled font family)',
        );
        expect(
          style.fontFamilyFallback,
          contains('Noto Sans Ethiopic'),
          reason: '$name must retain Ethiopic fallback',
        );
        expect(
          style.fontFeatures,
          isNull,
          reason: '$name prose is non-tabular',
        );
      }

      final amount = DaywellTypography.amountTabular(
        fontWeight: FontWeight.w600,
      );
      expect(amount.fontSize, 17.0);
      expect(amount.fontWeight, FontWeight.w600);
      expect(amount.fontFamily, isNull);
      expect(amount.fontFamilyFallback, contains('Noto Sans Ethiopic'));
      expect(amount.fontFeatures, const [FontFeature.tabularFigures()]);

      final tabularLargeTitle = DaywellTypography.withTabularFigures(
        DaywellTypography.largeTitle(),
      );
      expect(tabularLargeTitle.fontSize, 34.0);
      expect(
        tabularLargeTitle.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });
  });

  group('Material Component Themes & Accessibility Contrast', () {
    test('Registers all centralized Material component themes', () {
      for (final theme in [DaywellTheme.light, DaywellTheme.dark]) {
        expect(theme.appBarTheme.elevation, SharedDesignTokens.elevationNone);
        expect(theme.cardTheme.shape, isA<RoundedRectangleBorder>());
        expect(theme.elevatedButtonTheme.style, isNotNull);
        expect(theme.filledButtonTheme.style, isNotNull);
        expect(theme.outlinedButtonTheme.style, isNotNull);
        expect(theme.textButtonTheme.style, isNotNull);
        expect(theme.inputDecorationTheme.filled, isTrue);
        expect(theme.dialogTheme.shape, isA<RoundedRectangleBorder>());
        expect(theme.bottomSheetTheme.shape, isA<RoundedRectangleBorder>());
        expect(theme.navigationBarTheme.height, isNull);
        expect(theme.chipTheme.backgroundColor, isNotNull);
        expect(
          theme.chipTheme.selectedColor,
          theme.colorScheme.primaryContainer,
        );
        expect(theme.dividerTheme.thickness, 1.0);
        expect(theme.popupMenuTheme.shape, isA<RoundedRectangleBorder>());
        expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
        expect(theme.appBarTheme.titleTextStyle?.inherit, isFalse);
        expect(
          theme.textButtonTheme.style?.textStyle
              ?.resolve(<WidgetState>{})?.inherit,
          isFalse,
        );
        expect(
          theme.elevatedButtonTheme.style?.textStyle
              ?.resolve(<WidgetState>{})?.inherit,
          isFalse,
        );
        expect(
          theme.filledButtonTheme.style?.textStyle
              ?.resolve(<WidgetState>{})?.inherit,
          isFalse,
        );
        expect(
          theme.outlinedButtonTheme.style?.textStyle
              ?.resolve(<WidgetState>{})?.inherit,
          isFalse,
        );
      }
    });

    testWidgets(
      'Theme transitions with MaterialApp AnimatedTheme and buttons do not throw TextStyle inherit mismatch',
      (tester) async {
        Widget buildHarness(ThemeData theme) {
          return MaterialApp(
            theme: theme,
            home: Scaffold(
              appBar: AppBar(title: const Text('Transition')),
              body: Column(
                children: [
                  TextButton(onPressed: () {}, child: const Text('Text')),
                  ElevatedButton(
                    onPressed: () {},
                    child: const Text('Elevated'),
                  ),
                  FilledButton(onPressed: () {}, child: const Text('Filled')),
                  OutlinedButton(
                    onPressed: () {},
                    child: const Text('Outlined'),
                  ),
                ],
              ),
            ),
          );
        }

        await tester.pumpWidget(buildHarness(DaywellTheme.light));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(buildHarness(ThemeData.light()));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(buildHarness(DaywellTheme.dark));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(buildHarness(ThemeData.dark()));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    test('Foreground/background contrast meets WCAG AA requirements', () {
      for (final theme in [DaywellTheme.light, DaywellTheme.dark]) {
        final cs = theme.colorScheme;
        final ext = theme.extension<DaywellSemanticColors>()!;

        final textPairs = <(String, Color, Color)>[
          ('onSurface / canvas', cs.onSurface, ext.canvas),
          ('onSurface / card', cs.onSurface, ext.card),
          ('onSurfaceVariant / canvas', cs.onSurfaceVariant, ext.canvas),
          ('onSurfaceVariant / card', cs.onSurfaceVariant, ext.card),
          ('textSecondary / canvas', ext.textSecondary, ext.canvas),
          ('onPrimary / primary', cs.onPrimary, cs.primary),
          (
            'onPrimaryContainer / primaryContainer',
            cs.onPrimaryContainer,
            cs.primaryContainer,
          ),
          ('onError / error', cs.onError, cs.error),
          ('error / card', cs.error, ext.card),
          (
            'onErrorContainer / errorContainer',
            cs.onErrorContainer,
            cs.errorContainer
          ),
          ('onIncome / income', ext.onIncome, ext.income),
          ('onExpense / expense', ext.onExpense, ext.expense),
          ('onTransfer / transfer', ext.onTransfer, ext.transfer),
          ('onSuccess / success', ext.onSuccess, ext.success),
          ('onWarning / warning', ext.onWarning, ext.warning),
          ('onInfo / info', ext.onInfo, ext.info),
          (
            'onIncomeContainer / incomeContainer',
            ext.onIncomeContainer,
            ext.incomeContainer,
          ),
          (
            'onExpenseContainer / expenseContainer',
            ext.onExpenseContainer,
            ext.expenseContainer,
          ),
          (
            'onTransferContainer / transferContainer',
            ext.onTransferContainer,
            ext.transferContainer,
          ),
          (
            'onSuccessContainer / successContainer',
            ext.onSuccessContainer,
            ext.successContainer,
          ),
          (
            'onErrorContainer / errorContainer (ext)',
            ext.onErrorContainer,
            ext.errorContainer,
          ),
          (
            'onWarningContainer / warningContainer',
            ext.onWarningContainer,
            ext.warningContainer,
          ),
          (
            'onInfoContainer / infoContainer',
            ext.onInfoContainer,
            ext.infoContainer,
          ),
          (
            'chip label / chip background',
            theme.chipTheme.labelStyle!.color!,
            theme.chipTheme.backgroundColor!,
          ),
          (
            'chip selected label / chip selected background',
            theme.chipTheme.secondaryLabelStyle!.color!,
            theme.chipTheme.selectedColor!,
          ),
        ];

        for (final (label, fg, bg) in textPairs) {
          final ratio = _contrastRatio(fg, bg);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason:
                '${theme.brightness.name} $label contrast ${ratio.toStringAsFixed(2)}:1 < 4.5:1',
          );
        }

        // Non-text interactive outline contrast >= 3.0:1
        final outlineOnCard = _contrastRatio(cs.outline, ext.card);
        expect(
          outlineOnCard,
          greaterThanOrEqualTo(3.0),
          reason:
              '${theme.brightness.name} outline on card ${outlineOnCard.toStringAsFixed(2)}:1 < 3.0:1',
        );
      }
    });

    test(
        'Stage 1.1 semantic label, tint, and destructive roles meet WCAG AA on intended surfaces with documented exceptions',
        () {
      const light = DaywellSemanticColors.light();
      const dark = DaywellSemanticColors.dark();

      final compliantLightPairs = <(String, Color, Color)>[
        (
          'labelPrimary / groupedBackground',
          light.labelPrimary,
          light.groupedBackground,
        ),
        (
          'labelPrimary / groupedSecondaryBackground',
          light.labelPrimary,
          light.groupedSecondaryBackground,
        ),
        ('labelPrimary / fillPrimary', light.labelPrimary, light.fillPrimary),
        (
          'labelPrimary / fillSecondary',
          light.labelPrimary,
          light.fillSecondary,
        ),
        ('labelPrimary / fillTertiary', light.labelPrimary, light.fillTertiary),
        (
          'labelSecondary / groupedBackground',
          light.labelSecondary,
          light.groupedBackground,
        ),
        (
          'labelSecondary / groupedSecondaryBackground',
          light.labelSecondary,
          light.groupedSecondaryBackground,
        ),
        (
          'labelSecondary / fillPrimary',
          light.labelSecondary,
          light.fillPrimary,
        ),
        (
          'labelSecondary / fillSecondary',
          light.labelSecondary,
          light.fillSecondary,
        ),
        (
          'labelSecondary / fillTertiary',
          light.labelSecondary,
          light.fillTertiary,
        ),
        (
          'labelTertiary / groupedSecondaryBackground',
          light.labelTertiary,
          light.groupedSecondaryBackground,
        ),
        ('tint / groupedBackground', light.tint, light.groupedBackground),
        (
          'tint / groupedSecondaryBackground',
          light.tint,
          light.groupedSecondaryBackground,
        ),
        ('tint / fillPrimary', light.tint, light.fillPrimary),
        ('tint / fillSecondary', light.tint, light.fillSecondary),
        ('tint / fillTertiary', light.tint, light.fillTertiary),
        (
          'destructive / groupedSecondaryBackground',
          light.destructive,
          light.groupedSecondaryBackground,
        ),
      ];
      for (final (label, fg, bg) in compliantLightPairs) {
        final ratio = _contrastRatio(fg, bg);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: 'Light $label contrast ${ratio.toStringAsFixed(2)}:1 < 4.5:1',
        );
      }

      final compliantDarkPairs = <(String, Color, Color)>[
        (
          'labelPrimary / groupedBackground',
          dark.labelPrimary,
          dark.groupedBackground,
        ),
        (
          'labelPrimary / groupedSecondaryBackground',
          dark.labelPrimary,
          dark.groupedSecondaryBackground,
        ),
        (
          'labelPrimary / groupedElevatedBackground',
          dark.labelPrimary,
          dark.groupedElevatedBackground,
        ),
        ('labelPrimary / fillPrimary', dark.labelPrimary, dark.fillPrimary),
        ('labelPrimary / fillSecondary', dark.labelPrimary, dark.fillSecondary),
        ('labelPrimary / fillTertiary', dark.labelPrimary, dark.fillTertiary),
        (
          'labelSecondary / groupedBackground',
          dark.labelSecondary,
          dark.groupedBackground,
        ),
        (
          'labelSecondary / groupedSecondaryBackground',
          dark.labelSecondary,
          dark.groupedSecondaryBackground,
        ),
        (
          'labelSecondary / groupedElevatedBackground',
          dark.labelSecondary,
          dark.groupedElevatedBackground,
        ),
        ('labelSecondary / fillPrimary', dark.labelSecondary, dark.fillPrimary),
        (
          'labelSecondary / fillSecondary',
          dark.labelSecondary,
          dark.fillSecondary,
        ),
        (
          'labelSecondary / fillTertiary',
          dark.labelSecondary,
          dark.fillTertiary,
        ),
        (
          'labelTertiary / groupedBackground',
          dark.labelTertiary,
          dark.groupedBackground,
        ),
        (
          'labelTertiary / groupedSecondaryBackground',
          dark.labelTertiary,
          dark.groupedSecondaryBackground,
        ),
        (
          'labelTertiary / groupedElevatedBackground',
          dark.labelTertiary,
          dark.groupedElevatedBackground,
        ),
        (
          'labelTertiary / fillSecondary',
          dark.labelTertiary,
          dark.fillSecondary,
        ),
        ('labelTertiary / fillTertiary', dark.labelTertiary, dark.fillTertiary),
        ('tint / groupedBackground', dark.tint, dark.groupedBackground),
        (
          'tint / groupedSecondaryBackground',
          dark.tint,
          dark.groupedSecondaryBackground,
        ),
        (
          'tint / groupedElevatedBackground',
          dark.tint,
          dark.groupedElevatedBackground,
        ),
        ('tint / fillPrimary', dark.tint, dark.fillPrimary),
        ('tint / fillSecondary', dark.tint, dark.fillSecondary),
        ('tint / fillTertiary', dark.tint, dark.fillTertiary),
        (
          'destructive / groupedBackground',
          dark.destructive,
          dark.groupedBackground,
        ),
        (
          'destructive / groupedSecondaryBackground',
          dark.destructive,
          dark.groupedSecondaryBackground,
        ),
        (
          'destructive / groupedElevatedBackground',
          dark.destructive,
          dark.groupedElevatedBackground,
        ),
        ('destructive / fillPrimary', dark.destructive, dark.fillPrimary),
        ('destructive / fillSecondary', dark.destructive, dark.fillSecondary),
        ('destructive / fillTertiary', dark.destructive, dark.fillTertiary),
      ];
      for (final (label, fg, bg) in compliantDarkPairs) {
        final ratio = _contrastRatio(fg, bg);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: 'Dark $label contrast ${ratio.toStringAsFixed(2)}:1 < 4.5:1',
        );
      }

      // Documented contrast exceptions:
      // - E1: labelQuaternary is restricted to disabled controls / decorative marks (< 4.5:1)
      expect(
        _contrastRatio(light.labelQuaternary, light.groupedSecondaryBackground),
        lessThan(4.5),
      );
      expect(
        _contrastRatio(dark.labelQuaternary, dark.groupedSecondaryBackground),
        lessThan(4.5),
      );
      // - E2: Light labelTertiary & destructive sit slightly below 4.5:1 directly on subtleLight (#F2F0E8);
      //       grouped headers on #F2F0E8 must use labelSecondary (verified >= 4.5:1 above).
      expect(
        _contrastRatio(light.labelTertiary, light.groupedBackground),
        lessThan(4.5),
      );
      expect(
        _contrastRatio(light.destructive, light.groupedBackground),
        lessThan(4.5),
      );
      // - E3: Dark labelTertiary inside fillPrimary (#394242) is < 4.5:1; use labelSecondary/labelPrimary.
      expect(
        _contrastRatio(dark.labelTertiary, dark.fillPrimary),
        lessThan(4.5),
      );
    });
  });

  group('DaywellThemeShowcase Widget & Text Scale Verification', () {
    Future<void> pumpShowcase(
      WidgetTester tester, {
      required ThemeMode themeMode,
      double textScale = 1.0,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('showcase-${themeMode.name}-$textScale'),
          theme: DaywellTheme.light,
          darkTheme: DaywellTheme.dark,
          themeMode: themeMode,
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(textScale),
              ),
              child: child!,
            );
          },
          home: const DaywellThemeShowcase(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
    }

    testWidgets('Renders cleanly in light theme at 1.0x text scale',
        (tester) async {
      await pumpShowcase(tester, themeMode: ThemeMode.light, textScale: 1.0);

      expect(tester.takeException(), isNull);
      expect(find.text('Daywell Theme Showcase'), findsOneWidget);
      expect(find.textContaining('Brightness: light'), findsOneWidget);
      expect(find.textContaining('ቀንዎን በአግባቡ ያደራጁ'), findsOneWidget);
      expect(find.text('1,250.00 ETB'), findsOneWidget);
    });

    testWidgets('Renders cleanly in dark theme at 1.0x text scale',
        (tester) async {
      await pumpShowcase(tester, themeMode: ThemeMode.dark, textScale: 1.0);

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Brightness: dark'), findsOneWidget);
      expect(find.text('Primary'), findsOneWidget);
      expect(find.text('Income'), findsOneWidget);
      expect(find.text('Expense'), findsOneWidget);
      expect(find.text('Transfer'), findsOneWidget);
    });

    testWidgets(
        'Handles enlarged 2.0x text scaling without layout overflow in light and dark themes',
        (tester) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await pumpShowcase(tester, themeMode: mode, textScale: 2.0);
        expect(tester.takeException(), isNull);

        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
        'Stage 1.2 showcase specimen renders all 11 roles, Amharic/Ethiopian calendar text, and tabular ETB column in light & dark modes',
        (tester) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await pumpShowcase(tester, themeMode: mode, textScale: 1.0);
        final scrollable = find.byType(Scrollable).first;

        await tester.scrollUntilVisible(
          find.text('Stage 1.2 · Semantic Type Scale & Tabular ETB Specimen'),
          200.0,
          scrollable: scrollable,
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);

        for (final labelPrefix in [
          'Large title · 34 / 42 Regular',
          'Title 1 · 28 / 35 Regular',
          'Title 2 · 22 / 28 Regular',
          'Title 3 · 20 / 26 Regular',
          'Headline · 17 / 24 Semibold',
          'Body · 17 / 24 Regular',
          'Callout · 16 / 22 Regular',
          'Subhead · 15 / 21 Regular',
          'Footnote · 13 / 18 Regular',
          'Caption · 12 / 16 Regular',
          'Caption 2 · 11 / 15 Regular',
        ]) {
          await tester.scrollUntilVisible(
            find.text(labelPrefix),
            160.0,
            scrollable: scrollable,
          );
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.text(labelPrefix), findsOneWidget);
        }

        await tester.scrollUntilVisible(
          find.text('Ethiopian Calendar Formatting Specimen'),
          160.0,
          scrollable: scrollable,
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.textContaining('መስከረም 1, 2019 ዓ.ም.'), findsOneWidget);
        expect(find.textContaining('Pagume 6, 2019 E.C.'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('8,888,888.88 ETB'),
          160.0,
          scrollable: scrollable,
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('1,111,111.11 ETB'), findsOneWidget);
        expect(find.text('8,888,888.88 ETB'), findsOneWidget);
        expect(find.text('+45,670.50 ብር'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Interactive controls, dialog, snackbar, and input work',
        (tester) async {
      await pumpShowcase(tester, themeMode: ThemeMode.light, textScale: 1.0);

      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Open Dialog'),
        200.0,
        scrollable: scrollable,
      );
      await tester.tap(find.text('Open Dialog'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Theme Dialog Preview'), findsOneWidget);
      expect(find.textContaining('መረጃው በትክክል ተቀምጧል።'), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Theme Dialog Preview'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Show SnackBar'),
        200.0,
        scrollable: scrollable,
      );
      await tester.tap(find.text('Show SnackBar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Theme SnackBar preview — ተግባሩ ተጠናቋል።'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byType(TextField).first,
        200.0,
        scrollable: scrollable,
      );
      await tester.enterText(
        find.byType(TextField).first,
        'ሰላም Daywell',
      );
      expect(find.text('ሰላም Daywell'), findsOneWidget);
    });
  });
}
