import 'dart:async' show unawaited;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/daily_rhythm/daily_rhythm_controller.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/daily_rhythm_repository.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_workflows.dart';
import 'package:personal_management_app/ui/screens/finance/finance_accounts_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_composer_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/widgets/finance/daily_finance_review_reminder.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_carousel.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_transaction_history.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_phone_navigation.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Future<void> _waitForCondition(
  WidgetTester tester,
  bool Function() predicate,
) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (predicate()) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
  await _settle(tester);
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

FinanceSmsDraftModel _makeDraft({
  required String id,
  required DateTime receivedAtUtc,
  String? transactionDateIso,
  int principalCents = 15000,
  SmsDraftStatus status = SmsDraftStatus.needsReview,
  bool isNonLedgerNotice = false,
}) {
  return FinanceSmsDraftModel(
    id: id,
    provider: SmsProvider.cbe,
    fingerprint: 'fp-$id',
    suggestedType: SmsSuggestedTransactionType.expense,
    direction: SmsDirection.outgoing,
    principalCents: principalCents,
    transactionDateIso: transactionDateIso,
    receivedAtUtc: receivedAtUtc,
    confidence: SmsParseConfidence.high,
    status: status,
    isNonLedgerNotice: isNonLedgerNotice,
    rawSmsText: 'Synthetic SMS $id',
  );
}

Future<
    ({
      AppDatabase db,
      FinanceController finance,
      DailyRhythmController dailyRhythm,
    })> _createRefinementFixture(
  WidgetTester tester, {
  bool seedActivity = false,
  bool seedSmsDiscrepancy = false,
  int extraExpenses = 0,
  DateTime Function()? nowUtc,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  late final DailyRhythmController dailyRhythm;
  dailyRhythm = DailyRhythmController(
    repository: DriftDailyRhythmRepository(db),
  );
  final finance = FinanceController(
    repository: DriftFinanceRepository(db),
    onSmsDraftsImported: (drafts) async {
      await dailyRhythm.handleFinanceSmsDraftsImported(
        newlyImportedDrafts: drafts,
        todayInstant: (nowUtc ?? () => DateTime.utc(2026, 12, 19, 17, 30))(),
      );
    },
  );

  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    finance.dispose();
    dailyRhythm.dispose();
    await tester.runAsync(
      () => db.close().timeout(const Duration(seconds: 10)),
    );
  });

  await tester.runAsync(() async {
    await db.ensureInitialized();
    await dailyRhythm.loadAll(
      todayInstant: (nowUtc ?? () => DateTime.utc(2026, 12, 19, 17, 30))(),
    );
    await finance.completeSetup(<AccountModel>[
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Checking',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: 3000000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-tele',
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        openingBalanceCents: 500000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);

    if (seedActivity) {
      final today = CalendarDate.today();
      final incCat =
          finance.state.categories.firstWhere((c) => c.type == 'income').id;
      final expCat =
          finance.state.categories.firstWhere((c) => c.type == 'expense').id;
      await finance.recordDirectIncome(
        accountId: 'acc-cbe',
        categoryId: incCat,
        amountCents: 900000,
        date: today,
        description: 'Salary',
      );
      await finance.recordDirectExpense(
        accountId: 'acc-cbe',
        categoryId: expCat,
        amountCents: 250000,
        date: today,
        description: 'Groceries',
      );
    }

    if (extraExpenses > 0) {
      final today = CalendarDate.today();
      final expCat =
          finance.state.categories.firstWhere((c) => c.type == 'expense').id;
      for (var i = 0; i < extraExpenses; i++) {
        await finance.recordDirectExpense(
          accountId: 'acc-cbe',
          categoryId: expCat,
          amountCents: 1000 + i * 100,
          date: today,
          description: 'Coffee #$i',
        );
      }
    }

    if (seedSmsDiscrepancy) {
      await finance.importSmsMessages(
        rawMessages: const <String>[
          'Your account 1****5678 was debited with ETB 120.00 for Coffee. '
              'Available Balance: ETB 29,880.00. '
              'https://apps.cbe.com.et:100/?id=FT26330REFIN1',
        ],
        receivedAtUtc: DateTime.utc(2026, 12, 19, 10, 0),
      );
    }
  });

  return (db: db, finance: finance, dailyRhythm: dailyRhythm);
}

