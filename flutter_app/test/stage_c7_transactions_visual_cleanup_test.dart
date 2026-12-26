import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/daily_rhythm/daily_rhythm_controller.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/daily_rhythm_repository.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_phone_navigation.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

const String _kCbeId = 'acc-cbe';
const String _kTelebirrId = 'acc-telebirr';
const String _kFoodCatId = 'cat-food';
const String _kSalaryCatId = 'cat-salary';
const String _kFeeCatId = SystemControlAccounts.feeCategoryId;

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
  Size surfaceSize = const Size(393, 852),
  double textScale = 1.0,
  ScrollPhysics? scrollPhysics,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    scrollBehavior: scrollPhysics != null
        ? const MaterialScrollBehavior().copyWith(physics: scrollPhysics)
        : null,
    builder: (BuildContext context, Widget? widget) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(
          size: surfaceSize,
          textScaler: TextScaler.linear(textScale),
        ),
        child: widget!,
      );
    },
    home: Scaffold(
      body: SafeArea(
        child: FinanceThemeScope(child: child),
      ),
    ),
  );
}

Future<
    ({
      AppDatabase db,
      FinanceController financeController,
      DailyRhythmController dailyRhythmController,
      PartyModel sara,
    })> _createFixture(
  WidgetTester tester, {
  Size surfaceSize = const Size(393, 852),
}) async {
  configureSqliteForHostTests();
  final db = AppDatabase(NativeDatabase.memory());
  final financeController = FinanceController(
    repository: DriftFinanceRepository(db),
  );
  final dailyRhythmController = DailyRhythmController(
    repository: DriftDailyRhythmRepository(db),
  );

  await tester.binding.setSurfaceSize(null);
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;

  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    dailyRhythmController.dispose();
    financeController.dispose();
    await tester.runAsync(
      () => db.close().timeout(const Duration(seconds: 10)),
    );
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  PartyModel? sara;
  await tester.runAsync(() async {
    await db.ensureInitialized();
    await financeController.completeSetup([
      AccountModel(
        id: _kCbeId,
        name: 'CBE Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2500000,
        openingBalanceDate: '2026-09-01',
      ),
      AccountModel(
        id: _kTelebirrId,
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 800000,
        openingBalanceDate: '2026-09-01',
      ),
    ]);
    await dailyRhythmController.loadAll();
    sara = await financeController.createParty(name: 'Sara Tadesse');
  });

  return (
    db: db,
    financeController: financeController,
    dailyRhythmController: dailyRhythmController,
    sara: sara!,
  );
}

Future<void> _insertPendingSmsDraft(
  AppDatabase db, {
  required String id,
  required DateTime timestamp,
  String provider = 'cbe',
  int principalCents = 15000,
  String? suggestedAccountId = _kCbeId,
  String rawSmsText = 'Debited ETB 150.00 at Market.',
}) {
  return db.into(db.smsDraftsTable).insert(
        SmsDraftsTableCompanion.insert(
          id: id,
          provider: provider,
          fingerprint: 'fp-c7-$id',
          suggestedType: const Value('expense'),
          direction: const Value('outgoing'),
          principalCents: Value(principalCents),
          serviceFeeCents: const Value(0),
          vatCents: const Value(0),
          otherChargesCents: const Value(0),
          transactionTimestampUtc: Value(timestamp),
          receivedAtUtc: timestamp,
          confidence: const Value('high'),
          status: const Value('needs_review'),
          suggestedAccountId: Value(suggestedAccountId),
          rawSmsText: rawSmsText,
          createdAt: timestamp,
          updatedAt: timestamp,
        ),
      );
}

