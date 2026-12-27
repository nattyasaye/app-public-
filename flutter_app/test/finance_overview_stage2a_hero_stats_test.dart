import 'dart:async' show unawaited;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_formatters.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Widget _wrapHost(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    builder: (BuildContext context, Widget? widget) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: widget!,
      );
    },
    home: FinanceThemeScope(
      child: Scaffold(body: SafeArea(child: child)),
    ),
  );
}

Future<
    ({
      AppDatabase db,
      DriftFinanceRepository repo,
      FinanceController controller,
    })> _createFixture(
  WidgetTester tester, {
  int checkingCents = 2500000,
  int vaultCents = 1000000,
  bool seedShortfall = false,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final repo = DriftFinanceRepository(db);
  final controller = FinanceController(repository: repo);

  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    controller.dispose();
    await tester.runAsync(
      () => db.close().timeout(const Duration(seconds: 10)),
    );
  });

  await tester.runAsync(() async {
    await db.ensureInitialized();
    final today = CalendarDate.today();
    final openingDate =
        CalendarDate(year: today.year, month: today.month, day: 1)
            .toIsoString();

    await controller.completeSetup(<AccountModel>[
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Checking',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: checkingCents,
        openingBalanceDate: openingDate,
      ),
      AccountModel(
        id: 'acc-vault',
        name: 'Emergency Vault',
        type: AccountType.asset,
        subType: AccountSubType.savingsVault,
        openingBalanceCents: vaultCents,
        openingBalanceDate: openingDate,
      ),
    ]);

    if (seedShortfall) {
      await controller.addCommitment(
        CommitmentModel(
          id: 'comm-shortfall',
          title: 'Large Rent',
          amountCents: checkingCents + 500000,
          dueDate: today,
          direction: CommitmentDirection.outflow,
          recurringRule: 'none',
          linkedAccountId: 'acc-cbe',
        ),
      );
    }
  });

  return (db: db, repo: repo, controller: controller);
}

