import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/ui/screens/finance/finance_formatters.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_modal_theme.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

void main() {
  group('DaywellFinanceTheme composition (Stage 1.4)', () {
    test('light and dark themes wire Stage 1.1-1.3 tokens and Cupertino theme',
        () {
      final light = DaywellFinanceTheme.light(devicePixelRatio: 3.0);
      final dark = DaywellFinanceTheme.dark(devicePixelRatio: 2.0);

      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);
      expect(light.extension<DaywellFinanceThemeMarker>(), isNotNull);
      expect(dark.extension<DaywellFinanceThemeMarker>(), isNotNull);

      final lightSem = light.extension<DaywellSemanticColors>()!;
      final darkSem = dark.extension<DaywellSemanticColors>()!;
      expect(light.scaffoldBackgroundColor, lightSem.groupedBackground);
      expect(light.cardColor, lightSem.groupedSecondaryBackground);
      expect(light.dividerColor, lightSem.separator);
      expect(lightSem.canvas, SharedDesignTokens.groupedBackgroundLight);
      expect(
        lightSem.card,
        SharedDesignTokens.groupedSecondaryBackgroundLight,
      );
      expect(
        lightSem.elevated,
        SharedDesignTokens.groupedElevatedBackgroundLight,
      );
      expect(darkSem.canvas, SharedDesignTokens.groupedBackgroundDark);
      expect(
        darkSem.card,
        SharedDesignTokens.groupedSecondaryBackgroundDark,
      );
      expect(
        darkSem.elevated,
        SharedDesignTokens.groupedElevatedBackgroundDark,
      );

      // System-sans scale + Ethiopic fallback (zero bundled fonts)
      expect(light.textTheme.displayLarge?.fontFamily, isNull);
      expect(light.textTheme.titleLarge?.fontFamily, isNull);
      expect(
        light.textTheme.bodyLarge?.fontFamilyFallback,
        contains('Noto Sans Ethiopic'),
      );
      expect(light.textTheme.displayLarge?.fontSize, 34.0);
      expect(light.textTheme.bodyLarge?.fontSize, 17.0);

      // DPR-aware hairline thickness & Stage 1.3 layout metrics
      expect(light.dividerTheme.thickness, closeTo(1.0 / 3.0, 1e-6));
      expect(dark.dividerTheme.thickness, closeTo(0.5, 1e-6));
      expect(light.bottomSheetTheme.showDragHandle, isFalse);
      final lightSheetShape =
          light.bottomSheetTheme.shape! as RoundedRectangleBorder;
      expect(
        lightSheetShape.borderRadius,
        BorderRadius.vertical(
          top: Radius.circular(SharedDesignTokens.layoutSheetTopRadius),
        ),
      );
      final cardShape = light.cardTheme.shape! as RoundedRectangleBorder;
      expect(
        cardShape.borderRadius,
        BorderRadius.circular(SharedDesignTokens.layoutCardRadius),
      );

      // Cupertino override synchronization
      final lightCupertino = light.cupertinoOverrideTheme;
      final darkCupertino = dark.cupertinoOverrideTheme;
      expect(lightCupertino, isA<CupertinoThemeData>());
      expect(lightCupertino?.brightness, Brightness.light);
      expect(lightCupertino?.primaryColor, lightSem.tint);
      expect(
        lightCupertino?.barBackgroundColor,
        lightSem.groupedSecondaryBackground,
      );
      expect(
        lightCupertino?.scaffoldBackgroundColor,
        lightSem.groupedBackground,
      );
      expect(darkCupertino?.brightness, Brightness.dark);
      expect(darkCupertino?.primaryColor, darkSem.tint);
      expect(
        darkCupertino?.scaffoldBackgroundColor,
        darkSem.groupedBackground,
      );
    });

    test('global DaywellTheme remains unmodified', () {
      final globalLight = DaywellTheme.light;
      final globalDark = DaywellTheme.dark;

      expect(globalLight.extension<DaywellFinanceThemeMarker>(), isNull);
      expect(globalDark.extension<DaywellFinanceThemeMarker>(), isNull);
      expect(globalLight.cupertinoOverrideTheme, isNull);
      expect(globalDark.cupertinoOverrideTheme, isNull);
      expect(
        globalLight.scaffoldBackgroundColor,
        SharedDesignTokens.canvasLight,
      );
      expect(globalDark.scaffoldBackgroundColor, SharedDesignTokens.canvasDark);
      expect(globalLight.dividerTheme.thickness, 1.0);
      expect(globalLight.textTheme.titleLarge?.fontFamily, 'serif');
      final globalSheetShape =
          globalLight.bottomSheetTheme.shape! as RoundedRectangleBorder;
      expect(
        globalSheetShape.borderRadius,
        const BorderRadius.vertical(
          top: Radius.circular(SharedDesignTokens.radiusSheet),
        ),
      );
    });

    testWidgets('AnimatedTheme transitions smoothly without inherit mismatches',
        (WidgetTester tester) async {
      ThemeData active = DaywellTheme.light;
      late StateSetter setHostState;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            setHostState = setState;
            return MaterialApp(
              theme: active,
              home: const Scaffold(
                body: Text('Transition Check'),
              ),
            );
          },
        ),
      );

      setHostState(() => active = DaywellFinanceTheme.light());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      setHostState(() => active = DaywellFinanceTheme.dark());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('FinanceThemeScope & Root-Navigator Isolation', () {
    testWidgets('FinanceThemeScope isolates Finance from adjacent non-Finance',
        (WidgetTester tester) async {
      bool? siblingIsFinance;
      Color? siblingScaffold;
      String? siblingTitleFont;

      bool? financeIsFinance;
      Color? financeScaffold;
      String? financeTitleFont;
      double? financeHairline;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 3.0),
          child: MaterialApp(
            theme: DaywellTheme.light,
            home: Row(
              children: [
                Expanded(
                  child: Builder(
                    builder: (ctx) {
                      siblingIsFinance = DaywellFinanceTheme.isActive(ctx);
                      siblingScaffold = Theme.of(ctx).scaffoldBackgroundColor;
                      siblingTitleFont =
                          Theme.of(ctx).textTheme.titleLarge?.fontFamily;
                      return const SizedBox.shrink();
                    },
                  ),
                ),
                Expanded(
                  child: FinanceThemeScope(
                    child: Builder(
                      builder: (ctx) {
                        financeIsFinance = DaywellFinanceTheme.isActive(ctx);
                        financeScaffold = Theme.of(ctx).scaffoldBackgroundColor;
                        financeTitleFont =
                            Theme.of(ctx).textTheme.titleLarge?.fontFamily;
                        financeHairline = Theme.of(ctx).dividerTheme.thickness;
                        return const SizedBox.shrink();
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(siblingIsFinance, isFalse);
      expect(siblingScaffold, SharedDesignTokens.canvasLight);
      expect(siblingTitleFont, 'serif');

      expect(financeIsFinance, isTrue);
      expect(financeScaffold, SharedDesignTokens.groupedBackgroundLight);
      expect(financeTitleFont, isNull);
      expect(financeHairline, closeTo(1.0 / 3.0, 1e-6));
    });

    testWidgets(
        'External Finance bottom sheet inherits FinanceTheme while non-Finance sheet retains global DaywellTheme',
        (WidgetTester tester) async {
      late BuildContext externalCtx;
      bool? financeSheetActive;
      Color? financeSheetBg;
      bool? financeSheetDragHandle;
      bool? nonFinanceSheetActive;
      Color? nonFinanceSheetBg;

      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (ctx) {
                externalCtx = ctx;
                return const Text('External Host');
              },
            ),
          ),
        ),
      );

      // External Finance modal (mirrors QuickCaptureDialog / DashboardView)
      final fFuture = showFinanceModalBottomSheet<void>(
        context: externalCtx,
        builder: (sheetCtx) {
          financeSheetActive = DaywellFinanceTheme.isActive(sheetCtx);
          financeSheetBg = Theme.of(sheetCtx).bottomSheetTheme.backgroundColor;
          financeSheetDragHandle =
              Theme.of(sheetCtx).bottomSheetTheme.showDragHandle;
          return const SizedBox(height: 120, child: Text('Finance Sheet'));
        },
      );
      await tester.pumpAndSettle();
      expect(financeSheetActive, isTrue);
      expect(
        financeSheetBg,
        SharedDesignTokens.groupedElevatedBackgroundDark,
      );
      expect(financeSheetDragHandle, isFalse);
      Navigator.of(externalCtx).pop();
      await fFuture;
      await tester.pumpAndSettle();

      // Non-Finance modal from the exact same external context
      final nfFuture = showModalBottomSheet<void>(
        context: externalCtx,
        builder: (sheetCtx) {
          nonFinanceSheetActive = DaywellFinanceTheme.isActive(sheetCtx);
          nonFinanceSheetBg =
              Theme.of(sheetCtx).bottomSheetTheme.backgroundColor;
          return const SizedBox(height: 120, child: Text('Global Sheet'));
        },
      );
      await tester.pumpAndSettle();
      expect(nonFinanceSheetActive, isFalse);
      expect(nonFinanceSheetBg, SharedDesignTokens.elevatedDark);
      Navigator.of(externalCtx).pop();
      await nfFuture;
      await tester.pumpAndSettle();
    });

    testWidgets(
        'Finance dialogs, pushed routes, and snackbars propagate FinanceTheme without mutating global DaywellTheme',
        (WidgetTester tester) async {
      late BuildContext financeCtx;
      late BuildContext globalCtx;
      bool? routeActive;
      Color? dialogBg;
      bool? globalDialogActive;

      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: Scaffold(
            body: Column(
              children: [
                Builder(
                  builder: (ctx) {
                    globalCtx = ctx;
                    return const Text('Global Node');
                  },
                ),
                FinanceThemeScope(
                  child: Builder(
                    builder: (ctx) {
                      financeCtx = ctx;
                      return const Text('Finance Node');
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // Finance dialog
      final dlgFuture = showFinanceDialog<void>(
        context: financeCtx,
        builder: (ctx) {
          dialogBg = Theme.of(ctx).dialogTheme.backgroundColor;
          return const AlertDialog(title: Text('Finance Dialog'));
        },
      );
      await tester.pumpAndSettle();
      expect(dialogBg, SharedDesignTokens.groupedElevatedBackgroundLight);
      Navigator.of(financeCtx).pop();
      await dlgFuture;
      await tester.pumpAndSettle();

      // Finance pushed MaterialPageRoute
      final routeFuture = pushFinanceRoute<void>(
        context: financeCtx,
        builder: (ctx) {
          routeActive = DaywellFinanceTheme.isActive(ctx);
          return const Scaffold(body: Text('Pushed Finance'));
        },
      );
      await tester.pumpAndSettle();
      expect(routeActive, isTrue);
      Navigator.of(financeCtx).pop();
      await routeFuture;
      await tester.pumpAndSettle();

      // Finance snackbar vs global snackbar shape/theme isolation
      showFinanceSnackBar(financeCtx, message: 'Saved Finance entry');
      await tester.pump();
      expect(find.text('Saved Finance entry'), findsOneWidget);
      ScaffoldMessenger.of(financeCtx).clearSnackBars();
      await tester.pumpAndSettle();

      // Finance confirmation & unsaved-changes dialogs vs global Daywell dialog
      final confirmFuture = showFinanceConfirmationDialog(
        financeCtx,
        title: 'Finance Confirm',
        message: 'Confirm action?',
      );
      await tester.pumpAndSettle();
      final confirmDialogCtx = tester.element(find.byType(AlertDialog));
      expect(DaywellFinanceTheme.isActive(confirmDialogCtx), isTrue);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await confirmFuture, isFalse);

      final unsavedFuture = showFinanceUnsavedChangesDialog(
        financeCtx,
        title: 'Discard?',
        message: 'Unsaved Finance edits.',
      );
      await tester.pumpAndSettle();
      final unsavedDialogCtx = tester.element(find.byType(AlertDialog));
      expect(DaywellFinanceTheme.isActive(unsavedDialogCtx), isTrue);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(await unsavedFuture, DaywellUnsavedChangesAction.discard);

      final globalConfirmFuture = DaywellConfirmationDialog.show(
        globalCtx,
        title: 'Global Confirm',
        message: 'Non-Finance confirmation.',
      );
      await tester.pumpAndSettle();
      final globalConfirmCtx = tester.element(find.byType(AlertDialog));
      expect(DaywellFinanceTheme.isActive(globalConfirmCtx), isFalse);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await globalConfirmFuture, isFalse);
    });

    testWidgets(
        'pickCalendarDate scopes to FinanceTheme inside FinanceThemeScope and retains DaywellTheme outside',
        (WidgetTester tester) async {
      late BuildContext financeCtx;
      late BuildContext globalCtx;

      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: Scaffold(
            body: Column(
              children: [
                Builder(
                  builder: (ctx) {
                    globalCtx = ctx;
                    return const Text('Dashboard Host');
                  },
                ),
                FinanceThemeScope(
                  child: Builder(
                    builder: (ctx) {
                      financeCtx = ctx;
                      return const Text('Finance Host');
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      final initial = CalendarDate(year: 2026, month: 6, day: 15);

      final financePicker = FinanceUiFormatters.pickCalendarDate(
        financeCtx,
        initialDate: initial,
      );
      await tester.pumpAndSettle();
      final financeDialogCtx =
          tester.element(find.byType(DatePickerDialog));
      expect(DaywellFinanceTheme.isActive(financeDialogCtx), isTrue);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await financePicker;

      final globalPicker = FinanceUiFormatters.pickCalendarDate(
        globalCtx,
        initialDate: initial,
      );
      await tester.pumpAndSettle();
      final globalDialogCtx = tester.element(find.byType(DatePickerDialog));
      expect(DaywellFinanceTheme.isActive(globalDialogCtx), isFalse);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await globalPicker;
    });
  });
}
