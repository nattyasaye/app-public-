import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/shared_foundation_core.dart'
    as core;

void main() {
  group('SharedDesignTokens & SharedFoundation Native Verification', () {
    test('Token version and color tokens compile with expected ARGB values',
        () {
      expect(SharedDesignTokens.tokenVersion, '1.1.0');
      expect(SharedDesignTokens.primaryEmerald, const Color(0xFF1B4D3E));
      expect(SharedDesignTokens.primaryDarkMode, const Color(0xFF81C784));
      expect(SharedDesignTokens.secondaryMint, const Color(0xFFE0EFE8));
      expect(SharedDesignTokens.canvasLight, const Color(0xFFFAF9F5));
      expect(SharedDesignTokens.canvasDark, const Color(0xFF121816));
      expect(SharedDesignTokens.semanticIncome, const Color(0xFF10B981));
      expect(SharedDesignTokens.semanticExpense, const Color(0xFFEF4444));
      expect(SharedDesignTokens.semanticTransfer, const Color(0xFF0D9488));

      // Stage 1.1 iOS-inspired semantic color roles (light & dark)
      expect(SharedDesignTokens.tintLight, const Color(0xFF1B4D3E));
      expect(SharedDesignTokens.tintDark, const Color(0xFF81C784));
      expect(
        SharedDesignTokens.groupedBackgroundLight,
        const Color(0xFFF2F0E8),
      );
      expect(
        SharedDesignTokens.groupedBackgroundDark,
        const Color(0xFF121816),
      );
      expect(
        SharedDesignTokens.groupedSecondaryBackgroundLight,
        const Color(0xFFFFFFFF),
      );
      expect(
        SharedDesignTokens.groupedSecondaryBackgroundDark,
        const Color(0xFF1A2320),
      );
      expect(
        SharedDesignTokens.groupedElevatedBackgroundLight,
        const Color(0xFFFFFFFF),
      );
      expect(
        SharedDesignTokens.groupedElevatedBackgroundDark,
        const Color(0xFF212C28),
      );
      expect(SharedDesignTokens.separatorLight, const Color(0xFFE2E3E5));
      expect(SharedDesignTokens.separatorDark, const Color(0xFF39413F));
      expect(SharedDesignTokens.opaqueSeparatorLight, const Color(0xFFE5E7EB));
      expect(SharedDesignTokens.opaqueSeparatorDark, const Color(0xFF2B3A34));
      expect(SharedDesignTokens.fillPrimaryLight, const Color(0xFFE4E6E8));
      expect(SharedDesignTokens.fillPrimaryDark, const Color(0xFF394242));
      expect(SharedDesignTokens.fillSecondaryLight, const Color(0xFFEDEEF0));
      expect(SharedDesignTokens.fillSecondaryDark, const Color(0xFF2F3737));
      expect(SharedDesignTokens.fillTertiaryLight, const Color(0xFFF3F4F5));
      expect(SharedDesignTokens.fillTertiaryDark, const Color(0xFF27302E));
      expect(SharedDesignTokens.labelPrimaryLight, const Color(0xFF111827));
      expect(SharedDesignTokens.labelPrimaryDark, const Color(0xFFF9FAFB));
      expect(SharedDesignTokens.labelSecondaryLight, const Color(0xFF4B5563));
      expect(SharedDesignTokens.labelSecondaryDark, const Color(0xFFCBD5E1));
      expect(SharedDesignTokens.labelTertiaryLight, const Color(0xFF6B7280));
      expect(SharedDesignTokens.labelTertiaryDark, const Color(0xFF9CA3AF));
      expect(SharedDesignTokens.labelQuaternaryLight, const Color(0xFF9CA3AF));
      expect(SharedDesignTokens.labelQuaternaryDark, const Color(0xFF5C6B64));
      expect(SharedDesignTokens.destructiveLight, const Color(0xFFDC2626));
      expect(SharedDesignTokens.destructiveDark, const Color(0xFFFECACA));
    });

    test(
        'Typography tokens resolve TextStyle and tabularFigures FontFeature accurately',
        () {
      expect(SharedDesignTokens.typeDisplay.fontSize, 28.0);
      expect(SharedDesignTokens.typeDisplay.lineHeight, 36.0);
      expect(
        SharedDesignTokens.typeDisplay.height,
        closeTo(36.0 / 28.0, 1e-9),
      );
      expect(SharedDesignTokens.typeDisplay.fontWeight, FontWeight.w700);
      expect(SharedDesignTokens.typeDisplay.tabularFigures, isFalse);

      final displayStyle = SharedDesignTokens.typeDisplay.toTextStyle(
        color: SharedDesignTokens.textPrimaryLight,
      );
      expect(displayStyle.fontFeatures, isNull);
      expect(displayStyle.color, SharedDesignTokens.textPrimaryLight);

      final heroNumericStyle = SharedDesignTokens.typeNumericHero.toTextStyle();
      expect(SharedDesignTokens.typeNumericHero.tabularFigures, isTrue);
      expect(
        heroNumericStyle.fontFeatures,
        const [FontFeature.tabularFigures()],
      );

      final bodyNumericStyle = SharedDesignTokens.typeNumericBody.toTextStyle();
      expect(
        bodyNumericStyle.fontFeatures,
        const [FontFeature.tabularFigures()],
      );

      final monoStyle = SharedDesignTokens.typeMono.toTextStyle();
      expect(
        monoStyle.fontFeatures,
        const [FontFeature.tabularFigures()],
      );

      // Preserve existing serif editorial roles
      expect(SharedDesignTokens.typeDisplay.fontFamilyRole, 'serif');
      expect(SharedDesignTokens.typeHeading.fontFamilyRole, 'serif');
      expect(SharedDesignTokens.typeBody.fontSize, 14.0);
      expect(SharedDesignTokens.typeCaption.fontSize, 11.0);
      expect(SharedDesignTokens.typeCaption.fontWeight, FontWeight.w500);

      // Stage 1.2 iOS-inspired semantic type scale (system sans + tabular monetary style)
      final stage12Expectations = <(
        SharedTextStyleToken token,
        double size,
        double lineHeight,
        FontWeight weight,
        bool tabular,
      )>[
        (SharedDesignTokens.typeLargeTitle, 34.0, 42.0, FontWeight.w400, false),
        (SharedDesignTokens.typeTitle1, 28.0, 35.0, FontWeight.w400, false),
        (SharedDesignTokens.typeTitle2, 22.0, 28.0, FontWeight.w400, false),
        (SharedDesignTokens.typeTitle3, 20.0, 26.0, FontWeight.w400, false),
        (SharedDesignTokens.typeHeadline, 17.0, 24.0, FontWeight.w600, false),
        (
          SharedDesignTokens.typeSemanticBody,
          17.0,
          24.0,
          FontWeight.w400,
          false
        ),
        (SharedDesignTokens.typeCallout, 16.0, 22.0, FontWeight.w400, false),
        (SharedDesignTokens.typeSubhead, 15.0, 21.0, FontWeight.w400, false),
        (SharedDesignTokens.typeFootnote, 13.0, 18.0, FontWeight.w400, false),
        (SharedDesignTokens.typeCaption1, 12.0, 16.0, FontWeight.w400, false),
        (SharedDesignTokens.typeCaption2, 11.0, 15.0, FontWeight.w400, false),
        (
          SharedDesignTokens.typeAmountTabular,
          17.0,
          24.0,
          FontWeight.w400,
          true
        ),
      ];

      for (final (token, size, lh, weight, tabular) in stage12Expectations) {
        expect(token.fontSize, size);
        expect(token.lineHeight, lh);
        expect(token.fontWeight, weight);
        expect(token.fontFamilyRole, 'sans');
        expect(token.tabularFigures, tabular);
        final style = token.toTextStyle();
        expect(
          style.fontFeatures,
          tabular ? const [FontFeature.tabularFigures()] : isNull,
        );
      }
    });

    test(
        'Spacing, radii, layout metrics, shadows, elevation, and breakpoints match canonical tokens',
        () {
      expect(SharedDesignTokens.spacingXxs, 2.0);
      expect(SharedDesignTokens.spacingXs, 4.0);
      expect(SharedDesignTokens.spacingSm, 8.0);
      expect(SharedDesignTokens.spacingCompact, 12.0);
      expect(SharedDesignTokens.spacingMd, 16.0);
      expect(SharedDesignTokens.spacingComfortable, 20.0);
      expect(SharedDesignTokens.spacingLg, 24.0);
      expect(SharedDesignTokens.spacingXl, 32.0);
      expect(SharedDesignTokens.spacingXxl, 40.0);

      expect(SharedDesignTokens.radiusSm, 8.0);
      expect(SharedDesignTokens.radiusMd, 12.0);
      expect(SharedDesignTokens.radiusLg, 16.0);
      expect(SharedDesignTokens.radiusXl, 20.0);
      expect(SharedDesignTokens.radiusSheet, 24.0);
      expect(SharedDesignTokens.radiusFull, 9999.0);

      expect(SharedDesignTokens.layoutScreenMarginHorizontal, 16.0);
      expect(SharedDesignTokens.layoutGroupedListInsetHorizontal, 16.0);
      expect(SharedDesignTokens.layoutSmallRadius, 8.0);
      expect(SharedDesignTokens.layoutGroupedSectionRadius, 12.0);
      expect(SharedDesignTokens.layoutCardRadius, 12.0);
      expect(SharedDesignTokens.layoutSheetTopRadius, 20.0);
      expect(SharedDesignTokens.layoutPillRadius, 9999.0);
      expect(SharedDesignTokens.layoutMinTouchTarget, 48.0);
      expect(SharedDesignTokens.layoutStandardRowMinHeight, 44.0);
      expect(SharedDesignTokens.layoutTwoLineRowMinHeight, 56.0);

      expect(SharedDesignTokens.elevationNone, 0.0);
      expect(SharedDesignTokens.elevationLow, 1.0);
      expect(SharedDesignTokens.elevationMedium, 3.0);
      expect(SharedDesignTokens.elevationHigh, 6.0);

      expect(
        SharedDesignTokens.shadowFloatingColorLight,
        const Color(0x14111827),
      );
      expect(
        SharedDesignTokens.shadowFloatingColorDark,
        const Color(0x3D090D16),
      );
      expect(SharedDesignTokens.shadowFloatingOpacityLight, 0.08);
      expect(SharedDesignTokens.shadowFloatingOpacityDark, 0.24);
      expect(SharedDesignTokens.shadowFloatingOffsetX, 0.0);
      expect(SharedDesignTokens.shadowFloatingOffsetY, 4.0);
      expect(SharedDesignTokens.shadowFloatingBlurRadius, 12.0);
      expect(SharedDesignTokens.shadowFloatingSpreadRadius, 0.0);

      expect(SharedDesignTokens.breakpointMedium, 600.0);
      expect(SharedDesignTokens.breakpointExpanded, 840.0);
      expect(SharedDesignTokens.breakpointMaxContentWidth, 720.0);
      expect(SharedDesignTokens.breakpointMaxWideWidth, 1120.0);
    });

    test('Pure-Dart core foundation exports rules and clean seed state', () {
      expect(core.SharedBusinessRules.currencyCode, 'ETB');
      expect(core.CanonicalSeedDatabase.schemaVersion, 5);
      final seedState = core.CanonicalSeedDatabase.state;
      expect(seedState['accounts'], isEmpty);
      expect((seedState['categories'] as List).length, 11);
      expect(core.KnownSeedIds.isKnownSeedId('acc-cbe'), isTrue);
      expect(core.KnownSeedIds.isKnownSeedId('user-real-acc'), isFalse);

      // Re-exported through shared_foundation.dart for UI compatibility
      expect(SharedBusinessRules.currencyCode, 'ETB');
      expect(CanonicalSeedDatabase.schemaVersion, 5);
    });
  });
}