void main() {
  configureSqliteForHostTests();

  group('Stage 2A — Daily Pace Helper', () {
    test('computes integer-safe pace and hides invalid or sub-cent states', () {
      final today = CalendarDate(year: 2026, month: 12, day: 20);

      // Inclusive range: Dec 20..Dec 24 = 5 days. 10,003 / 5 = 2,000 cents/day.
      final normal = FinanceOverviewTab.computeDailyPace(
        availableToSpendCents: 10003,
        today: today,
        horizonEnd: CalendarDate(year: 2026, month: 12, day: 24),
      );
      expect(normal, isNotNull);
      expect(normal!.remainingDays, 5);
      expect(normal.centsPerDay, 2000);

      // Same-day horizon counts as 1 remaining day.
      final sameDay = FinanceOverviewTab.computeDailyPace(
        availableToSpendCents: 75000,
        today: today,
        horizonEnd: today,
      );
      expect(sameDay, isNotNull);
      expect(sameDay!.remainingDays, 1);
      expect(sameDay.centsPerDay, 75000);

      // Zero, shortfall, past horizon, and sub-cent pace return null.
      expect(
        FinanceOverviewTab.computeDailyPace(
          availableToSpendCents: 0,
          today: today,
          horizonEnd: CalendarDate(year: 2026, month: 12, day: 24),
        ),
        isNull,
      );
      expect(
        FinanceOverviewTab.computeDailyPace(
          availableToSpendCents: -100,
          today: today,
          horizonEnd: CalendarDate(year: 2026, month: 12, day: 24),
        ),
        isNull,
      );
      expect(
        FinanceOverviewTab.computeDailyPace(
          availableToSpendCents: 50000,
          today: today,
          horizonEnd: today.addDays(-1),
        ),
        isNull,
      );
      expect(
        FinanceOverviewTab.computeDailyPace(
          availableToSpendCents: 4,
          today: today,
          horizonEnd: today.addDays(9),
        ),
        isNull,
      );
    });
  });

  group('Stage 2A — Available to Spend Hero', () {
    testWidgets(
      'displays authoritative amount, tabular figures, daily pace, '
      'and opens Breakdown sheet on Hero or Breakdown tap',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final today = CalendarDate.today();
        final state = fixture.controller.state;
        final expectedAmount = FinanceUiFormatters.formatEtbCents(
          state.availableToSpendBreakdown.availableToSpendCents,
        );
        final expectedPace = FinanceOverviewTab.computeDailyPace(
          availableToSpendCents:
              state.availableToSpendBreakdown.availableToSpendCents,
          today: today,
          horizonEnd: state.effectivePlanningPeriodEnd,
        )!;

        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: fixture.controller)),
        );
        await _settle(tester);

        expect(find.text('Available to Spend'), findsOneWidget);
        final heroCard = find.byKey(FinanceOverviewTab.heroCardKey);
        expect(
          find.descendant(of: heroCard, matching: find.text(expectedAmount)),
          findsOneWidget,
        );
        final heroAmount = find.descendant(
          of: heroCard,
          matching: find.byType(FinanceAmountText),
        );
        final heroText = tester.widget<Text>(
          find.descendant(of: heroAmount, matching: find.byType(Text)),
        );
        expect(
          heroText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        final dayLabel = expectedPace.remainingDays == 1 ? 'day' : 'days';
        expect(
          find.byKey(FinanceOverviewTab.dailyPaceKey),
          findsOneWidget,
        );
        expect(
          find.text(
            '~${FinanceUiFormatters.formatEtbCents(expectedPace.centsPerDay)}'
            '/day · ${expectedPace.remainingDays} $dayLabel left',
          ),
          findsOneWidget,
        );

        // Tap Hero card -> opens existing Breakdown sheet.
        await tester.tap(find.byKey(FinanceOverviewTab.heroCardKey));
        await _settle(tester);
        expect(find.text('Available to Spend Breakdown'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await _settle(tester);
        expect(find.text('Available to Spend Breakdown'), findsNothing);

        // Tap Breakdown button -> also opens existing Breakdown sheet.
        await tester.tap(find.byKey(FinanceOverviewTab.breakdownButtonKey));
        await _settle(tester);
        expect(find.text('Available to Spend Breakdown'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await _settle(tester);
      },
    );

    testWidgets(
      'shortfall shows Shortfall badge and hides daily pace; '
      'missing, past, and changed horizons update cleanly',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester, seedShortfall: true);

        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: fixture.controller)),
        );
        await _settle(tester);

        expect(find.text('Shortfall'), findsOneWidget);
        expect(find.byKey(FinanceOverviewTab.dailyPaceKey), findsNothing);
        expect(
          find.byKey(FinanceOverviewTab.horizonExpiredNoticeKey),
          findsNothing,
        );

        // Zero balance with a valid future horizon must not look expired.
        final zeroBalance = await _createFixture(tester, checkingCents: 0);
        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: zeroBalance.controller)),
        );
        await _settle(tester);
        expect(
          find.byKey(FinanceOverviewTab.horizonExpiredNoticeKey),
          findsNothing,
        );

        // Switch to a healthy balance fixture for horizon tests.
        final healthy = await _createFixture(tester);
        final today = CalendarDate.today();
        final defaultEnd = healthy.controller.state.effectivePlanningPeriodEnd;

        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: healthy.controller)),
        );
        await _settle(tester);

        // Default missing (null) planningPeriodEnd uses month-end.
        expect(healthy.controller.state.planningPeriodEnd, isNull);
        expect(
          find.text(
            'Through ${SharedDateFormatter.formatGregorianShort(defaultEnd)}',
          ),
          findsOneWidget,
        );
        expect(find.text('Reset Month'), findsNothing);
        expect(
          find.byKey(FinanceOverviewTab.horizonExpiredNoticeKey),
          findsNothing,
        );

        // Past horizon stays persisted (not auto-extended), hides daily pace,
        // shows Horizon passed + Reset Month, and resets cleanly on tap.
        final pastHorizon = today.addDays(-2);
        await tester.runAsync(
          () => healthy.controller.setPlanningPeriodEnd(pastHorizon),
        );
        await _settle(tester);
        expect(healthy.controller.state.planningPeriodEnd, pastHorizon);
        expect(
          find.text(
            'Through ${SharedDateFormatter.formatGregorianShort(pastHorizon)}',
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(FinanceOverviewTab.horizonExpiredNoticeKey),
          findsOneWidget,
        );
        expect(find.byKey(FinanceOverviewTab.dailyPaceKey), findsNothing);
        expect(find.text('Reset Month'), findsOneWidget);

        await tester.tap(find.text('Reset Month'));
        await _settle(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await _settle(tester);
        expect(healthy.controller.state.planningPeriodEnd, isNull);
        expect(
          find.byKey(FinanceOverviewTab.horizonExpiredNoticeKey),
          findsNothing,
        );

        // Changed future horizon recalculates daily pace immediately.
        final futureHorizon = today.addDays(9);
        await tester.runAsync(
          () => healthy.controller.setPlanningPeriodEnd(futureHorizon),
        );
        await _settle(tester);
        expect(
          find.text(
            'Through '
            '${SharedDateFormatter.formatGregorianShort(futureHorizon)}',
          ),
          findsOneWidget,
        );
        final updatedPace = FinanceOverviewTab.computeDailyPace(
          availableToSpendCents: healthy
              .controller.state.availableToSpendBreakdown.availableToSpendCents,
          today: today,
          horizonEnd: futureHorizon,
        )!;
        expect(
          find.text(
            '~${FinanceUiFormatters.formatEtbCents(updatedPace.centsPerDay)}'
            '/day · 10 days left',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'horizon picker persists selection and long-press Hero resets '
      'to month-end with feedback',
      (WidgetTester tester) async {
        final haptics = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (MethodCall call) async {
            if (call.method == 'HapticFeedback.vibrate') {
              haptics.add('${call.arguments}');
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        final fixture = await _createFixture(tester);
        final today = CalendarDate.today();
        final defaultEnd = fixture.controller.state.effectivePlanningPeriodEnd;
        final expectedPicked =
            today.isBefore(defaultEnd) ? today.addDays(1) : defaultEnd;
        final targetDay = expectedPicked.day;

        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Long-press when already using month-end gives non-destructive notice.
        await tester.longPress(find.byKey(FinanceOverviewTab.heroCardKey));
        await _settle(tester);
        expect(find.text('Already using month-end horizon.'), findsOneWidget);

        // Tap Through <date> -> verify past dates disabled -> pick targetDay.
        await tester.tap(find.byKey(FinanceOverviewTab.horizonButtonKey));
        await _settle(tester);
        final datePicker = tester.widget<DatePickerDialog>(
          find.byType(DatePickerDialog),
        );
        expect(
          datePicker.firstDate,
          DateTime(today.year, today.month, today.day),
        );
        await tester.tap(
          find.descendant(
            of: find.byType(DatePickerDialog),
            matching: find.text('$targetDay'),
          ),
        );
        await _settle(tester);
        await tester.tap(
          find.descendant(
            of: find.byType(DatePickerDialog),
            matching: find.text('OK'),
          ),
        );
        await _settle(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await _settle(tester);

        expect(fixture.controller.state.planningPeriodEnd, expectedPicked);
        final persisted = await tester.runAsync(
          () => fixture.repo.getOverviewPreferences(),
        );
        expect(persisted?.planningPeriodEnd, expectedPicked);
        expect(
          find.text(
            'Through '
            '${SharedDateFormatter.formatGregorianShort(expectedPicked)}',
          ),
          findsOneWidget,
        );
        expect(find.text('Reset Month'), findsOneWidget);

        // Long-press Hero resets planningPeriodEnd to null and persists.
        await tester.longPress(find.byKey(FinanceOverviewTab.heroCardKey));
        await _settle(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await _settle(tester);

        expect(fixture.controller.state.planningPeriodEnd, isNull);
        final resetPrefs = await tester.runAsync(
          () => fixture.repo.getOverviewPreferences(),
        );
        expect(resetPrefs?.planningPeriodEnd, isNull);
        expect(find.text('Reset Month'), findsNothing);
        expect(
          find.text('Planning horizon reset to end of month.'),
          findsOneWidget,
        );
        expect(haptics, isNotEmpty);
      },
    );
  });

  group('Stage 2A — 2×2 Financial Stat Strip', () {
    testWidgets(
      'collapses empty obligation tiles cleanly (2, 3 full-width, and 4 tiles) '
      'and routes Net Worth & Vault Savings accurately',
      (WidgetTester tester) async {
        final fixture = await _createFixture(
          tester,
          checkingCents: 2000000,
          vaultCents: 800000,
        );
        var openedReports = 0;
        var openedSavings = 0;
        var openedPlan = 0;

        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenReports: () => openedReports += 1,
              onOpenSavingsGoals: () => openedSavings += 1,
              onOpenPlan: () => openedPlan += 1,
            ),
          ),
        );
        await _settle(tester);

        // 2-tile state: Net Worth and Vault Savings only.
        expect(
          find.byKey(FinanceOverviewTab.netWorthTileKey),
          findsOneWidget,
        );
        expect(
          find.byKey(FinanceOverviewTab.vaultSavingsTileKey),
          findsOneWidget,
        );
        expect(find.byKey(FinanceOverviewTab.owedToYouTileKey), findsNothing);
        expect(find.byKey(FinanceOverviewTab.youOweTileKey), findsNothing);

        final netWorthExpected = FinanceUiFormatters.formatEtbCents(
          fixture.controller.state.netFinancialPositionCents,
        );
        final vaultExpected = FinanceUiFormatters.formatEtbCents(
          fixture.controller.state.availableToSpendBreakdown.vaultSavingsCents,
        );
        expect(
          find.descendant(
            of: find.byKey(FinanceOverviewTab.netWorthTileKey),
            matching: find.text(netWorthExpected),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(FinanceOverviewTab.vaultSavingsTileKey),
            matching: find.text(vaultExpected),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(FinanceOverviewTab.netWorthTileKey));
        await _settle(tester);
        expect(openedReports, 1);

        await tester.tap(find.byKey(FinanceOverviewTab.vaultSavingsTileKey));
        await _settle(tester);
        expect(openedSavings, 1);
        expect(openedPlan, 0);

        // Fallback to onOpenPlan when onOpenSavingsGoals is omitted.
        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenPlan: () => openedPlan += 1,
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(find.byKey(FinanceOverviewTab.vaultSavingsTileKey));
        await _settle(tester);
        expect(openedPlan, 1);

        // 3-tile state (receivable only): Owed to You spans full width.
        final today = CalendarDate.today();
        late PartyModel selam;
        await tester.runAsync(() async {
          selam = (await fixture.controller.createParty(name: 'Selam'))!;
          await fixture.controller.lendMoney(
            partyId: selam.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 300000,
            date: today,
            description: 'Short loan',
          );
        });
        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenReports: () {},
              onOpenSavingsGoals: () {},
              onOpenPeopleBalances: () {},
            ),
          ),
        );
        await _settle(tester);

        expect(
          find.byKey(FinanceOverviewTab.owedToYouTileKey),
          findsOneWidget,
        );
        expect(find.byKey(FinanceOverviewTab.youOweTileKey), findsNothing);
        final stripWidth =
            tester.getSize(find.byKey(FinanceOverviewTab.statStripKey)).width;
        final owedWidth = tester
            .getSize(find.byKey(FinanceOverviewTab.owedToYouTileKey))
            .width;
        expect(owedWidth, closeTo(stripWidth, 2.0));

        // 4-tile state (receivable + payable).
        await tester.runAsync(() async {
          final abebe = (await fixture.controller.createParty(name: 'Abebe'))!;
          await fixture.controller.borrowMoney(
            partyId: abebe.id,
            destinationAccountId: 'acc-cbe',
            amountCents: 150000,
            date: today,
            description: 'Borrowed cash',
          );
        });
        await _settle(tester);

        expect(
          find.byKey(FinanceOverviewTab.owedToYouTileKey),
          findsOneWidget,
        );
        expect(find.byKey(FinanceOverviewTab.youOweTileKey), findsOneWidget);
        expect(
          find.text(
            FinanceUiFormatters.formatEtbCents(
              fixture
                  .controller.state.availableToSpendBreakdown.receivablesCents,
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            FinanceUiFormatters.formatEtbCents(
              fixture.controller.state.totalPayablesCents,
            ),
          ),
          findsOneWidget,
        );
        expect(
          tester.getSize(find.byKey(FinanceOverviewTab.owedToYouTileKey)).width,
          lessThan(stripWidth * 0.6),
        );
      },
    );

    testWidgets(
      'deep-links Owed to You and You Owe when unambiguous and falls back '
      'to list when multiple parties or debts match',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final today = CalendarDate.today();
        final calls = <({String? partyId, String? debtId})>[];

        late PartyModel selam;
        late DebtModel selamDebt;
        late PartyModel abebe;
        late DebtModel abebePayable;
        await tester.runAsync(() async {
          selam = (await fixture.controller.createParty(name: 'Selam'))!;
          selamDebt = (await fixture.controller.lendMoney(
            partyId: selam.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 100000,
            date: today,
            description: 'Loan 1',
          ))!;
          abebe = (await fixture.controller.createParty(name: 'Abebe'))!;
          abebePayable = (await fixture.controller.borrowMoney(
            partyId: abebe.id,
            destinationAccountId: 'acc-cbe',
            amountCents: 50000,
            date: today,
            description: 'Payable 1',
          ))!;
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenPeopleBalancesFocus: ({String? partyId, String? debtId}) {
                calls.add((partyId: partyId, debtId: debtId));
              },
            ),
          ),
        );
        await _settle(tester);

        // Single receivable & single payable -> exact partyId + debtId.
        await tester.tap(find.byKey(FinanceOverviewTab.owedToYouTileKey));
        await _settle(tester);
        expect(calls.last, (partyId: selam.id, debtId: selamDebt.id));

        await tester.tap(find.byKey(FinanceOverviewTab.youOweTileKey));
        await _settle(tester);
        expect(calls.last, (partyId: abebe.id, debtId: abebePayable.id));

        // Second receivable for same party -> partyId preserved, debtId null.
        await tester.runAsync(() async {
          await fixture.controller.lendMoney(
            partyId: selam.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 50000,
            date: today,
            description: 'Loan 2',
          );
        });
        await _settle(tester);
        await tester.tap(find.byKey(FinanceOverviewTab.owedToYouTileKey));
        await _settle(tester);
        expect(calls.last, (partyId: selam.id, debtId: null));

        // Second party with payable -> both null.
        await tester.runAsync(() async {
          final dawit = (await fixture.controller.createParty(name: 'Dawit'))!;
          await fixture.controller.borrowMoney(
            partyId: dawit.id,
            destinationAccountId: 'acc-cbe',
            amountCents: 40000,
            date: today,
            description: 'Payable 2',
          );
        });
        await _settle(tester);
        await tester.tap(find.byKey(FinanceOverviewTab.youOweTileKey));
        await _settle(tester);
        expect(calls.last, (partyId: null, debtId: null));

        // Single unassigned receivable (no parties with receivables).
        final unassignedFixture = await _createFixture(tester);
        late DebtModel unassignedDebt;
        await tester.runAsync(() async {
          unassignedDebt = (await unassignedFixture.controller.lendMoney(
            partyId: null,
            sourceAccountId: 'acc-cbe',
            amountCents: 60000,
            date: today,
            description: 'Unassigned loan',
          ))!;
        });
        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: unassignedFixture.controller,
              onOpenPeopleBalancesFocus: ({String? partyId, String? debtId}) {
                calls.add((partyId: partyId, debtId: debtId));
              },
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(find.byKey(FinanceOverviewTab.owedToYouTileKey));
        await _settle(tester);
        expect(calls.last, (partyId: null, debtId: unassignedDebt.id));
      },
    );

    testWidgets(
      'long-press and semantic Copy amount copy formatted ETB values '
      'with snackbar feedback',
      (WidgetTester tester) async {
        final copied = <String>[];
        final haptics = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (MethodCall call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<dynamic, dynamic>;
              copied.add(args['text'] as String);
            } else if (call.method == 'HapticFeedback.vibrate') {
              haptics.add('${call.arguments}');
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        final semanticsHandle = tester.ensureSemantics();
        try {
          final fixture = await _createFixture(
            tester,
            checkingCents: 2500000,
            vaultCents: 1000000,
          );
          final expectedNetWorth = FinanceUiFormatters.formatEtbCents(
            fixture.controller.state.netFinancialPositionCents,
          );
          final expectedVault = FinanceUiFormatters.formatEtbCents(
            fixture.controller.state.availableToSpendBreakdown
                .vaultSavingsCents,
          );

          await tester.pumpWidget(
            _wrapHost(
              FinanceOverviewTab(
                controller: fixture.controller,
                onOpenReports: () {},
                onOpenSavingsGoals: () {},
              ),
            ),
          );
          await _settle(tester);

          // Long-press Net Worth copies formatted amount.
          await tester.longPress(
            find.byKey(FinanceOverviewTab.netWorthTileKey),
          );
          await _settle(tester);
          expect(copied.last, expectedNetWorth);
          expect(haptics, isNotEmpty);
          expect(
            find.text('Copied Net Worth: $expectedNetWorth'),
            findsOneWidget,
          );

          // Semantic custom action 'Copy amount' works on Vault Savings.
          final vaultNode = tester.getSemantics(
            find.byKey(FinanceOverviewTab.vaultSavingsTileKey),
          );
          const copyAction = CustomSemanticsAction(label: 'Copy amount');
          final copyActionId = CustomSemanticsAction.getIdentifier(copyAction);
          expect(
            vaultNode.getSemanticsData().customSemanticsActionIds,
            contains(copyActionId),
          );
          vaultNode.owner!.performAction(
            vaultNode.id,
            SemanticsAction.customAction,
            copyActionId,
          );
          await _settle(tester);
          expect(copied.last, expectedVault);
          expect(
            find.text('Copied Vault Savings: $expectedVault'),
            findsOneWidget,
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'adapts layout across 320dp + 2.0x scale, 360dp, and 1024dp, '
      'and exposes valid accessibility semantics in Light and Dark themes',
      (WidgetTester tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final fixture = await _createFixture(tester);
          final today = CalendarDate.today();
          await tester.runAsync(() async {
            final selam =
                (await fixture.controller.createParty(name: 'Selam'))!;
            await fixture.controller.lendMoney(
              partyId: selam.id,
              sourceAccountId: 'acc-cbe',
              amountCents: 200000,
              date: today,
              description: 'Receivable',
            );
            final abebe =
                (await fixture.controller.createParty(name: 'Abebe'))!;
            await fixture.controller.borrowMoney(
              partyId: abebe.id,
              destinationAccountId: 'acc-cbe',
              amountCents: 100000,
              date: today,
              description: 'Payable',
            );
          });

          addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

          // Narrow 320dp + 2.0x text scale stacks tiles in single column.
          await tester.binding.setSurfaceSize(const Size(320, 780));
          for (final mode in const <ThemeMode>[
            ThemeMode.light,
            ThemeMode.dark,
          ]) {
            await tester.pumpWidget(
              _wrapHost(
                FinanceOverviewTab(
                  key: ValueKey<ThemeMode>(mode),
                  controller: fixture.controller,
                  onOpenReports: () {},
                  onOpenSavingsGoals: () {},
                  onOpenPeopleBalancesFocus: ({partyId, debtId}) {},
                ),
                themeMode: mode,
                textScale: 2.0,
              ),
            );
            await _settle(tester);

            final netPos =
                tester.getTopLeft(
                  find.byKey(FinanceOverviewTab.netWorthTileKey),
                );
            final vaultPos = tester
                .getTopLeft(find.byKey(FinanceOverviewTab.vaultSavingsTileKey));
            expect(vaultPos.dx, closeTo(netPos.dx, 0.5));
            expect(vaultPos.dy, greaterThan(netPos.dy));
            expect(tester.takeException(), isNull);
          }

          // Standard 360dp phone renders 2×2 grid with >= 48dp touch targets.
          await tester.binding.setSurfaceSize(const Size(360, 800));
          await tester.pumpWidget(
            _wrapHost(
              FinanceOverviewTab(
                controller: fixture.controller,
                onOpenReports: () {},
                onOpenPeopleBalancesFocus: ({String? partyId, String? debtId}) {
                },
              ),
            ),
          );
          await _settle(tester);

          final netRect =
              tester.getRect(find.byKey(FinanceOverviewTab.netWorthTileKey));
          final vaultRect =
              tester.getRect(
                find.byKey(FinanceOverviewTab.vaultSavingsTileKey),
              );
          expect(netRect.top, closeTo(vaultRect.top, 0.5));
          expect(vaultRect.left, greaterThan(netRect.left));
          expect(netRect.height, greaterThanOrEqualTo(48.0));
          expect(vaultRect.height, greaterThanOrEqualTo(48.0));
          expect(
            tester
                .getSize(find.byKey(FinanceOverviewTab.owedToYouTileKey))
                .height,
            greaterThanOrEqualTo(48.0),
          );
          expect(
            tester.getSize(find.byKey(FinanceOverviewTab.youOweTileKey)).height,
            greaterThanOrEqualTo(48.0),
          );

          // Semantics: Net Worth is interactive button; Vault Savings has no
          // callback so is NOT flagged as a button, yet still supports copy.
          final netData = tester
              .getSemantics(find.byKey(FinanceOverviewTab.netWorthTileKey))
              .getSemanticsData();
          expect(netData.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(netData.hasAction(SemanticsAction.tap), isTrue);
          expect(netData.hasAction(SemanticsAction.longPress), isTrue);
          expect(netData.label, contains('Net Worth:'));

          final vaultData = tester
              .getSemantics(find.byKey(FinanceOverviewTab.vaultSavingsTileKey))
              .getSemanticsData();
          expect(vaultData.hasFlag(SemanticsFlag.isButton), isFalse);
          expect(vaultData.hasAction(SemanticsAction.tap), isFalse);
          expect(vaultData.hasAction(SemanticsAction.longPress), isTrue);
          expect(vaultData.label, contains('Vault Savings:'));

          // Wide 1024dp viewport renders cleanly without overflow.
          await tester.binding.setSurfaceSize(const Size(1024, 820));
          await tester.pumpWidget(
            _wrapHost(
              FinanceOverviewTab(
                controller: fixture.controller,
                onOpenReports: () {},
                onOpenSavingsGoals: () {},
                onOpenPeopleBalancesFocus: ({String? partyId, String? debtId}) {
                },
              ),
            ),
          );
          await _settle(tester);
          expect(
            find.byKey(FinanceOverviewTab.statStripKey),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });
}
