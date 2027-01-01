import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/daily_rhythm/daily_rhythm_controller.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/application/inbox/inbox_controller.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/application/notifications/notifications_controller.dart';
import 'package:personal_management_app/application/projects/projects_controller.dart';
import 'package:personal_management_app/application/tasks/tasks_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/calendar_repository.dart';
import 'package:personal_management_app/data/repositories/daily_rhythm_repository.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/data/repositories/inbox_repository.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/data/repositories/projects_repository.dart';
import 'package:personal_management_app/data/repositories/tasks_repository.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_workflows.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/daily_rhythm/daily_rhythm_screen.dart';
import 'package:personal_management_app/ui/screens/dashboard_view.dart';
import 'package:personal_management_app/ui/screens/more_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/daily_rhythm/daily_rhythm_dashboard_summary_card.dart';
import 'package:personal_management_app/ui/widgets/daily_rhythm/daily_rhythm_requirements_section.dart';
import 'package:personal_management_app/ui/widgets/daily_rhythm_dashboard_widgets.dart';
import 'package:personal_management_app/ui/widgets/daily_rhythm_workflow_widgets.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

class _NoOpNotificationService implements INotificationService {
  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {}

  @override
  Future<void> cancelReminder(String id) async {}

  @override
  Future<void> cancelAllReminders() async {}
}

class _DailyRhythmTestState extends ChangeNotifier implements AppStateManager {
  @override
  final FinanceController financeController;
  @override
  final TasksController tasksController;
  @override
  final ProjectsController projectsController;
  @override
  final CalendarController calendarController;
  @override
  final NotesController notesController;
  @override
  final InboxController inboxController;
  @override
  final DailyRhythmController dailyRhythmController;
  @override
  final NotificationsController notificationsController;

  _DailyRhythmTestState({required AppDatabase db})
      : financeController = FinanceController(
          repository: DriftFinanceRepository(db),
        ),
        tasksController = TasksController(
          repository: DriftTasksRepository(db),
        ),
        projectsController = ProjectsController(
          repository: DriftProjectsRepository(db),
        ),
        calendarController = CalendarController(
          repository: DriftCalendarRepository(db),
        ),
        notesController = NotesController(
          repository: DriftNotesRepository(db),
        ),
        inboxController = InboxController(
          repository: DriftInboxRepository(db),
        ),
        dailyRhythmController = DailyRhythmController(
          repository: DriftDailyRhythmRepository(db),
        ),
        notificationsController = NotificationsController(
          notificationService: _NoOpNotificationService(),
          readAppSetting: db.readAppSetting,
          writeAppSetting: db.writeAppSetting,
        ) {
    dailyRhythmController.addListener(notifyListeners);
  }

  Future<void> loadAllControllers() async {
    await Future.wait<void>(<Future<void>>[
      financeController.loadAll(),
      tasksController.loadAll(),
      projectsController.loadAll(),
      calendarController.loadAll(),
      notesController.loadNotes(),
      inboxController.loadItems(includeProcessed: true),
      dailyRhythmController.loadAll(),
      notificationsController.loadAll(),
    ]);
  }

  @override
  void dispose() {
    dailyRhythmController.removeListener(notifyListeners);
    financeController.dispose();
    tasksController.dispose();
    projectsController.dispose();
    calendarController.dispose();
    notesController.dispose();
    inboxController.dispose();
    dailyRhythmController.dispose();
    notificationsController.dispose();
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _disposeHarness(
  WidgetTester tester,
  _DailyRhythmTestState state,
  AppDatabase db,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 20));
  state.dispose();
  var closed = false;
  final closeFuture = db.close().whenComplete(() {
    closed = true;
  });
  final watch = Stopwatch()..start();
  while (!closed && watch.elapsed < const Duration(seconds: 10)) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  if (closed) {
    await closeFuture;
  } else {
    await tester.runAsync(
      () => closeFuture.timeout(const Duration(seconds: 5)),
    );
  }
}

Future<void> _waitForCondition(
  WidgetTester tester,
  bool Function() predicate,
) async {
  final watch = Stopwatch()..start();
  while (!predicate() && watch.elapsed < const Duration(seconds: 5)) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await tester.pumpAndSettle();
}

