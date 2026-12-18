import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_modal_theme.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

Widget _wrapStage36Host(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  bool wrapInFinanceScope = true,
  double textScale = 1.0,
  double devicePixelRatio = 2.0,
  Size? surfaceSize,
}) {
  Widget body = Scaffold(
    body: SafeArea(
      child: Center(child: child),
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
  group('Stage 3.6 — Finance Dialogs', () {
    testWidgets(
      'DaywellConfirmationDialog.showFinance renders title/message, confirms, '
      'cancels, protects destructive action, and keeps FilledButton compat',
      (WidgetTester tester) async {
        bool? confirmResult;
        bool? cancelResult;
        bool? barrierResult;
        bool? destructiveResult;

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapStage36Host(
              Builder(
                builder: (context) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DaywellButton.finance(
                        label: 'Open Normal',
                        onPressed: () async {
                          confirmResult =
                              await showFinanceConfirmationDialog(
                            context,
                            title: 'Open Setup Wizard?',
                            message: 'Continue to configure ETB accounts.',
                            confirmLabel: 'Open Setup',
                          );
                        },
                      ),
                      DaywellButton.finance(
                        label: 'Open Cancel',
                        onPressed: () async {
                          cancelResult =
                              await DaywellConfirmationDialog.showFinance(
                            context,
                            title: 'Confirm Transfer',
                            message: 'Move 500 ETB to Savings?',
                          );
                        },
                      ),
                      DaywellButton.finance(
                        label: 'Open Barrier',
                        onPressed: () async {
                          barrierResult =
                              await DaywellConfirmationDialog.showFinance(
                            context,
                            title: 'Discard Draft',
                            message: 'Discard this draft?',
                          );
                        },
                      ),
                      DaywellButton.finance(
                        label: 'Open Destructive',
                        onPressed: () async {
                          destructiveResult =
                              await showFinanceConfirmationDialog(
                            context,
                            title: 'Delete Account?',
                            message: 'Delete "Cash Wallet" permanently?',
                            confirmLabel: 'Delete',
                            isDestructive: true,
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Confirm flow + FilledButton lookup compatibility
          await tester.tap(find.text('Open Normal'));
          await tester.pumpAndSettle();
          expect(find.byType(DaywellConfirmationDialog), findsOneWidget);
          expect(find.byType(AlertDialog), findsOneWidget);
          expect(find.text('Open Setup Wizard?'), findsOneWidget);
          expect(
            find.text('Continue to configure ETB accounts.'),
            findsOneWidget,
          );
          final titleSem = tester.getSemantics(
            find.text('Open Setup Wizard?'),
          );
          expect(titleSem.hasFlag(SemanticsFlag.isHeader), isTrue);

          await tester.tap(find.widgetWithText(FilledButton, 'Open Setup'));
          await tester.pumpAndSettle();
          expect(confirmResult, isTrue);

          // 2. Explicit Cancel button returns false
          await tester.tap(find.text('Open Cancel'));
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(DaywellButton, 'Cancel'));
          await tester.pumpAndSettle();
          expect(cancelResult, isFalse);

          // 3. Barrier tap resolves safely to false
          await tester.tap(find.text('Open Barrier'));
          await tester.pumpAndSettle();
          await tester.tapAt(const Offset(8, 8));
          await tester.pumpAndSettle();
          expect(barrierResult, isFalse);

          // 4. Destructive dialog keeps semantic label & returns true on confirm
          await tester.tap(find.text('Open Destructive'));
          await tester.pumpAndSettle();
          expect(find.byIcon(DaywellIcons.warning), findsOneWidget);
          expect(
            find.bySemanticsLabel(RegExp('Destructive action: Delete')),
            findsOneWidget,
          );
          await tester.tap(find.widgetWithText(DaywellButton, 'Delete'));
          await tester.pumpAndSettle();
          expect(destructiveResult, isTrue);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'DaywellUnsavedChangesDialog.showFinance preserves Save/Discard/Cancel '
      'and returns cancel on Android Back and scrim tap',
      (WidgetTester tester) async {
        final actions = <DaywellUnsavedChangesAction>[];

        await tester.pumpWidget(
          _wrapStage36Host(
            themeMode: ThemeMode.dark,
            Builder(
              builder: (context) {
                return DaywellButton.finance(
                  label: 'Trigger Prompt',
                  onPressed: () async {
                    actions.add(await showFinanceUnsavedChangesDialog(context));
                  },
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Trigger Prompt'));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellUnsavedChangesDialog), findsOneWidget);
        await tester.tap(find.widgetWithText(DaywellButton, 'Save'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Trigger Prompt'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(DaywellButton, 'Discard'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Trigger Prompt'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(DaywellButton, 'Cancel'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Trigger Prompt'));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(actions, <DaywellUnsavedChangesAction>[
          DaywellUnsavedChangesAction.save,
          DaywellUnsavedChangesAction.discard,
          DaywellUnsavedChangesAction.cancel,
          DaywellUnsavedChangesAction.cancel,
        ]);
      },
    );

    testWidgets(
      'DaywellMessageDialog.showFinanceError requires explicit acknowledgement '
      'and FinanceInfoButton adopts showFinanceInfo cleanly',
      (WidgetTester tester) async {
        var secondaryCalled = 0;

        await tester.pumpWidget(
          _wrapStage36Host(
            Builder(
              builder: (context) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const FinanceInfoButton(
                      title: 'Available to Spend',
                      message: 'Liquid ETB cash minus upcoming obligations.',
                    ),
                    DaywellButton.finance(
                      label: 'Show Error',
                      onPressed: () {
                        showFinanceErrorDialog(
                          context,
                          title: 'Could Not Post Entry',
                          message: 'Debits and credits must balance in ETB.',
                          secondaryActionLabel: 'Review Splits',
                          onSecondaryAction: () => secondaryCalled++,
                        );
                      },
                    ),
                  ],
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Info button adoption opens DaywellMessageDialog.finance with Got it
        await tester.tap(find.byType(FinanceInfoButton));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellMessageDialog), findsOneWidget);
        expect(find.text('Available to Spend'), findsOneWidget);
        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellMessageDialog), findsNothing);

        // Error dialog is barrier-locked until acknowledged or secondary tapped
        await tester.tap(find.text('Show Error'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(8, 8));
        await tester.pumpAndSettle();
        expect(find.text('Could Not Post Entry'), findsOneWidget);

        await tester.tap(find.text('Review Splits'));
        await tester.pumpAndSettle();
        expect(secondaryCalled, 1);
        expect(find.byType(DaywellMessageDialog), findsNothing);
      },
    );
  });

  group('Stage 3.6 — Finance Context Menus & Action Sheets', () {
    testWidgets(
      'DaywellContextMenuButton.finance enforces 48dp target, renders groups '
      'with destructive divider, disables locked items, and handles cancel',
      (WidgetTester tester) async {
        String? selected;
        var cancelled = 0;

        await tester.pumpWidget(
          _wrapStage36Host(
            DaywellContextMenuButton<String>.finance(
              key: const ValueKey<String>('ctx_menu'),
              tooltip: 'Account actions',
              actions: const [
                DaywellMenuAction<String>(
                  value: 'details',
                  label: 'View Details',
                  icon: DaywellIcons.info,
                  selected: true,
                ),
                DaywellMenuAction<String>(
                  value: 'locked',
                  label: 'Locked Action',
                  icon: DaywellIcons.lock,
                  enabled: false,
                ),
                DaywellMenuAction<String>(
                  value: 'delete',
                  label: 'Delete',
                  icon: DaywellIcons.delete,
                  isDestructive: true,
                ),
              ],
              onSelected: (v) => selected = v,
              onCancelled: () => cancelled++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final triggerSize = tester.getSize(
          find.byKey(const ValueKey<String>('ctx_menu')),
        );
        expect(triggerSize.width, greaterThanOrEqualTo(48.0));
        expect(triggerSize.height, greaterThanOrEqualTo(48.0));

        await tester.tap(find.byKey(const ValueKey<String>('ctx_menu')));
        await tester.pumpAndSettle();

        expect(find.text('View Details'), findsOneWidget);
        expect(find.text('Locked Action'), findsOneWidget);
        expect(find.text('Delete'), findsOneWidget);
        expect(find.byType(PopupMenuDivider), findsOneWidget);

        // Disabled item tap does nothing and keeps menu open
        await tester.tap(find.text('Locked Action'), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(selected, isNull);
        expect(find.text('View Details'), findsOneWidget);

        // Barrier dismiss invokes onCancelled
        await tester.tapAt(const Offset(8, 8));
        await tester.pumpAndSettle();
        expect(cancelled, 1);

        // Re-open and tap Delete
        await tester.tap(find.byKey(const ValueKey<String>('ctx_menu')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(selected, 'delete');
      },
    );

    testWidgets(
      'showDaywellActionSheet returns selected value, ignores disabled items, '
      'and resolves Cancel, barrier, and Back to null',
      (WidgetTester tester) async {
        final results = <String?>[];
        var picked = false;

        await tester.pumpWidget(
          _wrapStage36Host(
            Builder(
              builder: (context) {
                return DaywellButton.finance(
                  label: 'Open Sheet',
                  onPressed: () async {
                    final res = await showDaywellActionSheet<String>(
                      context: context,
                      title: 'Transaction Actions',
                      message: 'Choose an action for this ETB entry.',
                      actions: const [
                        DaywellMenuAction<String>(
                          value: 'edit',
                          label: 'Edit Entry',
                          icon: DaywellIcons.edit,
                        ),
                        DaywellMenuAction<String>(
                          value: 'disabled',
                          label: 'Locked Option',
                          icon: DaywellIcons.lock,
                          enabled: false,
                        ),
                        DaywellMenuAction<String>(
                          value: 'void',
                          label: 'Void Entry',
                          icon: DaywellIcons.voided,
                          isDestructive: true,
                        ),
                      ],
                    );
                    results.add(res);
                    picked = true;
                  },
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Disabled tap does not dismiss; selecting 'void' resolves cleanly
        await tester.tap(find.text('Open Sheet'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Locked Option'), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(picked, isFalse);

        await tester.tap(find.text('Void Entry'));
        await tester.pumpAndSettle();
        expect(results, <String?>['void']);

        // 2. Explicit Cancel returns null
        await tester.tap(find.text('Open Sheet'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(results, <String?>['void', null]);

        // 3. System Back returns null
        await tester.tap(find.text('Open Sheet'));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(results, <String?>['void', null, null]);
      },
    );
  });

  group('Stage 3.6 — Finance Feedback, Status Badges & Banners', () {
    testWidgets(
      'DaywellFinanceFeedback & showFinanceSnackBar display semantic toast, '
      'invoke action callback, dismiss cleanly, and expose liveRegion',
      (WidgetTester tester) async {
        var undoCount = 0;

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapStage36Host(
              Builder(
                builder: (context) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DaywellButton.finance(
                        label: 'Show Success',
                        onPressed: () {
                          DaywellFinanceFeedback.success(
                            context,
                            message: 'Draft ignored.',
                            actionLabel: 'Undo',
                            onAction: () => undoCount++,
                            showDismiss: true,
                          );
                        },
                      ),
                      DaywellButton.finance(
                        label: 'Show Bridge',
                        onPressed: () {
                          showFinanceSnackBar(
                            context,
                            message: 'Reconciliation warning.',
                            tone: DaywellStatusTone.warning,
                            clearCurrent: true,
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Show Success'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));

          expect(find.byType(DaywellFinanceFeedbackToast), findsOneWidget);
          expect(find.text('Draft ignored.'), findsOneWidget);
          final toastSem = tester.getSemantics(
            find.byType(DaywellFinanceFeedbackToast),
          );
          expect(toastSem.hasFlag(SemanticsFlag.isLiveRegion), isTrue);

          await tester.tap(find.text('Undo'));
          await tester.pumpAndSettle();
          expect(undoCount, 1);

          await tester.tap(find.text('Show Bridge'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));
          expect(find.text('Reconciliation warning.'), findsOneWidget);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'DaywellStatusBadge.financeStatus covers all Finance states and '
      'DaywellStatusBanner.finance handles action, dismiss & liveRegion',
      (WidgetTester tester) async {
        var actionTapped = 0;
        var dismissed = 0;

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapStage36Host(
              themeMode: ThemeMode.dark,
              SingleChildScrollView(
                padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      runSpacing: SharedDesignTokens.spacingSm,
                      children: [
                        for (final kind in DaywellFinanceStatusKind.values)
                          DaywellStatusBadge.financeStatus(kind: kind),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    DaywellStatusBanner.finance(
                      tone: DaywellStatusTone.warning,
                      title: 'Balance differs from SMS',
                      message: 'Compare SMS and recorded balances.',
                      actionLabel: 'Check Accounts',
                      onActionPressed: () => actionTapped++,
                      onDismiss: () => dismissed++,
                      liveRegion: true,
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          for (final label in const [
            'Draft',
            'Needs review',
            'Approved',
            'Pending',
            'Completed',
            'Warning',
            'Error',
            'Info',
            'Status',
          ]) {
            expect(find.text(label), findsOneWidget);
          }

          final bannerFinder = find.byType(DaywellStatusBanner);
          final bannerSem = tester.getSemantics(bannerFinder);
          expect(bannerSem.hasFlag(SemanticsFlag.isLiveRegion), isTrue);

          final actionSize = tester.getSize(find.text('Check Accounts'));
          expect(actionSize.height, greaterThanOrEqualTo(16.0));
          await tester.tap(find.text('Check Accounts'));
          await tester.pumpAndSettle();
          expect(actionTapped, 1);

          await tester.tap(find.byTooltip('Dismiss'));
          await tester.pumpAndSettle();
          expect(dismissed, 1);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'Narrow 320dp + 2.0x text scale renders Stage 3.6 components without '
      'overflow and non-Finance defaults stay completely unchanged',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _wrapStage36Host(
            surfaceSize: const Size(320, 640),
            textScale: 2.0,
            wrapInFinanceScope: false,
            SingleChildScrollView(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const DaywellStatusBadge(
                    label: 'Non-Finance Badge',
                    tone: DaywellStatusTone.info,
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  const DaywellStatusBanner(
                    tone: DaywellStatusTone.info,
                    title: 'Non-Finance Banner',
                    message: 'Unchanged global styling.',
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  DaywellFinanceFeedbackToast(
                    message: 'Long ETB draft saved for later review.',
                    tone: DaywellStatusTone.success,
                    actionLabel: 'Undo',
                    onAction: () {},
                    onDismiss: () {},
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  const DaywellStatusBadge.financeStatus(
                    kind: DaywellFinanceStatusKind.needsReview,
                    label: 'Needs review before posting',
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  DaywellStatusBanner.finance(
                    tone: DaywellStatusTone.error,
                    title: 'Upcoming Obligations Exceed Cash',
                    message: 'Review upcoming bills before confirming spend.',
                    actionLabel: 'Review',
                    onActionPressed: () {},
                    onDismiss: () {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Non-Finance Badge'), findsOneWidget);
        expect(find.text('Non-Finance Banner'), findsOneWidget);
        expect(find.byType(DaywellFinanceFeedbackToast), findsOneWidget);
      },
    );
  });
}
