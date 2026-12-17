import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import '../shared_foundation.dart';

/// Screen-independent helper returning the logical-pixel thickness of one
/// physical pixel on the active display.
class DaywellHairline {
  const DaywellHairline._();

  /// Returns `1.0 / devicePixelRatio` for positive finite ratios, falling back
  /// safely to `1.0` for non-positive or non-finite values.
  static double forDevicePixelRatio(double devicePixelRatio) {
    if (!devicePixelRatio.isFinite || devicePixelRatio <= 0.0) {
      return 1.0;
    }
    return 1.0 / devicePixelRatio;
  }

  /// Resolves one physical pixel for [context] from [MediaQuery] or [View],
  /// falling back to `1.0` when no density metric is available.
  static double of(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ??
        View.maybeOf(context)?.devicePixelRatio ??
        1.0;
    return forDevicePixelRatio(dpr);
  }
}

/// Application-wide layout, spacing, radius, touch-target, elevation, and
/// minimal floating-shadow metrics driven by [SharedDesignTokens].
@immutable
class DaywellLayoutMetrics extends ThemeExtension<DaywellLayoutMetrics> {
  static const BoxShadow _lightFloatingShadow = BoxShadow(
    color: SharedDesignTokens.shadowFloatingColorLight,
    offset: Offset(
      SharedDesignTokens.shadowFloatingOffsetX,
      SharedDesignTokens.shadowFloatingOffsetY,
    ),
    blurRadius: SharedDesignTokens.shadowFloatingBlurRadius,
    spreadRadius: SharedDesignTokens.shadowFloatingSpreadRadius,
  );

  static const BoxShadow _darkFloatingShadow = BoxShadow(
    color: SharedDesignTokens.shadowFloatingColorDark,
    offset: Offset(
      SharedDesignTokens.shadowFloatingOffsetX,
      SharedDesignTokens.shadowFloatingOffsetY,
    ),
    blurRadius: SharedDesignTokens.shadowFloatingBlurRadius,
    spreadRadius: SharedDesignTokens.shadowFloatingSpreadRadius,
  );

  final double spacingXxs;
  final double spacingXs;
  final double spacingSm;
  final double spacingCompact;
  final double spacingMd;
  final double spacingComfortable;
  final double spacingLg;
  final double spacingXl;
  final double spacingXxl;

  final double screenMarginHorizontal;
  final double groupedListHorizontalInset;

  final double smallRadius;
  final double groupedSectionRadius;
  final double cardRadius;
  final double sheetTopRadius;
  final double pillRadius;

  final double minTouchTarget;
  final double standardRowMinHeight;
  final double twoLineRowMinHeight;

  final double elevationNone;
  final double elevationLow;
  final double elevationMedium;
  final double elevationHigh;
  final List<BoxShadow> floatingShadow;

  const DaywellLayoutMetrics({
    this.spacingXxs = SharedDesignTokens.spacingXxs,
    this.spacingXs = SharedDesignTokens.spacingXs,
    this.spacingSm = SharedDesignTokens.spacingSm,
    this.spacingCompact = SharedDesignTokens.spacingCompact,
    this.spacingMd = SharedDesignTokens.spacingMd,
    this.spacingComfortable = SharedDesignTokens.spacingComfortable,
    this.spacingLg = SharedDesignTokens.spacingLg,
    this.spacingXl = SharedDesignTokens.spacingXl,
    this.spacingXxl = SharedDesignTokens.spacingXxl,
    this.screenMarginHorizontal =
        SharedDesignTokens.layoutScreenMarginHorizontal,
    this.groupedListHorizontalInset =
        SharedDesignTokens.layoutGroupedListInsetHorizontal,
    this.smallRadius = SharedDesignTokens.layoutSmallRadius,
    this.groupedSectionRadius = SharedDesignTokens.layoutGroupedSectionRadius,
    this.cardRadius = SharedDesignTokens.layoutCardRadius,
    this.sheetTopRadius = SharedDesignTokens.layoutSheetTopRadius,
    this.pillRadius = SharedDesignTokens.layoutPillRadius,
    this.minTouchTarget = SharedDesignTokens.layoutMinTouchTarget,
    this.standardRowMinHeight = SharedDesignTokens.layoutStandardRowMinHeight,
    this.twoLineRowMinHeight = SharedDesignTokens.layoutTwoLineRowMinHeight,
    this.elevationNone = SharedDesignTokens.elevationNone,
    this.elevationLow = SharedDesignTokens.elevationLow,
    this.elevationMedium = SharedDesignTokens.elevationMedium,
    this.elevationHigh = SharedDesignTokens.elevationHigh,
    this.floatingShadow = const <BoxShadow>[_lightFloatingShadow],
  });

  const DaywellLayoutMetrics.light() : this();

  const DaywellLayoutMetrics.dark()
      : this(floatingShadow: const <BoxShadow>[_darkFloatingShadow]);

  /// Flat surfaces carry zero elevation shadows by default.
  List<BoxShadow> get flatShadow => const <BoxShadow>[];

  EdgeInsets get screenHorizontalPadding =>
      EdgeInsets.symmetric(horizontal: screenMarginHorizontal);

  EdgeInsets get groupedListHorizontalPadding =>
      EdgeInsets.symmetric(horizontal: groupedListHorizontalInset);

  double hairlineThickness(BuildContext context) => DaywellHairline.of(context);

  double hairlineForDevicePixelRatio(double devicePixelRatio) =>
      DaywellHairline.forDevicePixelRatio(devicePixelRatio);

