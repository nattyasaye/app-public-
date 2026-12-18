import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

Widget _wrapStage37Host(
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
  group('Stage 3.7 — Loading & Progress Components', () {
    testWidgets(
      'DaywellLoadingIndicator.finance supports inline, section, and fullContent '
      'with light/dark themes and accessible semantics',
      (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        try {
          for (final mode in [ThemeMode.light, ThemeMode.dark]) {
            await tester.pumpWidget(
              _wrapStage37Host(
                themeMode: mode,
                const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DaywellLoadingIndicator.finance(
                      presentation: DaywellFinanceLoadingPresentation.inline,
                      label: 'Refreshing balances',
                    ),
                    SizedBox(height: 12),
                    DaywellLoadingIndicator.finance(
                      presentation: DaywellFinanceLoadingPresentation.section,
                      grouped: true,
                      label: 'Loading accounts',
                      subtitle: 'Reading local ledger',
                    ),
                    SizedBox(height: 12),
                    DaywellLoadingIndicator.finance(
                      presentation:
                          DaywellFinanceLoadingPresentation.fullContent,
                      label: 'Loading double-entry ledger...',
                      liveRegion: true,
                    ),
                  ],
                ),
              ),
            );
            await tester.pump();

            expect(find.byType(CircularProgressIndicator), findsNWidgets(3));
            expect(find.text('Refreshing balances'), findsOneWidget);
            expect(find.text('Loading accounts'), findsOneWidget);
            expect(find.text('Reading local ledger'), findsOneWidget);
            expect(find.text('Loading double-entry ledger...'), findsOneWidget);

            final indicators = find.byType(DaywellLoadingIndicator);
            final inlineSem =
                tester.getSemantics(indicators.at(0)).getSemanticsData();
            expect(inlineSem.label, 'Refreshing balances');
            expect(inlineSem.hasFlag(SemanticsFlag.isLiveRegion), isFalse);

            final sectionSem =
                tester.getSemantics(indicators.at(1)).getSemanticsData();
            expect(sectionSem.label, 'Loading accounts. Reading local ledger');

            final fullSem =
                tester.getSemantics(indicators.at(2)).getSemanticsData();
            expect(fullSem.label, 'Loading double-entry ledger...');
            expect(fullSem.hasFlag(SemanticsFlag.isLiveRegion), isTrue);
            expect(tester.takeException(), isNull);
          }
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'DaywellButton.finance(isLoading: true) preserves disabled loading state',
      (WidgetTester tester) async {
        var taps = 0;
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapStage37Host(
              DaywellButton.finance(
                label: 'Save Entry',
                isLoading: true,
                onPressed: () => taps++,
              ),
            ),
          );
          await tester.pump();

          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          await tester.tap(find.byType(DaywellButton));
          await tester.pump();
          expect(taps, 0);

          final buttonData = tester
              .getSemantics(find.byType(DaywellButton))
              .getSemanticsData();
          expect(buttonData.hasFlag(SemanticsFlag.isEnabled), isFalse);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'DaywellProgressBar.finance handles determinate, indeterminate, clamped, '
      'NaN, narrow width, and 2.0x text scaling without overflow',
      (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapStage37Host(
              textScale: 2.0,
              surfaceSize: const Size(320, 640),
              const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DaywellProgressBar.finance(
                    label: 'Onboarding Progress',
                    valueText: '67%',
                    value: 0.67,
                  ),
                  SizedBox(height: 12),
                  DaywellProgressBar.finance(
                    label: 'Syncing Local Store',
                    value: null,
                  ),
                  SizedBox(height: 12),
                  DaywellProgressBar.finance(
                    label: 'Clamped Goal',
                    value: 1.5,
                    tone: DaywellStatusTone.success,
                  ),
                  SizedBox(height: 12),
                  DaywellProgressBar.finance(
                    label: 'Safe Guard',
                    value: double.nan,
                  ),
                ],
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);

          final bars = find.byType(DaywellProgressBar);
          expect(
            tester.getSemantics(bars.at(0)).getSemanticsData().value,
            '67%',
          );
          expect(
            tester.getSemantics(bars.at(1)).getSemanticsData().value,
            '',
          );
          expect(
            tester.getSemantics(bars.at(2)).getSemanticsData().value,
            '100%',
          );
          expect(
            tester.getSemantics(bars.at(3)).getSemanticsData().value,
            '',
          );
        } finally {
          handle.dispose();
        }
      },
    );
  });

  group('Stage 3.7 — Finance Empty States', () {
    testWidgets(
      'DaywellEmptyState.finance supports optional icon, description, '
      'primary/secondary actions, and omits blank buttons',
      (WidgetTester tester) async {
        var primaryCalls = 0;
        var secondaryCalls = 0;

        await tester.pumpWidget(
          _wrapStage37Host(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DaywellEmptyState.finance(
                  icon: DaywellIcons.search,
                  message: 'No matching entries',
                  subtitle: 'Try clearing your active filter selection.',
                  actionLabel: 'Clear Filters',
                  onActionPressed: () => primaryCalls++,
                  secondaryActionLabel: 'Record Entry',
                  onSecondaryActionPressed: () => secondaryCalls++,
                  compact: true,
                  grouped: true,
                ),
                const SizedBox(height: 12),
                DaywellEmptyState.finance(
                  icon: null,
                  message: 'No pending items',
                  actionLabel: '   ',
                  onActionPressed: () {},
                  compact: true,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(DaywellIcons.search), findsOneWidget);
        expect(find.text('No matching entries'), findsOneWidget);
        expect(
          find.text('Try clearing your active filter selection.'),
          findsOneWidget,
        );
        expect(find.text('No pending items'), findsOneWidget);
        expect(find.byType(DaywellButton), findsNWidgets(2));

        await tester.tap(find.text('Clear Filters'));
        await tester.tap(find.text('Record Entry'));
        await tester.pump();
        expect(primaryCalls, 1);
        expect(secondaryCalls, 1);
      },
    );

    testWidgets(
      'DaywellEmptyState.finance full and compact variants handle light/dark, '
      '320dp width, long text, and 2.0x scaling without overflow',
      (WidgetTester tester) async {
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapStage37Host(
              themeMode: mode,
              textScale: 2.0,
              surfaceSize: const Size(320, 640),
              SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DaywellEmptyState.finance(
                      icon: DaywellIcons.wallet,
                      message: 'No active ETB accounts configured yet',
                      subtitle:
                          'Add a cash wallet, bank account, or savings vault '
                          'to start recording double-entry entries.',
                      actionLabel: 'Add Account',
                      actionIcon: DaywellIcons.add,
                      onActionPressed: () {},
                      secondaryActionLabel: 'View Archive',
                      onSecondaryActionPressed: () {},
                    ),
                    DaywellEmptyState.finance(
                      icon: DaywellIcons.handshake,
                      message: 'No active person balances',
                      subtitle: 'Record a loan or opening receivable.',
                      actionLabel: 'Add Balance',
                      onActionPressed: () {},
                      compact: true,
                      grouped: true,
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('Stage 3.7 — Finance Error States & Sanitization', () {
    test('sanitizeDisplayMessage strips internal SQL, paths, and stack traces',
        () {
      expect(
        DaywellErrorState.sanitizeDisplayMessage('Account not found.'),
        'Account not found.',
      );
      expect(
        DaywellErrorState.sanitizeDisplayMessage(
          'Exception: Cannot archive active category.',
        ),
        'Cannot archive active category.',
      );
      expect(
        DaywellErrorState.sanitizeDisplayMessage(
          'SqliteException(1): no such table: accounts, SQL: SELECT * FROM accounts',
        ),
        DaywellErrorState.defaultUserSafeMessage,
      );
      expect(
        DaywellErrorState.sanitizeDisplayMessage(
          'Bad state: failure\n#0 FinanceController.loadAll (package:app/finance.dart:42:5)',
        ),
        DaywellErrorState.defaultUserSafeMessage,
      );
      expect(
        DaywellErrorState.sanitizeDisplayMessage(
          'FileSystemException: Cannot open file /data/user/0/app/db.sqlite',
        ),
        DaywellErrorState.defaultUserSafeMessage,
      );
    });

    testWidgets(
      'DaywellErrorState.finance renders title, sanitized message, optional '
      'Retry/Secondary/Dismiss, and suppresses Retry when unsupported',
      (WidgetTester tester) async {
        var retryCalls = 0;
        var secondaryCalls = 0;
        var dismissCalls = 0;

        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapStage37Host(
              SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DaywellErrorState.finance(
                      title: 'Could Not Load Ledger',
                      message: 'SqliteException(14): unable to open db file',
                      retryLabel: 'Retry',
                      onRetry: () => retryCalls++,
                      secondaryActionLabel: 'Go Back',
                      onSecondaryAction: () => secondaryCalls++,
                      compact: true,
                      onDismiss: () => dismissCalls++,
                    ),
                    const SizedBox(height: 12),
                    const DaywellErrorState.finance(
                      title: 'Export Blocked',
                      message: 'Select at least one account first.',
                      showIcon: false,
                      onRetry: null,
                      compact: true,
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Could Not Load Ledger'), findsOneWidget);
          expect(
            find.text(DaywellErrorState.defaultUserSafeMessage),
            findsOneWidget,
          );
          expect(find.textContaining('SqliteException'), findsNothing);
          expect(find.text('Retry'), findsOneWidget);
          expect(find.text('Go Back'), findsOneWidget);
          expect(find.byTooltip('Dismiss'), findsOneWidget);
          expect(find.text('Export Blocked'), findsOneWidget);
          expect(
            find.text('Select at least one account first.'),
            findsOneWidget,
          );
          // Only one Retry + one Secondary across both cards.
          expect(find.byType(DaywellButton), findsNWidgets(2));
          expect(find.byIcon(DaywellIcons.error), findsOneWidget);

          await tester.tap(find.text('Retry'));
          await tester.tap(find.text('Go Back'));
          await tester.tap(find.byTooltip('Dismiss'));
          await tester.pump();
          expect(retryCalls, 1);
          expect(secondaryCalls, 1);
          expect(dismissCalls, 1);

          expect(
            find.bySemanticsLabel(RegExp(r'^Error: Could Not Load Ledger\.')),
            findsOneWidget,
          );
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'DaywellErrorState.finance full and compact variants handle light/dark, '
      '320dp width, and 2.0x text scaling without overflow',
      (WidgetTester tester) async {
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapStage37Host(
              themeMode: mode,
              textScale: 2.0,
              surfaceSize: const Size(320, 640),
              SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DaywellErrorState.finance(
                      title: 'Ledger Unavailable',
                      message: 'Unable to read local balances right now.',
                      onRetry: () {},
                      secondaryActionLabel: 'Open Backup',
                      onSecondaryAction: () {},
                    ),
                    DaywellErrorState.finance(
                      title: 'Sync Warning',
                      message: 'Could not refresh drafts.',
                      onRetry: () {},
                      onDismiss: () {},
                      compact: true,
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('Stage 3.7 — DaywellContentState.finance & Non-Finance Isolation', () {
    testWidgets(
      'DaywellContentState.finance switches cleanly across loading, empty, '
      'error, and content while keeping standard DaywellContentState unchanged',
      (WidgetTester tester) async {
        DaywellContentStatus status = DaywellContentStatus.loading;
        var emptyTaps = 0;
        var retryTaps = 0;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              return _wrapStage37Host(
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: 4,
                      children: [
                        for (final next in DaywellContentStatus.values)
                          ChoiceChip(
                            label: Text('fin-${next.name}'),
                            selected: status == next,
                            onSelected: (_) => setState(() => status = next),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 360,
                      child: DaywellContentState.finance(
                        status: status,
                        loadingLabel: 'Loading double-entry ledger...',
                        emptyIcon: DaywellIcons.wallet,
                        emptyMessage: 'No active accounts yet',
                        emptySubtitle: 'Add an ETB account to start.',
                        emptyActionLabel: 'Add Account',
                        emptyActionIcon: DaywellIcons.add,
                        onEmptyAction: () => emptyTaps++,
                        errorTitle: 'Unable to Load Ledger',
                        errorMessage: 'Database read interrupted.',
                        retryLabel: 'Reload',
                        onRetry: () => retryTaps++,
                        contentBuilder: (_) => const Text('Finance Ready'),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );

        expect(find.byType(DaywellLoadingIndicator), findsOneWidget);
        expect(find.text('Loading double-entry ledger...'), findsOneWidget);

        await tester.tap(find.text('fin-empty'));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellEmptyState), findsOneWidget);
        await tester.tap(find.text('Add Account'));
        await tester.pump();
        expect(emptyTaps, 1);

        await tester.tap(find.text('fin-error'));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellErrorState), findsOneWidget);
        expect(find.byType(DaywellEmptyState), findsNothing);
        await tester.tap(find.text('Reload'));
        await tester.pump();
        expect(retryTaps, 1);

        await tester.tap(find.text('fin-content'));
        await tester.pumpAndSettle();
        expect(find.text('Finance Ready'), findsOneWidget);

        // Non-Finance standard DaywellContentState remains untouched.
        await tester.pumpWidget(
          _wrapStage37Host(
            wrapInFinanceScope: false,
            DaywellContentState(
              status: DaywellContentStatus.error,
              errorTitle: 'Non-Finance Error',
              errorMessage: 'Task load failed.',
              onRetry: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DaywellStatusBanner), findsOneWidget);
        expect(find.byType(DaywellErrorState), findsNothing);
        expect(
          Theme.of(tester.element(find.byType(DaywellStatusBanner)))
              .extension<DaywellFinanceThemeMarker>(),
          isNull,
        );
      },
    );
  });
}