DailyRhythmDayEntity _qualifyingDay(String dateIso) {
  return DailyRhythmDayEntity(
    dateIso: dateIso,
    bibleStudyDone: true,
    bibleStudyCompletedAt: '${dateIso}T06:00:00.000Z',
    prayerDone: true,
    prayerCompletedAt: '${dateIso}T06:15:00.000Z',
    taskReviewConfirmed: true,
    taskReviewedAt: '${dateIso}T09:00:00.000Z',
    taskReviewEvidence: const DailyRhythmTaskReviewEvidence(
      overdueCount: 0,
      todayCount: 1,
      plannedCount: 1,
      completedTodayCount: 1,
    ),
    financeCloseStatus: DailyRhythmFinanceCloseStatuses.closedWithTransactions,
    financeClosedAt: '${dateIso}T19:00:00.000Z',
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  tearDown(() {
    EthiopiaClock.setClockForTesting(null);
  });

  group('Daily Rhythm Redesign Stage 1 UI', () {
    testWidgets(
      '1. Dashboard summary displays progress, streak, and navigation callback',
      (WidgetTester tester) async {
        final fixedToday = CalendarDate(year: 2026, month: 11, day: 23);
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 6, 30),
        );

        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));

        final repo = DriftDailyRhythmRepository(db);
        for (var offset = -16; offset <= -2; offset += 1) {
          await repo.upsertDay(
            _qualifyingDay(fixedToday.addDays(offset).toIsoString()),
          );
        }
        await state.loadAllControllers();

        var opened = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: DashboardView(
              state: state,
              onOpenQuickCapture: () {},
              onOpenDailyRhythm: () => opened = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final summaryCard = find.byKey(
          const ValueKey<String>('daily_rhythm_dashboard_summary_card'),
        );
        expect(summaryCard, findsOneWidget);
        expect(find.text('Daily Rhythm'), findsOneWidget);
        expect(find.text('15-day streak'), findsOneWidget);
        expect(find.text('0/3'), findsOneWidget);
        expect(find.text('· Provisional freeze active'), findsOneWidget);
        expect(find.byIcon(Icons.chevron_right_rounded), findsWidgets);

        await tester.tap(summaryCard);
        await tester.pumpAndSettle();
        expect(opened, isTrue);
      },
    );

    testWidgets(
      '2. Dedicated screen renders hero, 7-day strip, Faith reversible toggles, Tasks link, and anytime Finance close/reconfirm',
      (WidgetTester tester) async {
        // 09:30 EAT (strictly before 20:00 EAT auto-reminder window)
        final fixedToday = CalendarDate(year: 2026, month: 11, day: 23);
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 6, 30),
        );

        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));

        final repo = DriftDailyRhythmRepository(db);
        for (var offset = -16; offset <= -2; offset += 1) {
          await repo.upsertDay(
            _qualifyingDay(fixedToday.addDays(offset).toIsoString()),
          );
        }
        await state.loadAllControllers();

        var openedTasksToday = false;
        var openedFinance = false;
        CalendarDate? openedCalendarDate;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: DailyRhythmScreen(
              state: state,
              onOpenTasksToday: () => openedTasksToday = true,
              onOpenFinance: () => openedFinance = true,
              onOpenCalendarDate: (CalendarDate date) {
                openedCalendarDate = date;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Hero stats & provisional freeze banner
        expect(
          find.byKey(
            const ValueKey<String>('daily_rhythm_hero_current_streak'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('daily_rhythm_hero_best_streak')),
          findsOneWidget,
        );
        expect(find.text('15'), findsWidgets);
        expect(find.text('15 days'), findsOneWidget);
        expect(find.text('Provisional freeze active'), findsOneWidget);

        // 7-day rolling strip ends on today; tapping yesterday inspects it
        final yesterdayIso = fixedToday.addDays(-1).toIsoString();
        final yesterdayCell = find.byKey(
          ValueKey<String>('daily_rhythm_7day_$yesterdayIso'),
        );
        expect(yesterdayCell, findsOneWidget);
        await tester.tap(yesterdayCell);
        await tester.pumpAndSettle();
        expect(find.textContaining(yesterdayIso), findsWidgets);

        // Faith independent controls & reversal for today
        final bibleRow = find.byKey(
          const ValueKey<String>('daily_rhythm_toggle_bible_study'),
        );
        final prayerRow = find.byKey(
          const ValueKey<String>('daily_rhythm_toggle_prayer'),
        );
        await tester.ensureVisible(bibleRow);
        await tester.pumpAndSettle();
        await tester.tap(bibleRow);
        await _waitForCondition(
          tester,
          () => state.dailyRhythmController.state.todayRecord.bibleStudyDone,
        );
        expect(
          state.dailyRhythmController.state.todayRecord.prayerDone,
          isFalse,
        );

        // Reverse Bible study completion
        await tester.tap(bibleRow);
        await _waitForCondition(
          tester,
          () => !state.dailyRhythmController.state.todayRecord.bibleStudyDone,
        );

        // Complete Prayer independently
        await tester.tap(prayerRow);
        await _waitForCondition(
          tester,
          () => state.dailyRhythmController.state.todayRecord.prayerDone,
        );
        expect(
          state.dailyRhythmController.state.todayRecord.bibleStudyDone,
          isFalse,
        );

        // Finance direct close works before 20:00 EAT
        final financeCloseBtn = find.byKey(
          const ValueKey<String>('daily_rhythm_finance_close_button'),
        );
        await tester.ensureVisible(financeCloseBtn);
        await tester.pumpAndSettle();
        await tester.tap(financeCloseBtn);
        await _waitForCondition(
          tester,
          () => state.dailyRhythmController.state.todayRecord.isFinanceComplete,
        );
        expect(
          state.dailyRhythmController.state.todayRecord.financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.closedNoTransactions,
        );
        // Closed state uses subtle text button variant rather than primary/outlined.
        final closedBtn = tester.widget<DaywellButton>(financeCloseBtn);
        expect(closedBtn.label, 'Reconfirm close');
        expect(closedBtn.variant, DaywellButtonVariant.text);

        // Real same-day qualifying ETB ledger mutation -> needs reconfirmation anytime.
        final etbAccount = AccountModel(
          id: 'acc-etb-ui',
          name: 'CBE ETB',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 100000,
          openingBalanceDate: '2026-11-01',
        );
        final expenseCtrl = AccountModel(
          id: SystemControlAccounts.expense,
          name: 'Expense Control',
          type: AccountType.expense,
          subType: AccountSubType.nominalExpense,
          isSystem: true,
        );
        final etbEntry = JournalEntryModel(
          id: 'je-etb-ui-1',
          entryType: EntryType.standard,
          description: 'Coffee',
          occurrenceDate: fixedToday.toIsoString(),
          createdAt: DateTime.utc(2026, 11, 23, 7, 0),
        );
        final etbPostings = [
          PostingModel(
            id: 'p-etb-ui-1',
            entryId: etbEntry.id,
            accountId: etbAccount.id,
            amountCents: 5000,
            direction: PostingDirection.credit,
            accountMovementDate: fixedToday.toIsoString(),
          ),
          PostingModel(
            id: 'p-etb-ui-2',
            entryId: etbEntry.id,
            accountId: expenseCtrl.id,
            amountCents: 5000,
            direction: PostingDirection.debit,
            accountMovementDate: fixedToday.toIsoString(),
          ),
        ];
        final etbCls = DoubleEntryEngine.classifyAllEntries(
          accounts: [etbAccount, expenseCtrl],
          entries: [etbEntry],
          postings: etbPostings,
        );
        await tester.runAsync(
          () => state.dailyRhythmController.handleFinanceLedgerMutation(
            prevEntries: const [],
            prevPostings: const [],
            prevClassificationsByEntryId: const {},
            nextEntries: [etbEntry],
            nextPostings: etbPostings,
            nextClassificationsByEntryId: etbCls,
            today: fixedToday,
            todayInstant: DateTime.utc(2026, 11, 23, 7, 0),
          ),
        );
        await tester.pumpAndSettle();
        final reconfirmBtn = tester.widget<DaywellButton>(financeCloseBtn);
        expect(reconfirmBtn.label, 'Reconfirm day');
        expect(reconfirmBtn.variant, DaywellButtonVariant.primary);
        await tester.tap(financeCloseBtn);
        await _waitForCondition(
          tester,
          () => state.dailyRhythmController.state.todayRecord.isFinanceComplete,
        );

        // Tasks navigation reuses existing Today review filter
        final tasksBtn = find.byKey(
          const ValueKey<String>('daily_rhythm_open_tasks_today'),
        );
        await tester.ensureVisible(tasksBtn);
        await tester.pumpAndSettle();
        await tester.tap(tasksBtn);
        await tester.pumpAndSettle();
        expect(openedTasksToday, isTrue);
        expect(state.tasksController.state.dueDateFilter, 'today');

        // View in Finance secondary link
        final viewFinanceBtn = find.byKey(
          const ValueKey<String>('daily_rhythm_view_in_finance'),
        );
        await tester.ensureVisible(viewFinanceBtn);
        await tester.pumpAndSettle();
        await tester.tap(viewFinanceBtn);
        await tester.pumpAndSettle();
        expect(openedFinance, isTrue);

        // Open in Calendar shortcut
        final openCalBtn = find.byKey(
          const ValueKey<String>('daily_rhythm_open_in_calendar'),
        );
        await tester.ensureVisible(openCalBtn);
        await tester.pumpAndSettle();
        await tester.tap(openCalBtn);
        await tester.pumpAndSettle();
        expect(openedCalendarDate, isNotNull);
      },
    );

    testWidgets(
      '3. Monthly history switches Ethiopian/Gregorian, keeps past/unrecorded dates read-only, and Freeze section discloses rules without manual activation',
      (WidgetTester tester) async {
        final fixedToday = CalendarDate(year: 2026, month: 11, day: 23);
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 8, 0),
        );

        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));

        final repo = DriftDailyRhythmRepository(db);
        final qualifiedDate = fixedToday.addDays(-3);
        await repo.upsertDay(_qualifyingDay(qualifiedDate.toIsoString()));
        await state.loadAllControllers();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.dark,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 780),
                textScaler: TextScaler.linear(1.6),
              ),
              child: DailyRhythmScreen(state: state),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Switch to Ethiopian calendar
        final ethOption = find.byKey(
          const ValueKey<String>('daily_rhythm_cal_ethiopian'),
        );
        await tester.ensureVisible(ethOption);
        await tester.pumpAndSettle();
        await tester.tap(ethOption);
        await tester.pumpAndSettle();
        expect(find.textContaining('E.C.'), findsOneWidget);

        // Deterministically select a guaranteed unrecorded past date in the active Ethiopian month
        final unrecordedIso = fixedToday.addDays(-12).toIsoString();
        final unrecordedCell = find.byKey(
          ValueKey<String>('daily_rhythm_month_cell_$unrecordedIso'),
        );
        expect(unrecordedCell, findsOneWidget);
        await tester.ensureVisible(unrecordedCell);
        await tester.pumpAndSettle();
        await tester.tap(unrecordedCell);
        await tester.pumpAndSettle();
        expect(find.text('No record'), findsOneWidget);

        // Navigate back one month, verify Today button >= 48dp height, and verify
        // toggling calendar system preserves the browsed month instead of jumping back.
        final prevMonthBtn = find.byKey(
          const ValueKey<String>('daily_rhythm_prev_month'),
        );
        await tester.ensureVisible(prevMonthBtn);
        await tester.pumpAndSettle();
        await tester.tap(prevMonthBtn);
        await tester.pumpAndSettle();
        final todayJumpFinder = find.widgetWithText(TextButton, 'Today');
        expect(todayJumpFinder, findsOneWidget);
        expect(
            tester.getSize(todayJumpFinder).height, greaterThanOrEqualTo(48));
        final browsedTitleEth = tester
            .widget<Text>(
                find.byKey(const ValueKey<String>('daily_rhythm_month_title')))
            .data;
        final gregOption = find.byKey(
          const ValueKey<String>('daily_rhythm_cal_gregorian'),
        );
        await tester.tap(gregOption);
        await tester.pumpAndSettle();
        final browsedTitleGreg = tester
            .widget<Text>(
                find.byKey(const ValueKey<String>('daily_rhythm_month_title')))
            .data;
        expect(browsedTitleGreg, isNot(contains('November 2026')));
        await tester.tap(ethOption);
        await tester.pumpAndSettle();
        final browsedTitleEthAfter = tester
            .widget<Text>(
                find.byKey(const ValueKey<String>('daily_rhythm_month_title')))
            .data;
        expect(browsedTitleEthAfter, equals(browsedTitleEth));

        // Freeze info progressive disclosure & no manual freeze activation
        final freezeToggle = find.byKey(
          const ValueKey<String>('daily_rhythm_freeze_rules_toggle'),
        );
        await tester.ensureVisible(freezeToggle);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('cannot be activated manually'),
          findsNothing,
        );
        await tester.tap(freezeToggle);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('cannot be activated manually'),
          findsOneWidget,
        );
        expect(find.text('Use freeze'), findsNothing);
        expect(find.text('Activate freeze'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    test(
      '4. Shell preserves 5 primary tabs and routes daily_rhythm as secondary destination',
      () async {
        expect(kDaywellPrimaryDestinations.length, 5);
        final shell = DaywellShellController();
        addTearDown(shell.dispose);

        shell.navigateByKey('daily_rhythm');
        expect(shell.activeSecondaryRoute, DaywellSecondaryRoute.dailyRhythm);

        final outcome = await shell.handleSystemBack();
        expect(outcome, DaywellShellBackOutcome.handledSecondaryRoute);
        expect(shell.activeSecondaryRoute, isNull);
        expect(shell.currentTab, DaywellTabId.today);
      },
    );

    test(
      '5. Stage 1.5 — notification deep link preserves prior tab history and avoids duplicates',
      () async {
        final shell = DaywellShellController();
        addTearDown(shell.dispose);

        shell.selectTab(DaywellTabId.tasks);
        shell.selectTab(DaywellTabId.finance);
        expect(shell.tabHistory, [
          DaywellTabId.today,
          DaywellTabId.tasks,
          DaywellTabId.finance,
        ]);

        // Opening Daily Rhythm from a notification must preserve tab history.
        var notifications = 0;
        shell.addListener(() => notifications += 1);
        shell.openSecondaryRoute(DaywellSecondaryRoute.dailyRhythm);
        expect(notifications, 1);
        expect(shell.activeSecondaryRoute, DaywellSecondaryRoute.dailyRhythm);
        expect(shell.tabHistory, [
          DaywellTabId.today,
          DaywellTabId.tasks,
          DaywellTabId.finance,
        ]);

        // Repeated notification tap does not duplicate stack entries.
        shell.openSecondaryRoute(DaywellSecondaryRoute.dailyRhythm);
        expect(notifications, 1);
        expect(shell.secondaryRouteStack, [DaywellSecondaryRoute.dailyRhythm]);

        // First Back returns to Finance; second returns to Tasks; third to Today.
        expect(
          await shell.handleSystemBack(),
          DaywellShellBackOutcome.handledSecondaryRoute,
        );
        expect(shell.currentTab, DaywellTabId.finance);
        expect(
          await shell.handleSystemBack(),
          DaywellShellBackOutcome.handledTabHistory,
        );
        expect(shell.currentTab, DaywellTabId.tasks);
        expect(
          await shell.handleSystemBack(),
          DaywellShellBackOutcome.handledTabHistory,
        );
        expect(shell.currentTab, DaywellTabId.today);
      },
    );

    testWidgets(
      '6. Stage 1.5 — Ethiopian Pagume 5 (2018 E.C.) and Pagume 6 (2019 E.C.) render accurately with surrounding transitions',
      (WidgetTester tester) async {
        // Anchor on Pagume 1, 2018 E.C. (ordinary year -> 5 days).
        final pagume1_2018 = CalendarDate.fromEthiopian(2018, 13, 1);
        final pagume5_2018 = CalendarDate.fromEthiopian(2018, 13, 5);
        final pagume6_2019 = CalendarDate.fromEthiopian(2019, 13, 6);
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(
            pagume1_2018.year,
            pagume1_2018.month,
            pagume1_2018.day,
            8,
            0,
          ),
        );

        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));
        await state.loadAllControllers();
        state.calendarController.setPrimaryCalendarSystem(
          CalendarSystem.ethiopian,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: DailyRhythmScreen(state: state),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Pagume 2018 E.C.'), findsOneWidget);
        expect(
          find.byKey(
            ValueKey<String>(
              'daily_rhythm_month_cell_${pagume5_2018.toIsoString()}',
            ),
          ),
          findsOneWidget,
        );
        // Day 6 must NOT exist in ordinary year 2018 E.C.
        expect(
          find.byKey(
            ValueKey<String>(
              'daily_rhythm_month_cell_${pagume5_2018.addDays(1).toIsoString()}',
            ),
          ),
          findsNothing,
        );

        // Next month transitions to Meskerem 2019 E.C., Previous returns to Pagume 2018 E.C.
        final nextBtn = find.byKey(
          const ValueKey<String>('daily_rhythm_next_month'),
        );
        final prevBtn = find.byKey(
          const ValueKey<String>('daily_rhythm_prev_month'),
        );
        await tester.ensureVisible(nextBtn);
        await tester.pumpAndSettle();
        await tester.tap(nextBtn);
        await tester.pumpAndSettle();
        expect(find.text('Meskerem 2019 E.C.'), findsOneWidget);
        await tester.tap(prevBtn);
        await tester.pumpAndSettle();
        expect(find.text('Pagume 2018 E.C.'), findsOneWidget);
        await tester.tap(prevBtn);
        await tester.pumpAndSettle();
        expect(find.text('Nehase 2018 E.C.'), findsOneWidget);

        // Jump forward 14 months from Nehase 2018 to Pagume 2019 E.C. (leap year -> 6 days).
        for (var i = 0; i < 14; i += 1) {
          await tester.tap(nextBtn);
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(find.text('Pagume 2019 E.C.'), findsOneWidget);
        final pagume6Cell = find.byKey(
          ValueKey<String>(
            'daily_rhythm_month_cell_${pagume6_2019.toIsoString()}',
          ),
        );
        expect(pagume6Cell, findsOneWidget);

        // Select Pagume 6, 2019 E.C. and switch to Gregorian: verifies exact canonical conversion.
        expect(pagume6_2019.toIsoString(), '2027-09-11');
        await tester.ensureVisible(pagume6Cell);
        await tester.pumpAndSettle();
        await tester.tap(pagume6Cell);
        await tester.pumpAndSettle();
        final gregOption = find.byKey(
          const ValueKey<String>('daily_rhythm_cal_gregorian'),
        );
        await tester.ensureVisible(gregOption);
        await tester.pumpAndSettle();
        await tester.tap(gregOption);
        await tester.pumpAndSettle();
        expect(find.text('September 2027'), findsOneWidget);
        expect(
          find.byKey(
            const ValueKey<String>('daily_rhythm_month_cell_2027-09-11'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '7. Stage 1.5 — standalone Dashboard preserves selected historical Calendar date and syncs with DailyRhythmScreen',
      (WidgetTester tester) async {
        final fixedToday = CalendarDate(year: 2026, month: 11, day: 23);
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 8, 0),
        );
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));
        await state.loadAllControllers();

        DaywellTabId? selectedTab;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: DashboardView(
              state: state,
              onOpenQuickCapture: () {},
              onSelectTab: (DaywellTabId tab) => selectedTab = tab,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open DailyRhythmScreen via standalone Dashboard route.
        final summaryCard = find.byKey(
          const ValueKey<String>('daily_rhythm_dashboard_summary_card'),
        );
        await tester.ensureVisible(summaryCard);
        await tester.pumpAndSettle();
        await tester.tap(summaryCard);
        await tester.pumpAndSettle();

        // Complete both Faith steps on dedicated screen, pop back, and confirm
        // Dashboard summary updates live to 1/3.
        final bibleRow = find.byKey(
          const ValueKey<String>('daily_rhythm_toggle_bible_study'),
        );
        final prayerRow = find.byKey(
          const ValueKey<String>('daily_rhythm_toggle_prayer'),
        );
        await tester.ensureVisible(bibleRow);
        await tester.pumpAndSettle();
        await tester.tap(bibleRow);
        await _waitForCondition(
          tester,
          () => state.dailyRhythmController.state.todayRecord.bibleStudyDone,
        );
        await tester.ensureVisible(prayerRow);
        await tester.pumpAndSettle();
        await tester.tap(prayerRow);
        await _waitForCondition(
          tester,
          () => state.dailyRhythmController.state.todayRecord.prayerDone,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('daily_rhythm_back_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('1/3'), findsOneWidget);

        // Reopen DailyRhythmScreen, select historical date (3 days ago), and open in Calendar.
        await tester.tap(summaryCard);
        await tester.pumpAndSettle();
        final historicalDate = fixedToday.addDays(-3);
        final historicalCell = find.byKey(
          ValueKey<String>('daily_rhythm_7day_${historicalDate.toIsoString()}'),
        );
        await tester.ensureVisible(historicalCell);
        await tester.pumpAndSettle();
        await tester.tap(historicalCell);
        await tester.pumpAndSettle();

        final openCalBtn = find.byKey(
          const ValueKey<String>('daily_rhythm_open_in_calendar'),
        );
        await tester.ensureVisible(openCalBtn);
        await tester.pumpAndSettle();
        await tester.tap(openCalBtn);
        await tester.pumpAndSettle();

        expect(selectedTab, DaywellTabId.calendar);
        expect(
          state.calendarController.state.selectedCalendarDate,
          equals(historicalDate),
        );
        // Also confirm standalone Dashboard fallback without onOpenCalendarDate keeps the date.
        CalendarDate? fallbackSelected;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: DashboardDailyRhythmSection(
                state: state,
                onOpenFaith: () {},
                onOpenTasksReview: () {},
                onOpenFinanceReview: () {},
                onOpenCalendarHistory: () {
                  fallbackSelected =
                      state.calendarController.state.selectedCalendarDate;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            const ValueKey<String>('daily_rhythm_dashboard_summary_card'),
          ),
        );
        await tester.pumpAndSettle();
        final histCell2 = find.byKey(
          ValueKey<String>('daily_rhythm_7day_${historicalDate.toIsoString()}'),
        );
        await tester.ensureVisible(histCell2);
        await tester.pumpAndSettle();
        await tester.tap(histCell2);
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('daily_rhythm_open_in_calendar')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('daily_rhythm_open_in_calendar')),
        );
        await tester.pumpAndSettle();
        expect(fallbackSelected, equals(historicalDate));
      },
    );

    testWidgets(
      '8. Stage 1.5 — MoreView Faith check-in synchronizes live with DailyRhythmScreen',
      (WidgetTester tester) async {
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 8, 0),
        );
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));
        await state.loadAllControllers();

        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Row(
              children: [
                Expanded(child: MoreView(state: state)),
                Expanded(child: DailyRhythmScreen(state: state)),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final bibleToggle = find.byKey(
          const ValueKey<String>('daily_rhythm_toggle_bible_study'),
        );
        await tester.ensureVisible(bibleToggle);
        await tester.pumpAndSettle();
        await tester.tap(bibleToggle);
        await _waitForCondition(
          tester,
          () => state.dailyRhythmController.state.todayRecord.bibleStudyDone,
        );

        final checkboxes = tester.widgetList<Checkbox>(find.byType(Checkbox));
        // Both DailyRhythmScreen and MoreView reflect Bible study as checked.
        expect(
          checkboxes.where((c) => c.value == true).length,
          greaterThanOrEqualTo(2),
        );
        expect(find.text('1/2 completed'), findsOneWidget);
      },
    );

    testWidgets(
      '9. Stage 1.5 — midnight EAT rollover updates Dashboard and DailyRhythmScreen to the new day',
      (WidgetTester tester) async {
        // 2026-11-23 23:59:59 EAT == 2026-11-23 20:59:59 UTC
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 20, 59, 59),
        );
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));
        await state.loadAllControllers();

        await state.dailyRhythmController.updateFaith(
          dateIso: '2026-11-23',
          bibleStudyDone: true,
          todayInstant: DateTime.utc(2026, 11, 23, 20, 59, 59),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: DailyRhythmScreen(state: state),
          ),
        );
        await tester.pumpAndSettle();
        expect(
            state.dailyRhythmController.state.summary.todayIso, '2026-11-23');
        expect(
          state.dailyRhythmController.state.todayRecord.bibleStudyDone,
          isTrue,
        );

        // Advance clock across midnight EAT -> 2026-11-24 00:00:01 EAT.
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 21, 0, 1),
        );
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();

        expect(
            state.dailyRhythmController.state.summary.todayIso, '2026-11-24');
        expect(
          state.dailyRhythmController.state.todayRecord.bibleStudyDone,
          isFalse,
        );
        expect(
          state.dailyRhythmController.state.dayFor('2026-11-23').bibleStudyDone,
          isTrue,
        );

        // Reset to pre-midnight and verify DashboardView rolls over too.
        final beforeUtc = DateTime.utc(2026, 11, 23, 20, 59, 59);
        EthiopiaClock.setClockForTesting(() => beforeUtc);
        await tester.runAsync(
          () => state.dailyRhythmController.loadAll(todayInstant: beforeUtc),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: DashboardView(
              state: state,
              onOpenQuickCapture: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        final expectedBefore = SharedDateFormatter.formatDual(
          CalendarDate(year: 2026, month: 11, day: 23),
          useAmharic: false,
        );
        final expectedAfter = SharedDateFormatter.formatDual(
          CalendarDate(year: 2026, month: 11, day: 24),
          useAmharic: false,
        );
        expect(find.text(expectedBefore), findsOneWidget);

        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 21, 0, 1),
        );
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(
            state.dailyRhythmController.state.summary.todayIso, '2026-11-24');
        expect(find.text(expectedAfter), findsOneWidget);
      },
    );

    testWidgets(
      '10. Stage 2 — Dashboard summary card reflects partial Faith as In progress and surfaces cached error Retry',
      (WidgetTester tester) async {
        final fixedToday = CalendarDate(year: 2026, month: 11, day: 23);
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 6, 30),
        );
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));
        await state.loadAllControllers();

        await state.dailyRhythmController.updateFaith(
          dateIso: fixedToday.toIsoString(),
          bibleStudyDone: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: DashboardView(
              state: state,
              onOpenQuickCapture: () {},
              onOpenDailyRhythm: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('0/3'), findsOneWidget);
        expect(find.text('· In progress'), findsOneWidget);
        expect(find.text('· Not started'), findsNothing);

        final todayIso = state.dailyRhythmController.state.summary.todayIso;
        final overview = DailyRhythmWorkflows.buildDashboardOverview(
          timelineSummary: state.dailyRhythmController.state.summary,
          taskSnapshot: DailyRhythmWorkflows.buildTaskReviewSnapshot(
            tasks: state.tasksController.state.tasks,
            planningEntries: state.tasksController.state.dailyPlanningEntries,
            targetDateIso: todayIso,
            todayIso: todayIso,
          ),
          financeSummary: DailyRhythmWorkflows.inspectFinanceDay(
            entries: state.financeController.state.journalEntries,
            classificationsByEntryId:
                state.financeController.state.classificationsByEntryId,
            targetDateIso: todayIso,
            todayIso: todayIso,
          ),
        );

        var retried = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: DailyRhythmDashboardSummaryCard(
                  overview: overview,
                  errorMessage: 'Sync warning',
                  onRetry: () => retried = true,
                  onOpenDailyRhythm: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('0/3'), findsOneWidget);
        expect(find.text('· In progress'), findsOneWidget);
        expect(find.text('Sync warning'), findsOneWidget);

        final retryFinder = find.widgetWithText(TextButton, 'Retry');
        expect(retryFinder, findsOneWidget);
        final retrySize = tester.getSize(retryFinder);
        expect(retrySize.width, greaterThanOrEqualTo(48));
        expect(retrySize.height, greaterThanOrEqualTo(48));

        await tester.tap(retryFinder);
        await tester.pumpAndSettle();
        expect(retried, isTrue);
      },
    );

    testWidgets(
      '11. Stage 2 — 7-day strip distinguishes unrecorded past days from today, clarifies copy, and supports Finance close Undo',
      (WidgetTester tester) async {
        final fixedToday = CalendarDate(year: 2026, month: 11, day: 23);
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 6, 30),
        );
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));
        await state.loadAllControllers();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: DailyRhythmScreen(state: state),
          ),
        );
        await tester.pumpAndSettle();

        final todayIso = fixedToday.toIsoString();
        final yesterdayIso = fixedToday.addDays(-1).toIsoString();
        final todayCell = find.byKey(
          ValueKey<String>('daily_rhythm_7day_$todayIso'),
        );
        final yesterdayCell = find.byKey(
          ValueKey<String>('daily_rhythm_7day_$yesterdayIso'),
        );
        expect(
          find.descendant(of: todayCell, matching: find.text('·')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: yesterdayCell, matching: find.text('–')),
          findsOneWidget,
        );

        expect(
          find.textContaining('no need to finish every task'),
          findsOneWidget,
        );
        expect(
          find.textContaining('No qualifying ETB transactions today'),
          findsOneWidget,
        );

        final financeCloseBtn = find.byKey(
          const ValueKey<String>('daily_rhythm_finance_close_button'),
        );
        await tester.ensureVisible(financeCloseBtn);
        await tester.pumpAndSettle();
        await tester.tap(financeCloseBtn);
        await _waitForCondition(
          tester,
          () => state.dailyRhythmController.state.todayRecord.isFinanceComplete,
        );

        expect(
          find.text(
            'Finance day closed (no qualifying ETB transactions). '
            'Balances unchanged.',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Closed (no transactions)'),
          findsOneWidget,
        );

        final undoFinder = find.widgetWithText(SnackBarAction, 'Undo');
        expect(undoFinder, findsOneWidget);
        await tester.tap(undoFinder);
        await _waitForCondition(
          tester,
          () =>
              !state.dailyRhythmController.state.todayRecord.isFinanceComplete,
        );
        expect(
          state.dailyRhythmController.state.todayRecord.financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.open,
        );
      },
    );

    testWidgets(
      '12. Stage 2 — Freeze disclosure avoids duplicate provisional text and exposes expanded semantics',
      (WidgetTester tester) async {
        final fixedToday = CalendarDate(year: 2026, month: 11, day: 23);
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 6, 30),
        );
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));

        final repo = DriftDailyRhythmRepository(db);
        for (var offset = -16; offset <= -2; offset += 1) {
          await repo.upsertDay(
            _qualifyingDay(fixedToday.addDays(offset).toIsoString()),
          );
        }
        await state.loadAllControllers();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: DailyRhythmScreen(state: state),
          ),
        );
        await tester.pumpAndSettle();

        final todayIso = state.dailyRhythmController.state.summary.todayIso;
        final overview = DailyRhythmWorkflows.buildDashboardOverview(
          timelineSummary: state.dailyRhythmController.state.summary,
          taskSnapshot: DailyRhythmWorkflows.buildTaskReviewSnapshot(
            tasks: state.tasksController.state.tasks,
            planningEntries: state.tasksController.state.dailyPlanningEntries,
            targetDateIso: todayIso,
            todayIso: todayIso,
          ),
          financeSummary: DailyRhythmWorkflows.inspectFinanceDay(
            entries: state.financeController.state.journalEntries,
            classificationsByEntryId:
                state.financeController.state.classificationsByEntryId,
            targetDateIso: todayIso,
            todayIso: todayIso,
          ),
        );
        expect(overview.provisionalFreezeActive, isTrue);

        expect(find.text('Provisional freeze active'), findsOneWidget);
        final disclosureTextFinder = find.text(
          'Provisional freeze active — complete today to finalize automatic '
          'protection.',
        );
        await tester.ensureVisible(disclosureTextFinder);
        await tester.pumpAndSettle();
        expect(disclosureTextFinder, findsOneWidget);
        expect(find.text(overview.freezeStatusSummary), findsNothing);

        final toggleFinder = find.byKey(
          const ValueKey<String>('daily_rhythm_freeze_rules_toggle'),
        );
        await tester.ensureVisible(toggleFinder);
        await tester.pumpAndSettle();

        final toggleSemanticsFinder = find.ancestor(
          of: toggleFinder,
          matching: find.byWidgetPredicate(
            (Widget widget) =>
                widget is Semantics && widget.properties.expanded != null,
          ),
        );
        expect(
          tester
              .widget<Semantics>(toggleSemanticsFinder.first)
              .properties
              .expanded,
          isFalse,
        );

        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<Semantics>(toggleSemanticsFinder.first)
              .properties
              .expanded,
          isTrue,
        );
        expect(find.textContaining('Activate freeze'), findsNothing);
        expect(find.textContaining('Use freeze'), findsNothing);
      },
    );

    testWidgets(
      '13. Stage 3 — 320dp width with 1.6x text scale renders cleanly in light and dark themes with reduced motion and >=48dp targets',
      (WidgetTester tester) async {
        final fixedToday = CalendarDate(year: 2026, month: 11, day: 23);
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 6, 30),
        );
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));

        final repo = DriftDailyRhythmRepository(db);
        for (var offset = -16; offset <= -2; offset += 1) {
          await repo.upsertDay(
            _qualifyingDay(fixedToday.addDays(offset).toIsoString()),
          );
        }
        await state.loadAllControllers();
        await state.dailyRhythmController.updateFaith(
          dateIso: fixedToday.toIsoString(),
          bibleStudyDone: true,
        );

        for (final brightness in <Brightness>[
          Brightness.light,
          Brightness.dark,
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: brightness == Brightness.light
                  ? DaywellTheme.light
                  : DaywellTheme.dark,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 800),
                  textScaler: TextScaler.linear(1.6),
                  disableAnimations: true,
                ),
                child: DailyRhythmScreen(state: state),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Touch targets remain >= 48dp at 320dp × 1.6x.
          final backBtn = find.byKey(
            const ValueKey<String>('daily_rhythm_back_button'),
          );
          expect(tester.getSize(backBtn).height, greaterThanOrEqualTo(48));

          final bibleToggle = find.byKey(
            const ValueKey<String>('daily_rhythm_toggle_bible_study'),
          );
          await tester.ensureVisible(bibleToggle);
          await tester.pumpAndSettle();
          expect(tester.getSize(bibleToggle).height, greaterThanOrEqualTo(48));

          final freezeToggle = find.byKey(
            const ValueKey<String>('daily_rhythm_freeze_rules_toggle'),
          );
          await tester.ensureVisible(freezeToggle);
          await tester.pumpAndSettle();
          expect(tester.getSize(freezeToggle).height, greaterThanOrEqualTo(48));
          await tester.tap(freezeToggle);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Calendar markers remain visible without overflow.
          final qualifiedIso = fixedToday.addDays(-3).toIsoString();
          final qualifiedCell = find.byKey(
            ValueKey<String>('daily_rhythm_month_cell_$qualifiedIso'),
          );
          await tester.ensureVisible(qualifiedCell);
          await tester.pumpAndSettle();
          expect(
            find.descendant(of: qualifiedCell, matching: find.text('✓')),
            findsOneWidget,
          );
          final yesterdayIso = fixedToday.addDays(-1).toIsoString();
          final yesterdayCell = find.byKey(
            ValueKey<String>('daily_rhythm_month_cell_$yesterdayIso'),
          );
          expect(
            find.descendant(of: yesterdayCell, matching: find.text('❄?')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      '14. Stage 3 — accessible semantics group hero/strip/weekdays/legend and keep cached error Retry independently focusable',
      (WidgetTester tester) async {
        final fixedToday = CalendarDate(year: 2026, month: 11, day: 23);
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 6, 30),
        );
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));

        final repo = DriftDailyRhythmRepository(db);
        for (var offset = -16; offset <= -2; offset += 1) {
          await repo.upsertDay(
            _qualifyingDay(fixedToday.addDays(offset).toIsoString()),
          );
        }
        await state.loadAllControllers();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: DailyRhythmScreen(state: state),
          ),
        );
        await tester.pumpAndSettle();

        // Hero groups streak, progress, best streak, and freeze reserve.
        final heroSemantics = find.byWidgetPredicate(
          (Widget w) =>
              w is Semantics &&
              (w.properties.label?.contains('Current streak: 15 days') ??
                  false),
        );
        expect(heroSemantics, findsOneWidget);

        // Monthly weekday headers expose full names for TalkBack.
        for (final weekday in const <String>[
          'Monday',
          'Tuesday',
          'Wednesday',
          'Thursday',
          'Friday',
          'Saturday',
          'Sunday',
        ]) {
          expect(
            find.byWidgetPredicate(
              (Widget w) => w is Semantics && w.properties.label == weekday,
            ),
            findsOneWidget,
          );
        }

        // Calendar legend labels expose non-glyph text semantics.
        for (final label in const <String>[
          'Complete',
          'In progress',
          'Provisional freeze',
          'Freeze protected',
          'Missed',
        ]) {
          expect(
            find.byWidgetPredicate(
              (Widget w) => w is Semantics && w.properties.label == label,
            ),
            findsOneWidget,
          );
        }

        // Dashboard summary card with long error keeps Retry readable & tappable.
        final todayIso = state.dailyRhythmController.state.summary.todayIso;
        final overview = DailyRhythmWorkflows.buildDashboardOverview(
          timelineSummary: state.dailyRhythmController.state.summary,
          taskSnapshot: DailyRhythmWorkflows.buildTaskReviewSnapshot(
            tasks: state.tasksController.state.tasks,
            planningEntries: state.tasksController.state.dailyPlanningEntries,
            targetDateIso: todayIso,
            todayIso: todayIso,
          ),
          financeSummary: DailyRhythmWorkflows.inspectFinanceDay(
            entries: state.financeController.state.journalEntries,
            classificationsByEntryId:
                state.financeController.state.classificationsByEntryId,
            targetDateIso: todayIso,
            todayIso: todayIso,
          ),
        );
        var retried = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.dark,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.6),
              ),
              child: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: DailyRhythmDashboardSummaryCard(
                    overview: overview,
                    errorMessage:
                        'Unable to refresh local rhythm summary right now. '
                        'Cached progress is still shown.',
                    onRetry: () => retried = true,
                    onOpenDailyRhythm: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final retryFinder = find.widgetWithText(TextButton, 'Retry');
        expect(retryFinder, findsOneWidget);
        expect(tester.getSize(retryFinder).height, greaterThanOrEqualTo(48));
        await tester.tap(retryFinder);
        await tester.pumpAndSettle();
        expect(retried, isTrue);
      },
    );

    testWidgets(
      '15. Stage 3 — typical/large phone widths render distinct selected vs today calendar decoration and qualified hero state',
      (WidgetTester tester) async {
        final fixedToday = CalendarDate(year: 2026, month: 11, day: 23);
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 6, 30),
        );
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));

        final repo = DriftDailyRhythmRepository(db);
        await repo.upsertDay(_qualifyingDay(fixedToday.toIsoString()));
        await repo.upsertDay(
          _qualifyingDay(fixedToday.addDays(-1).toIsoString()),
        );
        await state.loadAllControllers();

        for (final size in const <Size>[Size(390, 844), Size(430, 932)]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: MediaQuery(
                data: MediaQueryData(size: size),
                child: DailyRhythmScreen(state: state),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Today is qualified'), findsOneWidget);
          expect(find.byIcon(Icons.verified_rounded), findsOneWidget);

          // Select yesterday so today displays unselected ring vs selected fill.
          final yesterdayIso = fixedToday.addDays(-1).toIsoString();
          final yesterdayCell = find.byKey(
            ValueKey<String>('daily_rhythm_month_cell_$yesterdayIso'),
          );
          await tester.ensureVisible(yesterdayCell);
          await tester.pumpAndSettle();
          await tester.tap(yesterdayCell);
          await tester.pumpAndSettle();

          final todayCell = find.byKey(
            ValueKey<String>(
              'daily_rhythm_month_cell_${fixedToday.toIsoString()}',
            ),
          );
          final todayBox = tester.widget<AnimatedContainer>(
            find.descendant(
              of: todayCell,
              matching: find.byType(AnimatedContainer),
            ),
          );
          final selectedBox = tester.widget<AnimatedContainer>(
            find.descendant(
              of: yesterdayCell,
              matching: find.byType(AnimatedContainer),
            ),
          );
          final todayDec = todayBox.decoration as BoxDecoration;
          final selectedDec = selectedBox.decoration as BoxDecoration;
          expect(todayDec.border, isNotNull);
          expect(
            selectedDec.color,
            equals(DaywellTheme.light.colorScheme.primary),
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      '16. Stage 4 — summary card cached error isolates tap targets and Retry semantics',
      (WidgetTester tester) async {
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 6, 30),
        );
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));
        await state.loadAllControllers();

        final todayIso = state.dailyRhythmController.state.summary.todayIso;
        final overview = DailyRhythmWorkflows.buildDashboardOverview(
          timelineSummary: state.dailyRhythmController.state.summary,
          taskSnapshot: DailyRhythmWorkflows.buildTaskReviewSnapshot(
            tasks: state.tasksController.state.tasks,
            planningEntries: state.tasksController.state.dailyPlanningEntries,
            targetDateIso: todayIso,
            todayIso: todayIso,
          ),
          financeSummary: DailyRhythmWorkflows.inspectFinanceDay(
            entries: state.financeController.state.journalEntries,
            classificationsByEntryId:
                state.financeController.state.classificationsByEntryId,
            targetDateIso: todayIso,
            todayIso: todayIso,
          ),
        );

        var openCount = 0;
        var retryCount = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: DailyRhythmDashboardSummaryCard(
                overview: overview,
                errorMessage: 'Refresh failed temporarily.',
                onRetry: () => retryCount += 1,
                onOpenDailyRhythm: () => openCount += 1,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final card = tester.widget<DaywellCard>(
          find.byKey(
            const ValueKey<String>('daily_rhythm_dashboard_summary_card'),
          ),
        );
        expect(card.onTap, isNull);

        await tester.tap(find.text('Refresh failed temporarily.'));
        await tester.pumpAndSettle();
        expect(openCount, 0);
        expect(retryCount, 0);

        await tester.tap(find.widgetWithText(TextButton, 'Retry'));
        await tester.pumpAndSettle();
        expect(retryCount, 1);
        expect(openCount, 0);

        await tester.tap(find.text('Daily Rhythm'));
        await tester.pumpAndSettle();
        expect(openCount, 1);
        expect(retryCount, 1);
      },
    );

    testWidgets(
      '17. Stage 4 — calendar detail uses info tone for provisional freeze and exact Faith count; More Faith matches undo wording',
      (WidgetTester tester) async {
        final fixedToday = CalendarDate(year: 2026, month: 11, day: 23);
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 6, 30),
        );
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));

        final repo = DriftDailyRhythmRepository(db);
        for (var i = 16; i >= 2; i -= 1) {
          await repo.upsertDay(
            _qualifyingDay(fixedToday.addDays(-i).toIsoString()),
          );
        }
        await repo.upsertDay(
          DailyRhythmDayEntity(
            dateIso: fixedToday.toIsoString(),
            bibleStudyDone: true,
          ),
        );
        await state.loadAllControllers();

        final summary = state.dailyRhythmController.state.summary;
        final yesterdayInspection = DailyRhythmWorkflows.describeCalendarDay(
          dateIso: fixedToday.addDays(-1).toIsoString(),
          timelineSummary: summary,
        );
        final todayInspection = DailyRhythmWorkflows.describeCalendarDay(
          dateIso: fixedToday.toIsoString(),
          timelineSummary: summary,
        );
        expect(yesterdayInspection.isProvisionalFreeze, isTrue);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    DailyRhythmCalendarDetailCard(
                      inspection: yesterdayInspection,
                    ),
                    DailyRhythmCalendarDetailCard(
                      inspection: todayInspection,
                    ),
                    DailyFaithCheckInCard(
                      dateIso: fixedToday.toIsoString(),
                      record: DailyRhythmDayEntity(
                        dateIso: fixedToday.toIsoString(),
                        bibleStudyDone: true,
                      ),
                      isToday: true,
                      onToggleBibleStudy: (_) {},
                      onTogglePrayer: (_) {},
                    ),
                    DailyFaithCheckInCard(
                      dateIso: fixedToday.addDays(-1).toIsoString(),
                      record: DailyRhythmDayEntity(
                        dateIso: fixedToday.addDays(-1).toIsoString(),
                        bibleStudyDone: true,
                      ),
                      isToday: false,
                      onToggleBibleStudy: (_) {},
                      onTogglePrayer: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final banner = tester.widget<DaywellStatusBanner>(
          find.byType(DaywellStatusBanner).first,
        );
        expect(banner.tone, DaywellStatusTone.info);
        expect(find.text('1/2 incomplete'), findsOneWidget);
        expect(find.text('Completed today · Tap to undo'), findsOneWidget);
        expect(find.text('Completed'), findsOneWidget);
      },
    );

    testWidgets(
      '18. Stage 4 — requirements section exposes cached-error Retry and scopes Finance saving spinner',
      (WidgetTester tester) async {
        EthiopiaClock.setClockForTesting(
          () => DateTime.utc(2026, 11, 23, 6, 30),
        );
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final state = _DailyRhythmTestState(db: db);
        addTearDown(() => _disposeHarness(tester, state, db));
        await state.loadAllControllers();

        final todayIso = state.dailyRhythmController.state.summary.todayIso;
        final overview = DailyRhythmWorkflows.buildDashboardOverview(
          timelineSummary: state.dailyRhythmController.state.summary,
          taskSnapshot: DailyRhythmWorkflows.buildTaskReviewSnapshot(
            tasks: state.tasksController.state.tasks,
            planningEntries: state.tasksController.state.dailyPlanningEntries,
            targetDateIso: todayIso,
            todayIso: todayIso,
          ),
          financeSummary: DailyRhythmWorkflows.inspectFinanceDay(
            entries: state.financeController.state.journalEntries,
            classificationsByEntryId:
                state.financeController.state.classificationsByEntryId,
            targetDateIso: todayIso,
            todayIso: todayIso,
          ),
        );

        var retryCount = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: DailyRhythmRequirementsSection(
                  overview: overview,
                  isSaving: true,
                  isFinanceSaving: false,
                  errorMessage: 'Sync failed.',
                  onRetry: () => retryCount += 1,
                  onToggleBibleStudy: (_) {},
                  onTogglePrayer: (_) {},
                  onOpenTasksToday: () {},
                  onConfirmFinanceClose: () {},
                  onOpenFinance: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final financeBtnIdle = tester.widget<DaywellButton>(
          find.byKey(
            const ValueKey<String>('daily_rhythm_finance_close_button'),
          ),
        );
        expect(financeBtnIdle.onPressed, isNull);
        expect(financeBtnIdle.isLoading, isFalse);

        final errorBanner = tester.widget<DaywellStatusBanner>(
          find.byType(DaywellStatusBanner),
        );
        expect(errorBanner.liveRegion, isTrue);
        expect(errorBanner.actionLabel, 'Retry');
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(retryCount, 1);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: DailyRhythmRequirementsSection(
                  overview: overview,
                  isSaving: true,
                  isFinanceSaving: true,
                  onToggleBibleStudy: (_) {},
                  onTogglePrayer: (_) {},
                  onOpenTasksToday: () {},
                  onConfirmFinanceClose: () {},
                  onOpenFinance: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final financeBtnBusy = tester.widget<DaywellButton>(
          find.byKey(
            const ValueKey<String>('daily_rhythm_finance_close_button'),
          ),
        );
        expect(financeBtnBusy.onPressed, isNull);
        expect(financeBtnBusy.isLoading, isTrue);
      },
    );
  });
}
