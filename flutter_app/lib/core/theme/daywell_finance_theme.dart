import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../shared_foundation.dart';
import 'daywell_theme.dart';

/// Marker [ThemeExtension] identifying a subtree wrapped in
/// [DaywellFinanceTheme].
@immutable
class DaywellFinanceThemeMarker
    extends ThemeExtension<DaywellFinanceThemeMarker> {
  const DaywellFinanceThemeMarker();

  @override
  DaywellFinanceThemeMarker copyWith() => this;

  @override
  DaywellFinanceThemeMarker lerp(
    covariant DaywellFinanceThemeMarker? other,
    double t,
  ) {
    return t < 0.5 ? this : (other ?? this);
  }
}

/// Opt-in, Finance-scoped theme composition wiring Stage 1.1 semantic colors,
/// Stage 1.2 system-sans typography, Stage 1.3 layout/hairline metrics, and
/// classic iOS 15–18 component overrides on top of [DaywellTheme].
class DaywellFinanceTheme {
  const DaywellFinanceTheme._();

  /// Returns `true` when [context] inherits [DaywellFinanceTheme].
  static bool isActive(BuildContext context) {
    return Theme.of(context).extension<DaywellFinanceThemeMarker>() != null;
  }

  /// Builds a light Finance-scoped [ThemeData] without mutating global
  /// [DaywellTheme.light].
  static ThemeData light({double devicePixelRatio = 1.0}) {
    return fromTheme(
      DaywellTheme.light,
      devicePixelRatio: devicePixelRatio,
    );
  }

  /// Builds a dark Finance-scoped [ThemeData] without mutating global
  /// [DaywellTheme.dark].
  static ThemeData dark({double devicePixelRatio = 1.0}) {
    return fromTheme(
      DaywellTheme.dark,
      devicePixelRatio: devicePixelRatio,
    );
  }

  /// Builds a Finance-scoped [ThemeData] matching [brightness].
  static ThemeData forBrightness(
    Brightness brightness, {
    double devicePixelRatio = 1.0,
  }) {
    return fromTheme(
      DaywellTheme.forBrightness(brightness),
      devicePixelRatio: devicePixelRatio,
    );
  }

  /// Derives a Finance-scoped [ThemeData] from the active [context] theme and
  /// display density.
  static ThemeData fromContext(BuildContext context) {
    final outerTheme = Theme.of(context);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ??
        View.maybeOf(context)?.devicePixelRatio ??
        1.0;
    return fromTheme(outerTheme, devicePixelRatio: dpr);
  }

