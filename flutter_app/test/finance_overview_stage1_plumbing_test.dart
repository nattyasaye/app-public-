import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/application/finance/finance_overview_snapshot.dart';
import 'package:personal_management_app/application/finance/finance_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/app_settings_policy.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_overview_insight_sheets.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_content_host.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Widget _wrapHost(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: ThemeMode.light,
    home: FinanceThemeScope(
      child: Scaffold(body: SafeArea(child: child)),
    ),
  );
}

Future<AppSetting?> _readSetting(AppDatabase db, String key) async {
  final rows = await db.select(db.appSettings).get();
  for (final row in rows) {
    if (row.key == key) return row;
  }
  return null;
}

Future<
    ({
      AppDatabase db,
      DriftFinanceRepository repo,
      FinanceController controller,
      CalendarDate today,
      String expenseCategoryId,
      String incomeCategoryId,
    })> _createFixture({
  WidgetTester? tester,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final repo = DriftFinanceRepository(db);
  final controller = FinanceController(repository: repo);

  if (tester != null) {
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      controller.dispose();
      await tester.runAsync(
        () => db.close().timeout(const Duration(seconds: 10)),
      );
    });
  } else {
    addTearDown(() async {
      controller.dispose();
      await db.close().timeout(const Duration(seconds: 10));
    });
  }

  final today = CalendarDate.today();
  var expenseCategoryId = '';
  var incomeCategoryId = '';

  Future<void> seed() async {
    await db.ensureInitialized();
    final openingDate = today.subtractDays(90).toIsoString();
    await controller.completeSetup(
      <AccountModel>[
        AccountModel(
          id: 'acc-cbe',
          name: 'CBE Checking',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          openingBalanceCents: 5000000,
          openingBalanceDate: openingDate,
        ),
        AccountModel(
          id: 'acc-telebirr',
          name: 'Telebirr Wallet',
          type: AccountType.asset,
          subType: AccountSubType.mobileMoney,
          openingBalanceCents: 1500000,
          openingBalanceDate: openingDate,
        ),
      ],
    );
    incomeCategoryId =
        controller.state.categories.firstWhere((c) => c.type == 'income').id;
    expenseCategoryId = controller.state.categories
        .firstWhere((c) => c.type == 'expense' && c.parentId == null)
        .id;
  }

  if (tester != null) {
    await tester.runAsync(seed);
  } else {
    await seed();
  }

  return (
    db: db,
    repo: repo,
    controller: controller,
    today: today,
    expenseCategoryId: expenseCategoryId,
    incomeCategoryId: incomeCategoryId,
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 1 — Overview preferences persistence (AppSettings, schema v18)',
      () {
    test(
        '1. persists, restores, skips unchanged writes, and clears '
        'planningPeriodEnd', () async {
      final fixture = await _createFixture();
      expect(fixture.db.schemaVersion, 18);
      expect(
        AppSettingsBackupPolicy.documentedUserOwnedKeys,
        contains(DriftFinanceRepository.planningHorizonKey),
      );

      final targetDate = CalendarDate(year: 2027, month: 3, day: 15);
      await fixture.controller.setPlanningPeriodEnd(targetDate);

      final firstRow = await _readSetting(
        fixture.db,
        DriftFinanceRepository.planningHorizonKey,
      );
      expect(firstRow, isNotNull);
      expect(firstRow!.value, targetDate.toIsoString());

      // Repeating identical write must be a no-op (updatedAt unchanged).
      await fixture.repo.setPlanningPeriodEnd(targetDate);
      final secondRow = await _readSetting(
        fixture.db,
        DriftFinanceRepository.planningHorizonKey,
      );
      expect(secondRow!.updatedAt, firstRow.updatedAt);

      // Fresh controller restores persisted planningPeriodEnd.
      final restored = FinanceController(repository: fixture.repo);
      addTearDown(restored.dispose);
      await restored.loadAll();
      expect(restored.state.planningPeriodEnd, targetDate);

      // Clearing to null deletes the row and stays cleared after reload.
      await restored.setPlanningPeriodEnd(null);
      final clearedRow = await _readSetting(
        fixture.db,
        DriftFinanceRepository.planningHorizonKey,
      );
      expect(clearedRow, isNull);

      final reloaded = FinanceController(repository: fixture.repo);
      addTearDown(reloaded.dispose);
      await reloaded.loadAll();
      expect(reloaded.state.planningPeriodEnd, isNull);
    });

    test(
        '2. persists and restores every supported overviewPeriodMode and '
        'normalizes custom to thisMonth', () async {
      final fixture = await _createFixture();
      expect(
        AppSettingsBackupPolicy.documentedUserOwnedKeys,
        contains(DriftFinanceRepository.overviewPeriodModeKey),
      );

      for (final mode in kSupportedOverviewPeriodModes) {
        await fixture.controller.setOverviewPeriodMode(mode);
        final row = await _readSetting(
          fixture.db,
          DriftFinanceRepository.overviewPeriodModeKey,
        );
        expect(row, isNotNull);
        expect(row!.value, mode.name);

        // Skipping unchanged write keeps updatedAt identical.
        await fixture.repo.setOverviewPeriodMode(mode);
        final repeatRow = await _readSetting(
          fixture.db,
          DriftFinanceRepository.overviewPeriodModeKey,
        );
        expect(repeatRow!.updatedAt, row.updatedAt);

        final restored = FinanceController(repository: fixture.repo);
        addTearDown(restored.dispose);
        await restored.loadAll();
        expect(restored.state.overviewPeriodMode, mode);
      }

      // Unsupported custom mode normalizes safely to thisMonth.
      await fixture.controller.setOverviewPeriodMode(ReportPeriodMode.custom);
      expect(
        fixture.controller.state.overviewPeriodMode,
        ReportPeriodMode.thisMonth,
      );
      final storedAfterCustom = await _readSetting(
        fixture.db,
        DriftFinanceRepository.overviewPeriodModeKey,
      );
      expect(storedAfterCustom!.value, ReportPeriodMode.thisMonth.name);
    });

    test('3. handles missing, empty, and malformed stored preferences safely',
        () async {
      final fixture = await _createFixture();

      // Missing keys -> null / thisMonth.
      final missing = await fixture.repo.getOverviewPreferences();
      expect(missing.planningPeriodEnd, isNull);
      expect(missing.overviewPeriodMode, ReportPeriodMode.thisMonth);

      // Empty values.
      final now = DateTime.utc(2026, 12, 1);
      await fixture.db.into(fixture.db.appSettings).insertOnConflictUpdate(
            AppSettingsCompanion.insert(
              key: DriftFinanceRepository.planningHorizonKey,
              value: '   ',
              updatedAt: now,
            ),
          );
      await fixture.db.into(fixture.db.appSettings).insertOnConflictUpdate(
            AppSettingsCompanion.insert(
              key: DriftFinanceRepository.overviewPeriodModeKey,
              value: '',
              updatedAt: now,
            ),
          );
      final empty = await fixture.repo.getOverviewPreferences();
      expect(empty.planningPeriodEnd, isNull);
      expect(empty.overviewPeriodMode, ReportPeriodMode.thisMonth);

      // Malformed / unsupported values.
      await fixture.db.into(fixture.db.appSettings).insertOnConflictUpdate(
            AppSettingsCompanion.insert(
              key: DriftFinanceRepository.planningHorizonKey,
              value: 'not-a-date',
              updatedAt: now,
            ),
          );
      await fixture.db.into(fixture.db.appSettings).insertOnConflictUpdate(
            AppSettingsCompanion.insert(
              key: DriftFinanceRepository.overviewPeriodModeKey,
              value: 'custom',
              updatedAt: now,
            ),
          );
      final invalid = await fixture.repo.getOverviewPreferences();
      expect(invalid.planningPeriodEnd, isNull);
      expect(invalid.overviewPeriodMode, ReportPeriodMode.thisMonth);
      expect(
          parseOverviewPeriodMode('unknownMode'), ReportPeriodMode.thisMonth);
      expect(parseOverviewPeriodMode(null), ReportPeriodMode.thisMonth);
    });
  });

  group('Stage 1 — FinanceOverviewCache memoization & invalidation', () {
    test(
      '4. invalidates only caches whose actual dependencies changed',
      () async {
        final fixture = await _createFixture();
        final cache = FinanceOverviewCache();
        var current = fixture.controller.state;

        cache.overviewSnapshot(current, today: fixture.today);
        expect(cache.sevenDayTrendComputeCount, 0);
        cache.sevenDayTrend(current, today: fixture.today);
        var expPresent = 1;
        var expRecon = 1;
        var expPeriod = 1;
        var expTrend = 1;

        void step(
          String label,
          FinanceModuleState next, {
          required bool invalidatesPresent,
          required bool invalidatesRecon,
          required bool invalidatesPeriod,
          required bool invalidatesTrend,
          CalendarDate? today,
        }) {
          final effectiveDay = today ?? fixture.today;
          final trendBeforeSnapshot = cache.sevenDayTrendComputeCount;
          if (invalidatesPresent) expPresent += 1;
          if (invalidatesRecon) expRecon += 1;
          if (invalidatesPeriod) expPeriod += 1;
          if (invalidatesTrend) expTrend += 1;

          cache.overviewSnapshot(next, today: effectiveDay);
          expect(
            cache.sevenDayTrendComputeCount,
            trendBeforeSnapshot,
            reason: 'overviewSnapshot skips sevenDayTrend after $label',
          );
          cache.sevenDayTrend(next, today: effectiveDay);
          expect(
            cache.presentAllComputeCount,
            expPresent,
            reason: 'presentAll after $label',
          );
          expect(
            cache.reconciliationComputeCount,
            expRecon,
            reason: 'reconciliation after $label',
          );
          expect(
            cache.periodSnapshotComputeCount,
            expPeriod,
            reason: 'periodSnapshot after $label',
          );
          expect(
            cache.sevenDayTrendComputeCount,
            expTrend,
            reason: 'sevenDayTrend after $label',
          );
          current = next;
        }

        // Core ledger lists affect all 4 caches.
        step(
          'accounts replaced',
          current.copyWith(accounts: List<AccountModel>.from(current.accounts)),
          invalidatesPresent: true,
          invalidatesRecon: true,
          invalidatesPeriod: true,
          invalidatesTrend: true,
        );
        step(
          'journalEntries replaced',
          current.copyWith(
            journalEntries:
                List<JournalEntryModel>.from(current.journalEntries),
          ),
          invalidatesPresent: true,
          invalidatesRecon: true,
          invalidatesPeriod: true,
          invalidatesTrend: true,
        );
        step(
          'postings replaced',
          current.copyWith(postings: List<PostingModel>.from(current.postings)),
          invalidatesPresent: true,
          invalidatesRecon: true,
          invalidatesPeriod: true,
          invalidatesTrend: true,
        );

        // Categories affect presentation + category spend (period), NOT recon or 7d trend.
        step(
          'categories replaced',
          current.copyWith(
            categories: List<TransactionCategoryModel>.from(current.categories),
          ),
          invalidatesPresent: true,
          invalidatesRecon: false,
          invalidatesPeriod: true,
          invalidatesTrend: false,
        );

        // Debts & allocations affect presentation, period, and 7d trend, NOT recon.
        step(
          'debts replaced',
          current.copyWith(debts: List<DebtModel>.from(current.debts)),
          invalidatesPresent: true,
          invalidatesRecon: false,
          invalidatesPeriod: true,
          invalidatesTrend: true,
        );
        step(
          'settlementAllocations replaced',
          current.copyWith(
            settlementAllocations: List<SettlementAllocationModel>.from(
              current.settlementAllocations,
            ),
          ),
          invalidatesPresent: true,
          invalidatesRecon: false,
          invalidatesPeriod: true,
          invalidatesTrend: true,
        );

        // SMS drafts affect presentation + recon, NOT period or 7d trend.
        step(
          'smsDrafts replaced',
          current.copyWith(
            smsDrafts: List<FinanceSmsDraftModel>.from(current.smsDrafts),
          ),
          invalidatesPresent: true,
          invalidatesRecon: true,
          invalidatesPeriod: false,
          invalidatesTrend: false,
        );

        // Parties, commitments, and commitmentSettlements affect ONLY presentation.
        step(
          'parties replaced',
          current.copyWith(parties: List<PartyModel>.from(current.parties)),
          invalidatesPresent: true,
          invalidatesRecon: false,
          invalidatesPeriod: false,
          invalidatesTrend: false,
        );
        step(
          'commitments replaced',
          current.copyWith(
            commitments: List<CommitmentModel>.from(current.commitments),
          ),
          invalidatesPresent: true,
          invalidatesRecon: false,
          invalidatesPeriod: false,
          invalidatesTrend: false,
        );
        step(
          'commitmentSettlements replaced',
          current.copyWith(
            commitmentSettlements: List<CommitmentSettlementModel>.from(
              current.commitmentSettlements,
            ),
          ),
          invalidatesPresent: true,
          invalidatesRecon: false,
          invalidatesPeriod: false,
          invalidatesTrend: false,
        );

        // Advancing today invalidates date-dependent caches only.
        step(
          'day advanced',
          current,
          invalidatesPresent: false,
          invalidatesRecon: false,
          invalidatesPeriod: true,
          invalidatesTrend: true,
          today: fixture.today.addDays(1),
        );

        // Changing planningPeriodEnd or overviewPeriodMode leaves unrelated caches warm.
        final horizonDate = fixture.today.addDays(45);
        step(
          'planningPeriodEnd set',
          current.copyWith(planningPeriodEnd: horizonDate),
          invalidatesPresent: false,
          invalidatesRecon: false,
          invalidatesPeriod: false,
          invalidatesTrend: false,
          today: fixture.today.addDays(1),
        );
        step(
          'planningPeriodEnd cleared',
          current.copyWith(clearPlanningPeriodEnd: true),
          invalidatesPresent: false,
          invalidatesRecon: false,
          invalidatesPeriod: false,
          invalidatesTrend: false,
          today: fixture.today.addDays(1),
        );
        step(
          'overviewPeriodMode changed',
          current.copyWith(overviewPeriodMode: ReportPeriodMode.ethiopianMonth),
          invalidatesPresent: false,
          invalidatesRecon: false,
          invalidatesPeriod: false,
          invalidatesTrend: false,
          today: fixture.today.addDays(1),
        );

        // Requesting a different periodSnapshot mode computes that mode once
        // without invalidating the cached thisMonth snapshot or other caches.
        cache.periodSnapshot(
          current,
          mode: ReportPeriodMode.ethiopianMonth,
          today: fixture.today.addDays(1),
        );
        expect(cache.periodSnapshotComputeCount, expPeriod + 1);
        expect(cache.presentAllComputeCount, expPresent);
        expect(cache.reconciliationComputeCount, expRecon);
        expect(cache.sevenDayTrendComputeCount, expTrend);
      },
    );

    test(
      '4b. setting, changing, and clearing planningPeriodEnd updates live '
      'availableToSpendBreakdown without leaving stale horizon totals',
      () async {
        final fixture = await _createFixture();
        final defaultEnd = fixture.today.endOfGregorianMonth;
        final futureDueDate = defaultEnd.addDays(15);

        await fixture.controller.addCommitment(
          CommitmentModel(
            id: 'comm-future-rent',
            title: 'Future Rent',
            amountCents: 200000,
            dueDate: futureDueDate,
            linkedAccountId: 'acc-cbe',
          ),
        );

        final baselineAvailable =
            fixture.controller.state.availableToSpendCents;
        final baselinePresentCount =
            fixture.controller.overviewCache.presentAllComputeCount;

        // Warm cache on default horizon.
        fixture.controller.overviewCache.overviewSnapshot(
          fixture.controller.state,
          today: fixture.today,
        );
        final warmedPresentCount =
            fixture.controller.overviewCache.presentAllComputeCount;
        final warmedPeriodCount =
            fixture.controller.overviewCache.periodSnapshotComputeCount;
        expect(warmedPresentCount, greaterThanOrEqualTo(baselinePresentCount));

        // Extending planningPeriodEnd past futureDueDate deducts the bill live.
        await fixture.controller.setPlanningPeriodEnd(futureDueDate);
        expect(
          fixture.controller.state.availableToSpendCents,
          baselineAvailable - 200000,
        );
        fixture.controller.overviewCache.overviewSnapshot(
          fixture.controller.state,
          today: fixture.today,
        );
        expect(
          fixture.controller.overviewCache.presentAllComputeCount,
          warmedPresentCount,
        );
        expect(
          fixture.controller.overviewCache.periodSnapshotComputeCount,
          warmedPeriodCount,
        );

        // Clearing planningPeriodEnd restores end-of-month horizon live.
        await fixture.controller.setPlanningPeriodEnd(null);
        expect(
          fixture.controller.state.effectivePlanningPeriodEnd,
          defaultEnd,
        );
        expect(
          fixture.controller.state.availableToSpendCents,
          baselineAvailable,
        );
      },
    );

    testWidgets(
      '5. avoids repeated presentAll(...) calls during unrelated rebuilds',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester: tester);
        await tester.runAsync(() async {
          await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 25000,
            date: fixture.today,
            description: 'Coffee beans',
          );
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceWorkspaceContentHost(
              controller: fixture.controller,
              destination: FinanceDestination.overview,
              onSelectDestination: (_) {},
            ),
          ),
        );
        await _settle(tester);

        final overview = tester.widget<FinanceOverviewTab>(
          find.byType(FinanceOverviewTab),
        );
        expect(overview.listenToController, isFalse);

        final initialCount =
            fixture.controller.overviewCache.presentAllComputeCount;
        expect(initialCount, 1);

        // Unrelated filter state updates trigger rebuilds without touching
        // ledger collections -> cache hit in O(1).
        fixture.controller.setSearchQuery('coffee');
        await _settle(tester);
        fixture.controller.setSearchQuery('');
        await _settle(tester);
        expect(
          fixture.controller.overviewCache.presentAllComputeCount,
          initialCount,
        );

        // Real ledger write invalidates and recomputes cleanly.
        await tester.runAsync(() async {
          await fixture.controller.recordDirectIncome(
            accountId: 'acc-cbe',
            categoryId: fixture.incomeCategoryId,
            amountCents: 100000,
            date: fixture.today,
            description: 'Bonus',
          );
        });
        await _settle(tester);
        expect(
          fixture.controller.overviewCache.presentAllComputeCount,
          greaterThan(initialCount),
        );
      },
    );
  });

  group('Stage 1 — Navigation IDs, refunds, insight sync & trend labels', () {
    testWidgets(
      '6. preserves accountId, partyId, and debtId from Overview through '
      'FinanceWorkspaceContentHost',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester: tester);
        String? capturedAccountId;
        String? fallbackSelectedAccountId;
        String? capturedPartyId;
        String? capturedDebtId;
        FinanceDestination? lastDestination;

        await tester.pumpWidget(
          _wrapHost(
            FinanceWorkspaceContentHost(
              controller: fixture.controller,
              destination: FinanceDestination.overview,
              onSelectDestination: (dest) => lastDestination = dest,
              onOpenAccount: ({String? accountId}) {
                capturedAccountId = accountId;
              },
              onOpenPeopleBalances: ({String? partyId, String? debtId}) {
                capturedPartyId = partyId;
                capturedDebtId = debtId;
              },
            ),
          ),
        );
        await _settle(tester);

        var overview = tester.widget<FinanceOverviewTab>(
          find.byType(FinanceOverviewTab),
        );
        overview.onOpenAccount!(accountId: 'acc-telebirr');
        expect(capturedAccountId, 'acc-telebirr');

        overview.onOpenPeopleBalancesFocus!(
          partyId: 'party-42',
          debtId: 'debt-99',
        );
        expect(capturedPartyId, 'party-42');
        expect(capturedDebtId, 'debt-99');

        // Fallback path when onOpenAccount is omitted still selects accountId
        // and navigates to Accounts.
        await tester.pumpWidget(
          _wrapHost(
            FinanceWorkspaceContentHost(
              controller: fixture.controller,
              destination: FinanceDestination.overview,
              onSelectDestination: (dest) => lastDestination = dest,
              onSelectedAccountChanged: (id) => fallbackSelectedAccountId = id,
            ),
          ),
        );
        await _settle(tester);

        overview = tester.widget<FinanceOverviewTab>(
          find.byType(FinanceOverviewTab),
        );
        overview.onOpenAccount!(accountId: 'acc-cbe');
        expect(fallbackSelectedAccountId, 'acc-cbe');
        expect(lastDestination, FinanceDestination.accounts);

        // Absent or whitespace accountId navigates to Accounts without overwriting selection.
        fallbackSelectedAccountId = null;
        lastDestination = null;
        overview.onOpenAccount!(accountId: '   ');
        expect(fallbackSelectedAccountId, isNull);
        expect(lastDestination, FinanceDestination.accounts);

        // Legacy callbacks without IDs still route cleanly.
        lastDestination = null;
        overview.onOpenAccounts!();
        expect(lastDestination, FinanceDestination.accounts);
        lastDestination = null;
        overview.onOpenPeopleBalances!();
        expect(lastDestination, FinanceDestination.debtsParties);
      },
    );

    test(
        '7. includes expenseRefund in expensesOnly drill-downs without '
        'double counting or pulling unrelated inflows', () async {
      final fixture = await _createFixture();

      final expenseEntry = await fixture.controller.recordDirectExpense(
        accountId: 'acc-cbe',
        categoryId: fixture.expenseCategoryId,
        amountCents: 100000,
        date: fixture.today,
        description: 'Jacket Purchase',
      );
      expect(expenseEntry, isNotNull);

      final refundEntry = await fixture.controller.recordExpenseRefund(
        originalEntryId: expenseEntry!.id,
        refundAccountId: 'acc-cbe',
        refundCents: 30000,
        date: fixture.today,
        note: 'Partial return',
      );
      expect(refundEntry, isNotNull);

      await fixture.controller.recordDirectIncome(
        accountId: 'acc-cbe',
        categoryId: fixture.incomeCategoryId,
        amountCents: 50000,
        date: fixture.today,
        description: 'Freelance Fee',
      );
      await fixture.controller.recordTransfer(
        fromAssetAccountId: 'acc-cbe',
        toAssetAccountId: 'acc-telebirr',
        amountCents: 20000,
        date: fixture.today.toIsoString(),
        description: 'Move funds',
      );

      final state = fixture.controller.state;
      final period = DoubleEntryEngine.resolveReportPeriodWithComparison(
        mode: ReportPeriodMode.thisMonth,
        todayIso: fixture.today.toIsoString(),
      );
      final allVms = fixture.controller.overviewCache
          .presentedTransactions(state)
          .allViewModels;

      final drilldown = filterOverviewTransactions(
        viewModels: allVms,
        startIso: period.currentStart,
        endIso: period.currentEnd,
        expensesOnly: true,
        categoryIds: <String>{fixture.expenseCategoryId},
      );

      expect(
        drilldown.any((vm) => vm.entryId == expenseEntry.id),
        isTrue,
      );
      expect(
        drilldown.any(
          (vm) =>
              vm.entryId == refundEntry!.id &&
              vm.transactionType == UnifiedTransactionType.expenseRefund,
        ),
        isTrue,
      );
      expect(
        drilldown.any(
          (vm) => vm.transactionType == UnifiedTransactionType.income,
        ),
        isFalse,
      );
      expect(
        drilldown.any(
          (vm) => vm.transactionType == UnifiedTransactionType.transfer,
        ),
        isFalse,
      );

      final categorySpend = fixture.controller.overviewCache
          .periodSnapshot(
            state,
            mode: ReportPeriodMode.thisMonth,
            today: fixture.today,
          )
          .categorySpend;
      expect(categorySpend.totalExpenseCents, 70000);
    });

    testWidgets(
      '8. opens insight sheets on Overview periodMode and keeps period '
      'changes local to each sheet without mutating Overview persistence',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester: tester);
        await tester.runAsync(() async {
          await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 40000,
            date: fixture.today,
            description: 'Groceries',
          );
          await fixture.controller
              .setOverviewPeriodMode(ReportPeriodMode.ethiopianMonth);
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
            ),
          ),
        );
        await _settle(tester);

        // Cash Flow sheet opens inheriting ethiopianMonth.
        await tester
            .ensureVisible(find.byKey(FinanceOverviewTab.cashFlowCardKey));
        await _settle(tester);
        await tester.tap(find.byKey(FinanceOverviewTab.cashFlowCardKey));
        await _settle(tester);
        final cfSegment =
            tester.widget<DaywellSegmentedControl<ReportPeriodMode>>(
          find.descendant(
            of: find.byKey(FinanceCashFlowSheet.sheetKey),
            matching: find.byType(DaywellSegmentedControl<ReportPeriodMode>),
          ),
        );
        expect(cfSegment.selectedValue, ReportPeriodMode.ethiopianMonth);

        // Changing Cash Flow to Year updates the sheet locally only.
        await tester.tap(
          find.descendant(
            of: find.byKey(FinanceCashFlowSheet.sheetKey),
            matching: find.text('Year'),
          ),
        );
        await _settle(tester);
        final cfSegmentAfter =
            tester.widget<DaywellSegmentedControl<ReportPeriodMode>>(
          find.descendant(
            of: find.byKey(FinanceCashFlowSheet.sheetKey),
            matching: find.byType(DaywellSegmentedControl<ReportPeriodMode>),
          ),
        );
        expect(cfSegmentAfter.selectedValue, ReportPeriodMode.thisYear);
        expect(
          fixture.controller.state.overviewPeriodMode,
          ReportPeriodMode.ethiopianMonth,
        );
        Navigator.of(tester.element(find.byKey(FinanceCashFlowSheet.sheetKey)))
            .pop();
        await _settle(tester);

        // Spending Breakdown sheet still opens on Overview's ethiopianMonth.
        await tester.ensureVisible(
          find.byKey(FinanceOverviewTab.spendingBreakdownCardKey),
        );
        await _settle(tester);
        await tester
            .tap(find.byKey(FinanceOverviewTab.spendingBreakdownCardKey));
        await _settle(tester);
        final spSegment =
            tester.widget<DaywellSegmentedControl<ReportPeriodMode>>(
          find.descendant(
            of: find.byKey(FinanceSpendingBreakdownSheet.sheetKey),
            matching: find.byType(DaywellSegmentedControl<ReportPeriodMode>),
          ),
        );
        expect(spSegment.selectedValue, ReportPeriodMode.ethiopianMonth);
        await tester.tap(
          find.descendant(
            of: find.byKey(FinanceSpendingBreakdownSheet.sheetKey),
            matching: find.text('30 Days'),
          ),
        );
        await _settle(tester);
        expect(
          fixture.controller.state.overviewPeriodMode,
          ReportPeriodMode.ethiopianMonth,
        );
        Navigator.of(
          tester.element(find.byKey(FinanceSpendingBreakdownSheet.sheetKey)),
        ).pop();
        await _settle(tester);

        // Trend sheet also opens on ethiopianMonth and isolates switches.
        await tester.ensureVisible(
          find.byKey(FinanceOverviewTab.trendChartCardKey),
        );
        await _settle(tester);
        await tester.tap(find.byKey(FinanceOverviewTab.trendChartCardKey));
        await _settle(tester);
        final trSegment =
            tester.widget<DaywellSegmentedControl<ReportPeriodMode>>(
          find.descendant(
            of: find.byKey(FinanceTrendSheet.sheetKey),
            matching: find.byType(DaywellSegmentedControl<ReportPeriodMode>),
          ),
        );
        expect(trSegment.selectedValue, ReportPeriodMode.ethiopianMonth);
        await tester.tap(
          find.descendant(
            of: find.byKey(FinanceTrendSheet.sheetKey),
            matching: find.text('Year'),
          ),
        );
        await _settle(tester);
        expect(
          fixture.controller.state.overviewPeriodMode,
          ReportPeriodMode.ethiopianMonth,
        );
      },
    );

    test(
        '9. produces Ethiopian-aware and unambiguous trend labels across '
        'Pagume daily, Ethiopian monthly, year, daily, and 30-day ranges', () {
      const emptyState = FinanceModuleState();

      // a) Ethiopian Pagume (5 days -> daily Ethiopian labels, no Gregorian).
      final pagumeStart =
          EthiopianDate(year: 2017, month: 13, day: 1).toCalendarDate();
      final pagumeEnd =
          EthiopianDate(year: 2017, month: 13, day: 5).toCalendarDate();
      final pagumeBuckets = buildOverviewTrendBuckets(
        state: emptyState,
        period: ResolvedReportPeriod(
          mode: ReportPeriodMode.ethiopianMonth,
          currentStart: pagumeStart.toIsoString(),
          currentEnd: pagumeEnd.toIsoString(),
          previousStart: pagumeStart.subtractDays(30).toIsoString(),
          previousEnd: pagumeStart.subtractDays(1).toIsoString(),
          label: 'Pagume 2017 E.C.',
          baselineLabel: 'Nehase 2017 E.C.',
          daysInCurrent: 5,
          daysInPrevious: 30,
        ),
      );
      expect(pagumeBuckets.length, 5);
      expect(pagumeBuckets.first.shortLabel, 'Pag 1');
      expect(pagumeBuckets.last.shortLabel, 'Pag 5');
      expect(pagumeBuckets.first.label, contains('Pagume'));
      expect(pagumeBuckets.first.label, isNot(contains('Sep')));

      // b) Ethiopian 30-day month -> weekly Ethiopian buckets with E.C. labels.
      final ethMonthStart =
          EthiopianDate(year: 2018, month: 2, day: 1).toCalendarDate();
      final ethMonthEnd =
          EthiopianDate(year: 2018, month: 2, day: 30).toCalendarDate();
      final ethMonthBuckets = buildOverviewTrendBuckets(
        state: emptyState,
        period: ResolvedReportPeriod(
          mode: ReportPeriodMode.ethiopianMonth,
          currentStart: ethMonthStart.toIsoString(),
          currentEnd: ethMonthEnd.toIsoString(),
          previousStart: ethMonthStart.subtractDays(30).toIsoString(),
          previousEnd: ethMonthStart.subtractDays(1).toIsoString(),
          label: 'Tikimt 2018 E.C.',
          baselineLabel: 'Meskerem 2018 E.C.',
          daysInCurrent: 30,
          daysInPrevious: 30,
        ),
      );
      expect(ethMonthBuckets, isNotEmpty);
      expect(ethMonthBuckets.first.label, contains('Tikimt'));
      expect(ethMonthBuckets.first.label, contains('E.C.'));
      expect(ethMonthBuckets.first.shortLabel, '1–7');

      // c) Gregorian year -> unambiguous 3-letter month shortLabels.
      final yearBuckets = buildOverviewTrendBuckets(
        state: emptyState,
        period: const ResolvedReportPeriod(
          mode: ReportPeriodMode.thisYear,
          currentStart: '2026-01-01',
          currentEnd: '2026-12-31',
          previousStart: '2025-01-01',
          previousEnd: '2025-12-31',
          label: '2026',
          baselineLabel: '2025',
          daysInCurrent: 365,
          daysInPrevious: 365,
        ),
      );
      expect(yearBuckets.length, 12);
      expect(yearBuckets.map((b) => b.shortLabel).toList(), <String>[
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ]);
      expect(
        yearBuckets.map((b) => b.shortLabel).toSet().length,
        12,
      );

      // d) Short Gregorian daily range -> unambiguous 3-letter weekday names.
      final dailyBuckets = buildOverviewTrendBuckets(
        state: emptyState,
        period: const ResolvedReportPeriod(
          mode: ReportPeriodMode.thisMonth,
          currentStart: '2026-12-07',
          currentEnd: '2026-12-13',
          previousStart: '2026-11-30',
          previousEnd: '2026-12-06',
          label: 'Dec 2026',
          baselineLabel: 'Nov 2026',
          daysInCurrent: 7,
          daysInPrevious: 7,
        ),
      );
      expect(dailyBuckets.length, 7);
      expect(dailyBuckets.first.shortLabel, 'Mon');
      expect(dailyBuckets.last.shortLabel, 'Sun');
      expect(dailyBuckets.map((b) => b.shortLabel).toSet().length, 7);

      // e) Multi-month rolling 30-day range -> month-prefixed shortLabels.
      final rollingBuckets = buildOverviewTrendBuckets(
        state: emptyState,
        period: const ResolvedReportPeriod(
          mode: ReportPeriodMode.last30Days,
          currentStart: '2026-11-15',
          currentEnd: '2026-12-14',
          previousStart: '2026-10-16',
          previousEnd: '2026-11-14',
          label: 'Last 30 Days',
          baselineLabel: 'Prior 30 Days',
          daysInCurrent: 30,
          daysInPrevious: 30,
        ),
      );
      expect(rollingBuckets.length, greaterThanOrEqualTo(4));
      expect(rollingBuckets.first.shortLabel, contains('Nov'));
      expect(rollingBuckets.last.shortLabel, contains('Dec'));
    });
  });

  group('Stage 3.4 — Overview Performance & Cache Cleanup', () {
    test(
      'overviewSnapshot skips legacy sevenDayTrend, isolates '
      'upcomingObligations/accounts/budget caches, and refreshes on '
      'rollover, horizon, and voided entries',
      () async {
        final fixture = await _createFixture();
        await fixture.controller.recordDirectExpense(
          accountId: 'acc-cbe',
          categoryId: fixture.expenseCategoryId,
          amountCents: 35000,
          date: fixture.today,
          description: 'Market Groceries',
        );

        final cache = FinanceOverviewCache();
        final base = fixture.controller.state;

        // 1. overviewSnapshot avoids legacy sevenDayTrend while deriving
        //    hasTrendActivity from period buckets with identical totals.
        final snap = cache.overviewSnapshot(base, today: fixture.today);
        expect(cache.sevenDayTrendComputeCount, 0);
        expect(snap.sevenDayTrend, isEmpty);
        expect(
          snap.hasTrendActivity,
          snap.monthSnapshot.buckets.any((b) => b.hasActivity),
        );
        expect(
          snap.monthSnapshot.comparison.currentOccurrence.expenseCents,
          35000,
        );

        // Direct caller still gets accurate 7-day trend points.
        final sevenDay = cache.sevenDayTrend(base, today: fixture.today);
        expect(cache.sevenDayTrendComputeCount, 1);
        expect(sevenDay.length, 7);
        expect(sevenDay.last.expenseCents, 35000);

        // 2. Warm upcomingObligations, accountsSnapshot, and budgetSummary.
        cache.upcomingObligations(base, today: fixture.today);
        cache.accountsSnapshot(base);
        cache.monthlyBudgetSummary(
          base,
          periodSnapshot: snap.monthSnapshot,
          today: fixture.today,
        );
        final upBefore = cache.upcomingObligationsComputeCount;
        final accBefore = cache.accountsSnapshotComputeCount;
        final budBefore = cache.budgetSummaryComputeCount;
        final perBefore = cache.periodSnapshotComputeCount;
        final recBefore = cache.reconciliationComputeCount;
        final preBefore = cache.presentAllComputeCount;

        // Unrelated changes (parties, smsDrafts, overviewPeriodMode) leave
        // upcomingObligations, accountsSnapshot, and budgetSummary warm.
        final unrelated = base.copyWith(
          parties: List<PartyModel>.from(base.parties),
          smsDrafts: List<FinanceSmsDraftModel>.from(base.smsDrafts),
          overviewPeriodMode: ReportPeriodMode.thisYear,
        );
        cache.upcomingObligations(unrelated, today: fixture.today);
        cache.accountsSnapshot(unrelated);
        final sameMonthSnap = cache.periodSnapshot(
          unrelated,
          mode: ReportPeriodMode.thisMonth,
          today: fixture.today,
        );
        cache.monthlyBudgetSummary(
          unrelated,
          periodSnapshot: sameMonthSnap,
          today: fixture.today,
        );
        expect(cache.upcomingObligationsComputeCount, upBefore);
        expect(cache.accountsSnapshotComputeCount, accBefore);
        expect(cache.budgetSummaryComputeCount, budBefore);
        expect(cache.periodSnapshotComputeCount, perBefore);
        expect(cache.reconciliationComputeCount, recBefore);

        // Horizon change invalidates ONLY upcomingObligations.
        final extended = base.copyWith(
          planningPeriodEnd: fixture.today.addDays(45),
        );
        cache.upcomingObligations(extended, today: fixture.today);
        expect(cache.upcomingObligationsComputeCount, upBefore + 1);
        expect(cache.accountsSnapshotComputeCount, accBefore);
        expect(cache.budgetSummaryComputeCount, budBefore);
        expect(cache.periodSnapshotComputeCount, perBefore);
        expect(cache.presentAllComputeCount, preBefore);

        // Date rollover updates periodSnapshot, budgetSummary, and upcoming.
        final nextDay = fixture.today.addDays(1);
        final nextPeriodSnap = cache.periodSnapshot(
          extended,
          mode: ReportPeriodMode.thisMonth,
          today: nextDay,
        );
        cache.monthlyBudgetSummary(
          extended,
          periodSnapshot: nextPeriodSnap,
          today: nextDay,
        );
        cache.upcomingObligations(extended, today: nextDay);
        expect(cache.periodSnapshotComputeCount, perBefore + 1);
        expect(cache.budgetSummaryComputeCount, budBefore + 1);
        expect(cache.upcomingObligationsComputeCount, upBefore + 2);
        expect(cache.accountsSnapshotComputeCount, accBefore);

        // Voiding an entry refreshes accountsSnapshot, periodSnapshot,
        // reconciliation, and presentation with updated financial totals.
        final targetEntryId = fixture.controller.state.journalEntries
            .firstWhere(
              (e) => !e.isVoided && e.description == 'Market Groceries',
            )
            .id;
        final cbeAccount = fixture.controller.state.accounts
            .firstWhere((a) => a.id == 'acc-cbe');
        final balanceBeforeVoid =
            fixture.controller.state.getAccountBalanceCents(cbeAccount);
        await fixture.controller.voidJournalEntry(
          targetEntryId,
          'Stage 3.4 test void',
        );
        final afterVoid = fixture.controller.state;
        final voidSnap = cache.overviewSnapshot(afterVoid, today: nextDay);
        final voidAcc = cache.accountsSnapshot(afterVoid);
        final cbeAfterVoid = voidAcc.etbAccounts
            .firstWhere((item) => item.account.id == 'acc-cbe')
            .balanceCents;
        expect(cbeAfterVoid, balanceBeforeVoid + 35000);
        expect(
          voidSnap.monthSnapshot.comparison.currentOccurrence.expenseCents,
          0,
        );
        expect(cache.sevenDayTrendComputeCount, 1);
      },
    );

    test(
      'memoizes ledgerStats and pendingSmsDraftCount with exact parity, '
      'isolates budgets/recurringRules/smsDrafts, and caches all period modes',
      () async {
        final fixture = await _createFixture();
        await fixture.controller.recordDirectExpense(
          accountId: 'acc-cbe',
          categoryId: fixture.expenseCategoryId,
          amountCents: 12000,
          date: fixture.today,
          description: 'Transit Pass',
        );
        final cache = FinanceOverviewCache();
        final base = fixture.controller.state;

        // Warm all relevant caches on base state.
        final monthSnap = cache.periodSnapshot(
          base,
          mode: ReportPeriodMode.thisMonth,
          today: fixture.today,
        );
        cache.monthlyBudgetSummary(
          base,
          periodSnapshot: monthSnap,
          today: fixture.today,
        );
        cache.upcomingObligations(base, today: fixture.today);
        cache.accountsSnapshot(base);
        cache.reconciliation(base);
        cache.presentedTransactions(base);
        final stats = cache.ledgerStats(base);
        final smsCount = cache.pendingSmsDraftCount(base);

        // Exact financial parity with uncached state getters.
        expect(stats.netFinancialPositionCents, base.netFinancialPositionCents);
        expect(stats.totalPayablesCents, base.totalPayablesCents);
        expect(stats.legacyNonEtbEntryCount, base.legacyNonEtbEntryCount);
        final auditMap = base.currencyIsolationAudit.classificationsByEntryId;
        final auditLegacyCount = base.journalEntries
            .where((e) => auditMap[e.id]?.isEligibleEtb != true)
            .length;
        expect(base.legacyNonEtbEntryCount, auditLegacyCount);
        expect(smsCount, base.pendingSmsDraftCount);

        final lsBefore = cache.ledgerStatsComputeCount;
        final smsBefore = cache.pendingSmsCountComputeCount;
        final upBefore = cache.upcomingObligationsComputeCount;
        final budBefore = cache.budgetSummaryComputeCount;
        final accBefore = cache.accountsSnapshotComputeCount;
        final perBefore = cache.periodSnapshotComputeCount;
        final recBefore = cache.reconciliationComputeCount;
        final preBefore = cache.presentAllComputeCount;

        // Unrelated UI/planning/category/party/commitment changes keep
        // ledgerStats and pendingSmsDraftCount warm.
        final unrelated = base.copyWith(
          searchQuery: 'transit',
          overviewPeriodMode: ReportPeriodMode.thisYear,
          planningPeriodEnd: fixture.today.addDays(30),
          categories: List<TransactionCategoryModel>.from(base.categories),
          parties: List<PartyModel>.from(base.parties),
          commitments: List<CommitmentModel>.from(base.commitments),
          commitmentSettlements: List<CommitmentSettlementModel>.from(
            base.commitmentSettlements,
          ),
        );
        cache.ledgerStats(unrelated);
        cache.pendingSmsDraftCount(unrelated);
        expect(cache.ledgerStatsComputeCount, lsBefore);
        expect(cache.pendingSmsCountComputeCount, smsBefore);

        // Budgets replacement invalidates ONLY budgetSummary.
        final budgetsChanged = base.copyWith(
          budgets: List<BudgetModel>.from(base.budgets),
        );
        cache.monthlyBudgetSummary(
          budgetsChanged,
          periodSnapshot: monthSnap,
          today: fixture.today,
        );
        cache.ledgerStats(budgetsChanged);
        cache.pendingSmsDraftCount(budgetsChanged);
        cache.upcomingObligations(budgetsChanged, today: fixture.today);
        cache.accountsSnapshot(budgetsChanged);
        expect(cache.budgetSummaryComputeCount, budBefore + 1);
        expect(cache.ledgerStatsComputeCount, lsBefore);
        expect(cache.pendingSmsCountComputeCount, smsBefore);
        expect(cache.upcomingObligationsComputeCount, upBefore);
        expect(cache.accountsSnapshotComputeCount, accBefore);
        expect(cache.periodSnapshotComputeCount, perBefore);
        expect(cache.reconciliationComputeCount, recBefore);
        expect(cache.presentAllComputeCount, preBefore);

        // Recurring rules replacement invalidates ONLY upcomingObligations.
        final rulesChanged = base.copyWith(
          recurringRules: List<RecurringRuleModel>.from(base.recurringRules),
        );
        cache.upcomingObligations(rulesChanged, today: fixture.today);
        cache.ledgerStats(rulesChanged);
        cache.pendingSmsDraftCount(rulesChanged);
        cache.accountsSnapshot(rulesChanged);
        expect(cache.upcomingObligationsComputeCount, upBefore + 1);
        expect(cache.ledgerStatsComputeCount, lsBefore);
        expect(cache.pendingSmsCountComputeCount, smsBefore);
        expect(cache.accountsSnapshotComputeCount, accBefore);
        expect(cache.budgetSummaryComputeCount, budBefore + 1);

        // SMS drafts replacement invalidates pendingSmsDraftCount without
        // invalidating ledgerStats, periodSnapshot, accounts, or upcoming.
        final smsChanged = base.copyWith(
          smsDrafts: List<FinanceSmsDraftModel>.from(base.smsDrafts),
        );
        cache.pendingSmsDraftCount(smsChanged);
        cache.ledgerStats(smsChanged);
        cache.accountsSnapshot(smsChanged);
        expect(cache.pendingSmsCountComputeCount, smsBefore + 1);
        expect(cache.ledgerStatsComputeCount, lsBefore);
        expect(cache.accountsSnapshotComputeCount, accBefore);

        // Postings/accounts/debts invalidate ledgerStats.
        final postingsChanged = base.copyWith(
          postings: List<PostingModel>.from(base.postings),
        );
        cache.ledgerStats(postingsChanged);
        expect(cache.ledgerStatsComputeCount, lsBefore + 1);

        final debtsChanged = base.copyWith(
          debts: List<DebtModel>.from(base.debts),
        );
        cache.ledgerStats(debtsChanged);
        expect(cache.ledgerStatsComputeCount, lsBefore + 2);

        // Switching across all 4 period modes computes each once, then hits cache.
        for (final mode in kSupportedOverviewPeriodModes) {
          cache.periodSnapshot(base, mode: mode, today: fixture.today);
        }
        final afterAllModes = cache.periodSnapshotComputeCount;
        expect(afterAllModes, perBefore + 3);
        for (final mode in kSupportedOverviewPeriodModes) {
          cache.periodSnapshot(base, mode: mode, today: fixture.today);
        }
        expect(cache.periodSnapshotComputeCount, afterAllModes);

        // Explicit invalidate clears ledgerStats and pendingSmsDraftCount.
        cache.invalidate();
        cache.ledgerStats(base);
        cache.pendingSmsDraftCount(base);
        expect(cache.ledgerStatsComputeCount, lsBefore + 3);
        expect(cache.pendingSmsCountComputeCount, smsBefore + 2);
      },
    );
  });
}
