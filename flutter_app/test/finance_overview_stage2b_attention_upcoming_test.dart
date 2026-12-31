import 'dart:async' show unawaited;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/application/finance/finance_overview_snapshot.dart';
import 'package:personal_management_app/application/finance/finance_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_formatters.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';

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

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester, {
  int checkingCents = 2500000,
  bool seedShortfall = false,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(repository: DriftFinanceRepository(db));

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
        openingBalanceCents: 1000000,
        openingBalanceDate: openingDate,
      ),
    ]);

    if (seedShortfall) {
      await controller.addCommitment(
        CommitmentModel(
          id: 'comm-shortfall',
          title: 'Annual Rent',
          amountCents: checkingCents + 500000,
          dueDate: today,
          direction: CommitmentDirection.outflow,
          recurringRule: 'none',
          linkedAccountId: 'acc-cbe',
        ),
      );
    }
  });

  return (db: db, controller: controller);
}

AccountModel _etbBank(String id) => AccountModel(
      id: id,
      name: 'ETB Bank',
      type: AccountType.asset,
      subType: AccountSubType.bank,
      currencyCode: 'ETB',
      openingBalanceCents: 5000000,
      openingBalanceDate: '2026-11-01',
    );

AccountModel _usdBank(String id) => AccountModel(
      id: id,
      name: 'USD Bank',
      type: AccountType.asset,
      subType: AccountSubType.bank,
      currencyCode: 'USD',
      openingBalanceCents: 100000,
      openingBalanceDate: '2026-11-01',
    );