  /// Composes a Finance-scoped [ThemeData] from [base] while preserving
  /// global theme compatibility and light/dark brightness selection.
  static ThemeData fromTheme(
    ThemeData base, {
    double? devicePixelRatio,
  }) {
    final brightness = base.brightness;
    final isDark = brightness == Brightness.dark;
    final baseSemantic = base.extension<DaywellSemanticColors>() ??
        (isDark
            ? const DaywellSemanticColors.dark()
            : const DaywellSemanticColors.light());
    final metrics = base.extension<DaywellLayoutMetrics>() ??
        (isDark
            ? const DaywellLayoutMetrics.dark()
            : const DaywellLayoutMetrics.light());
    final dpr = devicePixelRatio ?? 1.0;
    final hairline = metrics.hairlineForDevicePixelRatio(dpr);

    final semantic = baseSemantic.copyWith(
      canvas: baseSemantic.groupedBackground,
      card: baseSemantic.groupedSecondaryBackground,
      elevated: baseSemantic.groupedElevatedBackground,
      divider: baseSemantic.separator,
      border: baseSemantic.opaqueSeparator,
      textPrimary: baseSemantic.labelPrimary,
      textSecondary: baseSemantic.labelSecondary,
      textMuted: baseSemantic.labelTertiary,
      textDisabled: baseSemantic.labelQuaternary,
    );

    final colorScheme = base.colorScheme.copyWith(
      primary: semantic.tint,
      surface: semantic.groupedBackground,
      surfaceContainerLowest: semantic.groupedSecondaryBackground,
      surfaceContainerLow: semantic.groupedBackground,
      surfaceContainer: semantic.fillTertiary,
      surfaceContainerHigh: semantic.groupedElevatedBackground,
      surfaceContainerHighest: semantic.fillSecondary,
      onSurface: semantic.labelPrimary,
      onSurfaceVariant: semantic.labelSecondary,
      outline: semantic.labelTertiary,
      outlineVariant: semantic.separator,
      error: isDark ? base.colorScheme.error : semantic.destructive,
    );

    final textTheme = buildTextTheme(semantic);
    final typography = Typography.material2021(colorScheme: colorScheme);
    final baseMaterialTextTheme = typography.englishLike.merge(
      isDark ? typography.white : typography.black,
    );
    final mergedTextTheme = baseMaterialTextTheme.merge(textTheme);
    final componentTextTheme = mergedTextTheme.copyWith(
      displayLarge: mergedTextTheme.displayLarge?.copyWith(inherit: false),
      displayMedium: mergedTextTheme.displayMedium?.copyWith(inherit: false),
      displaySmall: mergedTextTheme.displaySmall?.copyWith(inherit: false),
      headlineLarge: mergedTextTheme.headlineLarge?.copyWith(inherit: false),
      headlineMedium: mergedTextTheme.headlineMedium?.copyWith(inherit: false),
      headlineSmall: mergedTextTheme.headlineSmall?.copyWith(inherit: false),
      titleLarge: mergedTextTheme.titleLarge?.copyWith(inherit: false),
      titleMedium: mergedTextTheme.titleMedium?.copyWith(inherit: false),
      titleSmall: mergedTextTheme.titleSmall?.copyWith(inherit: false),
      bodyLarge: mergedTextTheme.bodyLarge?.copyWith(inherit: false),
      bodyMedium: mergedTextTheme.bodyMedium?.copyWith(inherit: false),
      bodySmall: mergedTextTheme.bodySmall?.copyWith(inherit: false),
      labelLarge: mergedTextTheme.labelLarge?.copyWith(inherit: false),
      labelMedium: mergedTextTheme.labelMedium?.copyWith(inherit: false),
      labelSmall: mergedTextTheme.labelSmall?.copyWith(inherit: false),
    );

    final cupertinoTheme = cupertinoThemeFor(
      brightness: brightness,
      colorScheme: colorScheme,
      semantic: semantic,
    );

    final mergedExtensions = Map.of(base.extensions);
    const marker = DaywellFinanceThemeMarker();
    mergedExtensions[DaywellSemanticColors] = semantic;
    mergedExtensions[DaywellLayoutMetrics] = metrics;
    mergedExtensions[DaywellFinanceThemeMarker] = marker;

    return base.copyWith(
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: semantic.groupedBackground,
      canvasColor: semantic.groupedBackground,
      cardColor: semantic.groupedSecondaryBackground,
      dividerColor: semantic.separator,
      disabledColor: semantic.labelQuaternary,
      textTheme: textTheme,
      cupertinoOverrideTheme: cupertinoTheme,
      appBarTheme: _appBarTheme(
        semantic: semantic,
        metrics: metrics,
        textTheme: componentTextTheme,
        hairline: hairline,
      ),
      dividerTheme: _dividerTheme(
        semantic: semantic,
        hairline: hairline,
      ),
      cardTheme: _cardTheme(
        semantic: semantic,
        metrics: metrics,
        hairline: hairline,
      ),
      listTileTheme: _listTileTheme(
        semantic: semantic,
        metrics: metrics,
        textTheme: componentTextTheme,
      ),
      switchTheme: _switchTheme(
        colorScheme: colorScheme,
        semantic: semantic,
        hairline: hairline,
      ),
      inputDecorationTheme: _inputDecorationTheme(
        semantic: semantic,
        metrics: metrics,
        textTheme: componentTextTheme,
        hairline: hairline,
      ),
      dialogTheme: _dialogTheme(
        semantic: semantic,
        metrics: metrics,
        textTheme: componentTextTheme,
        hairline: hairline,
      ),
      bottomSheetTheme: _bottomSheetTheme(
        semantic: semantic,
        metrics: metrics,
      ),
      datePickerTheme: _datePickerTheme(
        colorScheme: colorScheme,
        semantic: semantic,
        metrics: metrics,
        textTheme: componentTextTheme,
        hairline: hairline,
      ),
      timePickerTheme: _timePickerTheme(
        colorScheme: colorScheme,
        semantic: semantic,
        metrics: metrics,
        textTheme: componentTextTheme,
        hairline: hairline,
      ),
      snackBarTheme: _snackBarTheme(
        brightness: brightness,
        semantic: semantic,
        metrics: metrics,
        textTheme: componentTextTheme,
        hairline: hairline,
      ),
      popupMenuTheme: _popupMenuTheme(
        semantic: semantic,
        metrics: metrics,
        textTheme: componentTextTheme,
        hairline: hairline,
      ),
      extensions: mergedExtensions.values,
    );
  }

