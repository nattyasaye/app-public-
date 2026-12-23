import 'dart:io';

import 'package:drift/drift.dart' show InsertMode, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_sheets.dart';
import 'package:personal_management_app/ui/screens/finance/sms_transaction_review_screen.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_transaction_detail_sheet.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<
    ({
      AppDatabase db,
      DriftFinanceRepository repo,
      FinanceController controller,
      PartyModel sara,
    })> _createFixture(WidgetTester tester) async {
  final result = await tester.runAsync(() async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized();
    final repo = DriftFinanceRepository(db);
    final controller = FinanceController(repository: repo);
    await controller.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2500000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-telebirr',
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 800000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    final sara = await controller.createParty(name: 'Sara Tadesse');
    return (
      db: db,
      repo: repo,
      controller: controller,
      sara: sara!,
    );
  });

  final fixture = result!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    fixture.controller.dispose();
    await tester.runAsync(
      () => fixture.db.close().timeout(const Duration(seconds: 10)),
    );
  });
  return fixture;
}

Future<void> _insertMultiAllocationSplit(
  AppDatabase db, {
  required String entryId,
  required String paidAssetAccountId,
  required String occurrenceDate,
  required String description,
  required List<MultiAllocationSplitItem> allocations,
  int feeCents = 0,
  String? feeCategoryId,
}) async {
  final built = DoubleEntryEngine.buildMultiAllocationSplitExpense(
    entryId: entryId,
    paidAssetAccountId: paidAssetAccountId,
    expenseAccountId: SystemControlAccounts.expense,
    receivableAccountId: SystemControlAccounts.receivable,
    occurrenceDate: occurrenceDate,
    description: description,
    allocations: allocations,
    feeCents: feeCents,
    feeCategoryId: feeCategoryId,
  );

  if (feeCategoryId == SystemControlAccounts.feeCategoryId) {
    await db.into(db.financialCategories).insert(
          FinancialCategoriesCompanion.insert(
            id: SystemControlAccounts.feeCategoryId,
            name: 'Financial Fees',
            type: 'expense',
            colorHex: const Value('#64748B'),
            isDefault: const Value(true),
            isArchived: const Value(false),
            sortOrder: const Value(99),
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }
  await db.into(db.journalEntriesTable).insert(
        JournalEntriesTableCompanion.insert(
          id: built.entry.id,
          entryType: built.entry.entryType.dbValue,
          description: built.entry.description,
          occurrenceDate: built.entry.occurrenceDate,
          isVoided: Value(built.entry.isVoided),
          createdAt: built.entry.createdAt,
        ),
      );
  for (final p in built.postings) {
    await db.into(db.postingsTable).insert(
          PostingsTableCompanion.insert(
            id: p.id,
            entryId: p.entryId,
            accountId: p.accountId,
            amountCents: p.amountCents,
            direction: p.direction.name,
            accountMovementDate: p.accountMovementDate,
            categoryId: Value(p.categoryId),
            note: Value(p.note),
          ),
        );
  }
  for (final d in built.debts) {
    await db.into(db.debtsTable).insert(
          DebtsTableCompanion.insert(
            id: d.id,
            originEntryId: d.originEntryId,
            partyId: Value(d.partyId),
            debtType: d.debtType.name,
            principalCents: d.principalCents,
            outstandingCents: d.outstandingCents,
            dueDate: Value(d.dueDate),
            description: Value(d.description),
            sourceType: Value(d.sourceType),
            sourceRef: Value(d.sourceRef),
            notes: Value(d.notes),
            currencyCode: Value(d.currencyCode),
            status: Value(d.status.dbValue),
            createdAt: d.createdAt,
            updatedAt: Value(d.updatedAt ?? d.createdAt),
          ),
        );
  }
}

Widget _wrapTab(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.forBrightness(Brightness.light),
    home: Scaffold(body: child),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3B.3 — Split Portions as First-Class Transactions (Flutter)',
      () {
    testWidgets(
      '1 & 2. FinanceTransactionsTab surfaces manual split portions directly, filters Expense vs Debt/Loans, opens portion detail directly with live sibling switching ("Viewing"), and returns cleanly without duplicate entries',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await _insertMultiAllocationSplit(
            fixture.db,
            entryId: 'je-manual-3b3',
            paidAssetAccountId: 'acc-cbe',
            occurrenceDate: '2026-11-12',
            description: 'Group Dinner',
            feeCents: 100,
            feeCategoryId: 'cat-fees',
            allocations: [
              const MultiAllocationSplitItem(
                treatment: SplitAllocationTreatment.personalExpense,
                amountCents: 30000,
                categoryId: 'cat-food',
                description: 'My Dinner Portion',
              ),
              MultiAllocationSplitItem(
                treatment: SplitAllocationTreatment.receivable,
                amountCents: 20000,
                partyId: fixture.sara.id,
                description: 'Sara Dinner Portion',
                dueDate: '2026-11-22',
              ),
            ],
          );
          await fixture.controller.loadAll();
        });

        final state = fixture.controller.state;
        final parentVm = UnifiedTransactionPresenter.presentEntry(
          entryId: 'je-manual-3b3',
          accounts: state.accounts,
          entries: state.journalEntries,
          postings: state.postings,
          categories: state.categories,
          parties: state.parties,
          debts: state.debts,
          smsDrafts: state.smsDrafts,
        );
        expect(parentVm, isNotNull);
        final portions =
            UnifiedTransactionPresenter.buildManualSplitPortionFeedItems(
          parentVm!,
        );
        expect(portions.length, 2);
        expect(portions.first.parentFeeCents, 100);
        expect(portions.last.canOpenInPeopleBalances, isTrue);
        expect(
          FinanceTransactionDetailSheet.formatVmCents(
            parentVm,
            portions.first.parentFeeCents,
          ),
          '1.00 ETB',
        );

        final initialEntryCount = state.journalEntries.length;
        final initialPostingCount = state.postings.length;
        String? navigatedPartyId;
        String? navigatedDebtId;

        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              controller: fixture.controller,
              onOpenPeopleBalances: ({partyId, debtId}) {
                navigatedPartyId = partyId;
                navigatedDebtId = debtId;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // First-class portion rows surfaced with parent fee context and zero combined parent outflow row
        expect(find.text('My Dinner Portion'), findsOneWidget);
        expect(find.text('-300.00 ETB'), findsOneWidget);
        expect(find.text('Sara Dinner Portion'), findsOneWidget);
        expect(find.text('-200.00 ETB'), findsOneWidget);
        expect(find.text('-501.00 ETB'), findsNothing);
        expect(
          find.text('Parent fee 1.00 ETB · Parent total 501.00 ETB'),
          findsNWidgets(2),
        );

        // Filter under Expense -> only personal expense portion appears
        final expenseChip = find.descendant(
          of: find.byType(DaywellSegmentedControl<String>),
          matching: find.text('Expense'),
        );
        await tester.ensureVisible(expenseChip);
        await tester.pumpAndSettle();
        await tester.tap(expenseChip);
        await tester.pumpAndSettle();
        expect(find.text('My Dinner Portion'), findsOneWidget);
        expect(find.text('Sara Dinner Portion'), findsNothing);

        // Filter under Debt (More Filters) -> only receivable portion appears
        final allChip = find.descendant(
          of: find.byType(DaywellSegmentedControl<String>),
          matching: find.text('All'),
        );
        await tester.ensureVisible(allChip);
        await tester.pumpAndSettle();
        await tester.tap(allChip);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('More Filters'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('More Filters'));
        await tester.pumpAndSettle();
        final debtChip = find.descendant(
          of: find.byType(DaywellSegmentedControl<String>),
          matching: find.text('Debt'),
        );
        await tester.ensureVisible(debtChip);
        await tester.pumpAndSettle();
        await tester.tap(debtChip);
        await tester.pumpAndSettle();
        expect(find.text('Sara Dinner Portion'), findsOneWidget);
        expect(find.text('My Dinner Portion'), findsNothing);

        // Tap receivable portion row -> opens portion detail sheet directly
        await tester.ensureVisible(find.text('Sara Dinner Portion'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sara Dinner Portion'));
        await tester.pumpAndSettle();
        final detailSheetScrollable = find
            .descendant(
              of: find.byType(BottomSheet).last,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;

        expect(find.text('Manual Split Allocation'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Other portions in this split (2)'),
          150,
          scrollable: detailSheetScrollable,
        );
        expect(find.text('Other portions in this split (2)'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Viewing'),
          150,
          scrollable: detailSheetScrollable,
        );
        expect(find.text('Viewing'), findsOneWidget);
        expect(find.text('Current'), findsNothing);

        // Live switch to sibling personal expense portion via switcher tile
        final siblingTile = find.descendant(
          of: find.byType(BottomSheet).last,
          matching: find.text('My Dinner Portion'),
        );
        await tester.scrollUntilVisible(
          siblingTile,
          150,
          scrollable: detailSheetScrollable,
        );
        await tester.ensureVisible(siblingTile);
        await tester.pumpAndSettle();
        await tester.tap(siblingTile);
        await tester.pumpAndSettle();
        final portion1Header =
            find.text('Portion 1 of 2 · Allocation within manual split');
        await tester.scrollUntilVisible(
          portion1Header,
          -150,
          scrollable: detailSheetScrollable,
        );
        await tester.ensureVisible(portion1Header);
        await tester.pumpAndSettle();
        expect(find.text('300.00 ETB'), findsWidgets);
        expect(portion1Header, findsOneWidget);

        // Switch back to receivable portion and invoke Open in People & Balances
        final saraSiblingTile = find.descendant(
          of: find.byType(BottomSheet).last,
          matching: find.text('Sara Dinner Portion'),
        );
        await tester.scrollUntilVisible(
          saraSiblingTile,
          150,
          scrollable: detailSheetScrollable,
        );
        await tester.ensureVisible(saraSiblingTile);
        await tester.pumpAndSettle();
        await tester.tap(saraSiblingTile);
        await tester.pumpAndSettle();
        final openPbBtn = find.descendant(
          of: find.byType(BottomSheet).last,
          matching: find.text('Open in People & Balances'),
        );
        await tester.scrollUntilVisible(
          openPbBtn,
          150,
          scrollable: detailSheetScrollable,
        );
        await tester.ensureVisible(openPbBtn);
        await tester.pumpAndSettle();
        await tester.tap(openPbBtn);
        await tester.pumpAndSettle();
        expect(navigatedPartyId, fixture.sara.id);
        expect(navigatedDebtId, isNotNull);

        expect(
            fixture.controller.state.journalEntries.length, initialEntryCount);
        expect(fixture.controller.state.postings.length, initialPostingCount);
      },
    );

    testWidgets(
      '3. SMS split portion opens exact source SMS draft via Open SMS Draft, surfaces voided siblings, and People & Balances opens manual split origin directly',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        String? smsReceivableDebtId;
        String? smsDraftId;

        await tester.runAsync(() async {
          const rawSms =
              'You have transferred ETB 300.00 to Tomoca Coffee (0911000001) on 12/04/2026 14:00:00. '
              'The service fee is ETB 0.00. Total paid is ETB 300.00. Your transaction number is TB3B3SMS01.';
          final imported = await fixture.controller.importSmsMessages(
            rawMessages: [rawSms],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 4, 12, 14, 0),
          );
          final draft = imported!.importedDrafts.first;
          smsDraftId = draft.id;
          await fixture.controller.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: 'acc-telebirr',
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 12),
            description: 'Tomoca SMS Split',
            principalCentsOverride: 30000,
            feeCentsOverride: 0,
            splitAllocations: [
              const SmsSplitAllocationModel(
                id: 'sp-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 18000,
                categoryId: 'cat-food',
                description: 'My Tomoca Coffee',
              ),
              SmsSplitAllocationModel(
                id: 'sp-2',
                type: SmsSplitAllocationType.receivable,
                amountCents: 12000,
                partyId: fixture.sara.id,
                description: 'Sara Tomoca Coffee',
              ),
            ],
          );

          await _insertMultiAllocationSplit(
            fixture.db,
            entryId: 'je-manual-pb-dart',
            paidAssetAccountId: 'acc-cbe',
            occurrenceDate: '2026-11-10',
            description: 'Weekend Lunch',
            allocations: [
              const MultiAllocationSplitItem(
                treatment: SplitAllocationTreatment.personalExpense,
                amountCents: 25000,
                categoryId: 'cat-food',
                description: 'My Lunch',
              ),
              MultiAllocationSplitItem(
                treatment: SplitAllocationTreatment.receivable,
                amountCents: 15000,
                partyId: fixture.sara.id,
                description: 'Sara Lunch Split',
              ),
            ],
          );
          await fixture.controller.loadAll();

          final saraDebts = fixture.controller.state.debts
              .where((d) => d.originEntryId == 'je-manual-pb-dart')
              .toList();
          smsReceivableDebtId = saraDebts.first.id;
        });

        // Verify FinanceView SMS split Open SMS Draft direct link
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(
              controller: fixture.controller,
              requestedTab: (tabIndex: 1, nonce: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final txListScrollable = find
            .descendant(
              of: find.byType(FinanceTransactionsTab),
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;
        final tomocaFinder = find.text('My Tomoca Coffee');
        await tester.scrollUntilVisible(
          tomocaFinder,
          150,
          scrollable: txListScrollable,
        );
        await tester.ensureVisible(tomocaFinder.first);
        await tester.pumpAndSettle();
        await tester.tap(tomocaFinder.first);
        await tester.pumpAndSettle();
        final detailScrollable = find
            .descendant(
              of: find.byType(BottomSheet).last,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;
        final openSmsBtn = find.text('Open SMS Draft');
        await tester.scrollUntilVisible(
          openSmsBtn,
          150,
          scrollable: detailScrollable,
        );
        await tester.ensureVisible(openSmsBtn);
        await tester.pumpAndSettle();
        await tester.tap(openSmsBtn);
        await tester.pumpAndSettle();
        expect(find.byType(SmsTransactionReviewScreen), findsOneWidget);
        expect(find.text('Approved SMS'), findsOneWidget);
        final openedReview = tester.widget<SmsTransactionReviewScreen>(
          find.byType(SmsTransactionReviewScreen),
        );
        expect(openedReview.draftId, smsDraftId);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // Verify PeopleBalancesSheets manual split origin opens portion detail directly
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    onPressed: () =>
                        PeopleBalancesSheets.showDebtDetailHistorySheet(
                      ctx,
                      controller: fixture.controller,
                      debtId: smsReceivableDebtId!,
                    ),
                    child: const Text('Open Debt History'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open Debt History'));
        await tester.pumpAndSettle();

        expect(find.text('Sara Lunch Split'), findsWidgets);
        final originTile = find.byKey(
          ValueKey<String>('pb_origin_entry_${smsReceivableDebtId!}'),
        );
        final debtSheetScrollable = find
            .descendant(
              of: find.byType(BottomSheet).last,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;
        await tester.scrollUntilVisible(
          originTile,
          150,
          scrollable: debtSheetScrollable,
        );
        await tester.ensureVisible(originTile);
        await tester.pumpAndSettle();
        await tester.tap(originTile);
        await tester.pumpAndSettle();
        expect(find.text('Manual Split Allocation'), findsOneWidget);
        expect(find.text('150.00 ETB'), findsWidgets);
      },
    );

    test(
        '4. Modified Flutter Finance UI files preserve zero Colors.* and Color(0x...) literals',
        () {
      const files = [
        'lib/ui/widgets/finance/finance_transaction_detail_sheet.dart',
        'lib/ui/screens/finance/finance_transactions_tab.dart',
        'lib/ui/screens/finance/people_balances_sheets.dart',
        'lib/ui/screens/finance/people_balances_workspace.dart',
        'lib/ui/screens/finance/finance_accounts_tab.dart',
        'lib/ui/screens/finance/finance_sms_drafts_sheet.dart',
        'lib/ui/widgets/finance/finance_workspace_content_host.dart',
      ];
      final forbiddenColors = RegExp(r'\bColors\.');
      final forbiddenHex = RegExp(r'\bColor\s*\(\s*0x');
      for (final rel in files) {
        final content = File(rel).readAsStringSync();
        expect(forbiddenColors.hasMatch(content), isFalse, reason: rel);
        expect(forbiddenHex.hasMatch(content), isFalse, reason: rel);
      }
    });
  });
}
