import 'dart:async' show unawaited;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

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
  double devicePixelRatio = 2.0,
  bool wrapInFinanceScope = true,
}) {
  Widget body = Scaffold(body: SafeArea(child: child));
  if (wrapInFinanceScope) {
    body = FinanceThemeScope(child: body);
  }
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    builder: (BuildContext context, Widget? widget) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(
          textScaler: TextScaler.linear(textScale),
          devicePixelRatio: devicePixelRatio,
        ),
        child: widget!,
      );
    },
    home: body,
  );
}

Future<({AppDatabase db, FinanceController controller})> _createOverviewFixture(
  WidgetTester tester, {
  List<AccountModel>? initialAccounts,
  bool seedMonthActivity = false,
  bool seedPendingSms = false,
  bool seedLegacyNonEtb = false,
  bool seedShortfall = false,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(
    repository: DriftFinanceRepository(db),
  );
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
    final todayIso = today.toIsoString();

    await controller.completeSetup(
      initialAccounts ??
          <AccountModel>[
            AccountModel(
              id: 'acc-cbe',
              name: 'CBE Checking 5678',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              openingBalanceCents: 2500000,
              openingBalanceDate: '2026-11-01',
            ),
            AccountModel(
              id: 'acc-vault',
              name: 'Emergency Vault',
              type: AccountType.asset,
              subType: AccountSubType.savingsVault,
              openingBalanceCents: 1000000,
              openingBalanceDate: '2026-11-01',
            ),
            AccountModel(
              id: 'acc-card',
              name: 'Travel Card',
              type: AccountType.liability,
              subType: AccountSubType.creditCard,
              openingBalanceCents: -50000,
              openingBalanceDate: '2026-11-01',
            ),
          ],
    );

    if (seedMonthActivity) {
      final expCatId =
          controller.state.categories.firstWhere((c) => c.type == 'expense').id;
      final incCatId =
          controller.state.categories.firstWhere((c) => c.type == 'income').id;
      await controller.recordDirectIncome(
        accountId: 'acc-cbe',
        categoryId: incCatId,
        amountCents: 500000,
        date: today,
        description: 'Monthly Salary',
      );
      await controller.recordDirectExpense(
        accountId: 'acc-cbe',
        categoryId: expCatId,
        amountCents: 120000,
        date: today,
        description: 'Groceries',
      );
      final party = await controller.createParty(name: 'Selam');
      if (party != null) {
        await controller.lendMoney(
          partyId: party.id,
          sourceAccountId: 'acc-cbe',
          amountCents: 80000,
          date: today,
          description: 'Short loan',
        );
      }
    }

    if (seedShortfall) {
      final shortfallAccountId =
          (initialAccounts != null && initialAccounts.isNotEmpty)
              ? initialAccounts.first.id
              : 'acc-cbe';
      await controller.addCommitment(
        CommitmentModel(
          id: 'comm-rent',
          title: 'Annual Rent',
          amountCents: 4000000,
          dueDate: today,
          direction: CommitmentDirection.outflow,
          recurringRule: 'none',
          linkedAccountId: shortfallAccountId,
        ),
      );
    }

    if (seedPendingSms) {
      await controller.importSmsMessages(
        rawMessages: const <String>[
          'Your account 1****5678 was debited with ETB 120.00 for Coffee. '
              'Available Balance: ETB 24,880.00. '
              'https://cs.bankofabyssinia.com/slip/?trx=FT26330S42SMS',
        ],
        receivedAtUtc: DateTime.utc(2026, 11, 22, 9, 5, 0),
      );
    }

    if (seedLegacyNonEtb) {
      final createdAt = DateTime.utc(2026, 10, 1);
      await db.into(db.accountsTable).insert(
            AccountsTableCompanion.insert(
              id: 'acc-usd',
              name: 'Legacy USD Account',
              type: 'asset',
              subType: const Value('bank'),
              currencyCode: const Value('USD'),
              openingBalanceCents: const Value(25000),
              openingBalanceDate: const Value('2026-10-01'),
              createdAt: createdAt,
            ),
          );
      await db.into(db.journalEntriesTable).insert(
            JournalEntriesTableCompanion.insert(
              id: 'je-usd-legacy',
              entryType: 'standard',
              description: 'Legacy USD Entry',
              occurrenceDate: todayIso,
              createdAt: createdAt,
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'post-usd-dr',
              entryId: 'je-usd-legacy',
              accountId: SystemControlAccounts.expense,
              amountCents: 5000,
              direction: 'debit',
              accountMovementDate: todayIso,
              categoryId: const Value('cat-food'),
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'post-usd-cr',
              entryId: 'je-usd-legacy',
              accountId: 'acc-usd',
              amountCents: 5000,
              direction: 'credit',
              accountMovementDate: todayIso,
            ),
          );
      await controller.loadAll();
    }
  });

  return (db: db, controller: controller);
}

