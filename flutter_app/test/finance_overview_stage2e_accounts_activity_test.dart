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
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_models.dart';
import 'package:personal_management_app/domain/finance/finance_sms_models.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_transaction_detail_sheet.dart';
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
  List<AccountModel>? initialAccounts,
  bool runSetup = true,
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
    if (runSetup) {
      final openingDate = today.subtractDays(120).toIsoString();
      await controller.completeSetup(
        initialAccounts ??
            <AccountModel>[
              AccountModel(
                id: 'acc-cbe',
                name: 'CBE Checking',
                type: AccountType.asset,
                subType: AccountSubType.bank,
                openingBalanceCents: 250000,
                openingBalanceDate: openingDate,
              ),
              AccountModel(
                id: 'acc-zero',
                name: 'Cash Wallet',
                type: AccountType.asset,
                subType: AccountSubType.cash,
                openingBalanceCents: 0,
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
            ],
      );
      incomeCategoryId =
          controller.state.categories.firstWhere((c) => c.type == 'income').id;
      expenseCategoryId = controller.state.categories
          .firstWhere((c) => c.type == 'expense' && c.parentId == null)
          .id;
    } else {
      await controller.loadAll();
    }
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

void main() {
  configureSqliteForHostTests();

  group('Stage 2E — Accounts Snapshot & Recent Activity Unit Rules', () {
    test(
      'filters eligible ETB accounts, excludes system/archived accounts, '
      'deduplicates IDs, preserves negative/zero balances, and isolates USD',
      () {
        final etbPositive = AccountModel(
          id: 'acc-etb-pos',
          name: 'CBE',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 0,
          openingBalanceDate: '2026-12-01',
        );
        final etbNegative = AccountModel(
          id: 'acc-etb-neg',
          name: 'Overdrawn Cash',
          type: AccountType.asset,
          subType: AccountSubType.cash,
          currencyCode: 'ETB',
          openingBalanceCents: 0,
          openingBalanceDate: '2026-12-01',
        );
        final etbZero = AccountModel(
          id: 'acc-etb-zero',
          name: 'Empty Vault',
          type: AccountType.asset,
          subType: AccountSubType.savingsVault,
          currencyCode: 'ETB',
          openingBalanceCents: 0,
          openingBalanceDate: '2026-12-01',
        );
        final archived = AccountModel(
          id: 'acc-archived',
          name: 'Old Bank',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          isArchived: true,
        );
        final usd = AccountModel(
          id: 'acc-usd',
          name: 'USD Account',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'USD',
        );
        final expenseCtrl = AccountModel(
          id: SystemControlAccounts.expense,
          name: 'Expense Control',
          type: AccountType.expense,
          subType: AccountSubType.nominalExpense,
          isSystem: true,
        );

        final entries = <JournalEntryModel>[
          JournalEntryModel(
            id: 'je-pos',
            entryType: EntryType.standard,
            description: 'Deposit',
            occurrenceDate: '2026-12-10',
          ),
          JournalEntryModel(
            id: 'je-neg',
            entryType: EntryType.standard,
            description: 'Overdraft spend',
            occurrenceDate: '2026-12-11',
          ),
          JournalEntryModel(
            id: 'je-void',
            entryType: EntryType.standard,
            description: 'Voided spend',
            occurrenceDate: '2026-12-12',
            isVoided: true,
          ),
          JournalEntryModel(
            id: 'je-usd',
            entryType: EntryType.standard,
            description: 'USD deposit',
            occurrenceDate: '2026-12-12',
          ),
        ];

        final postings = <PostingModel>[
          PostingModel(
            id: 'p-1',
            entryId: 'je-pos',
            accountId: 'acc-etb-pos',
            amountCents: 500000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-10',
          ),
          PostingModel(
            id: 'p-2',
            entryId: 'je-pos',
            accountId: SystemControlAccounts.income,
            amountCents: 500000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-10',
          ),
          PostingModel(
            id: 'p-3',
            entryId: 'je-neg',
            accountId: SystemControlAccounts.expense,
            amountCents: 25000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-11',
          ),
          PostingModel(
            id: 'p-4',
            entryId: 'je-neg',
            accountId: 'acc-etb-neg',
            amountCents: 25000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-11',
          ),
          PostingModel(
            id: 'p-void-dr',
            entryId: 'je-void',
            accountId: SystemControlAccounts.expense,
            amountCents: 99900,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-12',
          ),
          PostingModel(
            id: 'p-void-cr',
            entryId: 'je-void',
            accountId: 'acc-etb-pos',
            amountCents: 99900,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-12',
          ),
          PostingModel(
            id: 'p-usd-dr',
            entryId: 'je-usd',
            accountId: 'acc-usd',
            amountCents: 15000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-12',
          ),
          PostingModel(
            id: 'p-usd-cr',
            entryId: 'je-usd',
            accountId: SystemControlAccounts.income,
            amountCents: 15000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-12',
          ),
        ];

        final state = FinanceModuleState(
          accounts: <AccountModel>[
            etbPositive,
            etbPositive, // duplicate ID
            etbNegative,
            etbZero,
            archived,
            usd,
            usd, // duplicate ID
            expenseCtrl,
          ],
          journalEntries: entries,
          postings: postings,
        );

        final snapshot = buildOverviewAccountsSnapshot(state);
        expect(
          snapshot.etbAccounts.map((i) => i.account.id).toList(),
          <String>['acc-etb-pos', 'acc-etb-neg', 'acc-etb-zero'],
        );
        expect(snapshot.etbAccounts[0].balanceCents, 500000);
        expect(snapshot.etbAccounts[1].balanceCents, -25000);
        expect(snapshot.etbAccounts[2].balanceCents, 0);

        expect(snapshot.foreignCurrencyAccounts.length, 1);
        expect(snapshot.foreignCurrencyAccounts.first.currencyCode, 'USD');
        expect(snapshot.foreignCurrencyAccounts.first.isEtb, isFalse);
        expect(snapshot.foreignCurrencyAccounts.first.balanceCents, 15000);
      },
    );

    test(
      'caches accountsSnapshot independently from period/budget/sms changes '
      'and deduplicates up to 5 latest confirmed transactions',
      () {
        final bank = AccountModel(
          id: 'acc-etb',
          name: 'ETB Bank',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
        );
        final expCtrl = AccountModel(
          id: SystemControlAccounts.expense,
          name: 'Expense Control',
          type: AccountType.expense,
          subType: AccountSubType.nominalExpense,
          isSystem: true,
        );

        final entries = <JournalEntryModel>[
          for (var i = 1; i <= 7; i++)
            JournalEntryModel(
              id: 'je-$i',
              entryType: EntryType.standard,
              description: 'Tx $i',
              occurrenceDate: '2026-12-${i.toString().padLeft(2, '0')}',
              createdAt: DateTime.utc(2026, 12, i, 10, 0),
            ),
          JournalEntryModel(
            id: 'je-void',
            entryType: EntryType.standard,
            description: 'Voided Tx',
            occurrenceDate: '2026-12-20',
            isVoided: true,
          ),
        ];
        final postings = <PostingModel>[
          for (var i = 1; i <= 7; i++) ...[
            PostingModel(
              id: 'p-dr-$i',
              entryId: 'je-$i',
              accountId: SystemControlAccounts.expense,
              amountCents: 1000 * i,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-12-${i.toString().padLeft(2, '0')}',
            ),
            PostingModel(
              id: 'p-cr-$i',
              entryId: 'je-$i',
              accountId: 'acc-etb',
              amountCents: 1000 * i,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-12-${i.toString().padLeft(2, '0')}',
            ),
          ],
        ];

        final baseState = FinanceModuleState(
          accounts: <AccountModel>[bank, expCtrl],
          journalEntries: entries,
          postings: postings,
        );
        final cache = FinanceOverviewCache();
        final today = CalendarDate(year: 2026, month: 12, day: 27);

        final firstOverview = cache.overviewSnapshot(baseState, today: today);
        expect(firstOverview.recentActivity.length, 5);
        expect(
          firstOverview.recentActivity.map((vm) => vm.entryId).toList(),
          <String>['je-7', 'je-6', 'je-5', 'je-4', 'je-3'],
        );

        cache.accountsSnapshot(baseState);
        final accCountBefore = cache.accountsSnapshotComputeCount;
        final reconBefore = cache.reconciliationComputeCount;
        final trend7Before = cache.sevenDayTrendComputeCount;
        final periodBefore = cache.periodSnapshotComputeCount;

        // Unrelated updates do not invalidate accountsSnapshot.
        final unrelated = baseState.copyWith(
          overviewPeriodMode: ReportPeriodMode.thisYear,
          budgets: const <BudgetModel>[],
          commitments: const <CommitmentModel>[],
          smsDrafts: const <FinanceSmsDraftModel>[],
        );
        cache.accountsSnapshot(unrelated);
        expect(cache.accountsSnapshotComputeCount, accCountBefore);

        // Replacing postings invalidates accountsSnapshot without touching unrelated caches.
        final changedPostings = baseState.copyWith(
          postings: List<PostingModel>.from(baseState.postings),
        );
        cache.accountsSnapshot(changedPostings);
        expect(cache.accountsSnapshotComputeCount, accCountBefore + 1);
        expect(cache.reconciliationComputeCount, reconBefore);
        expect(cache.sevenDayTrendComputeCount, trend7Before);
        expect(cache.periodSnapshotComputeCount, periodBefore);
      },
    );
  });

  group('Stage 2E — Accounts Snapshot & Recent Activity Widget Behavior', () {
    testWidgets(
      'collapses Accounts Snapshot when no eligible accounts exist and keeps '
      'Recent Activity empty even with pending SMS drafts',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester, runSetup: false);
        await tester.runAsync(() async {
          await fixture.repo.importSmsDrafts(
            rawMessages: const <String>[
              'Dear Customer, your Account 1000****5678 has been debited with '
                  'ETB 120.00. Ref FT261227EMPTY.',
            ],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 12, 27, 9, 0),
          );
          await fixture.controller.loadAll();
        });

        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: fixture.controller)),
        );
        await _settle(tester);

        expect(
          find.byKey(FinanceOverviewTab.accountsSnapshotSectionKey),
          findsNothing,
        );
        await tester.scrollUntilVisible(
          find.byKey(FinanceOverviewTab.recentActivitySectionKey),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await _settle(tester);
        expect(find.text('No recent activity yet'), findsOneWidget);
        expect(find.textContaining('FT261227EMPTY'), findsNothing);
      },
    );

    testWidgets(
      'renders Accounts rail & up to 5 Recent Activity rows, preserves IDs in '
      'navigation, stays independent of period switcher, distinguishes refunds '
      '& transfers, and survives 320dp 2.0x text scale',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        String? openedAccountId;
        var openedAccountsCount = 0;
        var openedTransactionsCount = 0;
        String? refundEntryId;

        await tester.runAsync(() async {
          await fixture.controller.recordDirectIncome(
            accountId: 'acc-cbe',
            categoryId: fixture.incomeCategoryId,
            amountCents: 600000,
            date: fixture.today.subtractDays(4),
            description: 'Salary Payment',
          );
          final expense = await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 100000,
            date: fixture.today.subtractDays(3),
            description: 'Shoes Purchase',
          );
          final refund = await fixture.controller.recordExpenseRefund(
            originalEntryId: expense!.id,
            refundAccountId: 'acc-cbe',
            refundCents: 30000,
            date: fixture.today.subtractDays(2),
            note: 'Partial shoe refund',
          );
          refundEntryId = refund?.id;
          await fixture.controller.recordTransfer(
            fromAssetAccountId: 'acc-cbe',
            toAssetAccountId: 'acc-vault',
            amountCents: 50000,
            date: fixture.today.subtractDays(1).toIsoString(),
            description: 'Vault Transfer',
          );
          await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 20000,
            date: fixture.today,
            description: 'Coffee Shop',
          );
          await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 15000,
            date: fixture.today,
            description: 'Bookstore Order',
          );
          await fixture.controller.addCommitment(
            CommitmentModel(
              id: 'comm-stage2e',
              title: 'Water Bill',
              amountCents: 10000,
              dueDate: fixture.today,
              direction: CommitmentDirection.outflow,
              recurringRule: 'none',
              linkedAccountId: 'acc-cbe',
            ),
          );
          await fixture.repo.importSmsDrafts(
            rawMessages: const <String>[
              'Dear Customer, your Account 1000****5678 has been debited with '
                  'ETB 777.00. Ref FT261227STAGE2E.',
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
              onOpenAccount: ({String? accountId}) {
                openedAccountsCount += 1;
                openedAccountId = accountId;
              },
              onOpenAccounts: () => openedAccountsCount += 1,
              onOpenTransactions: () => openedTransactionsCount += 1,
            ),
          ),
        );
        await _settle(tester);

        final cbeBalanceBefore =
            fixture.controller.state.getAccountBalanceCents(
          fixture.controller.state.accounts
              .firstWhere((a) => a.id == 'acc-cbe'),
        );
        final availableBefore = fixture
            .controller.state.availableToSpendBreakdown.availableToSpendCents;

        // Switch Stage 2C period to Year -> Accounts & Recent Activity stay current.
        final switcher = find.byKey(FinanceOverviewTab.periodSwitcherKey);
        await tester.ensureVisible(switcher);
        await _settle(tester);
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Year')),
        );
        await _settle(tester);
        expect(find.text('Cash Flow Trend'), findsOneWidget);
        expect(
          fixture
              .controller.state.availableToSpendBreakdown.availableToSpendCents,
          availableBefore,
        );

        // Accounts Snapshot rail appears with authoritative balances & preserves accountId.
        final accountsSection =
            find.byKey(FinanceOverviewTab.accountsSnapshotSectionKey);
        await tester.scrollUntilVisible(
          accountsSection,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await _settle(tester);
        expect(accountsSection, findsOneWidget);
        expect(find.text('CBE Checking'), findsOneWidget);
        final cbeTile =
            find.byKey(FinanceOverviewTab.accountSnapshotTileKey('acc-cbe'));
        final zeroTile =
            find.byKey(FinanceOverviewTab.accountSnapshotTileKey('acc-zero'));
        expect(
          find.descendant(of: zeroTile, matching: find.text('0.00 ETB')),
          findsOneWidget,
        );

        await tester.ensureVisible(cbeTile);
        await _settle(tester);
        await tester.tap(cbeTile);
        await _settle(tester);
        expect(openedAccountId, 'acc-cbe');
        expect(openedAccountsCount, 1);

        final accountsSeeAll =
            find.byKey(FinanceOverviewTab.accountsSeeAllButtonKey);
        await tester.ensureVisible(accountsSeeAll);
        await _settle(tester);
        await tester.tap(accountsSeeAll);
        await _settle(tester);
        expect(openedAccountsCount, 2);
        expect(openedAccountId, isNull);

        expect(
          fixture.controller.state.getAccountBalanceCents(
            fixture.controller.state.accounts
                .firstWhere((a) => a.id == 'acc-cbe'),
          ),
          cbeBalanceBefore,
        );

        // Recent Activity shows 5 latest confirmed transactions (6th oldest excluded) & no pending SMS.
        await tester.scrollUntilVisible(
          find.byKey(FinanceOverviewTab.recentActivitySectionKey),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await _settle(tester);
        expect(find.text('Bookstore Order'), findsOneWidget);
        expect(find.text('Coffee Shop'), findsOneWidget);
        expect(find.text('Vault Transfer'), findsOneWidget);
        expect(find.text('Salary Payment'), findsNothing);
        expect(find.textContaining('FT261227STAGE2E'), findsNothing);
        expect(refundEntryId, isNotNull);
        final refundRow =
            find.byKey(FinanceOverviewTab.recentActivityRowKey(refundEntryId!));
        await tester.scrollUntilVisible(
          refundRow,
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await _settle(tester);
        expect(refundRow, findsOneWidget);

        // Tapping a row opens FinanceTransactionDetailSheet.
        final bookstoreRow = find.text('Bookstore Order');
        await tester.ensureVisible(bookstoreRow);
        await _settle(tester);
        await tester.tap(bookstoreRow);
        await _settle(tester);
        expect(find.byType(FinanceTransactionDetailSheet), findsOneWidget);
        Navigator.of(tester.element(find.byType(FinanceTransactionDetailSheet)))
            .pop();
        await _settle(tester);

        // See All opens Transactions.
        final recentSeeAll =
            find.byKey(FinanceOverviewTab.recentActivitySeeAllButtonKey);
        await tester.ensureVisible(recentSeeAll);
        await _settle(tester);
        await tester.tap(recentSeeAll);
        await _settle(tester);
        expect(openedTransactionsCount, 1);

        // Narrow 320dp + 2.0x text scale in Light & Dark modes.
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final mode in const <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapHost(
              FinanceOverviewTab(
                controller: fixture.controller,
                onOpenAccount: ({String? accountId}) {},
                onOpenTransactions: () {},
              ),
              themeMode: mode,
              textScale: 2.0,
            ),
          );
          await _settle(tester);
          await tester.scrollUntilVisible(
            find.byKey(FinanceOverviewTab.accountsSnapshotSectionKey),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await _settle(tester);
          await tester.scrollUntilVisible(
            find.byKey(FinanceOverviewTab.recentActivitySectionKey),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
