import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  configureSqliteForHostTests();

  Future<BuildContext> pumpHost(
    WidgetTester tester, {
    required ThemeData theme,
    bool wrapInFinanceScope = false,
    FakeViewPadding padding = FakeViewPadding.zero,
    FakeViewPadding viewInsets = FakeViewPadding.zero,
    Size viewportSize = const Size(412, 820),
    double devicePixelRatio = 2.0,
  }) async {
    tester.view.devicePixelRatio = devicePixelRatio;
    tester.view.physicalSize = Size(
      viewportSize.width * devicePixelRatio,
      viewportSize.height * devicePixelRatio,
    );
    tester.view.padding = padding;
    tester.view.viewInsets = viewInsets;
    addTearDown(tester.view.reset);

    late BuildContext capturedCtx;
    Widget child = Scaffold(
      body: Builder(
        builder: (ctx) {
          capturedCtx = ctx;
          return const Center(child: Text('Host Screen'));
        },
      ),
    );
    if (wrapInFinanceScope) {
      child = FinanceThemeScope(child: child);
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: child,
      ),
    );
    await tester.pumpAndSettle();
    return capturedCtx;
  }

  group('Stage 2.5 — showDaywellSheet presentation & isolation', () {
    testWidgets(
      '1. Renders grabber, token top radius, Finance groupedElevatedBackground surface, and dark/light scrim',
      (WidgetTester tester) async {
        for (final isDark in [false, true]) {
          final hostCtx = await pumpHost(
            tester,
            theme: isDark ? DaywellTheme.dark : DaywellTheme.light,
          );

          final future = showDaywellSheet<void>(
            context: hostCtx,
            useFinanceTheme: true,
            builder: (_) => const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Finance Sheet Body'),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(DaywellSheetKeys.grabberKey), findsOneWidget);
          expect(find.byType(DaywellSheetGrabber), findsOneWidget);

          final surface = tester.widget<Material>(
            find.byKey(DaywellSheetKeys.surfaceKey),
          );
          expect(
            surface.color,
            isDark
                ? SharedDesignTokens.groupedElevatedBackgroundDark
                : SharedDesignTokens.groupedElevatedBackgroundLight,
          );
          expect(
            surface.shape,
            const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(SharedDesignTokens.layoutSheetTopRadius),
              ),
            ),
          );
          expect(surface.clipBehavior, Clip.antiAlias);

          final barriers = tester
              .widgetList<ModalBarrier>(find.byType(ModalBarrier))
              .where((b) => b.color != null)
              .toList();
          expect(barriers, isNotEmpty);
          final expectedScrim = isDark
              ? DaywellTheme.darkColorScheme.scrim.withValues(alpha: 0.52)
              : DaywellTheme.lightColorScheme.scrim.withValues(alpha: 0.36);
          expect(barriers.last.color, expectedScrim);

          Navigator.of(hostCtx).pop();
          await future;
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      '2. Applies bottom SafeArea when keyboard closed and shifts cleanly for keyboard viewInsets without double padding or overflow',
      (WidgetTester tester) async {
        double? innerViewInsetBottom;
        final hostCtx = await pumpHost(
          tester,
          theme: DaywellTheme.light,
          viewportSize: const Size(360, 720),
          devicePixelRatio: 1.0,
          padding: const FakeViewPadding(bottom: 24),
          viewInsets: FakeViewPadding.zero,
        );

        final future = showDaywellSheet<void>(
          context: hostCtx,
          useFinanceTheme: true,
          builder: (sheetCtx) {
            innerViewInsetBottom = MediaQuery.viewInsetsOf(sheetCtx).bottom;
            return const SizedBox(
              height: 180,
              child: Center(child: Text('Form Body')),
            );
          },
        );
        await tester.pumpAndSettle();

        // With keyboard closed, bottom SafeArea (24dp) is respected.
        final formBottomNoKeyboard =
            tester.getBottomLeft(find.text('Form Body')).dy;
        expect(formBottomNoKeyboard, lessThanOrEqualTo(720.0 - 24.0 + 0.5));
        expect(innerViewInsetBottom, 0.0);

        // Open keyboard (280dp bottom inset).
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        await tester.pumpAndSettle();

        final surfaceBottomWithKeyboard =
            tester.getBottomLeft(find.byKey(DaywellSheetKeys.surfaceKey)).dy;
        expect(
            surfaceBottomWithKeyboard, lessThanOrEqualTo(720.0 - 280.0 + 0.5));
        expect(innerViewInsetBottom, 0.0);
        expect(tester.takeException(), isNull);

        Navigator.of(hostCtx).pop();
        await future;
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      '3. Dragging downward dismisses clean sheet and resolves null',
      (WidgetTester tester) async {
        final hostCtx = await pumpHost(tester, theme: DaywellTheme.light);

        final future = showDaywellSheet<String>(
          context: hostCtx,
          useFinanceTheme: true,
          builder: (_) => const SizedBox(
            height: 220,
            child: Center(child: Text('Draggable Clean Sheet')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Draggable Clean Sheet'), findsOneWidget);

        await tester.drag(
          find.byKey(DaywellSheetKeys.grabberKey),
          const Offset(0, 300),
        );
        await tester.pumpAndSettle();

        expect(find.text('Draggable Clean Sheet'), findsNothing);
        expect(await future, isNull);
      },
    );

    testWidgets(
      '4. System Back dismisses clean sheet (and guarded sheet when clean) without showing dialog',
      (WidgetTester tester) async {
        final hostCtx = await pumpHost(tester, theme: DaywellTheme.light);

        final cleanFuture = showDaywellSheet<String>(
          context: hostCtx,
          useFinanceTheme: true,
          hasUnsavedChanges: () => false,
          builder: (_) => const SizedBox(
            height: 160,
            child: Center(child: Text('Clean Guarded Sheet')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Clean Guarded Sheet'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.byType(DaywellUnsavedChangesDialog), findsNothing);
        expect(find.text('Clean Guarded Sheet'), findsNothing);
        expect(await cleanFuture, isNull);
      },
    );

    testWidgets(
      '5 & 6. Dirty sheet triggers confirmation on System Back and Drag, preserving edits on Cancel and returning right result on Discard/Save',
      (WidgetTester tester) async {
        final hostCtx = await pumpHost(tester, theme: DaywellTheme.light);
        final ctrl = TextEditingController(text: 'Initial');
        addTearDown(ctrl.dispose);

        // Scenario A: Cancel keeps edits open; Back & Drag both prompt; Discard resolves discardResult.
        final discardFuture = showDaywellSheet<String>(
          context: hostCtx,
          useFinanceTheme: true,
          hasUnsavedChanges: () => ctrl.text != 'Initial',
          discardResult: 'discarded',
          unsavedChangesTitle: 'Discard Note?',
          unsavedChangesMessage: 'Save or discard your draft?',
          onSaveUnsavedChanges: (sheetCtx) async {
            Navigator.of(sheetCtx).pop('saved:${ctrl.text}');
          },
          builder: (_) => Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(controller: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'Edited Value');
        await tester.pump();

        // System Back opens confirmation dialog instead of closing sheet.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Discard Note?'), findsOneWidget);
        expect(find.text('Edited Value'), findsOneWidget);

        // Cancel keeps sheet open and preserves edits.
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Discard Note?'), findsNothing);
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(ctrl.text, 'Edited Value');

        // Downward drag opens confirmation dialog instead of closing sheet.
        await tester.drag(
          find.byKey(DaywellSheetKeys.grabberKey),
          const Offset(0, 260),
        );
        await tester.pumpAndSettle();
        expect(find.text('Discard Note?'), findsOneWidget);

        // Discard closes sheet and resolves discardResult.
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsNothing);
        expect(await discardFuture, 'discarded');

        // Scenario B: Save from unsaved-changes dialog saves and returns saved value.
        ctrl.text = 'Initial';
        final saveFuture = showDaywellSheet<String>(
          context: hostCtx,
          useFinanceTheme: true,
          hasUnsavedChanges: () => ctrl.text != 'Initial',
          onSaveUnsavedChanges: (sheetCtx) async {
            Navigator.of(sheetCtx).pop('saved:${ctrl.text}');
          },
          builder: (_) => Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(controller: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'Final Saved');
        await tester.pump();

        await tester.drag(
          find.byKey(DaywellSheetKeys.grabberKey),
          const Offset(0, 260),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DaywellUnsavedChangesDialog), findsOneWidget);

        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsNothing);
        expect(await saveFuture, 'saved:Final Saved');

        // Scenario C: Discard-only confirmation (onSaveUnsavedChanges omitted) + scrollable overscroll drag.
        final noSaveFuture = showDaywellSheet<String>(
          context: hostCtx,
          useFinanceTheme: true,
          hasUnsavedChanges: () => true,
          discardResult: 'closed_without_save',
          builder: (_) => SingleChildScrollView(
            child: Column(
              children: [
                for (var i = 0; i < 20; i++)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('Row $i'),
                  ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.drag(find.text('Row 0'), const Offset(0, 240));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellUnsavedChangesDialog), findsOneWidget);
        expect(find.text('Save'), findsNothing);

        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(await noSaveFuture, 'closed_without_save');
      },
    );

    testWidgets(
      '7. Original Future<T?> return values remain unchanged on programmatic pop',
      (WidgetTester tester) async {
        final hostCtx = await pumpHost(tester, theme: DaywellTheme.light);

        final intFuture = showDaywellSheet<int>(
          context: hostCtx,
          useFinanceTheme: true,
          hasUnsavedChanges: () => true,
          builder: (sheetCtx) => Padding(
            padding: const EdgeInsets.all(16),
            child: DaywellButton(
              label: 'Return 42',
              onPressed: () => Navigator.of(sheetCtx).pop(42),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Return 42'));
        await tester.pumpAndSettle();
        expect(await intFuture, 42);
      },
    );

    testWidgets(
      '8. Supports medium (~58%) and large (~92%) detents via DraggableScrollableSheet',
      (WidgetTester tester) async {
        final hostCtx = await pumpHost(
          tester,
          theme: DaywellTheme.light,
          viewportSize: const Size(412, 800),
          devicePixelRatio: 1.0,
        );

        // Medium detent
        final mediumFuture = showDaywellSheet<void>(
          context: hostCtx,
          useFinanceTheme: true,
          detent: DaywellSheetDetent.medium,
          scrollableBuilder: (_, scrollController) => ListView.builder(
            controller: scrollController,
            itemCount: 30,
            itemBuilder: (_, idx) => Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Medium Item $idx'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DraggableScrollableSheet), findsOneWidget);
        final mediumInitialHeight =
            tester.getSize(find.byKey(DaywellSheetKeys.surfaceKey)).height;
        expect(mediumInitialHeight, closeTo(800 * 0.58, 24.0));

        // Drag upward to expand medium -> large (~92%)
        await tester.drag(find.text('Medium Item 0'), const Offset(0, -320));
        await tester.pumpAndSettle();
        final expandedHeight =
            tester.getSize(find.byKey(DaywellSheetKeys.surfaceKey)).height;
        expect(expandedHeight, greaterThan(mediumInitialHeight + 100.0));

        Navigator.of(hostCtx).pop();
        await mediumFuture;
        await tester.pumpAndSettle();

        // Large detent
        final largeFuture = showDaywellSheet<void>(
          context: hostCtx,
          useFinanceTheme: true,
          detent: DaywellSheetDetent.large,
          scrollableBuilder: (_, scrollController) => ListView.builder(
            controller: scrollController,
            itemCount: 15,
            itemBuilder: (_, idx) => Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Large Item $idx'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DraggableScrollableSheet), findsOneWidget);
        final largeHeight =
            tester.getSize(find.byKey(DaywellSheetKeys.surfaceKey)).height;
        expect(largeHeight, closeTo(800 * 0.92, 24.0));

        Navigator.of(hostCtx).pop();
        await largeFuture;
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      '9. Finance theme isolation: Finance sheet receives DaywellFinanceTheme while non-Finance showModalBottomSheet retains global DaywellTheme',
      (WidgetTester tester) async {
        final externalCtx = await pumpHost(
          tester,
          theme: DaywellTheme.dark,
        );
        bool? financeActive;
        String? financeFontFamily;
        bool? nonFinanceActive;
        Color? nonFinanceBottomSheetBg;
        String? nonFinanceFontFamily;

        final financeFuture = showDaywellSheet<void>(
          context: externalCtx,
          useFinanceTheme: true,
          builder: (sheetCtx) {
            financeActive = DaywellFinanceTheme.isActive(sheetCtx);
            financeFontFamily =
                Theme.of(sheetCtx).textTheme.titleLarge?.fontFamily;
            return const SizedBox(
              height: 120,
              child: Center(child: Text('Scoped Finance Sheet')),
            );
          },
        );
        await tester.pumpAndSettle();
        expect(financeActive, isTrue);
        expect(financeFontFamily, isNull);
        Navigator.of(externalCtx).pop();
        await financeFuture;
        await tester.pumpAndSettle();

        // Standard non-Finance showModalBottomSheet from the same host stays unmodified.
        final nonFinanceFuture = showModalBottomSheet<void>(
          context: externalCtx,
          builder: (sheetCtx) {
            nonFinanceActive = DaywellFinanceTheme.isActive(sheetCtx);
            nonFinanceBottomSheetBg =
                Theme.of(sheetCtx).bottomSheetTheme.backgroundColor;
            nonFinanceFontFamily =
                Theme.of(sheetCtx).textTheme.titleLarge?.fontFamily;
            return const SizedBox(
              height: 120,
              child: Center(child: Text('Unchanged Non-Finance Sheet')),
            );
          },
        );
        await tester.pumpAndSettle();
        expect(nonFinanceActive, isFalse);
        expect(nonFinanceBottomSheetBg, SharedDesignTokens.elevatedDark);
        expect(nonFinanceFontFamily, 'serif');
        Navigator.of(externalCtx).pop();
        await nonFinanceFuture;
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Pilot integration: FinanceOverviewTab Breakdown opens with showDaywellSheet, Finance theme, grabber, and clean Close / Back / Drag dismissal',
      (WidgetTester tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        final controller = FinanceController(
          repository: DriftFinanceRepository(db),
        );
        addTearDown(() async {
          controller.dispose();
          await tester.runAsync(
            () => db.close().timeout(const Duration(seconds: 10)),
          );
        });

        await tester.runAsync(() async {
          await db.ensureInitialized();
          await controller.completeSetup([
            AccountModel(
              id: 'acc-cbe',
              name: 'CBE Checking',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              currencyCode: 'ETB',
              openingBalanceCents: 250000,
              openingBalanceDate: CalendarDate.today().toIsoString(),
            ),
          ]);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceThemeScope(
              child: Scaffold(
                body: FinanceOverviewTab(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Breakdown pilot sheet -> Close button dismisses cleanly.
        await tester.tap(find.text('Breakdown'));
        await tester.pumpAndSettle();

        expect(find.text('Available to Spend Breakdown'), findsOneWidget);
        expect(find.byKey(DaywellSheetKeys.grabberKey), findsOneWidget);
        final surface = tester.widget<Material>(
          find.byKey(DaywellSheetKeys.surfaceKey),
        );
        expect(
            surface.color, SharedDesignTokens.groupedElevatedBackgroundLight);
        expect(
          DaywellFinanceTheme.isActive(
            tester.element(find.text('Available to Spend Breakdown')),
          ),
          isTrue,
        );

        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Available to Spend Breakdown'), findsNothing);

        // Re-open Breakdown -> Drag downward dismisses cleanly.
        await tester.tap(find.text('Breakdown'));
        await tester.pumpAndSettle();
        expect(find.text('Available to Spend Breakdown'), findsOneWidget);

        await tester.drag(
          find.byKey(DaywellSheetKeys.grabberKey),
          const Offset(0, 300),
        );
        await tester.pumpAndSettle();
        expect(find.text('Available to Spend Breakdown'), findsNothing);

        // Re-open Breakdown -> System Back dismisses cleanly.
        await tester.tap(find.text('Breakdown'));
        await tester.pumpAndSettle();
        expect(find.text('Available to Spend Breakdown'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Available to Spend Breakdown'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