  @override
  DaywellLayoutMetrics copyWith({
    double? spacingXxs,
    double? spacingXs,
    double? spacingSm,
    double? spacingCompact,
    double? spacingMd,
    double? spacingComfortable,
    double? spacingLg,
    double? spacingXl,
    double? spacingXxl,
    double? screenMarginHorizontal,
    double? groupedListHorizontalInset,
    double? smallRadius,
    double? groupedSectionRadius,
    double? cardRadius,
    double? sheetTopRadius,
    double? pillRadius,
    double? minTouchTarget,
    double? standardRowMinHeight,
    double? twoLineRowMinHeight,
    double? elevationNone,
    double? elevationLow,
    double? elevationMedium,
    double? elevationHigh,
    List<BoxShadow>? floatingShadow,
  }) {
    return DaywellLayoutMetrics(
      spacingXxs: spacingXxs ?? this.spacingXxs,
      spacingXs: spacingXs ?? this.spacingXs,
      spacingSm: spacingSm ?? this.spacingSm,
      spacingCompact: spacingCompact ?? this.spacingCompact,
      spacingMd: spacingMd ?? this.spacingMd,
      spacingComfortable: spacingComfortable ?? this.spacingComfortable,
      spacingLg: spacingLg ?? this.spacingLg,
      spacingXl: spacingXl ?? this.spacingXl,
      spacingXxl: spacingXxl ?? this.spacingXxl,
      screenMarginHorizontal:
          screenMarginHorizontal ?? this.screenMarginHorizontal,
      groupedListHorizontalInset:
          groupedListHorizontalInset ?? this.groupedListHorizontalInset,
      smallRadius: smallRadius ?? this.smallRadius,
      groupedSectionRadius: groupedSectionRadius ?? this.groupedSectionRadius,
      cardRadius: cardRadius ?? this.cardRadius,
      sheetTopRadius: sheetTopRadius ?? this.sheetTopRadius,
      pillRadius: pillRadius ?? this.pillRadius,
      minTouchTarget: minTouchTarget ?? this.minTouchTarget,
      standardRowMinHeight: standardRowMinHeight ?? this.standardRowMinHeight,
      twoLineRowMinHeight: twoLineRowMinHeight ?? this.twoLineRowMinHeight,
      elevationNone: elevationNone ?? this.elevationNone,
      elevationLow: elevationLow ?? this.elevationLow,
      elevationMedium: elevationMedium ?? this.elevationMedium,
      elevationHigh: elevationHigh ?? this.elevationHigh,
      floatingShadow: floatingShadow ?? this.floatingShadow,
    );
  }

  @override
  DaywellLayoutMetrics lerp(
    covariant DaywellLayoutMetrics? other,
    double t,
  ) {
    if (other is! DaywellLayoutMetrics) {
      return this;
    }
    return DaywellLayoutMetrics(
      spacingXxs: lerpDouble(spacingXxs, other.spacingXxs, t)!,
      spacingXs: lerpDouble(spacingXs, other.spacingXs, t)!,
      spacingSm: lerpDouble(spacingSm, other.spacingSm, t)!,
      spacingCompact: lerpDouble(spacingCompact, other.spacingCompact, t)!,
      spacingMd: lerpDouble(spacingMd, other.spacingMd, t)!,
      spacingComfortable:
          lerpDouble(spacingComfortable, other.spacingComfortable, t)!,
      spacingLg: lerpDouble(spacingLg, other.spacingLg, t)!,
      spacingXl: lerpDouble(spacingXl, other.spacingXl, t)!,
      spacingXxl: lerpDouble(spacingXxl, other.spacingXxl, t)!,
      screenMarginHorizontal: lerpDouble(
        screenMarginHorizontal,
        other.screenMarginHorizontal,
        t,
      )!,
      groupedListHorizontalInset: lerpDouble(
        groupedListHorizontalInset,
        other.groupedListHorizontalInset,
        t,
      )!,
      smallRadius: lerpDouble(smallRadius, other.smallRadius, t)!,
      groupedSectionRadius: lerpDouble(
        groupedSectionRadius,
        other.groupedSectionRadius,
        t,
      )!,
      cardRadius: lerpDouble(cardRadius, other.cardRadius, t)!,
      sheetTopRadius: lerpDouble(sheetTopRadius, other.sheetTopRadius, t)!,
      pillRadius: lerpDouble(pillRadius, other.pillRadius, t)!,
      minTouchTarget: lerpDouble(minTouchTarget, other.minTouchTarget, t)!,
      standardRowMinHeight: lerpDouble(
        standardRowMinHeight,
        other.standardRowMinHeight,
        t,
      )!,
      twoLineRowMinHeight: lerpDouble(
        twoLineRowMinHeight,
        other.twoLineRowMinHeight,
        t,
      )!,
      elevationNone: lerpDouble(elevationNone, other.elevationNone, t)!,
      elevationLow: lerpDouble(elevationLow, other.elevationLow, t)!,
      elevationMedium: lerpDouble(elevationMedium, other.elevationMedium, t)!,
      elevationHigh: lerpDouble(elevationHigh, other.elevationHigh, t)!,
      floatingShadow:
          BoxShadow.lerpList(floatingShadow, other.floatingShadow, t) ??
              const <BoxShadow>[],
    );
  }
}

extension DaywellLayoutMetricsContext on BuildContext {
  DaywellLayoutMetrics get daywellMetrics {
    final ext = Theme.of(this).extension<DaywellLayoutMetrics>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? const DaywellLayoutMetrics.dark()
        : const DaywellLayoutMetrics.light();
  }

  double get daywellHairline => DaywellHairline.of(this);
}