void main() {
  configureSqliteForHostTests();

  group('Stage 4.2 — FinanceOverviewTab Visual Migration & Regression', () {
    testWidgets(
      'Renders Hero Card, Prepaid Credit, Income vs Expenses snapshot, '
      'Spending Breakdown, 7-Day Trend, Recent Activity, and Legacy Archive',
      (WidgetTester tester) async {
        final fixture = await _createOverviewFixture(
          tester,
          seedMonthActivity: true,
          seedPendingSms: true,
          seedLegacyNonEtb: true,
        );

        var openedReports = 0;
        var openedTransactions = 0;
        var openedAccounts = 0;
        var openedPeople = 0;
        var openedLegacy = 0;

        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenReports: () => openedReports += 1,
              onOpenTransactions: () => openedTransactions += 1,
              onOpenAccounts: () => openedAccounts += 1,
              onOpenPeopleBalances: () => openedPeople += 1,
              onOpenLegacyArchive: () => openedLegacy += 1,
            ),
            wrapInFinanceScope: false,
          ),
        );
        await _settle(tester);

        // Standalone FinanceOverviewTab activates FinanceThemeScope internally.
        final listCtx = tester.element(find.byType(ListView));
        expect(DaywellFinanceTheme.isActive(listCtx), isTrue);

        // Hero Card figures & tabular figures enforcement.
        expect(find.text('Available to Spend'), findsOneWidget);
        expect(find.text('+ Prepaid Card Credit'), findsOneWidget);
        expect(find.text('Net Worth'), findsOneWidget);
        expect(find.text('Vault Savings'), findsOneWidget);
        expect(find.text('Owed to You'), findsOneWidget);

        final heroAmount = find.byType(FinanceAmountText).first;
        final heroText = tester.widget<Text>(
          find.descendant(of: heroAmount, matching: find.byType(Text)),
        );
        expect(
          heroText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Interactive Owed to You link preserves ValueKey & 48dp min target.
        final owedBtn = find.byKey(
          const ValueKey<String>('finance_overview_owed_to_you_btn'),
        );
        expect(tester.getSize(owedBtn).height, greaterThanOrEqualTo(48.0));
        await tester.tap(owedBtn);
        await _settle(tester);
        expect(openedPeople, 1);

        // Consolidated alerts: highest-priority exception strip + disclosure sheet.
        expect(find.byType(DaywellStatusBanner), findsOneWidget);
        expect(find.text('Check Accounts'), findsOneWidget);
        expect(
          find.byKey(FinanceOverviewTab.moreAlertsButtonKey),
          findsOneWidget,
        );
        expect(find.text('2 more notices'), findsOneWidget);

        // Open Attention & Notices sheet to verify every alert & action remain available.
        await tester.tap(find.byKey(FinanceOverviewTab.moreAlertsButtonKey));
        await _settle(tester);
        expect(find.text('Attention & Notices'), findsOneWidget);
        expect(find.byType(DaywellStatusBanner), findsAtLeastNWidgets(3));
        expect(find.text('Open SMS Inbox'), findsOneWidget);
        expect(
          find.text('Historical Non-ETB Records Preserved'),
          findsOneWidget,
        );

        // Dismiss non-ETB notice safely from the disclosure sheet.
        await tester.ensureVisible(find.byTooltip('Dismiss'));
        await _settle(tester);
        await tester.tap(find.byTooltip('Dismiss'));
        await _settle(tester);
        expect(
          find.text('Historical Non-ETB Records Preserved'),
          findsNothing,
        );
        await tester.ensureVisible(find.text('Close'));
        await _settle(tester);
        await tester.tap(find.text('Close'));
        await _settle(tester);
        expect(find.text('1 more notice'), findsOneWidget);

        final listScrollable = find.byType(Scrollable).first;

        // This Month summary + Spending Breakdown + 7-Day Trend + Recent Activity.
        await tester.scrollUntilVisible(
          find.text('This Month'),
          200,
          scrollable: listScrollable,
        );
        await _settle(tester);
        expect(find.text('This Month'), findsOneWidget);
        expect(find.text('Income'), findsWidgets);
        expect(find.text('Expenses'), findsOneWidget);
        expect(find.text('Net'), findsOneWidget);
        expect(find.text('Spending Breakdown'), findsOneWidget);
        expect(find.byType(DaywellProgressBar), findsAtLeastNWidgets(1));

        await tester.tap(find.text('Full Report'));
        await _settle(tester);
        expect(openedReports, 1);

        // Cash Flow Trend renders when real activity exists.
        await tester.scrollUntilVisible(
          find.text('Cash Flow Trend'),
          200,
          scrollable: listScrollable,
        );
        await _settle(tester);
        expect(
            find.byKey(FinanceOverviewTab.trendChartCardKey), findsOneWidget);

        // Compact Accounts Snapshot rail appears without full card chrome.
        await tester.scrollUntilVisible(
          find.byKey(FinanceOverviewTab.accountsSnapshotSectionKey),
          200,
          scrollable: listScrollable,
        );
        await _settle(tester);
        expect(find.text('Manage'), findsNothing);
        expect(find.text('CBE Checking 5678'), findsOneWidget);
        expect(find.text('SMS differs'), findsNothing);
        expect(find.text('Prepaid 500.00 ETB'), findsNothing);

        await tester.scrollUntilVisible(
          find.text('Recent Activity'),
          200,
          scrollable: listScrollable,
        );
        await _settle(tester);
        expect(
          find.byKey(FinanceOverviewTab.recentActivitySectionKey),
          findsOneWidget,
        );
        expect(find.byType(DaywellGroupedSection), findsAtLeastNWidgets(1));
        expect(find.byType(DaywellListRow), findsAtLeastNWidgets(1));
        await tester.tap(
          find.byKey(FinanceOverviewTab.recentActivitySeeAllButtonKey),
        );
        await _settle(tester);
        expect(openedTransactions, 1);

        // Tapping the alert strip still navigates to Accounts.
        await tester.scrollUntilVisible(
          find.text('Check Accounts'),
          -200,
          scrollable: listScrollable,
        );
        await _settle(tester);
        await tester.tap(find.text('Check Accounts'));
        await _settle(tester);
        expect(openedAccounts, 1);

        // Collapsible Legacy Archive expands and invokes callback.
        await tester.scrollUntilVisible(
          find.text('Legacy Non-ETB Archive (Read-Only)'),
          200,
          scrollable: listScrollable,
        );
        await _settle(tester);
        await tester.tap(find.text('Legacy Non-ETB Archive (Read-Only)'));
        await _settle(tester);
        expect(find.text('Legacy USD Account (USD)'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Open Legacy Archive'),
          200,
          scrollable: listScrollable,
        );
        await _settle(tester);
        await tester.tap(find.text('Open Legacy Archive'));
        await _settle(tester);
        expect(openedLegacy, 1);
      },
    );

    testWidgets(
      'Shortfall badge & banner, Breakdown sheet, omitted recording actions '
      '& Accounts, hidden empty 7-Day Trend, and empty Recent Activity work',
      (WidgetTester tester) async {
        final manyAccounts = <AccountModel>[
          for (var i = 1; i <= 7; i++)
            AccountModel(
              id: 'acc-$i',
              name: 'ETB Account $i',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              openingBalanceCents: 100000 * i,
              openingBalanceDate: '2026-11-01',
            ),
        ];
        final fixture = await _createOverviewFixture(
          tester,
          initialAccounts: manyAccounts,
          seedShortfall: true,
        );

        var openedPlan = 0;
        var openedTransactions = 0;
        var openedSmsDrafts = 0;

        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenPlan: () => openedPlan += 1,
              onOpenTransactions: () => openedTransactions += 1,
              onOpenSmsDrafts: () => openedSmsDrafts += 1,
            ),
          ),
        );
        await _settle(tester);

        // Shortfall badge & action banner.
        expect(find.text('Shortfall'), findsOneWidget);
        expect(find.text('Upcoming Obligations Exceed Cash'), findsOneWidget);
        await tester.tap(find.text('Review Planning'));
        await _settle(tester);
        expect(openedPlan, 1);

        // Breakdown sheet opens via DaywellSheet with grouped metrics & Close.
        await tester.tap(find.text('Breakdown'));
        await _settle(tester);
        expect(find.text('Available to Spend Breakdown'), findsOneWidget);
        expect(find.byKey(DaywellSheetKeys.grabberKey), findsOneWidget);
        expect(find.text('Everyday Cash'), findsOneWidget);
        expect(find.text('− Due Bills & Commitments'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await _settle(tester);
        expect(find.text('Available to Spend Breakdown'), findsNothing);

        // Quick Actions & embedded Accounts are removed from Overview.
        expect(find.text('Expense'), findsNothing);
        expect(find.text('Transfer'), findsNothing);
        expect(find.text('Split Expense'), findsNothing);
        expect(find.text('Lend'), findsNothing);
        expect(find.text('Borrow'), findsNothing);
        expect(find.text('SMS Import'), findsNothing);
        expect(find.text('View All 7 Accounts'), findsNothing);
        final listScrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.byKey(FinanceOverviewTab.accountsSnapshotSectionKey),
          200,
          scrollable: listScrollable,
        );
        await _settle(tester);
        expect(
          find.byKey(FinanceOverviewTab.accountsSnapshotSectionKey),
          findsOneWidget,
        );

        // No real daily activity -> 7-Day Trend card is hidden (no fake chart).
        expect(find.byKey(FinanceOverviewTab.trendChartCardKey), findsNothing);
        expect(openedSmsDrafts, 0);

        // Planning horizon date picker & Reset Month button.
        final nextEnd = CalendarDate(year: 2026, month: 12, day: 28);
        unawaited(fixture.controller.setPlanningPeriodEnd(nextEnd));
        await _settle(tester);
        final resetMonthBtn = find.text('Reset Month');
        await tester.scrollUntilVisible(
          resetMonthBtn,
          -200,
          scrollable: listScrollable,
        );
        await tester.ensureVisible(resetMonthBtn);
        await _settle(tester);
        await tester.tap(resetMonthBtn);
        await _settle(tester);
        expect(fixture.controller.state.planningPeriodEnd, isNull);
        expect(find.text('Reset Month'), findsNothing);

        // Default full-screen SMS review route when onOpenSmsDrafts is omitted.
        final smsFixture = await _createOverviewFixture(
          tester,
          seedPendingSms: true,
        );
        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: smsFixture.controller)),
        );
        await _settle(tester);
        await tester.ensureVisible(
          find.byKey(FinanceOverviewTab.moreAlertsButtonKey),
        );
        await _settle(tester);
        await tester.tap(find.byKey(FinanceOverviewTab.moreAlertsButtonKey));
        await _settle(tester);
        await tester.ensureVisible(find.text('Open SMS Inbox'));
        await _settle(tester);
        await tester.tap(find.text('Open SMS Inbox'));
        await _settle(tester);
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        await tester.binding.handlePopRoute();
        await _settle(tester);

        // Empty Recent Activity routes cleanly to Transactions.
        final emptyFixture = await _createOverviewFixture(
          tester,
          initialAccounts: const <AccountModel>[],
        );
        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: emptyFixture.controller,
              onOpenTransactions: () => openedTransactions += 1,
            ),
          ),
        );
        await _settle(tester);
        await tester.scrollUntilVisible(
          find.text('No recent activity yet'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await _settle(tester);
        expect(find.byType(DaywellEmptyState), findsOneWidget);
        await tester.tap(find.text('Go to Transactions'));
        await _settle(tester);
        expect(openedTransactions, 1);
      },
    );

    testWidgets(
      'Survives Light & Dark Finance themes, 320dp + 2.0x text scale, 1024dp '
      'wide width, and preserves non-Finance DaywellTheme isolation',
      (WidgetTester tester) async {
        final fixture = await _createOverviewFixture(
          tester,
          seedMonthActivity: true,
          seedPendingSms: true,
          seedLegacyNonEtb: true,
          seedShortfall: true,
        );

        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapHost(
              FinanceOverviewTab(
                key: ValueKey<ThemeMode>(mode),
                controller: fixture.controller,
                onOpenReports: () {},
                onOpenAccounts: () {},
                onOpenPlan: () {},
                onOpenPeopleBalances: () {},
                onOpenLegacyArchive: () {},
              ),
              themeMode: mode,
              textScale: 2.0,
            ),
          );
          await _settle(tester);

          // Scroll full snapshot & open Breakdown sheet under 320dp + 2.0x scale.
          final listScrollable = find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          );
          await tester.drag(
            find.byType(ListView),
            const Offset(0, -1400),
          );
          await _settle(tester);
          await tester.drag(
            find.byType(ListView),
            const Offset(0, 1400),
          );
          await _settle(tester);

          await tester.scrollUntilVisible(
            find.text('Breakdown'),
            -200,
            scrollable: listScrollable,
          );
          await tester.ensureVisible(find.text('Breakdown'));
          await _settle(tester);
          await tester.tap(find.text('Breakdown'));
          await _settle(tester);
          expect(find.text('Available to Spend Breakdown'), findsOneWidget);
          await tester.ensureVisible(find.text('Close'));
          await _settle(tester);
          await tester.tap(find.text('Close'));
          await _settle(tester);

          expect(tester.takeException(), isNull);
        }

        // 360dp standard Android phone width sanity check.
        await tester.binding.setSurfaceSize(const Size(360, 800));
        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenReports: () {},
              onOpenAccounts: () {},
              onOpenPlan: () {},
              onOpenPeopleBalances: () {},
            ),
          ),
        );
        await _settle(tester);
        expect(find.text('Available to Spend'), findsOneWidget);
        expect(find.byType(DaywellStatusBanner), findsOneWidget);
        expect(
          find.byKey(FinanceOverviewTab.moreAlertsButtonKey),
          findsOneWidget,
        );
        expect(find.textContaining('need attention'), findsOneWidget);
        expect(
          tester
              .getSize(find.byKey(FinanceOverviewTab.horizonButtonKey))
              .height,
          greaterThanOrEqualTo(48.0),
        );
        expect(
          tester
              .getSize(find.byKey(FinanceOverviewTab.moreAlertsButtonKey))
              .height,
          greaterThanOrEqualTo(48.0),
        );
        expect(tester.takeException(), isNull);

        // Wide viewport sanity.
        await tester.binding.setSurfaceSize(const Size(1024, 820));
        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenReports: () {},
              onOpenAccounts: () {},
              onOpenPeopleBalances: () {},
            ),
          ),
        );
        await _settle(tester);
        expect(find.text('Available to Spend'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Non-Finance DaywellTheme sibling isolation check.
        late BuildContext nonFinanceCtx;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Column(
                children: [
                  Builder(
                    builder: (BuildContext context) {
                      nonFinanceCtx = context;
                      return const DaywellCard(child: Text('Non-Finance'));
                    },
                  ),
                  Expanded(
                    child: FinanceOverviewTab(controller: fixture.controller),
                  ),
                ],
              ),
            ),
          ),
        );
        await _settle(tester);
        expect(DaywellFinanceTheme.isActive(nonFinanceCtx), isFalse);
        expect(
          DaywellFinanceTheme.isActive(
            tester.element(find.byType(ListView)),
          ),
          isTrue,
        );
      },
    );
  });
}