void main() {
  configureSqliteForHostTests();

  group('Stage 2B — Upcoming & Due Soon Domain Rules', () {
    final today = CalendarDate(year: 2026, month: 12, day: 15);
    final horizon = CalendarDate(year: 2026, month: 12, day: 31);

    test(
      'filters settled, legacy, voided-debt, inflow, non-ETB, unlinked, '
      'and out-of-horizon items; uses remainingCents for partial',
      () {
        final originOk = JournalEntryModel(
          id: 'je-debt-ok',
          entryType: EntryType.debtIssuance,
          description: 'Active ETB debt',
          occurrenceDate: '2026-12-01',
        );
        final originVoid = JournalEntryModel(
          id: 'je-debt-void',
          entryType: EntryType.debtIssuance,
          description: 'Voided debt',
          occurrenceDate: '2026-12-01',
          isVoided: true,
        );
        final activeDebt = DebtModel(
          id: 'debt-ok',
          debtType: DebtType.payable,
          principalCents: 200000,
          outstandingCents: 200000,
          status: DebtStatus.active,
          originEntryId: 'je-debt-ok',
        );
        final voidDebt = DebtModel(
          id: 'debt-void',
          debtType: DebtType.payable,
          principalCents: 300000,
          outstandingCents: 300000,
          status: DebtStatus.voided,
          originEntryId: 'je-debt-void',
        );

        final state = FinanceModuleState(
          accounts: <AccountModel>[_etbBank('acc-etb'), _usdBank('acc-usd')],
          journalEntries: <JournalEntryModel>[originOk, originVoid],
          postings: <PostingModel>[
            PostingModel(
              id: 'p1',
              entryId: 'je-debt-ok',
              accountId: 'acc-etb',
              amountCents: 200000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-12-01',
            ),
            PostingModel(
              id: 'p2',
              entryId: 'je-debt-ok',
              accountId: SystemControlAccounts.payable,
              amountCents: 200000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-12-01',
            ),
          ],
          debts: <DebtModel>[activeDebt, voidDebt],
          commitments: <CommitmentModel>[
            // Overdue ETB unpaid.
            CommitmentModel(
              id: 'c-overdue',
              title: 'Overdue Water',
              amountCents: 45000,
              dueDate: today.addDays(-3),
              linkedAccountId: 'acc-etb',
            ),
            // Partial ETB commitment -> must use remainingCents (70000).
            CommitmentModel(
              id: 'c-partial',
              title: 'Electric Partial',
              amountCents: 100000,
              verifiedSettledCents: 30000,
              dueDate: today.addDays(2),
              linkedAccountId: 'acc-etb',
            ),
            // Active ETB debt-linked commitment -> included.
            CommitmentModel(
              id: 'c-debt-ok',
              title: 'Active Debt Installment',
              amountCents: 50000,
              dueDate: today.addDays(4),
              linkedDebtId: 'debt-ok',
            ),
            // Excluded: paid, fully settled without isPaid flag, legacy.
            CommitmentModel(
              id: 'c-paid',
              title: 'Paid Internet',
              amountCents: 60000,
              dueDate: today,
              isPaid: true,
              linkedAccountId: 'acc-etb',
            ),
            CommitmentModel(
              id: 'c-settled-zero',
              title: 'Settled Full',
              amountCents: 60000,
              verifiedSettledCents: 60000,
              dueDate: today,
              linkedAccountId: 'acc-etb',
            ),
            CommitmentModel(
              id: 'c-legacy',
              title: 'Legacy Unverified',
              amountCents: 60000,
              dueDate: today,
              legacyPaidUnverified: true,
              linkedAccountId: 'acc-etb',
            ),
            // Excluded: voided debt, inflow, USD, unlinked, beyond horizon.
            CommitmentModel(
              id: 'c-debt-void',
              title: 'Voided Debt Bill',
              amountCents: 80000,
              dueDate: today,
              linkedDebtId: 'debt-void',
            ),
            CommitmentModel(
              id: 'c-inflow',
              title: 'Expected Salary',
              amountCents: 900000,
              dueDate: today,
              direction: CommitmentDirection.inflow,
              linkedAccountId: 'acc-etb',
            ),
            CommitmentModel(
              id: 'c-usd',
              title: 'USD Subscription',
              amountCents: 2000,
              dueDate: today,
              linkedAccountId: 'acc-usd',
            ),
            CommitmentModel(
              id: 'c-unlinked',
              title: 'Unlinked Bill',
              amountCents: 10000,
              dueDate: today,
            ),
            CommitmentModel(
              id: 'c-future',
              title: 'Next Month Rent',
              amountCents: 1200000,
              dueDate: horizon.addDays(1),
              linkedAccountId: 'acc-etb',
            ),
          ],
        );

        final summary = buildOverviewUpcomingObligations(
          state: state,
          today: today,
          horizonEnd: horizon,
        );
        expect(summary.totalCount, 3);
        expect(
          summary.items.map((e) => e.id).toList(),
          <String>['c-overdue', 'c-partial', 'c-debt-ok'],
        );
        expect(summary.items[0].isOverdue, isTrue);
        expect(summary.items[1].isPartial, isTrue);
        expect(summary.items[1].amountCents, 70000);
        expect(summary.items[2].isOverdue, isFalse);
      },
    );

    test(
      'deduplicates materialized commitments and auto-posted recurring '
      'entries, excludes income/transfer/USD/unlinked rules, and caps at 3',
      () {
        final occ1 = CalendarDate(year: 2026, month: 12, day: 16);
        final occ2 = CalendarDate(year: 2026, month: 12, day: 23);
        final occ3 = CalendarDate(year: 2026, month: 12, day: 30);

        final state = FinanceModuleState(
          accounts: <AccountModel>[_etbBank('acc-etb'), _usdBank('acc-usd')],
          journalEntries: <JournalEntryModel>[
            // Auto-posted recurring expense entry for occ1 -> skip occ1.
            JournalEntryModel(
              id: 'je-rec-1',
              entryType: EntryType.standard,
              description: 'Gym Auto',
              occurrenceDate: occ1.toIsoString(),
              legacySourceTxId: 'rec:rule-exp:${occ1.toIsoString()}',
            ),
            // Voided auto-posted entry for occ2 -> still skipped to match
            // processDueRecurringRules.
            JournalEntryModel(
              id: 'je-rec-2',
              entryType: EntryType.standard,
              description: 'Gym Auto Voided',
              occurrenceDate: occ2.toIsoString(),
              legacySourceTxId: 'rec:rule-exp:${occ2.toIsoString()}',
              isVoided: true,
            ),
          ],
          commitments: <CommitmentModel>[
            // Already materialized (and PAID) commitment for rule-bill on occ1.
            CommitmentModel(
              id: 'com-rec-rule-bill-${occ1.toIsoString()}',
              title: 'Phone Bill',
              amountCents: 30000,
              dueDate: occ1,
              isPaid: true,
              linkedAccountId: 'acc-etb',
              recurringRuleId: 'rule-bill',
            ),
            // Materialized unpaid commitment using ruleId + dueDate match.
            CommitmentModel(
              id: 'custom-id-occ2',
              title: 'Phone Bill',
              amountCents: 30000,
              dueDate: occ2,
              linkedAccountId: 'acc-etb',
              recurringRuleId: 'rule-bill',
            ),
          ],
          recurringRules: <RecurringRuleModel>[
            // Weekly ETB commitment rule -> occ1 (paid), occ2 (materialized),
            // occ3 (projected).
            RecurringRuleModel(
              id: 'rule-bill',
              title: 'Phone Bill',
              ruleType: RecurringRuleType.commitment,
              amountCents: 30000,
              frequency: RecurrenceFrequency.weekly,
              startDate: occ1,
              nextOccurrenceDate: occ1,
              accountId: 'acc-etb',
            ),
            // Weekly ETB expense rule -> occ1 & occ2 posted, occ3 projected.
            RecurringRuleModel(
              id: 'rule-exp',
              title: 'Gym Auto',
              ruleType: RecurringRuleType.expense,
              amountCents: 80000,
              frequency: RecurrenceFrequency.weekly,
              startDate: occ1,
              nextOccurrenceDate: occ1,
              accountId: 'acc-etb',
              autoPost: true,
            ),
            // Extra valid upcoming rules to verify cap of 3.
            RecurringRuleModel(
              id: 'rule-extra',
              title: 'Cleaning',
              ruleType: RecurringRuleType.commitment,
              amountCents: 50000,
              frequency: RecurrenceFrequency.monthly,
              startDate: today.addDays(1),
              nextOccurrenceDate: today.addDays(1),
              accountId: 'acc-etb',
            ),
            // Excluded: income, transfer, USD, unlinked, inactive.
            RecurringRuleModel(
              id: 'rule-income',
              title: 'Salary',
              ruleType: RecurringRuleType.income,
              amountCents: 900000,
              frequency: RecurrenceFrequency.monthly,
              startDate: today,
              nextOccurrenceDate: today,
              accountId: 'acc-etb',
            ),
            RecurringRuleModel(
              id: 'rule-transfer',
              title: 'Vault Move',
              ruleType: RecurringRuleType.transfer,
              amountCents: 100000,
              frequency: RecurrenceFrequency.monthly,
              startDate: today,
              nextOccurrenceDate: today,
              accountId: 'acc-etb',
              destinationAccountId: 'acc-etb',
            ),
            RecurringRuleModel(
              id: 'rule-usd',
              title: 'USD Cloud',
              ruleType: RecurringRuleType.expense,
              amountCents: 1500,
              frequency: RecurrenceFrequency.monthly,
              startDate: today,
              nextOccurrenceDate: today,
              accountId: 'acc-usd',
            ),
            RecurringRuleModel(
              id: 'rule-unlinked',
              title: 'Unlinked Rule',
              ruleType: RecurringRuleType.commitment,
              amountCents: 20000,
              frequency: RecurrenceFrequency.monthly,
              startDate: today,
              nextOccurrenceDate: today,
            ),
            RecurringRuleModel(
              id: 'rule-inactive',
              title: 'Paused Rule',
              ruleType: RecurringRuleType.commitment,
              amountCents: 20000,
              frequency: RecurrenceFrequency.monthly,
              startDate: today,
              nextOccurrenceDate: today,
              accountId: 'acc-etb',
              isActive: false,
            ),
          ],
        );

        final summary = buildOverviewUpcomingObligations(
          state: state,
          today: today,
          horizonEnd: horizon,
        );
        // Total qualifying: Cleaning (16th), Phone Bill (23rd),
        // Gym Auto (30th), Phone Bill (30th) -> 4 items, capped to 3.
        expect(summary.totalCount, 4);
        expect(summary.items.length, 3);
        expect(
          summary.items.map((e) => e.id).toList(),
          <String>[
            'com-rec-rule-extra-${today.addDays(1).toIsoString()}',
            'custom-id-occ2',
            'com-rec-rule-exp-${occ3.toIsoString()}',
          ],
        );
        expect(summary.items[1].isMaterialized, isTrue);
        expect(summary.items[2].isMaterialized, isFalse);
        expect(summary.items[2].isRecurring, isTrue);
      },
    );
  });

  group('Stage 2B — Attention Queue & Upcoming Widgets', () {
    testWidgets(
      'shows masked SMS chip beneath higher-priority alert, opens SMS drafts, '
      'dismisses ephemerally without modifying drafts, and reappears on '
      'alert/count change',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester, seedShortfall: true);
        var openedSms = 0;

        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const <String>[
              'Your account 1****5678 was debited with ETB 120.00 for Coffee. '
                  'Available Balance: ETB 24,880.00. '
                  'https://cs.bankofabyssinia.com/slip/?trx=FT26330S2B01',
            ],
            receivedAtUtc: DateTime.utc(2026, 12, 15, 9, 0, 0),
          );
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenSmsDrafts: () => openedSms += 1,
              onOpenPlan: () {},
            ),
          ),
        );
        await _settle(tester);

        // Top alert remains shortfall; masked SMS chip appears directly below.
        expect(find.text('Upcoming Obligations Exceed Cash'), findsOneWidget);
        expect(
          find.byKey(FinanceOverviewTab.pendingSmsChipKey),
          findsOneWidget,
        );
        expect(find.text('1 SMS draft pending · Review'), findsOneWidget);
        expect(
          tester
              .getSize(find.byKey(FinanceOverviewTab.pendingSmsChipKey))
              .height,
          greaterThanOrEqualTo(48.0),
        );
        expect(
          tester
              .getSize(find.byKey(FinanceOverviewTab.pendingSmsChipDismissKey))
              .height,
          greaterThanOrEqualTo(48.0),
        );

        // Tapping chip invokes existing SMS review callback.
        await tester.tap(find.byKey(FinanceOverviewTab.pendingSmsChipKey));
        await _settle(tester);
        expect(openedSms, 1);

        // Dismissing chip hides it locally without altering draft records.
        final beforeCount = fixture.controller.state.pendingSmsDraftCount;
        await tester
            .tap(find.byKey(FinanceOverviewTab.pendingSmsChipDismissKey));
        await _settle(tester);
        expect(find.byKey(FinanceOverviewTab.pendingSmsChipKey), findsNothing);
        expect(fixture.controller.state.pendingSmsDraftCount, beforeCount);
        expect(
          fixture.controller.state.pendingSmsDrafts.every(
            (d) => d.status == SmsDraftStatus.needsReview,
          ),
          isTrue,
        );

        // Importing a second SMS draft changes the count -> chip reappears.
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const <String>[
              'Your account 1****5678 was debited with ETB 80.00 for Tea. '
                  'Available Balance: ETB 24,800.00. '
                  'https://cs.bankofabyssinia.com/slip/?trx=FT26330S2B02',
            ],
            receivedAtUtc: DateTime.utc(2026, 12, 15, 10, 0, 0),
          );
        });
        await _settle(tester);
        expect(
          find.byKey(FinanceOverviewTab.pendingSmsChipKey),
          findsOneWidget,
        );
        expect(find.text('2 SMS drafts pending · Review'), findsOneWidget);

        // Opening Attention & Notices sheet uses live builder context cleanly
        // and routes alert actions after dismissing the sheet.
        await tester.tap(find.byKey(FinanceOverviewTab.moreAlertsButtonKey));
        await _settle(tester);
        expect(find.text('Attention & Notices'), findsOneWidget);
        expect(find.text('Upcoming Obligations Exceed Cash'), findsWidgets);
        expect(find.text('2 SMS draft(s) ready to review'), findsOneWidget);
        final openSmsInSheet = find.text('Open SMS Inbox');
        await tester.ensureVisible(openSmsInSheet);
        await _settle(tester);
        await tester.tap(openSmsInSheet);
        await _settle(tester);
        expect(openedSms, 2);
      },
    );

    testWidgets(
      'does not show duplicate SMS chip when SMS alert is top priority '
      'or when pendingSmsDraftCount is zero',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);

        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: fixture.controller)),
        );
        await _settle(tester);
        expect(find.byKey(FinanceOverviewTab.pendingSmsChipKey), findsNothing);

        // Seed SMS with matching recorded balance -> zero discrepancies, so
        // sms_drafts itself is the highest-priority alert banner.
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const <String>[
              'Your account 1****5678 was debited with ETB 100.00 for Book. '
                  'Available Balance: ETB 25,000.00. '
                  'https://cs.bankofabyssinia.com/slip/?trx=FT26330S2BNODUP',
            ],
            receivedAtUtc: DateTime.utc(2026, 12, 15, 8, 0, 0),
          );
        });
        await _settle(tester);

        expect(
          fixture.controller.overviewCache
              .reconciliation(fixture.controller.state)
              .discrepancies,
          isEmpty,
        );
        expect(find.text('1 SMS draft(s) ready to review'), findsOneWidget);
        expect(find.byKey(FinanceOverviewTab.pendingSmsChipKey), findsNothing);
      },
    );

    testWidgets(
      'collapses Upcoming & Due Soon when empty, renders sorted max 3 items '
      'without duplicating materialized recurring rules, routes See Plan, '
      'and preserves Hero & Stat Strip in 320dp + 2.0x scale',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        var openedBills = 0;
        var openedPlan = 0;

        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenBillsCommitments: () => openedBills += 1,
              onOpenPlan: () => openedPlan += 1,
              onOpenReports: () {},
              onOpenSavingsGoals: () {},
            ),
          ),
        );
        await _settle(tester);

        // Empty state collapses completely.
        expect(find.byKey(FinanceOverviewTab.upcomingSectionKey), findsNothing);
        expect(find.text('Upcoming & Due Soon'), findsNothing);

        // Stage 2A Hero & Stat Strip remain intact.
        expect(find.byKey(FinanceOverviewTab.heroCardKey), findsOneWidget);
        expect(find.byKey(FinanceOverviewTab.statStripKey), findsOneWidget);

        final today = CalendarDate.today();
        final overdueDate = today.addDays(-2);
        final currentHorizon =
            fixture.controller.state.effectivePlanningPeriodEnd;
        // On the last day of the Gregorian month effectivePlanningPeriodEnd
        // equals today, which would tie Later Rent Reserve with due-today items
        // and displace Electricity via the amount tie-breaker.
        final laterDueDate =
            currentHorizon > today ? currentHorizon : today.addDays(1);
        await tester.runAsync(() async {
          if (laterDueDate > currentHorizon) {
            await fixture.controller.setPlanningPeriodEnd(laterDueDate);
          }
          await fixture.controller.addCommitment(
            CommitmentModel(
              id: 'c-overdue',
              title: 'Overdue Water Bill',
              amountCents: 45000,
              dueDate: overdueDate,
              linkedAccountId: 'acc-cbe',
            ),
          );
          await fixture.controller.addCommitment(
            CommitmentModel(
              id: 'c-partial',
              title: 'Electricity',
              amountCents: 100000,
              dueDate: today,
              linkedAccountId: 'acc-cbe',
            ),
          );
          await fixture.controller.recordCommitmentSettlement(
            commitmentId: 'c-partial',
            accountId: 'acc-cbe',
            amountCents: 25000,
            settledDate: today,
          );
          await fixture.controller.upsertRecurringRule(
            RecurringRuleModel(
              id: 'r-internet',
              title: 'Fiber Internet',
              ruleType: RecurringRuleType.commitment,
              amountCents: 150000,
              frequency: RecurrenceFrequency.monthly,
              startDate: today,
              nextOccurrenceDate: today,
              accountId: 'acc-cbe',
            ),
          );
          await fixture.controller.addCommitment(
            CommitmentModel(
              id: 'c-later',
              title: 'Later Rent Reserve',
              amountCents: 500000,
              dueDate: laterDueDate,
              linkedAccountId: 'acc-cbe',
            ),
          );
        });
        await _settle(tester);

        expect(
          find.byKey(FinanceOverviewTab.upcomingSectionKey),
          findsOneWidget,
        );
        expect(find.text('Showing 3 of 4'), findsOneWidget);
        expect(find.text('Overdue Water Bill'), findsOneWidget);
        expect(find.text('Electricity'), findsOneWidget);
        expect(
          find.text(FinanceUiFormatters.formatEtbCents(75000)),
          findsOneWidget,
        );
        expect(find.text('Fiber Internet'), findsOneWidget);
        expect(find.text('Later Rent Reserve'), findsNothing);

        // Overdue appears above due-today item.
        expect(
          tester.getTopLeft(find.text('Overdue Water Bill')).dy,
          lessThan(tester.getTopLeft(find.text('Electricity')).dy),
        );

        // Materialize recurring rule -> must NOT duplicate Fiber Internet.
        await tester.runAsync(
          () => fixture.controller.processDueRecurringRules(asOfDate: today),
        );
        await _settle(tester);
        expect(find.text('Fiber Internet'), findsOneWidget);
        expect(find.text('Showing 3 of 4'), findsOneWidget);

        // Rows are interactive with 48dp target and button semantics, routing
        // through the same billsCommitments callback as See Plan.
        final overdueFinder =
            find.byKey(FinanceOverviewTab.upcomingItemKey('c-overdue'));
        expect(
          tester.getSize(overdueFinder).height,
          greaterThanOrEqualTo(48.0),
        );
        final overdueSemantics =
            tester.getSemantics(overdueFinder).getSemanticsData();
        expect(overdueSemantics.hasFlag(SemanticsFlag.isButton), isTrue);
        expect(overdueSemantics.hasAction(SemanticsAction.tap), isTrue);

        await tester.tap(find.text('Overdue Water Bill'));
        await _settle(tester);
        expect(openedBills, 1);
        expect(openedPlan, 0);

        await tester.ensureVisible(
          find.byKey(FinanceOverviewTab.seePlanButtonKey),
        );
        await _settle(tester);
        await tester.tap(find.byKey(FinanceOverviewTab.seePlanButtonKey));
        await _settle(tester);
        expect(openedBills, 2);
        expect(openedPlan, 0);

        // Fallback to onOpenPlan when onOpenBillsCommitments is omitted.
        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenPlan: () => openedPlan += 1,
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(find.text('Overdue Water Bill'));
        await _settle(tester);
        expect(openedPlan, 1);
        await tester.tap(find.byKey(FinanceOverviewTab.seePlanButtonKey));
        await _settle(tester);
        expect(openedPlan, 2);

        // 320dp + 2.0x text scale sanity in Light & Dark modes.
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));
        await tester.binding.setSurfaceSize(const Size(320, 780));
        for (final mode in const <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapHost(
              FinanceOverviewTab(
                key: ValueKey<ThemeMode>(mode),
                controller: fixture.controller,
                onOpenPlan: () {},
                onOpenSmsDrafts: () {},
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

    testWidgets(
      'Stage 3.5A — more alerts link stays inline at normal width and stacks '
      'cleanly at 320dp + 2.0x text scale with full semantics',
      (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        try {
          final fixture = await _createFixture(tester, seedShortfall: true);
          await tester.runAsync(() async {
            await fixture.controller.importSmsMessages(
              rawMessages: const <String>[
                'Your account 1****5678 was debited with ETB 120.00 for '
                    'Coffee. Available Balance: ETB 24,880.00. '
                    'https://cs.bankofabyssinia.com/slip/?trx=FT26330S35A01',
              ],
              receivedAtUtc: DateTime.utc(2026, 12, 15, 9, 0, 0),
            );
          });

          addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

          // Normal phone width (390dp, 1.0x): alert count & View all inline.
          await tester.binding.setSurfaceSize(const Size(390, 844));
          await tester.pumpWidget(
            _wrapHost(
              FinanceOverviewTab(
                key: const ValueKey<String>('stage35a_normal'),
                controller: fixture.controller,
                onOpenSmsDrafts: () {},
                onOpenPlan: () {},
              ),
            ),
          );
          await _settle(tester);

          final moreBtn = find.byKey(FinanceOverviewTab.moreAlertsButtonKey);
          expect(moreBtn, findsOneWidget);
          expect(tester.getSize(moreBtn).height, greaterThanOrEqualTo(48.0));

          final normalCount = find.descendant(
            of: moreBtn,
            matching: find.textContaining('need attention'),
          );
          final normalViewAll = find.descendant(
            of: moreBtn,
            matching: find.text('View all'),
          );
          expect(normalCount, findsOneWidget);
          expect(normalViewAll, findsOneWidget);
          expect(
            tester.getCenter(normalCount).dy,
            closeTo(tester.getCenter(normalViewAll).dy, 2.0),
          );
          expect(
            tester.getTopLeft(normalViewAll).dx,
            greaterThan(tester.getTopLeft(normalCount).dx),
          );
          final normalSemantics =
              tester.getSemantics(moreBtn).getSemanticsData();
          expect(normalSemantics.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(normalSemantics.hasAction(SemanticsAction.tap), isTrue);
          expect(normalSemantics.label, contains('View all notices'));
          expect(tester.takeException(), isNull);

          // Narrow width (320dp, 2.0x): stacks View all below alert count.
          await tester.binding.setSurfaceSize(const Size(320, 780));
          await tester.pumpWidget(
            _wrapHost(
              FinanceOverviewTab(
                key: const ValueKey<String>('stage35a_narrow'),
                controller: fixture.controller,
                onOpenSmsDrafts: () {},
                onOpenPlan: () {},
              ),
              textScale: 2.0,
            ),
          );
          await _settle(tester);

          await tester.scrollUntilVisible(
            moreBtn,
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await _settle(tester);
          expect(moreBtn, findsOneWidget);
          expect(tester.getSize(moreBtn).height, greaterThanOrEqualTo(48.0));

          final narrowCount = find.descendant(
            of: moreBtn,
            matching: find.textContaining('need attention'),
          );
          final narrowViewAll = find.descendant(
            of: moreBtn,
            matching: find.text('View all'),
          );
          expect(narrowCount, findsOneWidget);
          expect(narrowViewAll, findsOneWidget);
          expect(
            tester.getBottomLeft(narrowCount).dy,
            lessThanOrEqualTo(tester.getTopLeft(narrowViewAll).dy + 1.0),
          );
          final narrowSemantics =
              tester.getSemantics(moreBtn).getSemanticsData();
          expect(narrowSemantics.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(narrowSemantics.hasAction(SemanticsAction.tap), isTrue);
          expect(narrowSemantics.label, contains('View all notices'));
          expect(tester.takeException(), isNull);

          // Tap opens Attention & Notices sheet cleanly.
          await tester.tap(moreBtn);
          await _settle(tester);
          expect(find.text('Attention & Notices'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          handle.dispose();
        }
      },
    );
  });
}