Finder _verticalScrollable() {
  return find
      .byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      )
      .first;
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage C7 — Transactions Visual Cleanup & Ledger Refinement', () {
    testWidgets(
      '1. Removes duplicate Transactions sub-header, standalone search/SMS row, pending SMS banner, and Daily Finance Review card even after 20:00 EAT',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.financeController.recordDirectExpense(
            accountId: _kTelebirrId,
            categoryId: _kFoodCatId,
            amountCents: 6000,
            feeCents: 61,
            feeCategoryId: _kFeeCatId,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Morning coffee',
          );
          await _insertPendingSmsDraft(
            fixture.db,
            id: 'c7-sms-1',
            timestamp: DateTime.utc(2026, 11, 10, 12, 0),
          );
          await fixture.financeController.loadAll();
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(
              controller: fixture.financeController,
              dailyRhythmController: fixture.dailyRhythmController,
              // 18:00 UTC == 21:00 EAT (past 20:00 close window).
              nowUtcProvider: () => DateTime.utc(2026, 11, 10, 18, 0),
            ),
          ),
        );
        await _settle(tester);

        // No duplicate sub-header, no standalone search/SMS icon row, no banner, no daily review card.
        expect(find.text('Transactions'), findsNothing);
        expect(
          find.byKey(FinanceTransactionsTab.searchToggleButtonKey),
          findsNothing,
        );
        expect(
          find.byKey(FinanceTransactionsTab.smsInboxButtonKey),
          findsNothing,
        );
        expect(
          find.byKey(FinanceTransactionsTab.pendingSmsBannerKey),
          findsNothing,
        );
        expect(find.textContaining('pending SMS draft'), findsNothing);
        expect(find.textContaining('Daily Finance Review'), findsNothing);
        expect(find.textContaining("Review today's finance"), findsNothing);
        expect(find.textContaining('Close Finance Day'), findsNothing);
        expect(find.byType(DaywellSearchField), findsNothing);
      },
    );

    testWidgets(
      '2. FinanceView phone header shows strictly 2 actions, hides SMS badge at 0, displays authoritative badge count when > 0, and opens SMS Inbox',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapHost(
            FinanceView(
              controller: fixture.financeController,
              dailyRhythmController: fixture.dailyRhythmController,
              onOpenMore: () {},
            ),
          ),
        );
        await _settle(tester);

        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          ),
        );
        await _settle(tester);

        // Strictly 2 actions on primary phone header: SMS Inbox + More menu.
        final smsBtn = find.byKey(FinanceView.phoneSmsInboxButtonKey);
        final moreBtn = find.byKey(FinanceView.phoneMoreMenuButtonKey);
        expect(smsBtn, findsOneWidget);
        expect(moreBtn, findsOneWidget);
        expect(find.byKey(FinanceView.phoneMoreButtonKey), findsNothing);
        expect(find.byKey(FinanceView.moreSettingsButtonKey), findsNothing);
        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);
        expect(find.byKey(FinanceView.quickCaptureButtonKey), findsNothing);

        // Badge hidden when pendingSmsDraftCount == 0.
        expect(find.byKey(FinanceView.phoneSmsInboxBadgeKey), findsNothing);
        expect(find.byTooltip('SMS Inbox'), findsOneWidget);

        // Insert 2 actionable SMS drafts -> badge shows 2.
        final ts = DateTime.utc(2026, 11, 20, 10, 0);
        await tester.runAsync(() async {
          await _insertPendingSmsDraft(
            fixture.db,
            id: 'c7-hdr-1',
            timestamp: ts,
          );
          await _insertPendingSmsDraft(
            fixture.db,
            id: 'c7-hdr-2',
            timestamp: ts.add(const Duration(minutes: 2)),
            provider: 'telebirr',
            suggestedAccountId: _kTelebirrId,
          );
          await fixture.financeController.loadAll();
        });
        await _settle(tester);

        expect(find.byKey(FinanceView.phoneSmsInboxBadgeKey), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(FinanceView.phoneSmsInboxBadgeKey),
            matching: find.text('2'),
          ),
          findsOneWidget,
        );
        expect(find.byTooltip('SMS Inbox (2)'), findsOneWidget);

        // Tapping SMS Inbox opens review workflow.
        await tester.tap(smsBtn);
        await _settle(tester);
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        expect(find.text('Needs Review (2)'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await _settle(tester);
      },
    );

    testWidgets(
      '3. Search is hidden by default, discoverable via header More menu and pull-to-search (even on short list), stays open until Cancel clears/collapses',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.financeController.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 25000,
            date: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Bole Bakery',
          );
          await fixture.financeController.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 12000,
            date: CalendarDate(year: 2026, month: 11, day: 11),
            description: 'Fresh Fruit',
          );
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceView(
              controller: fixture.financeController,
              dailyRhythmController: fixture.dailyRhythmController,
              onOpenMore: () {},
            ),
          ),
        );
        await _settle(tester);

        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          ),
        );
        await _settle(tester);

        expect(find.byType(DaywellSearchField), findsNothing);

        // Path A: More (•••) -> Search transactions.
        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await _settle(tester);
        expect(find.text('Search transactions'), findsOneWidget);
        expect(find.text('Finance Tools'), findsOneWidget);
        expect(find.text('More & Settings'), findsOneWidget);
        await tester.tap(find.text('Search transactions'));
        await _settle(tester);

        expect(
          find.byKey(FinanceTransactionsTab.searchFieldKey),
          findsOneWidget,
        );
        expect(find.text('Search transactions...'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);

        await tester.enterText(
          find.descendant(
            of: find.byKey(FinanceTransactionsTab.searchFieldKey),
            matching: find.byType(TextField),
          ),
          'Bakery',
        );
        await _settle(tester);
        expect(find.text('Bole Bakery'), findsOneWidget);
        expect(find.text('Fresh Fruit'), findsNothing);

        // Clear search button clears text but keeps search open.
        await tester.tap(find.byTooltip('Clear search'));
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.searchFieldKey),
          findsOneWidget,
        );
        expect(find.text('Fresh Fruit'), findsOneWidget);

        // Cancel clears query and collapses search field.
        await tester.enterText(
          find.descendant(
            of: find.byKey(FinanceTransactionsTab.searchFieldKey),
            matching: find.byType(TextField),
          ),
          'Fruit',
        );
        await _settle(tester);
        await tester.tap(find.text('Cancel'));
        await _settle(tester);
        expect(find.byType(DaywellSearchField), findsNothing);
        expect(fixture.financeController.state.searchQuery, isEmpty);
        expect(find.text('Bole Bakery'), findsOneWidget);

        // Path B: Pull down from top on a short list opens search.
        await tester.drag(find.byType(ListView).first, const Offset(0, 180));
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.searchFieldKey),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await _settle(tester);
        expect(find.byType(DaywellSearchField), findsNothing);
      },
    );

    testWidgets(
      '4. Filter chips keep exact order, 16px horizontal padding, 8px spacing, and >=48dp touch targets',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.financeController),
          ),
        );
        await _settle(tester);

        final orderedKeys = <Key>[
          FinanceTransactionsTab.filterChipKey('all'),
          FinanceTransactionsTab.filterChipKey('expense'),
          FinanceTransactionsTab.filterChipKey('income'),
          FinanceTransactionsTab.filterChipKey('transfer'),
          FinanceTransactionsTab.filterChipKey('account'),
          FinanceTransactionsTab.filterChipKey('date'),
          FinanceTransactionsTab.moreFiltersButtonKey,
        ];

        final chipStrip = find.ancestor(
          of: find.byKey(orderedKeys.first),
          matching: find.byType(SingleChildScrollView),
        );
        final stripWidget = tester.widget<SingleChildScrollView>(chipStrip);
        final resolvedPadding = stripWidget.padding?.resolve(TextDirection.ltr);
        expect(resolvedPadding?.left, 16.0);
        expect(resolvedPadding?.right, 16.0);

        Rect? prevRect;
        for (final key in orderedKeys) {
          final finder = find.byKey(key);
          expect(finder, findsOneWidget);
          final rect = tester.getRect(finder);
          expect(rect.height, greaterThanOrEqualTo(48.0));
          if (prevRect != null) {
            expect(rect.left - prevRect.right, closeTo(8.0, 0.5));
          }
          prevRect = rect;
        }
      },
    );

    testWidgets(
      '5. Ledger rows omit inline fee formulas, use circular badge, no chevron, 12px trailing gap, while detail sheet preserves full fee breakdown',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.financeController.recordDirectExpense(
            accountId: _kTelebirrId,
            categoryId: _kFoodCatId,
            amountCents: 6000,
            feeCents: 61,
            feeCategoryId: _kFeeCatId,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Evening macchiato',
          );
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.financeController),
          ),
        );
        await _settle(tester);

        final rowFinder = find.ancestor(
          of: find.text('Evening macchiato'),
          matching: find.byType(DaywellListRow),
        );
        expect(rowFinder, findsOneWidget);

        final rowWidget = tester.widget<DaywellListRow>(rowFinder);
        expect(rowWidget.showChevron, isFalse);
        expect(rowWidget.trailingSpacing, 12.0);

        // Leading badge uses circular BoxShape.circle.
        final circularContainers = find.descendant(
          of: rowFinder,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).shape == BoxShape.circle,
          ),
        );
        expect(circularContainers, findsOneWidget);

        // No inline additive formula and no ordinary 'Bank fee' badge on row.
        expect(
          find.descendant(
            of: rowFinder,
            matching: find.text('60.00 + 0.61 = 60.61 ETB'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: rowFinder,
            matching: find.textContaining(' = '),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: rowFinder,
            matching: find.textContaining('Bank fee'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: rowFinder,
            matching: find.text('-60.61 ETB'),
          ),
          findsOneWidget,
        );

        // Detail sheet retains complete Principal / Fee / Total deduction breakdown.
        await tester.tap(rowFinder);
        await _settle(tester);
        expect(find.text('Expense Fee Breakdown'), findsOneWidget);
        expect(find.text('Principal'), findsOneWidget);
        expect(find.text('60.00 ETB'), findsOneWidget);
        expect(find.text('0.61 ETB'), findsOneWidget);
        expect(find.text('Total deduction'), findsOneWidget);
        expect(find.text('60.61 ETB'), findsWidgets);
      },
    );

    testWidgets(
      '6. Preserves dual Ethiopian/Gregorian headers, same-day grouping integrity, special-type indicators, and hides redundant SMS/Edited tags',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          final c = fixture.financeController;
          await c.recordTransfer(
            fromAssetAccountId: _kCbeId,
            toAssetAccountId: _kTelebirrId,
            amountCents: 20000,
            transferFeeCents: 200,
            feeCategoryId: _kFeeCatId,
            date: '2026-11-15',
            description: 'Wallet transfer',
          );
          await c.lendMoney(
            partyId: fixture.sara.id,
            sourceAccountId: _kCbeId,
            amountCents: 50000,
            feeCents: 300,
            feeCategoryId: _kFeeCatId,
            date: CalendarDate(year: 2026, month: 11, day: 14),
            dueDate: CalendarDate(year: 2026, month: 12, day: 14),
            description: 'Taxi advance',
          );
          final refunded = await c.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 40000,
            date: CalendarDate(year: 2026, month: 11, day: 13),
            description: 'Grocery order',
          );
          await c.recordExpenseRefund(
            originalEntryId: refunded!.id,
            refundAccountId: _kCbeId,
            refundCents: 10000,
            date: CalendarDate(year: 2026, month: 11, day: 13),
          );
          await c.recordSplitExpense(
            paidAccountId: _kCbeId,
            myCategoryId: _kFoodCatId,
            myShareCents: 15000,
            theirShareCents: 10000,
            partyId: fixture.sara.id,
            date: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Shared lunch',
          );
          final voidTarget = await c.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 5000,
            date: CalendarDate(year: 2026, month: 11, day: 11),
            description: 'Mistaken snack',
          );
          await c.voidJournalEntry(voidTarget!.id, 'Duplicate');
          await c.recordDirectIncome(
            accountId: _kCbeId,
            categoryId: _kSalaryCatId,
            amountCents: 900000,
            date: CalendarDate(year: 2026, month: 11, day: 11),
            description: 'Bonus payout',
          );
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.financeController),
          ),
        );
        await _settle(tester);

        // Dual Ethiopian/Gregorian plain header renders cleanly.
        final nov15Dual = SharedDateFormatter.formatDual(
          CalendarDate(year: 2026, month: 11, day: 15),
          useAmharic: false,
        );
        expect(find.text(nov15Dual), findsOneWidget);

        // Show voided so Voided tag is verified too.
        final moreChip =
            find.byKey(FinanceTransactionsTab.moreFiltersButtonKey);
        await tester.ensureVisible(moreChip);
        await _settle(tester);
        await tester.tap(moreChip);
        await _settle(tester);
        final showVoided =
            find.byKey(FinanceTransactionsTab.showVoidedSwitchKey);
        await tester.ensureVisible(showVoided);
        await _settle(tester);
        await tester.tap(showVoided);
        await _settle(tester);
        await tester.binding.handlePopRoute();
        await _settle(tester);

        // Transfer arrow, no inline formula.
        expect(find.textContaining('→'), findsWidgets);
        expect(find.textContaining(' = '), findsNothing);
        // No standalone 'Edited' tag.
        expect(find.textContaining('Edited'), findsNothing);
        // Debt + Your bank fee kept.
        expect(find.textContaining('Lent'), findsOneWidget);
        expect(find.textContaining('Your bank fee'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Grocery order'),
          200,
          scrollable: _verticalScrollable(),
        );
        expect(find.textContaining('Partial Refund'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.textContaining('Shared lunch'),
          200,
          scrollable: _verticalScrollable(),
        );
        expect(find.textContaining('Split 1/2'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Mistaken snack'),
          200,
          scrollable: _verticalScrollable(),
        );
        expect(find.textContaining('Voided'), findsWidgets);
      },
    );

    testWidgets(
      '7. FAB does not obscure last row at full scroll bottom; swipe Edit/Void, long-press menu, and TalkBack More actions remain functional',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late final String lastEntryId;
        await tester.runAsync(() async {
          for (var i = 0; i < 12; i++) {
            final created = await fixture.financeController.recordDirectExpense(
              accountId: _kCbeId,
              categoryId: _kFoodCatId,
              amountCents: 1000 + i * 100,
              date: CalendarDate(year: 2026, month: 11, day: 1 + i),
              description: 'Ledger Row $i',
            );
            if (i == 11) {
              lastEntryId = created!.id;
            }
          }
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.financeController),
          ),
        );
        await _settle(tester);

        // Swipe right reveals Edit, swipe left reveals Void.
        final topRow = find.ancestor(
          of: find.text('Ledger Row 11'),
          matching: find.byType(DaywellListRow),
        );
        final topSlidable = find.ancestor(
          of: topRow,
          matching: find.byType(Slidable),
        );
        await tester.drag(topSlidable, const Offset(160, 0));
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.swipeEditActionKey(lastEntryId)),
          findsOneWidget,
        );
        await tester.drag(topSlidable, const Offset(-320, 0));
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.swipeVoidActionKey(lastEntryId)),
          findsOneWidget,
        );

        // Close swipe pane via tap outside / drag back, then verify TalkBack More actions.
        await tester.drag(topSlidable, const Offset(160, 0));
        await _settle(tester);
        final semData = tester.getSemantics(topRow).getSemanticsData();
        expect(
          semData.customSemanticsActionIds,
          contains(
            CustomSemanticsAction.getIdentifier(
              const CustomSemanticsAction(label: 'More actions'),
            ),
          ),
        );

        // Long-press opens contextual menu.
        await tester.longPress(topRow);
        await _settle(tester);
        expect(find.text('Edit Transaction'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await _settle(tester);

        // Scroll to very bottom: last row clears the floating Record (+) FAB.
        final scrollable = _verticalScrollable();
        final scrollState = tester.state<ScrollableState>(scrollable);
        var prevExtent = -1.0;
        for (var i = 0; i < 6; i++) {
          final maxExtent = scrollState.position.maxScrollExtent;
          if ((maxExtent - prevExtent).abs() < 0.5 &&
              (scrollState.position.pixels - maxExtent).abs() < 0.5) {
            break;
          }
          prevExtent = maxExtent;
          scrollState.position.jumpTo(maxExtent);
          await _settle(tester);
        }
        expect(find.textContaining('Opening Balance'), findsWidgets);
        final fabRect =
            tester.getRect(find.byKey(FinanceTransactionsTab.recordFabKey));
        final lastRowRect = tester.getRect(find.byType(DaywellListRow).last);
        expect(lastRowRect.bottom, lessThanOrEqualTo(fabRect.top + 8.0));
      },
    );

    testWidgets(
      '8. Responsive with zero overflow at 320dp and 393dp, text scales 1.3x and 1.6x, in Light and Dark themes',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.financeController.recordDirectExpense(
            accountId: _kTelebirrId,
            categoryId: _kFoodCatId,
            amountCents: 6000,
            feeCents: 61,
            feeCategoryId: _kFeeCatId,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Long cafe description with team',
          );
          await _insertPendingSmsDraft(
            fixture.db,
            id: 'c7-resp-1',
            timestamp: DateTime.utc(2026, 11, 10, 12, 0),
          );
          await fixture.financeController.loadAll();
        });

        final configs = <(Size, double, ThemeMode)>[
          (const Size(320, 740), 1.3, ThemeMode.light),
          (const Size(320, 740), 1.6, ThemeMode.dark),
          (const Size(393, 852), 1.3, ThemeMode.light),
          (const Size(393, 852), 1.6, ThemeMode.dark),
        ];

        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final cfg in configs) {
          await tester.binding.setSurfaceSize(cfg.$1);
          tester.view.physicalSize = cfg.$1;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            _wrapHost(
              FinanceView(
                controller: fixture.financeController,
                dailyRhythmController: fixture.dailyRhythmController,
                onOpenMore: () {},
              ),
              surfaceSize: cfg.$1,
              textScale: cfg.$2,
              themeMode: cfg.$3,
            ),
          );
          await _settle(tester);

          final transactionsSegment = find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          );
          final sectionPicker =
              find.byKey(FinancePhoneSectionControl.pickerButtonKey);
          final expectPickerFallback = cfg.$1.width < 340.0 || cfg.$2 > 1.3;
          if (expectPickerFallback) {
            expect(sectionPicker, findsOneWidget);
            expect(transactionsSegment, findsNothing);
            await tester.tap(sectionPicker);
            await _settle(tester);
            await tester.tap(
              find.descendant(
                of: find.byType(PopupMenuItem<FinancePrimarySection>),
                matching: find.text('Transactions'),
              ),
            );
          } else {
            expect(transactionsSegment, findsOneWidget);
            expect(sectionPicker, findsNothing);
            await tester.tap(transactionsSegment);
          }
          await _settle(tester);

          expect(
            tester.takeException(),
            isNull,
            reason:
                'Unexpected layout error at ${cfg.$1}, scale ${cfg.$2}, ${cfg.$3}',
          );
        }
      },
    );

    testWidgets(
      '9. Empty and short lists support pull-to-search under both ClampingScrollPhysics and BouncingScrollPhysics; sub-threshold pull resets without opening',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        for (final physics in const <ScrollPhysics>[
          ClampingScrollPhysics(),
          BouncingScrollPhysics(),
        ]) {
          // Empty list (voidedOnly has zero seeded entries).
          await tester.pumpWidget(
            _wrapHost(
              FinanceTransactionsTab(
                controller: fixture.financeController,
                viewMode: FinanceTransactionsViewMode.voidedOnly,
              ),
              scrollPhysics: physics,
            ),
          );
          await _settle(tester);
          expect(find.byType(DaywellSearchField), findsNothing);

          // Short pull below 72px threshold does NOT open search.
          await tester.drag(find.byType(ListView).first, const Offset(0, 40));
          await _settle(tester);
          expect(find.byType(DaywellSearchField), findsNothing);
          expect(
            find.byKey(FinanceTransactionsTab.pullToSearchIndicatorKey),
            findsNothing,
          );

          // Deliberate pull-down past threshold opens search on empty list.
          await tester.drag(find.byType(ListView).first, const Offset(0, 180));
          await _settle(tester);
          expect(
            find.byKey(FinanceTransactionsTab.searchFieldKey),
            findsOneWidget,
          );
          await tester.tap(find.text('Cancel'));
          await _settle(tester);
          expect(find.byType(DaywellSearchField), findsNothing);
        }
      },
    );

    testWidgets(
      '10. Long list normal vertical scrolling does not accidentally reveal search under ClampingScrollPhysics or BouncingScrollPhysics; pull-down at top does',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          for (var i = 0; i < 24; i++) {
            await fixture.financeController.recordDirectExpense(
              accountId: _kCbeId,
              categoryId: _kFoodCatId,
              amountCents: 1000 + i * 100,
              date: CalendarDate(year: 2026, month: 11, day: 1 + (i % 25)),
              description: 'Scroll Entry $i',
            );
          }
        });

        for (final physics in const <ScrollPhysics>[
          ClampingScrollPhysics(),
          BouncingScrollPhysics(),
        ]) {
          await tester.pumpWidget(
            _wrapHost(
              FinanceTransactionsTab(controller: fixture.financeController),
              scrollPhysics: physics,
            ),
          );
          await _settle(tester);
          expect(find.byType(DaywellSearchField), findsNothing);

          // Scroll down into the list, then partially back up (still > 0px).
          await tester.drag(find.byType(ListView).first, const Offset(0, -450));
          await _settle(tester);
          expect(find.byType(DaywellSearchField), findsNothing);

          await tester.drag(find.byType(ListView).first, const Offset(0, 150));
          await _settle(tester);
          expect(find.byType(DaywellSearchField), findsNothing);

          // Scroll all the way back to top with a normal drag staying above overscroll trigger.
          final scrollPos =
              tester.state<ScrollableState>(_verticalScrollable()).position;
          scrollPos.jumpTo(0);
          await _settle(tester);
          expect(find.byType(DaywellSearchField), findsNothing);

          // Deliberate pull-down at top opens search.
          await tester.drag(find.byType(ListView).first, const Offset(0, 180));
          await _settle(tester);
          expect(
            find.byKey(FinanceTransactionsTab.searchFieldKey),
            findsOneWidget,
          );
          await tester.tap(find.text('Cancel'));
          await _settle(tester);
          expect(find.byType(DaywellSearchField), findsNothing);
        }
      },
    );

    testWidgets(
      '11. Opening search via More menu requests focus, Cancel unfocuses and clears query while preserving active type/account filters',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.financeController.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 25000,
            date: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'CBE Espresso',
          );
          await fixture.financeController.recordDirectExpense(
            accountId: _kTelebirrId,
            categoryId: _kFoodCatId,
            amountCents: 18000,
            date: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Telebirr Tea',
          );
          await fixture.financeController.recordDirectIncome(
            accountId: _kCbeId,
            categoryId: _kSalaryCatId,
            amountCents: 900000,
            date: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'CBE Bonus',
          );
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceView(
              controller: fixture.financeController,
              dailyRhythmController: fixture.dailyRhythmController,
              onOpenMore: () {},
            ),
          ),
        );
        await _settle(tester);

        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          ),
        );
        await _settle(tester);

        // Apply Expense + CBE Main filters.
        await tester.tap(
          find.byKey(FinanceTransactionsTab.filterChipKey('expense')),
        );
        await _settle(tester);
        final accountChip =
            find.byKey(FinanceTransactionsTab.filterChipKey('account'));
        await tester.ensureVisible(accountChip);
        await _settle(tester);
        await tester.tap(accountChip);
        await _settle(tester);
        await tester.tap(find.text('CBE Main').last);
        await _settle(tester);

        expect(find.text('CBE Espresso'), findsOneWidget);
        expect(find.text('Telebirr Tea'), findsNothing);
        expect(find.text('CBE Bonus'), findsNothing);

        // Open search via More menu -> text field gains focus; existing filters stay active.
        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await _settle(tester);
        await tester.tap(find.text('Search transactions'));
        await _settle(tester);

        final textField = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(FinanceTransactionsTab.searchFieldKey),
            matching: find.byType(TextField),
          ),
        );
        final searchFocusNode = textField.focusNode;
        expect(searchFocusNode?.hasFocus, isTrue);
        expect(fixture.financeController.state.typeFilter, 'expense');
        expect(fixture.financeController.state.accountFilter, _kCbeId);

        // Enter unmatched query -> empty filtered card, then Cancel clears query & unfocuses while keeping Expense + CBE Main.
        await tester.enterText(
          find.descendant(
            of: find.byKey(FinanceTransactionsTab.searchFieldKey),
            matching: find.byType(TextField),
          ),
          'NoSuchItem',
        );
        await _settle(tester);
        expect(find.text('CBE Espresso'), findsNothing);

        await tester.tap(find.text('Cancel'));
        await _settle(tester);
        expect(find.byType(DaywellSearchField), findsNothing);
        expect(fixture.financeController.state.searchQuery, isEmpty);
        expect(fixture.financeController.state.typeFilter, 'expense');
        expect(fixture.financeController.state.accountFilter, _kCbeId);
        expect(searchFocusNode?.hasFocus ?? false, isFalse);
        expect(find.text('CBE Espresso'), findsOneWidget);
        expect(find.text('Telebirr Tea'), findsNothing);
        expect(find.text('CBE Bonus'), findsNothing);
      },
    );

    testWidgets(
      '12. One-shot More-menu search request does not auto-reopen search after leaving and returning to Transactions',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapHost(
            FinanceView(
              controller: fixture.financeController,
              dailyRhythmController: fixture.dailyRhythmController,
              onOpenMore: () {},
            ),
          ),
        );
        await _settle(tester);

        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          ),
        );
        await _settle(tester);

        // Open search via More menu, then cancel.
        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await _settle(tester);
        await tester.tap(find.text('Search transactions'));
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.searchFieldKey),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await _settle(tester);
        expect(find.byType(DaywellSearchField), findsNothing);

        // Switch to Overview and back to Transactions -> search must stay hidden.
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.overview,
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          ),
        );
        await _settle(tester);
        expect(find.byType(DaywellSearchField), findsNothing);
      },
    );
  });
}
