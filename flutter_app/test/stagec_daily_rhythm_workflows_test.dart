import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/daily_rhythm/daily_rhythm_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/daily_rhythm_repository.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_workflows.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_sms_models.dart';
import 'package:personal_management_app/domain/tasks/daily_planning_engine.dart';
import 'package:personal_management_app/domain/tasks/task_models.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/widgets/daily_rhythm_workflow_widgets.dart';

import 'support/sqlite_test_helper.dart';

Widget _wrapWithTheme(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    home: Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage C — Flutter Daily Rhythm Module Workflows', () {
    final fixedToday = CalendarDate(year: 2026, month: 11, day: 23);
    const fixedTodayIso = '2026-11-23';

    test(
      '1. Pure DailyRhythmWorkflows computes task review counts, Finance day state, and same-day ledger diffs accurately',
      () {
        final tasks = [
          TaskEntity(
            id: 't-overdue',
            title: 'Overdue bill',
            dueDate: CalendarDate(year: 2026, month: 11, day: 21),
            priority: 'high',
            createdAt: DateTime.utc(2026, 11, 20),
          ),
          TaskEntity(
            id: 't-today',
            title: 'Today call',
            dueDate: fixedToday,
            createdAt: DateTime.utc(2026, 11, 22),
          ),
          TaskEntity(
            id: 't-done',
            title: 'Morning stretch',
            status: 'completed',
            completedAt: DateTime.utc(2026, 11, 23, 5, 0),
            createdAt: DateTime.utc(2026, 11, 22),
          ),
        ];
        final planningEntries = [
          DailyPlanningEntryEntity(
            id: 'p-1',
            taskId: 't-today',
            planDate: fixedToday,
            action: DailyPlanningActions.planned,
            createdAt: DateTime.utc(2026, 11, 23, 4, 0),
            updatedAt: DateTime.utc(2026, 11, 23, 4, 0),
          ),
        ];

        final snapshot = DailyRhythmWorkflows.buildTaskReviewSnapshot(
          tasks: tasks,
          planningEntries: planningEntries,
          targetDateIso: fixedTodayIso,
          today: fixedToday,
        );
        expect(snapshot.hasRelevantTasks, isTrue);
        expect(snapshot.confirmActionLabel, 'Confirm daily review');
        expect(snapshot.evidence.overdueCount, 1);
        expect(snapshot.evidence.todayCount, 1);
        expect(snapshot.evidence.plannedCount, 1);
        expect(snapshot.evidence.completedTodayCount, 1);

        final clearSnapshot = DailyRhythmWorkflows.buildTaskReviewSnapshot(
          tasks: const [],
          planningEntries: const [],
          targetDateIso: fixedTodayIso,
          today: fixedToday,
        );
        expect(clearSnapshot.hasRelevantTasks, isFalse);
        expect(clearSnapshot.confirmActionLabel, 'Confirm clear day');

        final entries = [
          JournalEntryModel(
            id: 'je-today',
            entryType: EntryType.standard,
            description: 'Coffee',
            occurrenceDate: fixedTodayIso,
            createdAt: DateTime.utc(2026, 11, 23, 7, 0),
          ),
          JournalEntryModel(
            id: 'je-void',
            entryType: EntryType.standard,
            description: 'Cancelled',
            occurrenceDate: fixedTodayIso,
            isVoided: true,
            createdAt: DateTime.utc(2026, 11, 23, 8, 0),
          ),
        ];
        final finSummary = DailyRhythmWorkflows.inspectFinanceDay(
          entries: entries,
          targetDateIso: fixedTodayIso,
          today: fixedToday,
        );
        expect(finSummary.hasTransactions, isTrue);
        expect(finSummary.transactionCount, 1);
        expect(
          finSummary.confirmActionLabel,
          "I've reviewed today's transactions",
        );

        final offDayEntries = [
          JournalEntryModel(
            id: 'je-old',
            entryType: EntryType.standard,
            description: 'Old',
            occurrenceDate: '2026-11-20',
            createdAt: DateTime.utc(2026, 11, 20, 7, 0),
          ),
        ];
        final offDayPostings = [
          PostingModel(
            id: 'p-old',
            entryId: 'je-old',
            accountId: 'acc-1',
            amountCents: 1000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-11-20',
          ),
        ];
        expect(
          DailyRhythmWorkflows.didLedgerChangeAffectDate(
            prevEntries: const [],
            prevPostings: const [],
            nextEntries: offDayEntries,
            nextPostings: offDayPostings,
            targetDateIso: fixedTodayIso,
            today: fixedToday,
          ),
          isFalse,
        );
        expect(
          DailyRhythmWorkflows.didLedgerChangeAffectDate(
            prevEntries: offDayEntries,
            prevPostings: offDayPostings,
            nextEntries: entries,
            nextPostings: [
              PostingModel(
                id: 'p-today',
                entryId: 'je-today',
                accountId: 'acc-1',
                amountCents: 500,
                direction: PostingDirection.credit,
                accountMovementDate: fixedTodayIso,
              ),
            ],
            targetDateIso: fixedTodayIso,
            today: fixedToday,
          ),
          isTrue,
        );
      },
    );

    test(
      '2. DailyRhythmController persists independent Faith, Task review, and Finance close transitions via DriftDailyRhythmRepository',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        addTearDown(db.close);

        final repo = DriftDailyRhythmRepository(db);
        final ctrl = DailyRhythmController(repository: repo);
        addTearDown(ctrl.dispose);

        await ctrl.loadAll(today: fixedToday);

        final faith1 = await ctrl.updateFaith(
          dateIso: fixedTodayIso,
          bibleStudyDone: true,
          today: fixedToday,
          nowIso: '2026-11-23T06:00:00.000Z',
        );
        expect(faith1.applied, isTrue);
        expect(ctrl.state.dayFor(fixedTodayIso).bibleStudyDone, isTrue);
        expect(ctrl.state.dayFor(fixedTodayIso).prayerDone, isFalse);

        final faith2 = await ctrl.updateFaith(
          dateIso: fixedTodayIso,
          prayerDone: true,
          today: fixedToday,
          nowIso: '2026-11-23T06:15:00.000Z',
        );
        expect(faith2.applied, isTrue);
        expect(ctrl.state.dayFor(fixedTodayIso).isFaithComplete, isTrue);

        final pastLock = await ctrl.updateFaith(
          dateIso: '2026-11-22',
          bibleStudyDone: true,
          today: fixedToday,
        );
        expect(pastLock.applied, isFalse);
        expect(pastLock.reason, DailyRhythmMutationReason.pastDayLocked);

        final futureLock = await ctrl.updateFaith(
          dateIso: '2026-11-24',
          bibleStudyDone: true,
          today: fixedToday,
        );
        expect(futureLock.applied, isFalse);
        expect(futureLock.reason, DailyRhythmMutationReason.futureDayLocked);

        final seededTask = TaskEntity(
          id: 't-keep-open',
          title: 'Pending item',
          dueDate: fixedToday,
          createdAt: DateTime.utc(2026, 11, 23, 3, 0),
        );
        final taskRes = await ctrl.confirmTaskReview(
          dateIso: fixedTodayIso,
          tasks: [seededTask],
          planningEntries: const [],
          today: fixedToday,
          nowIso: '2026-11-23T17:00:00.000Z',
        );
        expect(taskRes.applied, isTrue);
        expect(seededTask.isCompleted, isFalse);
        expect(ctrl.state.dayFor(fixedTodayIso).taskReviewConfirmed, isTrue);
        expect(ctrl.state.dayFor(fixedTodayIso).bibleStudyDone, isTrue);
        expect(ctrl.state.dayFor(fixedTodayIso).prayerDone, isTrue);

        // Day still partial until Finance closes
        expect(ctrl.state.summary.byDate[fixedTodayIso]!.qualifies, isFalse);

        final finClose = await ctrl.confirmFinanceClose(
          dateIso: fixedTodayIso,
          entries: const [],
          today: fixedToday,
          nowIso: '2026-11-23T18:00:00.000Z',
        );
        expect(finClose.applied, isTrue);
        expect(
          ctrl.state.dayFor(fixedTodayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.closedNoTransactions,
        );
        expect(ctrl.state.dayFor(fixedTodayIso).taskReviewConfirmed, isTrue);
        expect(ctrl.state.dayFor(fixedTodayIso).isFaithComplete, isTrue);
        expect(ctrl.state.summary.byDate[fixedTodayIso]!.qualifies, isTrue);

        // Reloading from SQLite preserves check-ins
        final reloaded = DailyRhythmController(repository: repo);
        addTearDown(reloaded.dispose);
        await reloaded.loadAll(today: fixedToday);
        expect(reloaded.state.summary.byDate[fixedTodayIso]!.qualifies, isTrue);
      },
    );

    test(
      '3. AppStateManager Finance observer marks closed today record needs_reconfirmation only on same-day ledger changes',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        final appState = AppStateManager(db: db);
        addTearDown(appState.dispose);
        await appState.initialize();

        await appState.financeController.completeSetup([
          AccountModel(
            id: 'acc-cash',
            name: 'Cash ETB',
            type: AccountType.asset,
            subType: AccountSubType.cash,
            openingBalanceCents: 100000,
            openingBalanceDate: '2026-11-01',
          ),
        ]);

        final today = CalendarDate.today();
        final todayIso = today.toIsoString();
        final yesterday = today.addDays(-1);
        final expCat = appState.financeController.state.activeCategories
            .firstWhere((c) => c.type == 'expense');

        final rhythmCtrl = appState.dailyRhythmController;
        await rhythmCtrl.confirmFinanceClose(
          dateIso: todayIso,
          entries: appState.financeController.state.journalEntries,
          today: today,
        );
        expect(
          rhythmCtrl.state.dayFor(todayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.closedNoTransactions,
        );

        // Historical yesterday entry must NOT trigger needs_reconfirmation for today
        await appState.financeController.recordDirectExpense(
          accountId: 'acc-cash',
          categoryId: expCat.id,
          amountCents: 2000,
          date: yesterday,
          description: 'Yesterday snack',
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          rhythmCtrl.state.dayFor(todayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.closedNoTransactions,
        );

        // Same-day entry MUST transition closed today -> needs_reconfirmation
        await appState.financeController.recordDirectExpense(
          accountId: 'acc-cash',
          categoryId: expCat.id,
          amountCents: 3500,
          date: today,
          description: 'Today lunch',
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          rhythmCtrl.state.dayFor(todayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.needsReconfirmation,
        );
      },
    );

    testWidgets(
      '4. Stage C Daily Rhythm cards render cleanly in Light & Dark modes and trigger callbacks',
      (tester) async {
        var bibleToggled = false;
        var prayerToggled = false;
        var taskConfirmed = false;
        var financeConfirmed = false;
        var filterTodayTapped = false;

        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapWithTheme(
              themeMode: mode,
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DailyFaithCheckInCard(
                    dateIso: fixedTodayIso,
                    record: DailyRhythmDayEntity.empty(fixedTodayIso),
                    onToggleBibleStudy: (val) => bibleToggled = val,
                    onTogglePrayer: (val) => prayerToggled = val,
                  ),
                  const SizedBox(height: 12),
                  DailyTaskReviewCard(
                    snapshot: DailyRhythmWorkflows.buildTaskReviewSnapshot(
                      tasks: const [],
                      planningEntries: const [],
                      targetDateIso: fixedTodayIso,
                      today: fixedToday,
                    ),
                    record: DailyRhythmDayEntity.empty(fixedTodayIso),
                    onConfirmReview: () => taskConfirmed = true,
                  ),
                  const SizedBox(height: 12),
                  DailyFinanceCloseCard(
                    summary: DailyRhythmWorkflows.inspectFinanceDay(
                      entries: const [],
                      targetDateIso: fixedTodayIso,
                      today: fixedToday,
                    ),
                    record: const DailyRhythmDayEntity(
                      dateIso: fixedTodayIso,
                      financeCloseStatus:
                          DailyRhythmFinanceCloseStatuses.needsReconfirmation,
                    ),
                    isShowingTodayFilter: false,
                    onFilterToday: () => filterTodayTapped = true,
                    onConfirmClose: () => financeConfirmed = true,
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Daily Faith check-in'), findsOneWidget);
          expect(find.text('Daily task review'), findsOneWidget);
          expect(find.text('Confirm clear day'), findsOneWidget);
          expect(find.text('Daily Finance review'), findsOneWidget);
          expect(find.text('Confirm no transactions today'), findsOneWidget);
          expect(find.text('View Today'), findsOneWidget);
        }

        await tester.tap(find.text('Bible study'));
        await tester.tap(find.text('Prayer'));
        await tester.tap(find.text('Confirm clear day'));
        await tester.ensureVisible(find.text('View Today'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('View Today'));
        await tester.ensureVisible(find.text('Confirm no transactions today'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm no transactions today'));
        await tester.pump();

        expect(bibleToggled, isTrue);
        expect(prayerToggled, isTrue);
        expect(taskConfirmed, isTrue);
        expect(filterTodayTapped, isTrue);
        expect(financeConfirmed, isTrue);
      },
    );

    test(
      '5. Stage 1.5 — inspectFinanceDay and didLedgerChangeAffectDate enforce canonical ETB eligibility',
      () {
        final etbAccount = AccountModel(
          id: 'acc-etb',
          name: 'CBE ETB',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 100000,
          openingBalanceDate: '2026-11-01',
        );
        final usdAccount = AccountModel(
          id: 'acc-usd',
          name: 'USD Bank',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'USD',
          openingBalanceCents: 50000,
          openingBalanceDate: '2026-11-01',
        );
        final expenseCtrl = AccountModel(
          id: SystemControlAccounts.expense,
          name: 'Expense Control',
          type: AccountType.expense,
          subType: AccountSubType.nominalExpense,
          isSystem: true,
        );
        final accounts = [etbAccount, usdAccount, expenseCtrl];

        final etbEntry = JournalEntryModel(
          id: 'je-etb',
          entryType: EntryType.standard,
          description: 'Lunch ETB',
          occurrenceDate: fixedTodayIso,
          createdAt: DateTime.utc(2026, 11, 23, 9, 0),
        );
        final etbPostings = [
          PostingModel(
            id: 'p-etb-1',
            entryId: 'je-etb',
            accountId: etbAccount.id,
            amountCents: 25000,
            direction: PostingDirection.credit,
            accountMovementDate: fixedTodayIso,
          ),
          PostingModel(
            id: 'p-etb-2',
            entryId: 'je-etb',
            accountId: expenseCtrl.id,
            amountCents: 25000,
            direction: PostingDirection.debit,
            accountMovementDate: fixedTodayIso,
          ),
        ];

        final usdEntry = JournalEntryModel(
          id: 'je-usd',
          entryType: EntryType.standard,
          description: 'Subscription USD',
          occurrenceDate: fixedTodayIso,
          createdAt: DateTime.utc(2026, 11, 23, 10, 0),
        );
        final usdPostings = [
          PostingModel(
            id: 'p-usd-1',
            entryId: 'je-usd',
            accountId: usdAccount.id,
            amountCents: 1500,
            direction: PostingDirection.credit,
            accountMovementDate: fixedTodayIso,
          ),
          PostingModel(
            id: 'p-usd-2',
            entryId: 'je-usd',
            accountId: expenseCtrl.id,
            amountCents: 1500,
            direction: PostingDirection.debit,
            accountMovementDate: fixedTodayIso,
          ),
        ];

        final voidedEtbEntry = JournalEntryModel(
          id: 'je-etb-void',
          entryType: EntryType.standard,
          description: 'Voided coffee',
          occurrenceDate: fixedTodayIso,
          isVoided: true,
          createdAt: DateTime.utc(2026, 11, 23, 11, 0),
        );
        final voidedEtbPostings = [
          PostingModel(
            id: 'p-void-1',
            entryId: 'je-etb-void',
            accountId: etbAccount.id,
            amountCents: 5000,
            direction: PostingDirection.credit,
            accountMovementDate: fixedTodayIso,
          ),
          PostingModel(
            id: 'p-void-2',
            entryId: 'je-etb-void',
            accountId: expenseCtrl.id,
            amountCents: 5000,
            direction: PostingDirection.debit,
            accountMovementDate: fixedTodayIso,
          ),
        ];

        // Mixed day: 1 qualifying ETB + 1 USD + 1 voided ETB -> count must be 1.
        final allEntries = [etbEntry, usdEntry, voidedEtbEntry];
        final allPostings = [
          ...etbPostings,
          ...usdPostings,
          ...voidedEtbPostings,
        ];
        final allClassifications = DoubleEntryEngine.classifyAllEntries(
          accounts: accounts,
          entries: allEntries,
          postings: allPostings,
        );
        expect(allClassifications['je-etb']?.isEligibleEtb, isTrue);
        expect(allClassifications['je-usd']?.isEligibleEtb, isFalse);
        expect(allClassifications['je-etb-void']?.isEligibleEtb, isFalse);

        final mixedSummary = DailyRhythmWorkflows.inspectFinanceDay(
          entries: allEntries,
          classificationsByEntryId: allClassifications,
          targetDateIso: fixedTodayIso,
          today: fixedToday,
        );
        expect(mixedSummary.hasTransactions, isTrue);
        expect(mixedSummary.transactionCount, 1);
        expect(mixedSummary.todayEntries.single.id, 'je-etb');

        // Explicitly excluded/ambiguous classification must also be ignored.
        final excludedSummary = DailyRhythmWorkflows.inspectFinanceDay(
          entries: [etbEntry],
          classificationsByEntryId: const {
            'je-etb': EntryCurrencyClassification(
              entryId: 'je-etb',
              status: EntryCurrencyStatus.mixedOrAmbiguous,
            ),
          },
          targetDateIso: fixedTodayIso,
          today: fixedToday,
        );
        expect(excludedSummary.hasTransactions, isFalse);
        expect(excludedSummary.transactionCount, 0);

        // Non-ETB-only day must report no qualifying transactions.
        final usdOnlyClassifications = DoubleEntryEngine.classifyAllEntries(
          accounts: accounts,
          entries: [usdEntry],
          postings: usdPostings,
        );
        final usdOnlySummary = DailyRhythmWorkflows.inspectFinanceDay(
          entries: [usdEntry],
          classificationsByEntryId: usdOnlyClassifications,
          targetDateIso: fixedTodayIso,
          today: fixedToday,
        );
        expect(usdOnlySummary.hasTransactions, isFalse);
        expect(usdOnlySummary.transactionCount, 0);
        expect(usdOnlySummary.confirmActionLabel, 'No transactions today');

        // Empty day must remain 0 / unqualified.
        final emptySummary = DailyRhythmWorkflows.inspectFinanceDay(
          entries: const [],
          classificationsByEntryId: const {},
          targetDateIso: fixedTodayIso,
          today: fixedToday,
        );
        expect(emptySummary.hasTransactions, isFalse);
        expect(emptySummary.transactionCount, 0);

        // Adding a non-ETB entry does NOT trigger didLedgerChangeAffectDate.
        final etbOnlyEntries = [etbEntry];
        final etbOnlyPostings = [...etbPostings];
        final etbOnlyCls = DoubleEntryEngine.classifyAllEntries(
          accounts: accounts,
          entries: etbOnlyEntries,
          postings: etbOnlyPostings,
        );
        expect(
          DailyRhythmWorkflows.didLedgerChangeAffectDate(
            prevEntries: etbOnlyEntries,
            prevPostings: etbOnlyPostings,
            prevClassificationsByEntryId: etbOnlyCls,
            nextEntries: [etbEntry, usdEntry],
            nextPostings: [...etbPostings, ...usdPostings],
            nextClassificationsByEntryId: DoubleEntryEngine.classifyAllEntries(
              accounts: accounts,
              entries: [etbEntry, usdEntry],
              postings: [...etbPostings, ...usdPostings],
            ),
            targetDateIso: fixedTodayIso,
            today: fixedToday,
          ),
          isFalse,
        );

        // Voiding a previously qualifying ETB entry MUST trigger reconfirmation.
        final voidedPrevEtb = etbEntry.copyWith(isVoided: true);
        expect(
          DailyRhythmWorkflows.didLedgerChangeAffectDate(
            prevEntries: etbOnlyEntries,
            prevPostings: etbOnlyPostings,
            prevClassificationsByEntryId: etbOnlyCls,
            nextEntries: [voidedPrevEtb],
            nextPostings: etbOnlyPostings,
            nextClassificationsByEntryId: DoubleEntryEngine.classifyAllEntries(
              accounts: accounts,
              entries: [voidedPrevEtb],
              postings: etbOnlyPostings,
            ),
            targetDateIso: fixedTodayIso,
            today: fixedToday,
          ),
          isTrue,
        );
      },
    );

    test(
      '6. Stage 1.5 — controller ignores non-ETB mutations, reopens on qualifying ETB and SMS arrivals, and closes non-ETB-only day as closed_no_transactions',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        addTearDown(db.close);

        final ctrl = DailyRhythmController(
          repository: DriftDailyRhythmRepository(db),
        );
        addTearDown(ctrl.dispose);

        final etbAccount = AccountModel(
          id: 'acc-etb-2',
          name: 'Telebirr',
          type: AccountType.asset,
          subType: AccountSubType.mobileMoney,
          currencyCode: 'ETB',
          openingBalanceCents: 200000,
          openingBalanceDate: '2026-11-01',
        );
        final usdAccount = AccountModel(
          id: 'acc-usd-2',
          name: 'USD Card',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'USD',
          openingBalanceCents: 50000,
          openingBalanceDate: '2026-11-01',
        );
        final expenseCtrl = AccountModel(
          id: SystemControlAccounts.expense,
          name: 'Expense Control',
          type: AccountType.expense,
          subType: AccountSubType.nominalExpense,
          isSystem: true,
        );
        final accounts = [etbAccount, usdAccount, expenseCtrl];

        final usdEntry = JournalEntryModel(
          id: 'je-usd-only',
          entryType: EntryType.standard,
          description: 'USD expense',
          occurrenceDate: fixedTodayIso,
          createdAt: DateTime.utc(2026, 11, 23, 8, 0),
        );
        final usdPostings = [
          PostingModel(
            id: 'p-u1',
            entryId: usdEntry.id,
            accountId: usdAccount.id,
            amountCents: 1000,
            direction: PostingDirection.credit,
            accountMovementDate: fixedTodayIso,
          ),
          PostingModel(
            id: 'p-u2',
            entryId: usdEntry.id,
            accountId: expenseCtrl.id,
            amountCents: 1000,
            direction: PostingDirection.debit,
            accountMovementDate: fixedTodayIso,
          ),
        ];
        final usdCls = DoubleEntryEngine.classifyAllEntries(
          accounts: accounts,
          entries: [usdEntry],
          postings: usdPostings,
        );

        final closeUtc = DateTime.utc(2026, 11, 23, 17, 15);
        await ctrl.loadAll(today: fixedToday, todayInstant: closeUtc);

        // Non-ETB-only day closes as closed_no_transactions.
        final closed = await ctrl.confirmFinanceClose(
          dateIso: fixedTodayIso,
          entries: [usdEntry],
          classificationsByEntryId: usdCls,
          today: fixedToday,
          todayInstant: closeUtc,
          nowIso: closeUtc.toIso8601String(),
        );
        expect(closed.applied, isTrue);
        expect(
          ctrl.state.dayFor(fixedTodayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.closedNoTransactions,
        );

        final snooze = await ctrl.snoozeFinanceReviewReminder(
          todayIso: fixedTodayIso,
          nowUtc: closeUtc,
        );
        expect(snooze, isNotNull);

        // Non-ETB edit must NOT reopen or clear snooze.
        final editedUsd = JournalEntryModel(
          id: usdEntry.id,
          entryType: usdEntry.entryType,
          description: 'USD expense updated',
          occurrenceDate: usdEntry.occurrenceDate,
          isVoided: usdEntry.isVoided,
          voidReason: usdEntry.voidReason,
          legacySourceTxId: usdEntry.legacySourceTxId,
          correctedFromEntryId: usdEntry.correctedFromEntryId,
          createdAt: usdEntry.createdAt,
        );
        final nonEtbMutation = await ctrl.handleFinanceLedgerMutation(
          prevEntries: [usdEntry],
          prevPostings: usdPostings,
          prevClassificationsByEntryId: usdCls,
          nextEntries: [editedUsd],
          nextPostings: usdPostings,
          nextClassificationsByEntryId: DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: [editedUsd],
            postings: usdPostings,
          ),
          today: fixedToday,
          todayInstant: closeUtc.add(const Duration(minutes: 5)),
        );
        expect(nonEtbMutation, isNull);
        expect(
          ctrl.state.dayFor(fixedTodayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.closedNoTransactions,
        );
        expect(ctrl.state.financeReviewSnooze, equals(snooze));

        // Qualifying ETB addition MUST reopen Finance review and clear snooze.
        final etbEntry = JournalEntryModel(
          id: 'je-etb-new',
          entryType: EntryType.standard,
          description: 'Bus fare',
          occurrenceDate: fixedTodayIso,
          createdAt: closeUtc.add(const Duration(minutes: 10)),
        );
        final etbPostings = [
          PostingModel(
            id: 'p-e1',
            entryId: etbEntry.id,
            accountId: etbAccount.id,
            amountCents: 2000,
            direction: PostingDirection.credit,
            accountMovementDate: fixedTodayIso,
          ),
          PostingModel(
            id: 'p-e2',
            entryId: etbEntry.id,
            accountId: expenseCtrl.id,
            amountCents: 2000,
            direction: PostingDirection.debit,
            accountMovementDate: fixedTodayIso,
          ),
        ];
        final etbMutation = await ctrl.handleFinanceLedgerMutation(
          prevEntries: [editedUsd],
          prevPostings: usdPostings,
          prevClassificationsByEntryId: DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: [editedUsd],
            postings: usdPostings,
          ),
          nextEntries: [editedUsd, etbEntry],
          nextPostings: [...usdPostings, ...etbPostings],
          nextClassificationsByEntryId: DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: [editedUsd, etbEntry],
            postings: [...usdPostings, ...etbPostings],
          ),
          today: fixedToday,
          todayInstant: closeUtc.add(const Duration(minutes: 10)),
        );
        expect(etbMutation, isNotNull);
        expect(
          ctrl.state.dayFor(fixedTodayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.needsReconfirmation,
        );
        expect(ctrl.state.financeReviewSnooze, isNull);

        // Reconfirm with qualifying ETB entry -> closed_with_transactions.
        final reconfirmUtc = closeUtc.add(const Duration(minutes: 20));
        await ctrl.confirmFinanceClose(
          dateIso: fixedTodayIso,
          entries: [editedUsd, etbEntry],
          classificationsByEntryId: DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: [editedUsd, etbEntry],
            postings: [...usdPostings, ...etbPostings],
          ),
          today: fixedToday,
          todayInstant: reconfirmUtc,
          nowIso: reconfirmUtc.toIso8601String(),
        );
        expect(
          ctrl.state.dayFor(fixedTodayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.closedWithTransactions,
        );

        // New same-day relevant SMS draft after close reopens Finance review.
        final smsRes = await ctrl.handleFinanceSmsDraftsImported(
          newlyImportedDrafts: [
            FinanceSmsDraftModel(
              id: 'sms-stage15-1',
              provider: SmsProvider.cbe,
              fingerprint: 'fp-stage15-1',
              suggestedType: SmsSuggestedTransactionType.expense,
              direction: SmsDirection.outgoing,
              principalCents: 15000,
              receivedAtUtc: reconfirmUtc.add(const Duration(minutes: 10)),
              transactionDateIso: fixedTodayIso,
              confidence: SmsParseConfidence.high,
              status: SmsDraftStatus.needsReview,
              rawSmsText: 'Debited ETB 150.00',
            ),
          ],
          today: fixedToday,
          todayInstant: reconfirmUtc.add(const Duration(minutes: 10)),
        );
        expect(smsRes, isNotNull);
        expect(
          ctrl.state.dayFor(fixedTodayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.needsReconfirmation,
        );
      },
    );

    test(
      '7. Stage 1.5 — timeUntilNextEthiopiaMidnight and ensureTodayIsCurrent roll cleanly across UTC+3 midnight',
      () async {
        // 2026-11-23 23:59:59 EAT == 2026-11-23 20:59:59 UTC
        final beforeMidnightUtc = DateTime.utc(2026, 11, 23, 20, 59, 59);
        final wait = DailyRhythmController.timeUntilNextEthiopiaMidnight(
          beforeMidnightUtc,
        );
        expect(wait, const Duration(milliseconds: 1050));

        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        addTearDown(db.close);

        final ctrl = DailyRhythmController(
          repository: DriftDailyRhythmRepository(db),
        );
        addTearDown(ctrl.dispose);

        await ctrl.loadAll(todayInstant: beforeMidnightUtc);
        expect(ctrl.state.summary.todayIso, '2026-11-23');
        await ctrl.updateFaith(
          dateIso: '2026-11-23',
          bibleStudyDone: true,
          todayInstant: beforeMidnightUtc,
        );
        await ctrl.snoozeFinanceReviewReminder(
          todayIso: '2026-11-23',
          nowUtc: beforeMidnightUtc,
        );

        // No-op before midnight
        expect(
          ctrl.ensureTodayIsCurrent(todayInstant: beforeMidnightUtc),
          isFalse,
        );

        // Advance past midnight EAT: 2026-11-24 00:00:01 EAT == 2026-11-23 21:00:01 UTC
        final afterMidnightUtc = DateTime.utc(2026, 11, 23, 21, 0, 1);
        expect(
          ctrl.ensureTodayIsCurrent(todayInstant: afterMidnightUtc),
          isTrue,
        );
        expect(ctrl.state.summary.todayIso, '2026-11-24');
        expect(ctrl.state.todayRecord.bibleStudyDone, isFalse);
        expect(ctrl.state.financeReviewSnooze, isNull);
        // Yesterday stays preserved as historical record and is write-locked.
        expect(ctrl.state.dayFor('2026-11-23').bibleStudyDone, isTrue);
        final blocked = await ctrl.updateFaith(
          dateIso: '2026-11-23',
          bibleStudyDone: false,
          todayInstant: afterMidnightUtc,
        );
        expect(blocked.applied, isFalse);
      },
    );
  });
}