void main() {
  configureSqliteForHostTests();

  group('Finance Focused UX Refinement', () {
    testWidgets(
      'Accounts hides duplicate SMS card, sticky bar, numbering, and Record '
      'shortcut while preserving card indicator and horizontal swipe',
      (WidgetTester tester) async {
        final fixture = await _createRefinementFixture(
          tester,
          seedSmsDiscrepancy: true,
          extraExpenses: 20,
        );
        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapHost(FinanceAccountsTab(controller: fixture.finance)),
          );
          await _settle(tester);

          // Card indicator retained; duplicate card below removed.
          expect(find.text('SMS differs'), findsOneWidget);
          expect(
            find.text('1 account(s) differ from latest SMS'),
            findsNothing,
          );

          // No visible account numbering; accessibility label preserved.
          expect(find.text('1 of 2'), findsNothing);
          expect(
            tester
                .getSemantics(
                  find.byKey(FinanceAccountCarousel.accountSelectorKey),
                )
                .label,
            contains('Account 1 of 2'),
          );

          // No + Record shortcut in Accounts.
          expect(find.text('+ Record'), findsNothing);
          expect(find.text('Record Transaction'), findsNothing);

          // Horizontal swipe still switches account & transaction history.
          await tester.drag(
            find.byKey(FinanceAccountCarousel.pageViewKey),
            const Offset(-320, 0),
          );
          await _settle(tester);
          expect(find.text('Activity for Telebirr Wallet'), findsNothing);
          expect(
            find.descendant(
              of: find.byKey(FinanceAccountTransactionHistory.sectionKey),
              matching: find.text('Transactions'),
            ),
            findsOneWidget,
          );
          expect(
            tester
                .widget<FinanceAccountTransactionHistory>(
                  find.byType(FinanceAccountTransactionHistory),
                )
                .account
                .name,
            'Telebirr Wallet',
          );

          // Swipe back to CBE Checking and scroll deeply down: full card
          // disappears completely with no compact sticky bar.
          await tester.drag(
            find.byKey(FinanceAccountCarousel.pageViewKey),
            const Offset(320, 0),
          );
          await _settle(tester);
          final scrollView = find.byKey(FinanceAccountsTab.scrollViewKey);
          await tester.drag(scrollView, const Offset(0, -640));
          await _settle(tester);
          expect(
            find.byKey(FinanceAccountStickySummaryBar.barKey),
            findsNothing,
          );
          expect(
            find.byKey(FinanceAccountCarousel.pageViewKey),
            findsNothing,
          );

          // Scrolling back up reveals full card again naturally.
          await tester.drag(scrollView, const Offset(0, 800));
          await _settle(tester);
          expect(
            find.byKey(FinanceAccountCarousel.pageViewKey),
            findsOneWidget,
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'Transactions hosts single Record FAB and picker reusing '
      'FinanceComposerSheet and SMS review callback',
      (WidgetTester tester) async {
        final fixture = await _createRefinementFixture(tester);
        var smsOpened = 0;

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(
              controller: fixture.finance,
              onOpenSmsDrafts: () => smsOpened += 1,
            ),
          ),
        );
        await _settle(tester);

        final fab = find.byKey(FinanceTransactionsTab.recordFabKey);
        expect(fab, findsOneWidget);
        expect(tester.getSize(fab).height, greaterThanOrEqualTo(48.0));

        await tester.tap(fab);
        await _settle(tester);
        expect(find.byType(FinanceComposerSheet), findsOneWidget);
        final sheet = find.byType(BottomSheet);
        for (final label in const ['Expense', 'Income', 'Transfer']) {
          expect(
            find.descendant(of: sheet, matching: find.text(label)),
            findsOneWidget,
          );
        }
        expect(
          find.descendant(of: sheet, matching: find.text('SMS Import')),
          findsNothing,
        );

        await tester.tap(find.byKey(FinanceComposerSheet.moreTypesButtonKey));
        await _settle(tester);
        final moreSheet = find.byType(DaywellActionSheet<FinanceComposerMode>);
        for (final label in const [
          'Split Expense',
          'Lend',
          'Borrow',
          'Collect Repayment',
          'Pay Back Debt',
        ]) {
          expect(
            find.descendant(of: moreSheet, matching: find.text(label)),
            findsOneWidget,
          );
        }
        expect(
          find.descendant(of: moreSheet, matching: find.text('SMS Import')),
          findsNothing,
        );
        await tester.binding.handlePopRoute();
        await _settle(tester);
        await tester.binding.handlePopRoute();
        await _settle(tester);

        // Stage C7: SMS Inbox button lives in the parent FinanceView header
        // rather than a duplicate sub-header inside FinanceTransactionsTab.
        expect(find.byTooltip('SMS Inbox'), findsNothing);
        await tester.pumpWidget(
          _wrapHost(FinanceView(controller: fixture.finance)),
        );
        await _settle(tester);
        final smsInboxButton = find.byKey(FinanceView.phoneSmsInboxButtonKey);
        expect(smsInboxButton, findsOneWidget);
        expect(
          tester.getSize(smsInboxButton).height,
          greaterThanOrEqualTo(48.0),
        );
        await tester.tap(smsInboxButton);
        await _settle(tester);
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(smsOpened, 0);
      },
    );

    testWidgets(
      'Overview omits Accounts and recording buttons while showing real '
      'visual snapshot cards and hiding empty 7-Day Trend',
      (WidgetTester tester) async {
        final emptyFixture = await _createRefinementFixture(tester);
        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: emptyFixture.finance)),
        );
        await _settle(tester);
        expect(find.text('Expense'), findsNothing);
        expect(find.text('Transfer'), findsNothing);
        expect(
          find.byKey(FinanceOverviewTab.accountsSnapshotSectionKey),
          findsOneWidget,
        );
        expect(find.byKey(FinanceOverviewTab.trendChartCardKey), findsNothing);

        final activeFixture = await _createRefinementFixture(
          tester,
          seedActivity: true,
        );
        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: activeFixture.finance)),
        );
        await _settle(tester);
        expect(find.text('This Month'), findsOneWidget);
        expect(find.text('Spending Breakdown'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(FinanceOverviewTab.trendChartCardKey),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await _settle(tester);
        expect(
          find.byKey(FinanceOverviewTab.trendChartCardKey),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.byKey(FinanceOverviewTab.accountsSnapshotSectionKey),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await _settle(tester);
        expect(
          find.byKey(FinanceOverviewTab.accountsSnapshotSectionKey),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.byKey(FinanceOverviewTab.recentActivitySectionKey),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await _settle(tester);
        expect(
          find.byKey(FinanceOverviewTab.recentActivitySectionKey),
          findsOneWidget,
        );
      },
    );

    test(
        'Daily review schedule uses Africa/Addis_Ababa UTC+3 and strict SMS '
        'reopening safeguards', () {
      const todayIso = '2026-12-19';
      // 16:59 UTC == 19:59 Africa/Addis_Ababa (hidden).
      expect(
        DailyRhythmWorkflows.shouldShowFinanceReviewCard(
          record: null,
          dateIso: todayIso,
          nowUtc: DateTime.utc(2026, 12, 19, 16, 59),
        ),
        isFalse,
      );
      // 17:00 UTC == 20:00 Africa/Addis_Ababa (shown).
      expect(
        DailyRhythmWorkflows.shouldShowFinanceReviewCard(
          record: null,
          dateIso: todayIso,
          nowUtc: DateTime.utc(2026, 12, 19, 17, 0),
        ),
        isTrue,
      );
      // Yesterday's confirmation does NOT suppress today's 20:00 review.
      final yesterdayConfirmed = DailyRhythmDayEntity(
        dateIso: '2026-12-18',
        financeCloseStatus:
            DailyRhythmFinanceCloseStatuses.closedNoTransactions,
        financeClosedAt: DateTime.utc(2026, 12, 18, 17, 5).toIso8601String(),
      );
      expect(
        DailyRhythmWorkflows.shouldShowFinanceReviewCard(
          record: yesterdayConfirmed,
          dateIso: todayIso,
          nowUtc: DateTime.utc(2026, 12, 19, 17, 0),
        ),
        isTrue,
      );

      final closedToday = DailyRhythmDayEntity(
        dateIso: todayIso,
        financeCloseStatus:
            DailyRhythmFinanceCloseStatuses.closedWithTransactions,
        financeClosedAt: DateTime.utc(2026, 12, 19, 17, 10).toIso8601String(),
      );
      final drafts = <FinanceSmsDraftModel>[
        _makeDraft(
          id: 'non-ledger',
          receivedAtUtc: DateTime.utc(2026, 12, 19, 17, 20),
          transactionDateIso: todayIso,
          isNonLedgerNotice: true,
        ),
        _makeDraft(
          id: 'ignored',
          receivedAtUtc: DateTime.utc(2026, 12, 19, 17, 20),
          transactionDateIso: todayIso,
          status: SmsDraftStatus.dismissed,
        ),
        _makeDraft(
          id: 'unrecognized',
          receivedAtUtc: DateTime.utc(2026, 12, 19, 17, 20),
          transactionDateIso: todayIso,
          status: SmsDraftStatus.unrecognized,
        ),
        _makeDraft(
          id: 'zero-amount',
          receivedAtUtc: DateTime.utc(2026, 12, 19, 17, 20),
          transactionDateIso: todayIso,
          principalCents: 0,
        ),
        _makeDraft(
          id: 'historical',
          receivedAtUtc: DateTime.utc(2026, 12, 19, 17, 20),
          transactionDateIso: '2026-12-18',
        ),
        _makeDraft(
          id: 'pre-confirm',
          receivedAtUtc: DateTime.utc(2026, 12, 19, 17, 5),
          transactionDateIso: todayIso,
        ),
        _makeDraft(
          id: 'valid-new',
          receivedAtUtc: DateTime.utc(2026, 12, 19, 17, 25),
          transactionDateIso: todayIso,
        ),
      ];
      final filtered =
          DailyRhythmWorkflows.filterSmsDraftsReopeningFinanceReview(
        newlyImportedDrafts: drafts,
        todayRecord: closedToday,
        todayIso: todayIso,
      );
      expect(filtered.map((d) => d.id), equals(const <String>['valid-new']));
    });

    testWidgets(
      'Daily review confirm persists, Undo restores unconfirmed state, and '
      'new relevant SMS reopens once while duplicates do not',
      (WidgetTester tester) async {
        var fakeNow = DateTime.utc(2026, 12, 19, 16, 30); // 19:30 Addis Ababa
        EthiopiaClock.setClockForTesting(() => fakeNow);
        addTearDown(() => EthiopiaClock.setClockForTesting(null));
        final fixture = await _createRefinementFixture(
          tester,
          nowUtc: () => fakeNow,
        );

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(
              controller: fixture.finance,
              dailyRhythmController: fixture.dailyRhythm,
              nowUtcProvider: () => fakeNow,
            ),
          ),
        );
        await _settle(tester);

        // Hidden before 20:00 UTC+3.
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsNothing,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsNothing,
        );

        // Advance to 20:05 UTC+3 (17:05 UTC) and rebuild -> pill + popover.
        fakeNow = DateTime.utc(2026, 12, 19, 17, 5);
        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(
              key: const ValueKey<String>('tx-after-20'),
              controller: fixture.finance,
              dailyRhythmController: fixture.dailyRhythm,
              nowUtcProvider: () => fakeNow,
            ),
          ),
        );
        await _settle(tester);
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsOneWidget,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsOneWidget,
        );
        expect(find.text('No posted transactions today'), findsOneWidget);

        // Confirm today's review -> hides reminder immediately & shows Undo.
        await tester.tap(
          find.byKey(DailyFinanceReviewPopover.confirmButtonKey),
        );
        await _waitForCondition(
          tester,
          () =>
              fixture.dailyRhythm.state.dayFor('2026-12-19').isFinanceComplete,
        );
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsNothing,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsNothing,
        );
        expect(find.text('Undo'), findsOneWidget);

        // Undo restores the unconfirmed reminder.
        await tester.tap(find.text('Undo'));
        await _waitForCondition(
          tester,
          () =>
              !fixture.dailyRhythm.state.dayFor('2026-12-19').isFinanceComplete,
        );
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsOneWidget,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsOneWidget,
        );

        // Confirm again and verify persistence across reload.
        await tester.tap(
          find.byKey(DailyFinanceReviewPopover.confirmButtonKey),
        );
        await _waitForCondition(
          tester,
          () =>
              fixture.dailyRhythm.state.dayFor('2026-12-19').isFinanceComplete,
        );
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsNothing,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsNothing,
        );
        await tester.runAsync(
          () => fixture.dailyRhythm.loadAll(todayInstant: fakeNow),
        );
        await _settle(tester);
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsNothing,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsNothing,
        );

        // Import 2 new relevant SMS messages at 20:15 UTC+3 -> ONE reminder
        // opens, and no ledger entry is created automatically.
        fakeNow = DateTime.utc(2026, 12, 19, 17, 15);
        final entriesBefore = fixture.finance.state.journalEntries.length;
        const msg1 =
            'Your account 1****5678 was debited with ETB 200.00 for Lunch. '
            'Available Balance: ETB 29,800.00. '
            'https://cs.bankofabyssinia.com/slip/?trx=FT26353NEW1';
        const msg2 =
            'Your account 1****5678 was debited with ETB 150.00 for Taxi. '
            'Available Balance: ETB 29,650.00. '
            'https://cs.bankofabyssinia.com/slip/?trx=FT26353NEW2';
        await tester.runAsync(() async {
          await fixture.finance.importSmsMessages(
            rawMessages: const <String>[msg1, msg2],
            receivedAtUtc: fakeNow,
          );
        });
        await _settle(tester);
        expect(
          fixture.dailyRhythm.state.dayFor('2026-12-19').financeCloseStatus,
          equals(DailyRhythmFinanceCloseStatuses.needsReconfirmation),
        );
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsOneWidget,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(DailyFinanceReviewPopover.popoverKey),
            matching: find.text('Reconfirm'),
          ),
          findsOneWidget,
        );
        expect(
          fixture.finance.state.journalEntries.length,
          equals(entriesBefore),
        );

        // Re-confirm the refreshed review -> hidden again.
        fakeNow = DateTime.utc(2026, 12, 19, 17, 20);
        final reconfirmButton =
            find.byKey(DailyFinanceReviewPopover.confirmButtonKey);
        await tester.ensureVisible(reconfirmButton);
        await _settle(tester);
        await tester.tap(reconfirmButton);
        await _waitForCondition(
          tester,
          () =>
              fixture.dailyRhythm.state.dayFor('2026-12-19').isFinanceComplete,
        );
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsNothing,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsNothing,
        );

        // Importing the same duplicate SMS messages does NOT reopen review.
        fakeNow = DateTime.utc(2026, 12, 19, 17, 25);
        await tester.runAsync(() async {
          await fixture.finance.importSmsMessages(
            rawMessages: const <String>[msg1, msg2],
            receivedAtUtc: fakeNow,
          );
        });
        await _settle(tester);
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsNothing,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Settings recovery resets confirmed daily review non-destructively',
      (WidgetTester tester) async {
        final nowUtc = DateTime.utc(2026, 12, 19, 17, 30); // 20:30 UTC+3
        EthiopiaClock.setClockForTesting(() => nowUtc);
        addTearDown(() => EthiopiaClock.setClockForTesting(null));
        final today = CalendarDate.today();
        final todayIso = today.toIsoString();
        final fixture = await _createRefinementFixture(
          tester,
          seedActivity: true,
          nowUtc: () => nowUtc,
        );
        await tester.runAsync(() async {
          await fixture.dailyRhythm.confirmFinanceClose(
            dateIso: todayIso,
            entries: fixture.finance.state.journalEntries,
            todayInstant: nowUtc,
          );
        });
        final entriesBefore = fixture.finance.state.journalEntries.length;

        await tester.binding.setSurfaceSize(const Size(400, 820));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinanceView(
                controller: fixture.finance,
                dailyRhythmController: fixture.dailyRhythm,
              ),
            ),
          ),
        );
        await _settle(tester);

        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await _settle(tester);
        await tester.tap(find.text('Finance Tools'));
        await _settle(tester);
        final resetRow = find.byKey(FinancePhoneMoreScreen.resetDailyReviewKey);
        await tester.scrollUntilVisible(
          resetRow,
          200,
          scrollable: find.descendant(
            of: find.byType(FinancePhoneMoreScreen),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.ensureVisible(resetRow);
        await _settle(tester);
        await tester.tap(resetRow);
        await _settle(tester);
        expect(find.text("Reset Today's Finance Review?"), findsOneWidget);
        expect(
          find.textContaining('No transactions, accounts, or balances'),
          findsOneWidget,
        );

        final confirmButton = find.widgetWithText(FilledButton, 'Reset Review');
        await tester.ensureVisible(confirmButton);
        await _settle(tester);
        await tester.tap(confirmButton);
        final resetWatch = Stopwatch()..start();
        bool isReset() =>
            fixture.dailyRhythm.state.dayFor(todayIso).financeCloseStatus ==
            DailyRhythmFinanceCloseStatuses.open;
        while (!isReset() &&
            fixture.dailyRhythm.state.errorMessage == null &&
            resetWatch.elapsed < const Duration(seconds: 10)) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
        }
        await _settle(tester);
        expect(find.text("Reset Today's Finance Review?"), findsNothing);
        expect(fixture.dailyRhythm.state.errorMessage, isNull);
        expect(
          fixture.dailyRhythm.state.dayFor(todayIso).financeCloseStatus,
          equals(DailyRhythmFinanceCloseStatuses.open),
        );
        expect(
          fixture.finance.state.journalEntries.length,
          equals(entriesBefore),
        );
      },
    );

    testWidgets(
      'No overflow at 320dp and 2.0x text scale across Light and Dark modes',
      (WidgetTester tester) async {
        final fakeNow = DateTime.utc(2026, 12, 19, 17, 30);
        final fixture = await _createRefinementFixture(
          tester,
          seedActivity: true,
          nowUtc: () => fakeNow,
        );
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapHost(
              FinanceTransactionsTab(
                key: ValueKey<String>('tx-${mode.name}'),
                controller: fixture.finance,
                dailyRhythmController: fixture.dailyRhythm,
                nowUtcProvider: () => fakeNow,
              ),
              themeMode: mode,
              textScale: 2.0,
            ),
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            _wrapHost(
              FinanceOverviewTab(
                key: ValueKey<String>('ov-${mode.name}'),
                controller: fixture.finance,
              ),
              themeMode: mode,
              textScale: 2.0,
            ),
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