  /// Builds the Finance system-sans [TextTheme] from Stage 1.2 tokens with
  /// Ethiopic fallbacks and zero bundled fonts.
  static TextTheme buildTextTheme(DaywellSemanticColors semantic) {
    return TextTheme(
      displayLarge: DaywellTypography.largeTitle(color: semantic.labelPrimary),
      displayMedium: DaywellTypography.title1(color: semantic.labelPrimary),
      displaySmall: DaywellTypography.title1(
        color: semantic.labelPrimary,
      ).copyWith(fontWeight: FontWeight.w600),
      headlineLarge: DaywellTypography.title1(color: semantic.labelPrimary),
      headlineMedium: DaywellTypography.title2(color: semantic.labelPrimary),
      headlineSmall: DaywellTypography.title3(color: semantic.labelPrimary),
      titleLarge: DaywellTypography.title3(
        color: semantic.labelPrimary,
      ).copyWith(fontWeight: FontWeight.w600),
      titleMedium: DaywellTypography.headline(color: semantic.labelPrimary),
      titleSmall: DaywellTypography.subhead(
        color: semantic.labelPrimary,
      ).copyWith(fontWeight: FontWeight.w600),
      bodyLarge: DaywellTypography.semanticBody(color: semantic.labelPrimary),
      bodyMedium: DaywellTypography.subhead(color: semantic.labelPrimary),
      bodySmall: DaywellTypography.footnote(color: semantic.labelSecondary),
      labelLarge: DaywellTypography.subhead(
        color: semantic.labelPrimary,
      ).copyWith(fontWeight: FontWeight.w600),
      labelMedium: DaywellTypography.caption1(color: semantic.labelSecondary),
      labelSmall: DaywellTypography.caption2(color: semantic.labelSecondary),
    );
  }

  /// Builds the [CupertinoThemeData] registered in
  /// `ThemeData.cupertinoOverrideTheme` for Finance subtrees.
  static CupertinoThemeData cupertinoThemeFor({
    required Brightness brightness,
    required ColorScheme colorScheme,
    required DaywellSemanticColors semantic,
  }) {
    return CupertinoThemeData(
      brightness: brightness,
      primaryColor: semantic.tint,
      primaryContrastingColor: colorScheme.onPrimary,
      barBackgroundColor: semantic.groupedSecondaryBackground,
      scaffoldBackgroundColor: semantic.groupedBackground,
      textTheme: CupertinoTextThemeData(
        primaryColor: semantic.tint,
        textStyle: DaywellTypography.semanticBody(color: semantic.labelPrimary),
        actionTextStyle: DaywellTypography.semanticBody(color: semantic.tint),
        navTitleTextStyle: DaywellTypography.headline(
          color: semantic.labelPrimary,
        ),
        navLargeTitleTextStyle: DaywellTypography.largeTitle(
          color: semantic.labelPrimary,
        ).copyWith(fontWeight: FontWeight.w700),
        navActionTextStyle: DaywellTypography.semanticBody(
          color: semantic.tint,
        ),
        pickerTextStyle: DaywellTypography.title3(
          color: semantic.labelPrimary,
        ),
        dateTimePickerTextStyle: DaywellTypography.title3(
          color: semantic.labelPrimary,
        ),
      ),
    );
  }

  static AppBarTheme _appBarTheme({
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
    required TextTheme textTheme,
    required double hairline,
  }) {
    final titleStyle = textTheme.titleLarge ??
        DaywellTypography.title3(
          color: semantic.labelPrimary,
        ).copyWith(fontWeight: FontWeight.w600);
    return AppBarTheme(
      backgroundColor: semantic.groupedBackground,
      foregroundColor: semantic.labelPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: metrics.elevationNone,
      scrolledUnderElevation: metrics.elevationNone,
      centerTitle: false,
      titleTextStyle: titleStyle.copyWith(
        color: semantic.labelPrimary,
        inherit: false,
      ),
      iconTheme: IconThemeData(color: semantic.labelPrimary),
      actionsIconTheme: IconThemeData(color: semantic.tint),
      shape: Border(
        bottom: BorderSide(color: semantic.separator, width: hairline),
      ),
    );
  }

