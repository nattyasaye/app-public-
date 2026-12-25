import 'dart:async' show unawaited;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/application/finance/finance_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';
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

Future<({AppDatabase db, FinanceController controller, String expenseEntryId})>
    _createTxFixture(
  WidgetTester tester, {
  bool seedEntries = true,
  bool seedPendingSms = false,
  bool seedLegacyNonEtb = false,
  int extraExpenseCount = 0,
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

  var expenseEntryId = '';
  await tester.runAsync(() async {
    await db.ensureInitialized();
    final today = CalendarDate.today();
    final todayIso = today.toIsoString();

    await controller.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Checking',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: 2500000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-telebirr',
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        openingBalanceCents: 800000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);

    if (seedEntries) {
      final exp = await controller.recordDirectExpense(
        accountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 100000,
        feeCents: 1500,
        feeCategoryId: 'cat-fees',
        date: today,
        description: 'Weekly Groceries',
      );
      expenseEntryId = exp!.id;

      await controller.recordDirectIncome(
        accountId: 'acc-cbe',
        categoryId: 'cat-salary',
        amountCents: 2500000,
        date: today,
        description: 'Monthly Salary',
      );

      await controller.recordTransfer(
        fromAssetAccountId: 'acc-cbe',
        toAssetAccountId: 'acc-telebirr',
        amountCents: 50000,
        transferFeeCents: 200,
        feeCategoryId: 'cat-fees',
        date: todayIso,
        description: 'Wallet Top Up',
      );

      final voidTarget = await controller.recordDirectExpense(
        accountId: 'acc-telebirr',
        categoryId: 'cat-food',
        amountCents: 15000,
        date: today,
        description: 'Voided Snack',
      );
      if (voidTarget != null) {
        await controller.voidJournalEntry(voidTarget.id, 'Duplicate charge');
      }
    }

    for (var i = 0; i < extraExpenseCount; i++) {
      await controller.recordDirectExpense(
        accountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 1000 + i * 100,
        date: CalendarDate(year: 2026, month: 10, day: 1 + (i % 20)),
        description: 'Paginated Expense #$i',
      );
    }

    if (seedPendingSms) {
      await controller.importSmsMessages(
        rawMessages: const <String>[
          'Your account 1****5678 was debited with ETB 240.00 for Artisan Coffee. '
              'Available Balance: ETB 24,760.00. '
              'https://cs.bankofabyssinia.com/slip/?trx=FT26330S43SMS',
        ],
        receivedAtUtc: DateTime.utc(2026, 11, 22, 9, 5, 0),
      );
    }

    if (seedLegacyNonEtb) {
      final createdAt = DateTime.utc(2026, 10, 1);
      await db.into(db.accountsTable).insert(
            AccountsTableCompanion.insert(
              id: 'acc-usd-legacy',
              name: 'Legacy USD Account',
              type: 'asset',
              subType: const Value('bank'),
              currencyCode: const Value('USD'),
              openingBalanceCents: const Value(50000),
              openingBalanceDate: const Value('2026-10-01'),
              createdAt: createdAt,
            ),
          );
      await db.into(db.journalEntriesTable).insert(
            JournalEntriesTableCompanion.insert(
              id: 'je-usd-legacy',
              entryType: 'standard',
              description: 'Legacy USD Stay',
              occurrenceDate: '2026-10-02',
              createdAt: createdAt,
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'post-usd-dr',
              entryId: 'je-usd-legacy',
              accountId: SystemControlAccounts.expense,
              amountCents: 12000,
              direction: 'debit',
              accountMovementDate: '2026-10-02',
              categoryId: const Value('cat-food'),
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'post-usd-cr',
              entryId: 'je-usd-legacy',
              accountId: 'acc-usd-legacy',
              amountCents: 12000,
              direction: 'credit',
              accountMovementDate: '2026-10-02',
            ),
          );
      await controller.loadAll();
    }
  });

  return (db: db, controller: controller, expenseEntryId: expenseEntryId);
}

