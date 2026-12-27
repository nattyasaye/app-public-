import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/application/finance/finance_overview_snapshot.dart';
import 'package:personal_management_app/application/finance/finance_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_overview_insight_sheets.dart';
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
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    builder: (BuildContext context, Widget? widget) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(textScaler: TextScaler.linear(textScale)),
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
      CalendarDate today,
      String expenseCategoryId,
      String incomeCategoryId,
    })> _createFixture(
  WidgetTester tester, {
  int checkingCents = 5000000,
  int vaultCents = 1000000,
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

  final today = CalendarDate.today();
  var expenseCategoryId = '';
  var incomeCategoryId = '';

  await tester.runAsync(() async {
    await db.ensureInitialized();
    final openingDate = today.subtractDays(200).toIsoString();
    await controller.completeSetup(<AccountModel>[
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Checking 5678',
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
    incomeCategoryId =
        controller.state.categories.firstWhere((c) => c.type == 'income').id;
    expenseCategoryId = controller.state.categories
        .firstWhere((c) => c.type == 'expense' && c.parentId == null)
        .id;
  });

  return (
    db: db,
    repo: repo,
    controller: controller,
    today: today,
    expenseCategoryId: expenseCategoryId,
    incomeCategoryId: incomeCategoryId,
  );
}

FinanceModuleState _buildReconciliationState() {
  final etbBank = AccountModel(
    id: 'acc-etb',
    name: 'ETB Checking',
    type: AccountType.asset,
    subType: AccountSubType.bank,
    currencyCode: 'ETB',
    openingBalanceCents: 2000000,
    openingBalanceDate: '2026-10-01',
  );
  final etbVault = AccountModel(
    id: 'acc-vault',
    name: 'ETB Vault',
    type: AccountType.asset,
    subType: AccountSubType.savingsVault,
    currencyCode: 'ETB',
    openingBalanceCents: 500000,
    openingBalanceDate: '2026-10-01',
  );
  final usdBank = AccountModel(
    id: 'acc-usd',
    name: 'USD Bank',
    type: AccountType.asset,
    subType: AccountSubType.bank,
    currencyCode: 'USD',
    openingBalanceCents: 100000,
    openingBalanceDate: '2026-10-01',
  );
  final expenseCtrl = AccountModel(
    id: SystemControlAccounts.expense,
    name: 'Expense Control',
    type: AccountType.expense,
    subType: AccountSubType.nominalExpense,
    isSystem: true,
  );
  final incomeCtrl = AccountModel(
    id: SystemControlAccounts.income,
    name: 'Income Control',
    type: AccountType.income,
    subType: AccountSubType.nominalIncome,
    isSystem: true,
  );
  final catFood = TransactionCategoryModel(
    id: 'cat-food',
    name: 'Food',
    type: 'expense',
  );
  final catSalary = TransactionCategoryModel(
    id: 'cat-salary',
    name: 'Salary',
    type: 'income',
  );

  final entries = <JournalEntryModel>[
    // Week 1 (Dec 1–7): Salary +5000, Expense -1200
    JournalEntryModel(
      id: 'je-sal',
      entryType: EntryType.standard,
      description: 'Salary',
      occurrenceDate: '2026-12-02',
    ),
    JournalEntryModel(
      id: 'je-exp-w1',
      entryType: EntryType.standard,
      description: 'Groceries',
      occurrenceDate: '2026-12-03',
    ),
    // Week 2 (Dec 8–14): Cross-bucket refund only (-300 expense -> net +300)
    JournalEntryModel(
      id: 'je-ref-w2',
      entryType: EntryType.standard,
      description: 'Refund from W1',
      occurrenceDate: '2026-12-10',
    ),
    // Week 3 (Dec 15–21): Transfer (excluded), voided expense (excluded), USD (excluded)
    JournalEntryModel(
      id: 'je-tr',
      entryType: EntryType.transfer,
      description: 'Vault move',
      occurrenceDate: '2026-12-16',
    ),
    JournalEntryModel(
      id: 'je-void',
      entryType: EntryType.standard,
      description: 'Voided',
      occurrenceDate: '2026-12-17',
      isVoided: true,
    ),
    JournalEntryModel(
      id: 'je-usd',
      entryType: EntryType.standard,
      description: 'USD lunch',
      occurrenceDate: '2026-12-18',
    ),
    // Week 4 (Dec 22–28): Expense -400
    JournalEntryModel(
      id: 'je-exp-w4',
      entryType: EntryType.standard,
      description: 'Utilities',
      occurrenceDate: '2026-12-24',
    ),
  ];

  final postings = <PostingModel>[
    PostingModel(
      id: 'p-sal-dr',
      entryId: 'je-sal',
      accountId: 'acc-etb',
      amountCents: 500000,
      direction: PostingDirection.debit,
      accountMovementDate: '2026-12-02',
    ),
    PostingModel(
      id: 'p-sal-cr',
      entryId: 'je-sal',
      accountId: SystemControlAccounts.income,
      amountCents: 500000,
      direction: PostingDirection.credit,
      accountMovementDate: '2026-12-02',
      categoryId: 'cat-salary',
    ),
    PostingModel(
      id: 'p-w1-dr',
      entryId: 'je-exp-w1',
      accountId: SystemControlAccounts.expense,
      amountCents: 120000,
      direction: PostingDirection.debit,
      accountMovementDate: '2026-12-03',
      categoryId: 'cat-food',
    ),
    PostingModel(
      id: 'p-w1-cr',
      entryId: 'je-exp-w1',
      accountId: 'acc-etb',
      amountCents: 120000,
      direction: PostingDirection.credit,
      accountMovementDate: '2026-12-03',
    ),
    PostingModel(
      id: 'p-ref-dr',
      entryId: 'je-ref-w2',
      accountId: 'acc-etb',
      amountCents: 30000,
      direction: PostingDirection.debit,
      accountMovementDate: '2026-12-10',
    ),
    PostingModel(
      id: 'p-ref-cr',
      entryId: 'je-ref-w2',
      accountId: SystemControlAccounts.expense,
      amountCents: 30000,
      direction: PostingDirection.credit,
      accountMovementDate: '2026-12-10',
      categoryId: 'cat-food',
    ),
    PostingModel(
      id: 'p-tr-dr',
      entryId: 'je-tr',
      accountId: 'acc-vault',
      amountCents: 250000,
      direction: PostingDirection.debit,
      accountMovementDate: '2026-12-16',
    ),
    PostingModel(
      id: 'p-tr-cr',
      entryId: 'je-tr',
      accountId: 'acc-etb',
      amountCents: 250000,
      direction: PostingDirection.credit,
      accountMovementDate: '2026-12-16',
    ),
    PostingModel(
      id: 'p-void-dr',
      entryId: 'je-void',
      accountId: SystemControlAccounts.expense,
      amountCents: 80000,
      direction: PostingDirection.debit,
      accountMovementDate: '2026-12-17',
      categoryId: 'cat-food',
    ),
    PostingModel(
      id: 'p-void-cr',
      entryId: 'je-void',
      accountId: 'acc-etb',
      amountCents: 80000,
      direction: PostingDirection.credit,
      accountMovementDate: '2026-12-17',
    ),
    PostingModel(
      id: 'p-usd-dr',
      entryId: 'je-usd',
      accountId: SystemControlAccounts.expense,
      amountCents: 60000,
      direction: PostingDirection.debit,
      accountMovementDate: '2026-12-18',
      categoryId: 'cat-food',
    ),
    PostingModel(
      id: 'p-usd-cr',
      entryId: 'je-usd',
      accountId: 'acc-usd',
      amountCents: 60000,
      direction: PostingDirection.credit,
      accountMovementDate: '2026-12-18',
    ),
    PostingModel(
      id: 'p-w4-dr',
      entryId: 'je-exp-w4',
      accountId: SystemControlAccounts.expense,
      amountCents: 40000,
      direction: PostingDirection.debit,
      accountMovementDate: '2026-12-24',
      categoryId: 'cat-food',
    ),
    PostingModel(
      id: 'p-w4-cr',
      entryId: 'je-exp-w4',
      accountId: 'acc-etb',
      amountCents: 40000,
      direction: PostingDirection.credit,
      accountMovementDate: '2026-12-24',
    ),
  ];

  return FinanceModuleState(
    accounts: <AccountModel>[
      etbBank,
      etbVault,
      usdBank,
      expenseCtrl,
      incomeCtrl
    ],
    categories: <TransactionCategoryModel>[catFood, catSalary],
    journalEntries: entries,
    postings: postings,
  );
}

void main() {
  configureSqliteForHostTests();

  group('Stage 2D — Trend Bucket Reconciliation & Calendar Rules', () {
    test(
      'preserves signed cross-bucket refunds, excludes transfers/voids/USD, '
      'and reconciles bucket sums identically to Stage 2C period totals',
      () {
        final state = _buildReconciliationState();
        final cache = FinanceOverviewCache();
        final today = CalendarDate(year: 2026, month: 12, day: 28);

        for (final mode in kSupportedOverviewPeriodModes) {
          final snap = cache.periodSnapshot(state, mode: mode, today: today);
          final sumIncome =
              snap.buckets.fold<int>(0, (sum, b) => sum + b.incomeCents);
          final sumExpense =
              snap.buckets.fold<int>(0, (sum, b) => sum + b.expenseCents);
          final sumNet =
              snap.buckets.fold<int>(0, (sum, b) => sum + b.netCents);

          expect(
            sumIncome,
            snap.comparison.currentOccurrence.incomeCents,
            reason: 'Income sum mismatch for $mode',
          );
          expect(
            sumExpense,
            snap.comparison.currentOccurrence.expenseCents,
            reason: 'Expense sum mismatch for $mode',
          );
          expect(
            sumNet,
            snap.comparison.currentOccurrence.netCashflowCents,
            reason: 'Net sum mismatch for $mode',
          );
          for (final b in snap.buckets) {
            expect(b.incomeCents - b.expenseCents, b.netCents);
          }
        }

        // Verify December thisMonth weekly buckets specifically.
        final decSnap = cache.periodSnapshot(
          state,
          mode: ReportPeriodMode.thisMonth,
          today: today,
        );
        expect(decSnap.buckets.length, 5);
        // Week 1: Dec 1–7 (+5000 income, +1200 expense, +3800 net)
        expect(decSnap.buckets[0].incomeCents, 500000);
        expect(decSnap.buckets[0].expenseCents, 120000);
        expect(decSnap.buckets[0].netCents, 380000);
        // Week 2: Dec 8–14 (refund only: expense -300, net +300, hasActivity true)
        expect(decSnap.buckets[1].incomeCents, 0);
        expect(decSnap.buckets[1].expenseCents, -30000);
        expect(decSnap.buckets[1].netCents, 30000);
        expect(decSnap.buckets[1].hasActivity, isTrue);
        // Week 3: Dec 15–21 (only transfer, voided, and USD -> empty)
        expect(decSnap.buckets[2].incomeCents, 0);
        expect(decSnap.buckets[2].expenseCents, 0);
        expect(decSnap.buckets[2].netCents, 0);
        expect(decSnap.buckets[2].hasActivity, isFalse);
        // Week 4: Dec 22–28 (+400 expense, -400 net)
        expect(decSnap.buckets[3].expenseCents, 40000);
        expect(decSnap.buckets[3].netCents, -40000);
        // Week 5: partial Dec 29–31 (empty)
        expect(decSnap.buckets[4].start,
            CalendarDate(year: 2026, month: 12, day: 29));
        expect(decSnap.buckets[4].end,
            CalendarDate(year: 2026, month: 12, day: 31));
        expect(decSnap.buckets[4].hasActivity, isFalse);
      },
    );

    test(
      'handles Ethiopian Pagume leap (6 days) & non-leap (5 days), Gregorian '
      'leap-year Feb 29, and year rollover in Last 30 Days',
      () {
        const emptyState = FinanceModuleState();

        // Ethiopian leap year 2015 E.C. (2015 % 4 == 3) -> 6 Pagume daily buckets.
        final ethLeapStart =
            EthiopianDate(year: 2015, month: 13, day: 1).toCalendarDate();
        final ethLeapEnd =
            EthiopianDate(year: 2015, month: 13, day: 6).toCalendarDate();
        final ethLeapBuckets = buildOverviewTrendBuckets(
          state: emptyState,
          period: ResolvedReportPeriod(
            mode: ReportPeriodMode.ethiopianMonth,
            currentStart: ethLeapStart.toIsoString(),
            currentEnd: ethLeapEnd.toIsoString(),
            previousStart: ethLeapStart.subtractDays(30).toIsoString(),
            previousEnd: ethLeapStart.subtractDays(1).toIsoString(),
            label: 'Pagume 2015 E.C.',
            baselineLabel: 'Nehase 2015 E.C.',
            daysInCurrent: 6,
            daysInPrevious: 30,
          ),
        );
        expect(ethLeapBuckets.length, 6);
        expect(ethLeapBuckets.last.shortLabel, 'Pag 6');

        // Gregorian leap year 2024: Feb ends on 29th (partial bucket is single day Feb 29).
        final feb2024Period =
            DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: ReportPeriodMode.thisMonth,
          todayIso: '2024-02-15',
        );
        final feb2024Buckets = buildOverviewTrendBuckets(
          state: emptyState,
          period: feb2024Period,
        );
        expect(feb2024Buckets.length, 5);
        expect(feb2024Buckets.last.start.toIsoString(), '2024-02-29');
        expect(feb2024Buckets.last.end.toIsoString(), '2024-02-29');

        // Last 30 Days across year boundary (Dec 12, 2026 -> Jan 10, 2027).
        final rolloverPeriod =
            DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: ReportPeriodMode.last30Days,
          todayIso: '2027-01-10',
        );
        final rolloverBuckets = buildOverviewTrendBuckets(
          state: emptyState,
          period: rolloverPeriod,
        );
        expect(rolloverBuckets.first.start.toIsoString(), '2026-12-12');
        expect(rolloverBuckets.last.end.toIsoString(), '2027-01-10');
        expect(rolloverBuckets.first.shortLabel, contains('Dec'));
        expect(rolloverBuckets.last.shortLabel, contains('Jan'));

        // This Year 2024: 12 monthly buckets with Feb ending on 29th.
        final year2024Period =
            DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: ReportPeriodMode.thisYear,
          todayIso: '2024-06-01',
        );
        final year2024Buckets = buildOverviewTrendBuckets(
          state: emptyState,
          period: year2024Period,
        );
        expect(year2024Buckets.length, 12);
        expect(year2024Buckets[1].end.toIsoString(), '2024-02-29');
      },
    );

    test(
      'caches buckets inside FinanceOverviewCache, invalidates on ledger or '
      'date rollover, and preserves unrelated Stage 1 caches',
      () {
        final state = _buildReconciliationState();
        final cache = FinanceOverviewCache();
        final day1 = CalendarDate(year: 2026, month: 12, day: 28);
        final day2 = CalendarDate(year: 2027, month: 1, day: 2);

        cache.overviewSnapshot(state, today: day1);
        final reconBefore = cache.reconciliationComputeCount;
        final trend7Before = cache.sevenDayTrendComputeCount;
        final periodBefore = cache.periodSnapshotComputeCount;

        // Switching mode computes that mode once without touching recon/7-day caches.
        cache.periodSnapshot(state,
            mode: ReportPeriodMode.thisYear, today: day1);
        expect(cache.periodSnapshotComputeCount, periodBefore + 1);
        expect(cache.reconciliationComputeCount, reconBefore);
        expect(cache.sevenDayTrendComputeCount, trend7Before);

        // Repeat hit is free.
        cache.periodSnapshot(state,
            mode: ReportPeriodMode.thisYear, today: day1);
        expect(cache.periodSnapshotComputeCount, periodBefore + 1);

        // Date rollover invalidates period cache cleanly.
        final janSnap = cache.periodSnapshot(
          state,
          mode: ReportPeriodMode.thisMonth,
          today: day2,
        );
        expect(cache.periodSnapshotComputeCount, periodBefore + 2);
        expect(janSnap.period.currentStart, '2027-01-01');
        expect(janSnap.buckets.every((b) => !b.hasActivity), isTrue);
      },
    );
  });

  group('Stage 2D — Overview Trend Widget & Sheet Interactions', () {
    testWidgets(
      'synchronizes trend with Stage 2C period selector, opens FinanceTrendSheet '
      'focused on tapped bucket, preserves period on return, excludes pending '
      'SMS drafts, and keeps Stage 2A/2B widgets unchanged',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        var openedReports = 0;

        await tester.runAsync(() async {
          // Record activity outside trailing 7 days so trend depends on period mode!
          final sixtyDaysAgo = fixture.today.subtractDays(60);
          await fixture.controller.recordDirectIncome(
            accountId: 'acc-cbe',
            categoryId: fixture.incomeCategoryId,
            amountCents: 400000,
            date: fixture.today,
            description: 'Current income',
          );
          await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 150000,
            date: fixture.today,
            description: 'Current expense',
          );
          await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 75000,
            date: sixtyDaysAgo,
            description: 'Older expense',
          );
          await fixture.controller.addCommitment(
            CommitmentModel(
              id: 'comm-stage2d',
              title: 'Internet Bill',
              amountCents: 50000,
              dueDate: fixture.today,
              direction: CommitmentDirection.outflow,
              recurringRule: 'none',
              linkedAccountId: 'acc-cbe',
            ),
          );
          await fixture.repo.importSmsDrafts(
            rawMessages: const <String>[
              'Dear Customer, your Account 1000****5678 has been debited with '
                  'ETB 999.00. Ref FT261227STAGE2D.',
            ],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 12, 27, 9, 0),
          );
          await fixture.controller.loadAll();
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenReports: () => openedReports += 1,
            ),
          ),
        );
        await _settle(tester);

        final availableBefore = fixture
            .controller.state.availableToSpendBreakdown.availableToSpendCents;
        final netWorthBefore =
            fixture.controller.state.netFinancialPositionCents;
        final vaultBefore = fixture
            .controller.state.availableToSpendBreakdown.vaultSavingsCents;

        // Pending SMS draft is excluded from trend totals.
        final monthSnap = fixture.controller.overviewCache.periodSnapshot(
          fixture.controller.state,
          mode: ReportPeriodMode.thisMonth,
          today: fixture.today,
        );
        expect(
          monthSnap.buckets.fold<int>(0, (s, b) => s + b.expenseCents),
          monthSnap.comparison.currentOccurrence.expenseCents,
        );

        // Switch Stage 2C selector to Year -> trend heading switches to Monthly.
        final switcher = find.byKey(FinanceOverviewTab.periodSwitcherKey);
        await tester.ensureVisible(switcher);
        await _settle(tester);
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Year')),
        );
        await _settle(tester);
        expect(find.text('Cash Flow Trend'), findsOneWidget);
        expect(find.textContaining('Monthly · '), findsOneWidget);
        expect(find.text('Net Movement'), findsNothing);

        // Tapping bucket 0 opens FinanceTrendSheet pre-selected on bucket 0 with Year preserved.
        final bucket0 = find.byKey(FinanceOverviewTab.trendBucketKey(0));
        await tester.ensureVisible(bucket0);
        await _settle(tester);
        await tester.tap(bucket0);
        await _settle(tester);

        expect(find.byKey(FinanceTrendSheet.sheetKey), findsOneWidget);
        final trSegment =
            tester.widget<DaywellSegmentedControl<ReportPeriodMode>>(
          find.descendant(
            of: find.byKey(FinanceTrendSheet.sheetKey),
            matching: find.byType(DaywellSegmentedControl<ReportPeriodMode>),
          ),
        );
        expect(trSegment.selectedValue, ReportPeriodMode.thisYear);
        expect(find.textContaining('Tap again for all.'), findsOneWidget);

        // Close sheet and confirm period remains Year.
        Navigator.of(tester.element(find.byKey(FinanceTrendSheet.sheetKey)))
            .pop();
        await _settle(tester);
        expect(
          fixture.controller.state.overviewPeriodMode,
          ReportPeriodMode.thisYear,
        );

        // Stage 2A & Stage 2B widgets remain unchanged.
        expect(
          fixture
              .controller.state.availableToSpendBreakdown.availableToSpendCents,
          availableBefore,
        );
        expect(
          fixture.controller.state.netFinancialPositionCents,
          netWorthBefore,
        );
        expect(
          fixture.controller.state.availableToSpendBreakdown.vaultSavingsCents,
          vaultBefore,
        );
        await tester.drag(find.byType(ListView).first, const Offset(0, 800));
        await _settle(tester);
        expect(find.text('1 SMS draft(s) ready to review'), findsOneWidget);
        expect(
          find.byKey(FinanceOverviewTab.upcomingSectionKey),
          findsOneWidget,
        );
        expect(find.text('Internet Bill'), findsOneWidget);

        // Verify narrow 320dp + 2.0x text scale renders cleanly in light and dark modes.
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final mode in const <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            KeyedSubtree(
              key: ValueKey<ThemeMode>(mode),
              child: _wrapHost(
                FinanceOverviewTab(
                  controller: fixture.controller,
                  onOpenReports: () => openedReports += 1,
                ),
                themeMode: mode,
                textScale: 2.0,
              ),
            ),
          );
          await _settle(tester);
          final verticalScrollable = find.descendant(
            of: find.byType(FinanceOverviewTab),
            matching: find.byWidgetPredicate(
              (Widget widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          );
          final trendTitleFinder = find.text('Cash Flow Trend');
          await tester.scrollUntilVisible(
            trendTitleFinder,
            200,
            scrollable: verticalScrollable,
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
          expect(trendTitleFinder, findsOneWidget);

          final trendCardFinder =
              find.byKey(FinanceOverviewTab.trendChartCardKey);
          await tester.scrollUntilVisible(
            trendCardFinder,
            200,
            scrollable: verticalScrollable,
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
          expect(trendCardFinder, findsOneWidget);
        }
        expect(openedReports, 0);
      },
    );
  });

  group('Stage 3.3 — Zero-Baseline Chart Scaling', () {
    FinanceOverviewTrendBucket makeBucket(
      int index, {
      required String label,
      required String shortLabel,
      required int incomeCents,
      required int expenseCents,
    }) {
      final date = CalendarDate(year: 2026, month: 12, day: index + 1);
      return FinanceOverviewTrendBucket(
        index: index,
        label: label,
        shortLabel: shortLabel,
        start: date,
        end: date,
        incomeCents: incomeCents,
        expenseCents: expenseCents,
        netCents: incomeCents - expenseCents,
      );
    }

    test(
        'computeScale and computeBarHeight keep zeros at 0 and scale '
        'positive and negative spans proportionally', () {
      // 1. All-positive data preserves full positive track height.
      final allPos = <FinanceOverviewTrendBucket>[
        makeBucket(
          0,
          label: 'Day 1',
          shortLabel: 'D1',
          incomeCents: 100000,
          expenseCents: 40000,
        ),
        makeBucket(
          1,
          label: 'Day 2',
          shortLabel: 'D2',
          incomeCents: 0,
          expenseCents: 0,
        ),
      ];
      final posScale = FinanceOverviewTrendChart.computeScale(allPos);
      expect(posScale.hasNegative, isFalse);
      expect(posScale.maxPositive, 100000);
      expect(posScale.maxNegative, 0);
      expect(posScale.positiveTrackHeight, 96.0);
      expect(posScale.negativeTrackHeight, 0.0);
      expect(
        FinanceOverviewTrendChart.computeBarHeight(
          0,
          maxPositive: posScale.maxPositive,
          maxNegative: posScale.maxNegative,
          positiveTrackHeight: posScale.positiveTrackHeight,
          negativeTrackHeight: posScale.negativeTrackHeight,
        ),
        0.0,
      );

      // 2. All-zero data strictly returns 0.0 (never a fake stub).
      final allZero = <FinanceOverviewTrendBucket>[
        makeBucket(
          0,
          label: 'Day 1',
          shortLabel: 'D1',
          incomeCents: 0,
          expenseCents: 0,
        ),
      ];
      final zeroScale = FinanceOverviewTrendChart.computeScale(allZero);
      expect(zeroScale.hasNegative, isFalse);
      expect(zeroScale.maxPositive, 0);
      expect(
        FinanceOverviewTrendChart.computeBarHeight(
          0,
          maxPositive: zeroScale.maxPositive,
          maxNegative: zeroScale.maxNegative,
          positiveTrackHeight: zeroScale.positiveTrackHeight,
          negativeTrackHeight: zeroScale.negativeTrackHeight,
        ),
        0.0,
      );

      // 3. Negative-only reversal uses full negative track height.
      final negIncomeOnly = <FinanceOverviewTrendBucket>[
        makeBucket(
          0,
          label: 'Day 1',
          shortLabel: 'D1',
          incomeCents: -50000,
          expenseCents: 0,
        ),
      ];
      final negOnlyScale =
          FinanceOverviewTrendChart.computeScale(negIncomeOnly);
      expect(negOnlyScale.hasNegative, isTrue);
      expect(negOnlyScale.maxPositive, 0);
      expect(negOnlyScale.maxNegative, 50000);
      expect(negOnlyScale.positiveTrackHeight, 0.0);
      expect(negOnlyScale.negativeTrackHeight, 96.0);
      expect(
        FinanceOverviewTrendChart.computeBarHeight(
          -50000,
          maxPositive: negOnlyScale.maxPositive,
          maxNegative: negOnlyScale.maxNegative,
          positiveTrackHeight: negOnlyScale.positiveTrackHeight,
          negativeTrackHeight: negOnlyScale.negativeTrackHeight,
        ),
        96.0,
      );

      // 4. Negative expense refund only scales proportionally downward.
      final negRefundOnly = <FinanceOverviewTrendBucket>[
        makeBucket(
          0,
          label: 'Day 1',
          shortLabel: 'D1',
          incomeCents: 0,
          expenseCents: -25000,
        ),
        makeBucket(
          1,
          label: 'Day 2',
          shortLabel: 'D2',
          incomeCents: 0,
          expenseCents: -50000,
        ),
      ];
      final refundScale = FinanceOverviewTrendChart.computeScale(negRefundOnly);
      expect(refundScale.positiveTrackHeight, 0.0);
      expect(refundScale.negativeTrackHeight, 96.0);
      expect(
        FinanceOverviewTrendChart.computeBarHeight(
          -25000,
          maxPositive: refundScale.maxPositive,
          maxNegative: refundScale.maxNegative,
          positiveTrackHeight: refundScale.positiveTrackHeight,
          negativeTrackHeight: refundScale.negativeTrackHeight,
        ),
        closeTo(48.0, 0.001),
      );

      // 5. Mixed positive & negative splits track strictly by span ratio.
      final mixed = <FinanceOverviewTrendBucket>[
        makeBucket(
          0,
          label: 'Day 1',
          shortLabel: 'D1',
          incomeCents: 100000,
          expenseCents: 40000,
        ),
        makeBucket(
          1,
          label: 'Day 2',
          shortLabel: 'D2',
          incomeCents: -50000,
          expenseCents: -25000,
        ),
      ];
      final mixedScale = FinanceOverviewTrendChart.computeScale(mixed);
      expect(mixedScale.hasNegative, isTrue);
      expect(mixedScale.maxPositive, 100000);
      expect(mixedScale.maxNegative, 50000);
      expect(
        mixedScale.positiveTrackHeight + mixedScale.negativeTrackHeight,
        closeTo(96.0, 0.001),
      );
      expect(mixedScale.positiveTrackHeight, closeTo(64.0, 0.001));
      expect(mixedScale.negativeTrackHeight, closeTo(32.0, 0.001));
      for (final b in mixed) {
        expect(b.incomeCents - b.expenseCents, b.netCents);
      }
    });

    testWidgets(
      'renders positive bars above baseline, negative bars below baseline, '
      'zeros at 0 height, signed semantics, and preserves tap selection',
      (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        try {
          final buckets = <FinanceOverviewTrendBucket>[
            makeBucket(
              0,
              label: 'Week 1',
              shortLabel: 'W1',
              incomeCents: 100000,
              expenseCents: 40000,
            ),
            makeBucket(
              1,
              label: 'Week 2',
              shortLabel: 'W2',
              incomeCents: -50000,
              expenseCents: 0,
            ),
            makeBucket(
              2,
              label: 'Week 3',
              shortLabel: 'W3',
              incomeCents: 0,
              expenseCents: -25000,
            ),
            makeBucket(
              3,
              label: 'Week 4',
              shortLabel: 'W4',
              incomeCents: 0,
              expenseCents: 0,
            ),
          ];

          int? selected;
          await tester.pumpWidget(
            _wrapHost(
              Padding(
                padding: const EdgeInsets.all(16),
                child: FinanceOverviewTrendChart(
                  buckets: buckets,
                  selectedIndex: null,
                  onSelectBucket: (idx) => selected = idx,
                ),
              ),
            ),
          );
          await _settle(tester);

          final baselineFinder =
              find.byKey(FinanceOverviewTrendChart.zeroBaselineKey);
          expect(baselineFinder, findsOneWidget);
          final baselineRect = tester.getRect(baselineFinder);

          final posIncome0 = tester.getRect(
            find.byKey(FinanceOverviewTrendChart.positiveIncomeBarKey(0)),
          );
          final posExpense0 = tester.getRect(
            find.byKey(FinanceOverviewTrendChart.positiveExpenseBarKey(0)),
          );
          final negIncome1 = tester.getRect(
            find.byKey(FinanceOverviewTrendChart.negativeIncomeBarKey(1)),
          );
          final negExpense2 = tester.getRect(
            find.byKey(FinanceOverviewTrendChart.negativeExpenseBarKey(2)),
          );
          final posIncome3 = tester.getRect(
            find.byKey(FinanceOverviewTrendChart.positiveIncomeBarKey(3)),
          );
          final posExpense3 = tester.getRect(
            find.byKey(FinanceOverviewTrendChart.positiveExpenseBarKey(3)),
          );

          expect(posIncome0.height, closeTo(64.0, 0.1));
          expect(posExpense0.height, closeTo(25.6, 0.1));
          expect(posIncome0.bottom, lessThanOrEqualTo(baselineRect.top + 0.01));
          expect(
              posExpense0.bottom, lessThanOrEqualTo(baselineRect.top + 0.01));

          expect(negIncome1.height, closeTo(32.0, 0.1));
          expect(
              negIncome1.top, greaterThanOrEqualTo(baselineRect.bottom - 0.01));

          expect(negExpense2.height, closeTo(16.0, 0.1));
          expect(negExpense2.top,
              greaterThanOrEqualTo(baselineRect.bottom - 0.01));

          expect(posIncome3.height, 0.0);
          expect(posExpense3.height, 0.0);

          expect(
            find.text('* Below zero baseline: net refund or reversal'),
            findsOneWidget,
          );

          // Signed reversal semantics include explicit non-color note.
          expect(
            find.bySemanticsLabel(
              RegExp(r'Week 2.*includes net refund or reversal'),
            ),
            findsOneWidget,
          );

          // Bucket tap selection still fires.
          await tester.tap(find.byKey(FinanceTrendSheet.barKey(2)));
          await _settle(tester);
          expect(selected, 2);
        } finally {
          handle.dispose();
        }
      },
    );
  });
}