  static DividerThemeData _dividerTheme({
    required DaywellSemanticColors semantic,
    required double hairline,
  }) {
    return DividerThemeData(
      color: semantic.separator,
      thickness: hairline,
      space: 1.0,
    );
  }

  static CardThemeData _cardTheme({
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
    required double hairline,
  }) {
    return CardThemeData(
      color: semantic.groupedSecondaryBackground,
      surfaceTintColor: Colors.transparent,
      elevation: metrics.elevationNone,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.cardRadius),
        side: BorderSide(color: semantic.separator, width: hairline),
      ),
    );
  }

  static ListTileThemeData _listTileTheme({
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
    required TextTheme textTheme,
  }) {
    return ListTileThemeData(
      tileColor: Colors.transparent,
      selectedTileColor: semantic.fillTertiary,
      iconColor: semantic.labelSecondary,
      textColor: semantic.labelPrimary,
      contentPadding: metrics.screenHorizontalPadding,
      minVerticalPadding: metrics.spacingSm,
      minTileHeight: metrics.standardRowMinHeight,
      titleTextStyle: textTheme.bodyLarge?.copyWith(
        color: semantic.labelPrimary,
        inherit: false,
      ),
      subtitleTextStyle: textTheme.bodySmall?.copyWith(
        color: semantic.labelSecondary,
        inherit: false,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.groupedSectionRadius),
      ),
    );
  }

  static SwitchThemeData _switchTheme({
    required ColorScheme colorScheme,
    required DaywellSemanticColors semantic,
    required double hairline,
  }) {
    return SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return semantic.labelQuaternary;
        }
        if (states.contains(WidgetState.selected)) {
          return colorScheme.onPrimary;
        }
        return semantic.groupedSecondaryBackground;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return semantic.fillTertiary;
        }
        if (states.contains(WidgetState.selected)) {
          return semantic.tint;
        }
        return semantic.fillPrimary;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return Colors.transparent;
        }
        return semantic.opaqueSeparator;
      }),
      trackOutlineWidth: WidgetStatePropertyAll<double>(hairline),
    );
  }

  static InputDecorationTheme _inputDecorationTheme({
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
    required TextTheme textTheme,
    required double hairline,
  }) {
    OutlineInputBorder buildBorder(Color color, {required double width}) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(metrics.cardRadius),
        borderSide: BorderSide(color: color, width: width),
      );
    }

    return InputDecorationTheme(
      filled: true,
      fillColor: semantic.groupedSecondaryBackground,
      contentPadding: EdgeInsets.symmetric(
        horizontal: metrics.spacingMd,
        vertical: metrics.spacingCompact,
      ),
      labelStyle: textTheme.bodyMedium?.copyWith(
        color: semantic.labelSecondary,
        inherit: false,
      ),
      floatingLabelStyle: textTheme.labelMedium?.copyWith(
        color: semantic.tint,
        inherit: false,
      ),
      hintStyle: textTheme.bodyMedium?.copyWith(
        color: semantic.labelTertiary,
        inherit: false,
      ),
      helperStyle: textTheme.bodySmall?.copyWith(
        color: semantic.labelSecondary,
        inherit: false,
      ),
      errorStyle: textTheme.bodySmall?.copyWith(
        color: semantic.destructive,
        inherit: false,
      ),
      border: buildBorder(semantic.separator, width: hairline),
      enabledBorder: buildBorder(semantic.separator, width: hairline),
      focusedBorder: buildBorder(semantic.tint, width: 1.5),
      errorBorder: buildBorder(semantic.destructive, width: 1.0),
      focusedErrorBorder: buildBorder(semantic.destructive, width: 1.5),
      disabledBorder: buildBorder(semantic.opaqueSeparator, width: hairline),
    );
  }

  static DialogThemeData _dialogTheme({
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
    required TextTheme textTheme,
    required double hairline,
  }) {
    return DialogThemeData(
      backgroundColor: semantic.groupedElevatedBackground,
      surfaceTintColor: Colors.transparent,
      elevation: metrics.elevationNone,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.sheetTopRadius),
        side: BorderSide(color: semantic.separator, width: hairline),
      ),
      titleTextStyle: textTheme.titleLarge?.copyWith(
        color: semantic.labelPrimary,
        inherit: false,
      ),
      contentTextStyle: textTheme.bodyMedium?.copyWith(
        color: semantic.labelSecondary,
        inherit: false,
      ),
    );
  }

  static BottomSheetThemeData _bottomSheetTheme({
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
  }) {
    return BottomSheetThemeData(
      backgroundColor: semantic.groupedElevatedBackground,
      modalBackgroundColor: semantic.groupedElevatedBackground,
      surfaceTintColor: Colors.transparent,
      elevation: metrics.elevationNone,
      showDragHandle: false,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(metrics.sheetTopRadius),
        ),
      ),
    );
  }

  static SnackBarThemeData _snackBarTheme({
    required Brightness brightness,
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
    required TextTheme textTheme,
    required double hairline,
  }) {
    final isDark = brightness == Brightness.dark;
    final bg = isDark
        ? semantic.groupedElevatedBackground
        : SharedDesignTokens.labelPrimaryLight;
    final fg =
        isDark ? semantic.labelPrimary : SharedDesignTokens.labelPrimaryDark;

    return SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: metrics.elevationLow,
      backgroundColor: bg,
      contentTextStyle: textTheme.bodyMedium?.copyWith(
        color: fg,
        inherit: false,
      ),
      actionTextColor: SharedDesignTokens.tintDark,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.cardRadius),
        side: isDark
            ? BorderSide(color: semantic.separator, width: hairline)
            : BorderSide.none,
      ),
    );
  }

  static PopupMenuThemeData _popupMenuTheme({
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
    required TextTheme textTheme,
    required double hairline,
  }) {
    final baseStyle = (textTheme.bodyMedium ?? DaywellTypography.subhead())
        .copyWith(color: semantic.labelPrimary, inherit: false);
    return PopupMenuThemeData(
      color: semantic.groupedElevatedBackground,
      surfaceTintColor: Colors.transparent,
      elevation: metrics.elevationMedium,
      shadowColor: metrics.floatingShadow.isNotEmpty
          ? metrics.floatingShadow.first.color
          : semantic.separator,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.cardRadius),
        side: BorderSide(color: semantic.separator, width: hairline),
      ),
      textStyle: baseStyle,
      labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>((states) {
        if (states.contains(WidgetState.disabled)) {
          return baseStyle.copyWith(color: semantic.labelQuaternary);
        }
        return baseStyle;
      }),
    );
  }

  static ButtonStyle _pickerConfirmButtonStyle(
    DaywellSemanticColors semantic,
  ) {
    return TextButton.styleFrom(
      foregroundColor: semantic.tint,
      minimumSize: const Size(48.0, 48.0),
      tapTargetSize: MaterialTapTargetSize.padded,
      textStyle: DaywellTypography.subhead(
        color: semantic.tint,
      ).copyWith(fontWeight: FontWeight.w600, inherit: false),
    );
  }

  static ButtonStyle _pickerCancelButtonStyle(
    DaywellSemanticColors semantic,
  ) {
    return TextButton.styleFrom(
      foregroundColor: semantic.labelSecondary,
      minimumSize: const Size(48.0, 48.0),
      tapTargetSize: MaterialTapTargetSize.padded,
      textStyle: DaywellTypography.subhead(
        color: semantic.labelSecondary,
      ).copyWith(inherit: false),
    );
  }

  static DatePickerThemeData _datePickerTheme({
    required ColorScheme colorScheme,
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
    required TextTheme textTheme,
    required double hairline,
  }) {
    final WidgetStateProperty<Color?> dayFg =
        WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.disabled)) {
        return semantic.labelQuaternary;
      }
      if (states.contains(WidgetState.selected)) {
        return colorScheme.onPrimary;
      }
      return semantic.labelPrimary;
    });
    final WidgetStateProperty<Color?> dayBg =
        WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.selected)) {
        return semantic.tint;
      }
      return null;
    });
    final WidgetStateProperty<Color?> todayFg =
        WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.selected)) {
        return colorScheme.onPrimary;
      }
      return semantic.tint;
    });
    final WidgetStateProperty<Color?> todayBg =
        WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.selected)) {
        return semantic.tint;
      }
      return Colors.transparent;
    });

    return DatePickerThemeData(
      backgroundColor: semantic.groupedElevatedBackground,
      surfaceTintColor: Colors.transparent,
      elevation: metrics.elevationNone,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.sheetTopRadius),
        side: BorderSide(color: semantic.separator, width: hairline),
      ),
      headerBackgroundColor: semantic.groupedSecondaryBackground,
      headerForegroundColor: semantic.labelPrimary,
      headerHeadlineStyle: textTheme.headlineMedium?.copyWith(
        color: semantic.labelPrimary,
        inherit: false,
      ),
      headerHelpStyle: textTheme.labelMedium?.copyWith(
        color: semantic.labelSecondary,
        inherit: false,
      ),
      weekdayStyle: textTheme.labelMedium?.copyWith(
        color: semantic.labelSecondary,
        inherit: false,
      ),
      dayStyle: textTheme.bodyMedium?.copyWith(inherit: false),
      dayForegroundColor: dayFg,
      dayBackgroundColor: dayBg,
      todayForegroundColor: todayFg,
      todayBackgroundColor: todayBg,
      todayBorder: BorderSide(color: semantic.tint, width: hairline),
      yearStyle: textTheme.bodyMedium?.copyWith(inherit: false),
      yearForegroundColor: dayFg,
      yearBackgroundColor: dayBg,
      dividerColor: semantic.separator,
      confirmButtonStyle: _pickerConfirmButtonStyle(semantic),
      cancelButtonStyle: _pickerCancelButtonStyle(semantic),
    );
  }

  static TimePickerThemeData _timePickerTheme({
    required ColorScheme colorScheme,
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
    required TextTheme textTheme,
    required double hairline,
  }) {
    final WidgetStateColor containerSelectedBg = WidgetStateColor.resolveWith(
      (states) => states.contains(WidgetState.selected)
          ? colorScheme.primaryContainer
          : semantic.fillTertiary,
    );
    final WidgetStateColor containerSelectedFg = WidgetStateColor.resolveWith(
      (states) => states.contains(WidgetState.selected)
          ? semantic.tint
          : semantic.labelPrimary,
    );
    final WidgetStateColor dayPeriodFg = WidgetStateColor.resolveWith(
      (states) => states.contains(WidgetState.selected)
          ? semantic.tint
          : semantic.labelSecondary,
    );
    final WidgetStateColor dialFg = WidgetStateColor.resolveWith(
      (states) => states.contains(WidgetState.selected)
          ? colorScheme.onPrimary
          : semantic.labelPrimary,
    );

    return TimePickerThemeData(
      backgroundColor: semantic.groupedElevatedBackground,
      elevation: metrics.elevationNone,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.sheetTopRadius),
        side: BorderSide(color: semantic.separator, width: hairline),
      ),
      dialBackgroundColor: semantic.fillTertiary,
      dialHandColor: semantic.tint,
      dialTextColor: dialFg,
      dialTextStyle: textTheme.bodyMedium?.copyWith(inherit: false),
      hourMinuteColor: containerSelectedBg,
      hourMinuteTextColor: containerSelectedFg,
      hourMinuteShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.cardRadius),
      ),
      hourMinuteTextStyle: DaywellTypography.withTabularFigures(
        textTheme.displayMedium ?? DaywellTypography.title1(),
      ).copyWith(inherit: false),
      dayPeriodColor: containerSelectedBg,
      dayPeriodTextColor: dayPeriodFg,
      dayPeriodBorderSide: BorderSide(
        color: semantic.separator,
        width: hairline,
      ),
      dayPeriodShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.smallRadius),
      ),
      dayPeriodTextStyle: textTheme.labelLarge?.copyWith(inherit: false),
      entryModeIconColor: semantic.labelSecondary,
      helpTextStyle: textTheme.labelMedium?.copyWith(
        color: semantic.labelSecondary,
        inherit: false,
      ),
      confirmButtonStyle: _pickerConfirmButtonStyle(semantic),
      cancelButtonStyle: _pickerCancelButtonStyle(semantic),
    );
  }
}

/// Applies [DaywellFinanceTheme] exclusively to [child], preserving global
/// [DaywellTheme] for all non-Finance screens.
class FinanceThemeScope extends StatelessWidget {
  final Widget child;
  final ThemeData? baseTheme;
  final double? devicePixelRatio;

  const FinanceThemeScope({
    super.key,
    required this.child,
    this.baseTheme,
    this.devicePixelRatio,
  });

  @override
  Widget build(BuildContext context) {
    final outerTheme = baseTheme ?? Theme.of(context);
    final dpr = devicePixelRatio ??
        MediaQuery.maybeDevicePixelRatioOf(context) ??
        View.maybeOf(context)?.devicePixelRatio ??
        1.0;
    final financeTheme = DaywellFinanceTheme.fromTheme(
      outerTheme,
      devicePixelRatio: dpr,
    );
    return Theme(
      data: financeTheme,
      child: child,
    );
  }
}