void main() {
  configureSqliteForHostTests();

  group('Stage 4.3 — FinanceTransactionsTab & Detail Sheet Migration', () {
    testWidgets(
      'Renders FinanceTransactionsTab with DaywellGroupedSection date headers, '
      'DaywellListRow, tabular FinanceAmountText, search, segmented & picker '
      'filters, collapsed Pending SMS & Legacy cards, and pagination',
      (WidgetTester tester) async {
        final fixture = await _createTxFixture(
          tester,
          seedEntries: true,
          seedPendingSms: true,
          seedLegacyNonEtb: true,
          extraExpenseCount: 25,
        );

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(
              controller: fixture.controller,
              onOpenSmsDrafts: () {},
              onOpenPeopleBalances: ({partyId, debtId}) {},
            ),
            wrapInFinanceScope: false,
          ),
        );
        await _settle(tester);

        // Standalone FinanceTransactionsTab activates FinanceThemeScope internally.
        final listCtx = tester.element(find.byType(ListView).first);
        expect(DaywellFinanceTheme.isActive(listCtx), isTrue);

        // Uses Stage C2 collapsible search, unified filter chips, grouped sections & rows.
        expect(
          find.byKey(FinanceTransactionsTab.searchToggleButtonKey),
          findsOneWidget,
        );
        expect(find.byType(DaywellSearchField), findsNothing);
        expect(
          find.byKey(FinanceTransactionsTab.filterChipKey('all')),
          findsOneWidget,
        );
        expect(find.byType(DaywellGroupedSection), findsAtLeastNWidgets(1));
        expect(find.byType(DaywellListRow), findsAtLeastNWidgets(3));

        // Tabular figures on transaction amount displays.
        final amountFinder = find.byType(FinanceAmountText).first;
        final amountTextWidget = tester.widget<Text>(
          find.descendant(of: amountFinder, matching: find.byType(Text)),
        );
        expect(
          amountTextWidget.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Minimum >=48dp touch target on transaction row.
        final rowSize = tester.getSize(
          find.ancestor(
            of: find.text('Monthly Salary').first,
            matching: find.byType(InkWell),
          ),
        );
        expect(rowSize.height, greaterThanOrEqualTo(48.0));

        // Dual calendar date header present.
        final dualToday = SharedDateFormatter.formatDual(
          CalendarDate.today(),
          useAmharic: false,
        );
        expect(find.text(dualToday), findsWidgets);

        // Stage C4: compact pending SMS banner replaces inline Needs Review card.
        expect(
          find.byKey(FinanceTransactionsTab.pendingSmsBannerKey),
          findsOneWidget,
        );
        expect(find.text('1 pending SMS draft to review'), findsOneWidget);
        expect(find.text('Review'), findsOneWidget);
        expect(find.text('Needs Review (1)'), findsNothing);
        expect(find.textContaining('Artisan Coffee'), findsNothing);

        // Search expands on icon tap and filters transactions via DaywellSearchField.finance.
        await tester.tap(
          find.byKey(FinanceTransactionsTab.searchToggleButtonKey),
        );
        await _settle(tester);
        expect(find.byType(DaywellSearchField), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byType(DaywellSearchField),
            matching: find.byType(TextField),
          ),
          'Monthly Salary',
        );
        await _settle(tester);
        expect(
          find.descendant(
            of: find.byType(DaywellListRow),
            matching: find.text('Monthly Salary'),
          ),
          findsOneWidget,
        );
        expect(find.text('Weekly Groceries'), findsNothing);
        await tester.tap(find.byTooltip('Clear search'));
        await _settle(tester);
        expect(find.text('Weekly Groceries'), findsOneWidget);

        // Unified filter chips filter Transfer vs All.
        final transferChip = find.byKey(
          FinanceTransactionsTab.filterChipKey('transfer'),
        );
        await tester.ensureVisible(transferChip);
        await _settle(tester);
        await tester.tap(transferChip);
        await _settle(tester);
        expect(find.text('CBE Checking → Telebirr Wallet'), findsOneWidget);
        expect(find.text('Monthly Salary'), findsNothing);

        final allChip = find.byKey(
          FinanceTransactionsTab.filterChipKey('all'),
        );
        await tester.ensureVisible(allChip);
        await _settle(tester);
        await tester.tap(allChip);
        await _settle(tester);

        // Account chip opens account picker directly from the filter strip.
        final accountChip = find.byKey(
          FinanceTransactionsTab.filterChipKey('account'),
        );
        await tester.ensureVisible(accountChip);
        await _settle(tester);
        await tester.tap(accountChip);
        await _settle(tester);
        expect(find.text('Filter by Account'), findsOneWidget);
        await tester.tap(find.text('Telebirr Wallet').last);
        await _settle(tester);
        expect(find.text('Monthly Salary'), findsNothing);

        // More chip opens bottom sheet with secondary types & Show Voided.
        final moreChip = find.byKey(
          FinanceTransactionsTab.moreFiltersButtonKey,
        );
        await tester.ensureVisible(moreChip);
        await _settle(tester);
        await tester.tap(moreChip);
        await _settle(tester);
        expect(find.text('More Filters'), findsOneWidget);
        final showVoidedSwitch = find.byKey(
          FinanceTransactionsTab.showVoidedSwitchKey,
        );
        await tester.ensureVisible(showVoidedSwitch);
        await _settle(tester);
        await tester.tap(showVoidedSwitch);
        await _settle(tester);
        await tester.binding.handlePopRoute();
        await _settle(tester);

        final txScrollable = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        );
        await tester.scrollUntilVisible(
          find.text('Voided Snack'),
          200,
          scrollable: txScrollable,
        );
        expect(find.text('Voided Snack'), findsOneWidget);

        // Reset chip clears all filters cleanly.
        final resetChip = find.byKey(
          FinanceTransactionsTab.filterChipKey('reset'),
        );
        await tester.ensureVisible(resetChip);
        await _settle(tester);
        await tester.tap(resetChip);
        await _settle(tester);
        expect(find.text('Monthly Salary'), findsOneWidget);
        expect(find.text('Voided Snack'), findsNothing);

        // Load More pagination & collapsed Legacy archive card.
        // 3 seeded entries + 2 opening balance entries + 25 extra = 30 total;
        // boundary #25 falls on Oct 3 (2 entries), kept intact -> 26 visible, 4 remaining.
        final loadMoreBtn = find.text('Load More (4 remaining)');
        await tester.scrollUntilVisible(
          loadMoreBtn,
          200,
          scrollable: txScrollable,
        );
        await tester.ensureVisible(loadMoreBtn);
        await _settle(tester);
        await tester.tap(loadMoreBtn);
        await _settle(tester);

        final legacyCard = find.textContaining(
          'Legacy Non-ETB Entries (1) · Read-Only',
        );
        await tester.scrollUntilVisible(
          legacyCard,
          200,
          scrollable: txScrollable,
        );
        await tester.ensureVisible(legacyCard);
        await _settle(tester);
        await tester.tap(legacyCard);
        await _settle(tester);
        expect(find.text('Legacy USD Stay'), findsOneWidget);
      },
    );

    testWidgets(
      'Handles DaywellLoadingIndicator.finance, DaywellErrorState.finance, '
      'and DaywellEmptyState.finance cleanly',
      (WidgetTester tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          await tester.runAsync(
            () => db.close().timeout(const Duration(seconds: 10)),
          );
        });
        await tester.runAsync(() async => db.ensureInitialized());
        final repo = DriftFinanceRepository(db);

        final loadingCtrl = FinanceController(
          repository: repo,
          initialState: const FinanceModuleState(isLoading: true),
        );
        addTearDown(loadingCtrl.dispose);

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: loadingCtrl)),
        );
        await tester.pump();
        expect(find.byType(DaywellLoadingIndicator), findsOneWidget);
        expect(find.text('Loading ledger entries...'), findsOneWidget);

        final errorCtrl = FinanceController(
          repository: repo,
          initialState: const FinanceModuleState(
            errorMessage: 'Ledger unavailable',
          ),
        );
        addTearDown(errorCtrl.dispose);

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: errorCtrl)),
        );
        await _settle(tester);
        expect(find.byType(DaywellErrorState), findsOneWidget);
        expect(find.text('Ledger unavailable'), findsOneWidget);

        final emptyCtrl = FinanceController(repository: repo);
        addTearDown(emptyCtrl.dispose);
        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: emptyCtrl)),
        );
        await _settle(tester);
        expect(find.byType(DaywellEmptyState), findsOneWidget);
        expect(find.text('No ledger entries recorded yet'), findsOneWidget);
      },
    );

    testWidgets(
      'FinanceTransactionDetailSheet uses showDaywellSheet outside '
      'FinanceThemeScope, displays tabular hero, collapsibles, refund flow '
      'with unsaved guard, void flow, and missing-entry fallback',
      (WidgetTester tester) async {
        final fixture = await _createTxFixture(
          tester,
          seedEntries: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (BuildContext ctx) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DaywellButton(
                        label: 'Open Expense',
                        onPressed: () => FinanceTransactionDetailSheet.show(
                          ctx,
                          controller: fixture.controller,
                          initialEntryId: fixture.expenseEntryId,
                        ),
                      ),
                      DaywellButton(
                        label: 'Open Missing',
                        onPressed: () => FinanceTransactionDetailSheet.show(
                          ctx,
                          controller: fixture.controller,
                          initialEntryId: 'missing-entry-id',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await _settle(tester);

        // Missing entry renders graceful DaywellStatusBanner.finance + Close.
        await tester.tap(find.text('Open Missing'));
        await _settle(tester);
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.byKey(DaywellSheetKeys.grabberKey), findsOneWidget);
        expect(
          find.text('This transaction is no longer available.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Close'));
        await _settle(tester);

        // Open expense detail from standalone host (e.g., Today dashboard).
        await tester.tap(find.text('Open Expense'));
        await _settle(tester);
        final sheetCtx = tester.element(
          find.byKey(DaywellSheetKeys.surfaceKey),
        );
        expect(DaywellFinanceTheme.isActive(sheetCtx), isTrue);
        expect(find.text('Money Out'), findsOneWidget);
        expect(find.text('Expense Fee Breakdown'), findsOneWidget);
        expect(find.textContaining('Entry ID:'), findsNothing);

        final detailScrollable = find
            .descendant(
              of: find.byType(BottomSheet).last,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;

        // Expand Accounting details collapsible card -> shows DR/CR rows.
        await tester.scrollUntilVisible(
          find.text('Accounting details'),
          150,
          scrollable: detailScrollable,
        );
        expect(find.text('Accounting details'), findsOneWidget);
        await tester.ensureVisible(find.text('Accounting details'));
        await tester.tap(find.text('Accounting details'));
        await _settle(tester);
        expect(find.textContaining('Entry ID:'), findsOneWidget);
        expect(find.text('DR'), findsWidgets);
        expect(find.text('CR'), findsWidgets);

        // Open Refund Expense sheet -> verify unsaved changes guard & recording.
        await tester.scrollUntilVisible(
          find.text('Refund Expense'),
          -150,
          scrollable: detailScrollable,
        );
        await tester.ensureVisible(find.text('Refund Expense'));
        await _settle(tester);
        await tester.tap(find.text('Refund Expense'));
        await _settle(tester);
        expect(find.text('Refund Expense'), findsWidgets);
        expect(find.text('Refund Date'), findsOneWidget);

        // Enter invalid amount first -> DaywellStatusBanner.finance error shown.
        await tester.enterText(find.byType(TextFormField), '0');
        await _settle(tester);
        await tester.tap(find.text('Record Expense Refund'));
        await _settle(tester);
        expect(
          find.text('Enter a refund amount greater than 0.'),
          findsOneWidget,
        );

        // Attempt back dismiss while edited -> unified Unsaved Changes prompt.
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(find.text('Unsaved Changes'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await _settle(tester);

        // Save valid partial refund.
        await tester.enterText(find.byType(TextFormField), '250.00');
        await _settle(tester);
        await tester.tap(find.text('Record Expense Refund'));
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (find.byKey(DaywellSheetKeys.surfaceKey).evaluate().isEmpty) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        await _settle(tester);
        expect(find.text('Record Expense Refund'), findsNothing);

        // Re-open expense -> shows Partial Refund badge & voiding flow via sheet.
        await tester.tap(find.text('Open Expense'));
        await _settle(tester);
        expect(find.text('Partial Refund'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await _settle(tester);

        // Void salary entry through Void Ledger Entry DaywellSheet.
        final salaryId = fixture.controller.state.journalEntries
            .firstWhere((e) => e.description == 'Monthly Salary')
            .id;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: DaywellButton(
                    label: 'Open Salary',
                    onPressed: () => FinanceTransactionDetailSheet.show(
                      ctx,
                      controller: fixture.controller,
                      initialEntryId: salaryId,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(find.text('Open Salary'));
        await _settle(tester);

        final salaryScrollable = find
            .descendant(
              of: find.byType(BottomSheet).last,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('Void Transaction'),
          150,
          scrollable: salaryScrollable,
        );
        await tester.tap(find.text('Void Transaction'));
        await _settle(tester);
        expect(find.text('Void Ledger Entry'), findsOneWidget);
        await tester.enterText(
          find.byType(TextFormField),
          'Entered by mistake',
        );
        await _settle(tester);
        await tester.tap(find.widgetWithText(DaywellButton, 'Void'));
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          final candidate = fixture.controller.state.journalEntries
              .firstWhere((e) => e.id == salaryId);
          if (candidate.isVoided) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        await _settle(tester);
        final updatedSalary = fixture.controller.state.journalEntries
            .firstWhere((e) => e.id == salaryId);
        expect(updatedSalary.isVoided, isTrue);
        expect(updatedSalary.voidReason, 'Entered by mistake');
      },
    );

    testWidgets(
      'Survives Light & Dark Finance themes, 320dp + 2.0x text scale, 1024dp '
      'wide width, and preserves non-Finance DaywellTheme isolation',
      (WidgetTester tester) async {
        final fixture = await _createTxFixture(
          tester,
          seedEntries: true,
          seedPendingSms: true,
          seedLegacyNonEtb: true,
        );

        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapHost(
              FinanceTransactionsTab(
                key: ValueKey<ThemeMode>(mode),
                controller: fixture.controller,
                onOpenSmsDrafts: () {},
                onOpenPeopleBalances: ({partyId, debtId}) {},
              ),
              themeMode: mode,
              textScale: 2.0,
            ),
          );
          await _settle(tester);

          final moreFiltersBtn =
              find.byKey(FinanceTransactionsTab.moreFiltersButtonKey);
          await tester.ensureVisible(moreFiltersBtn);
          await _settle(tester);
          await tester.tap(moreFiltersBtn);
          await _settle(tester);
          await tester.binding.handlePopRoute();
          await _settle(tester);

          final txListScrollable = find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            find.text('Weekly Groceries'),
            150,
            scrollable: txListScrollable,
          );
          await tester.ensureVisible(find.text('Weekly Groceries').first);
          await _settle(tester);
          await tester.tap(find.text('Weekly Groceries').first);
          await _settle(tester);

          expect(find.text('Money Out'), findsOneWidget);
          await tester.tap(find.byTooltip('Close'));
          await _settle(tester);
          expect(tester.takeException(), isNull);
        }

        // Wide viewport sanity.
        await tester.binding.setSurfaceSize(const Size(1024, 820));
        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.controller),
          ),
        );
        await _settle(tester);
        expect(find.text('Monthly Salary'), findsOneWidget);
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
                    child: FinanceTransactionsTab(
                      controller: fixture.controller,
                    ),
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
            tester.element(find.byType(ListView).first),
          ),
          isTrue,
        );
      },
    );
  });
}
