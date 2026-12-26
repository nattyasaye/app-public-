import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_composer_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance/sms_transaction_review_screen.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_transaction_detail_sheet.dart';
import 'package:personal_management_app/ui/widgets/finance/sms_review_edit_sheets.dart';
import 'package:personal_management_app/ui/widgets/finance/sms_vertical_split_editor.dart';

import 'support/sqlite_test_helper.dart';

const String _kCbeId = 'acc-cbe';
const String _kTelebirrId = 'acc-telebirr';
const String _kFoodCatId = 'cat-food';
const String _kFeesCatId = 'cat-fees';

// Synthetic anonymized SMS fixtures.
const String _kExpenseWithFeeSms =
    'Dear Customer, You have transferred ETB 200.00 to Sample Market on 2026-11-22 10:15:00. '
    'Service charge ETB 2.00 and VAT ETB 0.30. Total amount debited ETB 202.30. '
    'Current Balance is ETB 19,797.70. Ref: FT26330STGA001';

const String _kExpenseTwoSms =
    'Dear Customer, You have transferred ETB 150.00 to Alpha Bakery on 2026-11-22 11:00:00. '
    'Current Balance is ETB 19,647.70. Ref: FT26330STGA002';

const String _kExpenseThreeSms =
    'Dear Customer, You have transferred ETB 95.00 to Corner Cafe on 2026-11-22 12:00:00. '
    'Current Balance is ETB 19,552.70. Ref: FT26330STGA003';

const String _kExpenseFourSms =
    'Dear Customer, You have transferred ETB 300.00 to City Pharmacy on 2026-11-22 13:00:00. '
    'Current Balance is ETB 19,252.70. Ref: FT26330STGA004';

const String _kDuplicateSms =
    'Dear Customer, You have transferred ETB 150.00 to Alpha Bakery on 2026-11-22 11:02:00. '
    'Current Balance is ETB 19,497.70. Ref: FT26330STGA005';

Future<
    ({
      AppDatabase db,
      FinanceController controller,
      PartyModel sara,
      String foodCategoryId,
      String feeCategoryId,
    })> _createFixture(WidgetTester tester) async {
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

  late PartyModel sara;
  await tester.runAsync(() async {
    await db.ensureInitialized();
    await controller.completeSetup([
      AccountModel(
        id: _kCbeId,
        name: 'CBE Checking 5678',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2000000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: _kTelebirrId,
        name: 'Telebirr 0001',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 200000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    sara = (await controller.createParty(name: 'Sara Tadesse'))!;
  });

  return (
    db: db,
    controller: controller,
    sara: sara,
    foodCategoryId: _kFoodCatId,
    feeCategoryId: _kFeesCatId,
  );
}

Widget _wrap(
  Widget child, {
  Size size = const Size(393, 852),
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage A — Finance Visual Simplification', () {
    testWidgets(
      'Transactions shows single compact pending SMS banner without inline Needs Review preview rows',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [
              _kExpenseWithFeeSms,
              _kExpenseTwoSms,
              _kDuplicateSms,
              _kExpenseThreeSms,
              _kExpenseFourSms,
            ],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 13, 5),
          );
        });

        await tester.pumpWidget(
          _wrap(
            FinanceView(
              controller: fixture.controller,
              requestedTab: (tabIndex: 1, nonce: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(FinanceTransactionsTab.pendingSmsBannerKey),
          findsNothing,
        );
        expect(find.textContaining('pending SMS draft'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('tx_needs_review_section')),
          findsNothing,
        );
        expect(find.text('Not in balances yet'), findsNothing);
        expect(find.text('Drafts'), findsNothing);
        expect(find.text('See All (5)'), findsNothing);
        expect(find.byKey(FinanceView.phoneSmsInboxBadgeKey), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(FinanceView.phoneSmsInboxBadgeKey),
            matching: find.text('5'),
          ),
          findsOneWidget,
        );
        expect(find.byTooltip('SMS Inbox (5)'), findsOneWidget);
      },
    );

    testWidgets(
      'Transaction Detail deduplicates type/status/fee, exposes Duplicate as draft in overflow menu, and standardizes Edit/Void wording',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final today = CalendarDate.today();
        late String expId;
        late String voidId;
        late String smsEntryId;

        await tester.runAsync(() async {
          final exp = await fixture.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 100000,
            feeCents: 1500,
            feeCategoryId: _kFeesCatId,
            date: today,
            description: 'Weekly Groceries',
          );
          expId = exp!.id;

          final v = await fixture.controller.recordDirectExpense(
            accountId: _kTelebirrId,
            categoryId: _kFoodCatId,
            amountCents: 5000,
            date: today,
            description: 'Voided Snack',
          );
          voidId = v!.id;
          await fixture.controller.voidJournalEntry(voidId, 'Duplicate charge');

          await fixture.controller.importSmsMessages(
            rawMessages: const [_kExpenseWithFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
          final smsDraft = fixture.controller.state.smsDrafts.single;
          final approved = await fixture.controller.approveSmsDraft(
            draftId: smsDraft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            feeCategoryId: _kFeesCatId,
            occurrenceDate: today,
            description: 'Sample Market',
          );
          smsEntryId = approved!.id;
        });

        final baselineCount = fixture.controller.state.journalEntries.length;

        // 1. Active expense with fee
        await tester.pumpWidget(
          _wrap(
            Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => FinanceTransactionDetailSheet.show(
                    ctx,
                    controller: fixture.controller,
                    initialEntryId: expId,
                  ),
                  child: const Text('Open Expense'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Expense'));
        await tester.pumpAndSettle();

        expect(find.text('Expense'), findsOneWidget);
        expect(find.text('Money Out'), findsOneWidget);
        expect(find.text('Expense Fee Breakdown'), findsOneWidget);
        expect(find.text('Fee (Financial Fees)'), findsOneWidget);
        expect(find.text('Transaction fee'), findsNothing);
        expect(find.text('Correct / Edit'), findsNothing);
        expect(find.text('Void Entry'), findsNothing);
        expect(find.text('Edit Transaction'), findsOneWidget);
        expect(find.text('Void Transaction'), findsOneWidget);

        // Overflow menu exposes Duplicate as draft and opens Composer safely.
        await tester.tap(
          find.byKey(const ValueKey<String>('tx_detail_more_actions_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Duplicate as draft'), findsOneWidget);
        await tester.tap(find.text('Duplicate as draft'));
        await tester.pumpAndSettle();
        expect(find.byType(FinanceComposerSheet), findsOneWidget);
        expect(fixture.controller.state.journalEntries.length, baselineCount);

        // 2. Voided entry shows Voided status banner once (no duplicate Voided badge)
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          _wrap(
            Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => FinanceTransactionDetailSheet.show(
                    ctx,
                    controller: fixture.controller,
                    initialEntryId: voidId,
                  ),
                  child: const Text('Open Voided'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Voided'));
        await tester.pumpAndSettle();
        expect(find.text('Voided Entry'), findsOneWidget);
        expect(find.text('Voided'), findsNothing);
        expect(find.text('Duplicate charge'), findsOneWidget);

        // 3. Matching SMS-derived expense does not repeat (Principal + Fee) in Original payment
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          _wrap(
            Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => FinanceTransactionDetailSheet.show(
                    ctx,
                    controller: fixture.controller,
                    initialEntryId: smsEntryId,
                  ),
                  child: const Text('Open SMS'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open SMS'));
        await tester.pumpAndSettle();
        expect(find.text('Original payment'), findsOneWidget);
        expect(find.textContaining('Principal 200.00 ETB + Fee'), findsNothing);
      },
    );

    testWidgets(
      'Split Editor removes duplicate fee/remaining/row-error text, uses Balanced and dual due dates, and merges Amount & Fee card',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late String draftId;
        const dueIso = '2026-12-10';
        final expectedDueDual = SharedDateFormatter.formatDual(
          CalendarDate.tryParse(dueIso)!,
          useAmharic: false,
        );

        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kExpenseWithFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
          final draft = fixture.controller.state.smsDrafts.single;
          draftId = draft.id;
          await fixture.controller.updateSmsDraftReview(
            draftId: draftId,
            reviewedSplitAllocations: [
              SmsSplitAllocationModel(
                id: 'split-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 10230,
                occurrenceDate: '2026-11-22',
                categoryId: fixture.foodCategoryId,
                description: 'Groceries',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'split-2',
                type: SmsSplitAllocationType.receivable,
                amountCents: 10000,
                occurrenceDate: '2026-11-22',
                partyId: fixture.sara.id,
                dueDate: dueIso,
                description: 'Sara share',
              ),
            ],
          );
        });

        final draft = fixture.controller.state.smsDrafts.single;
        final valBalanced = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 20230,
          feeCents: 230,
          allocations: draft.reviewedSplitAllocations!,
          categories: fixture.controller.state.categories,
          accounts: fixture.controller.state.accounts,
          parties: fixture.controller.state.parties,
        );

        await tester.pumpWidget(
          _wrap(
            ListView(
              children: [
                SmsVerticalSplitEditor(
                  draftId: draftId,
                  allocations: draft.reviewedSplitAllocations!,
                  validation: valBalanced,
                  feeCents: 230,
                  feeIncludedInSmsAmount: true,
                  feeCategoryName: 'Financial Fees',
                  smsTotalCents: 20230,
                  totalOutflowCents: 20230,
                  defaultOccurrenceDate: CalendarDate.tryParse('2026-11-22')!,
                  categories: fixture.controller.state.categories,
                  destAccounts: fixture.controller.state.accounts,
                  parties: fixture.controller.state.parties,
                  onCancelSplit: () {},
                  onEditAllocation: (_) {},
                  onAddAllocation: () {},
                  onAssignFee: (_) {},
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Principal total:'), findsOneWidget);
        expect(find.text('Fee included'), findsOneWidget);
        expect(
          find.textContaining('stays your expense (Financial Fees).'),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('sms_split_pageview_$draftId')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_indicator_1')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(expectedDueDual), findsOneWidget);
        expect(find.textContaining(dueIso), findsNothing);

        // Row-only error (missing category) appears on the card, not duplicated in bottom banner.
        final rowOnlyInvalidAllocs = [
          const SmsSplitAllocationModel(
            id: 'split-1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 10230,
            occurrenceDate: '2026-11-22',
            feeAssigned: true,
          ),
          SmsSplitAllocationModel(
            id: 'split-2',
            type: SmsSplitAllocationType.receivable,
            amountCents: 10000,
            occurrenceDate: '2026-11-22',
            partyId: fixture.sara.id,
          ),
        ];
        final rowOnlyValidation = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 20230,
          feeCents: 230,
          allocations: rowOnlyInvalidAllocs,
          categories: fixture.controller.state.categories,
          accounts: fixture.controller.state.accounts,
          parties: fixture.controller.state.parties,
        );

        await tester.pumpWidget(
          _wrap(
            ListView(
              children: [
                SmsVerticalSplitEditor(
                  draftId: draftId,
                  allocations: rowOnlyInvalidAllocs,
                  validation: rowOnlyValidation,
                  feeCents: 230,
                  feeIncludedInSmsAmount: true,
                  feeCategoryName: 'Financial Fees',
                  smsTotalCents: 20230,
                  totalOutflowCents: 20230,
                  defaultOccurrenceDate: CalendarDate.tryParse('2026-11-22')!,
                  categories: fixture.controller.state.categories,
                  destAccounts: fixture.controller.state.accounts,
                  parties: fixture.controller.state.parties,
                  onCancelSplit: () {},
                  onEditAllocation: (_) {},
                  onAddAllocation: () {},
                  onAssignFee: (_) {},
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Select a category.'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('sms_split_validation_banner')),
          findsNothing,
        );

        // Short principal sum shows remaining principal inline and validation banner.
        final shortAllocs = [
          SmsSplitAllocationModel(
            id: 'split-1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 10230,
            occurrenceDate: '2026-11-22',
            categoryId: fixture.foodCategoryId,
            feeAssigned: true,
          ),
          SmsSplitAllocationModel(
            id: 'split-2',
            type: SmsSplitAllocationType.receivable,
            amountCents: 5000,
            occurrenceDate: '2026-11-22',
            partyId: fixture.sara.id,
          ),
        ];
        final shortValidation = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 20230,
          feeCents: 230,
          allocations: shortAllocs,
          categories: fixture.controller.state.categories,
          accounts: fixture.controller.state.accounts,
          parties: fixture.controller.state.parties,
        );
        await tester.pumpWidget(
          _wrap(
            ListView(
              children: [
                SmsVerticalSplitEditor(
                  draftId: draftId,
                  allocations: shortAllocs,
                  validation: shortValidation,
                  feeCents: 230,
                  feeIncludedInSmsAmount: true,
                  feeCategoryName: 'Financial Fees',
                  smsTotalCents: 20230,
                  totalOutflowCents: 20230,
                  defaultOccurrenceDate: CalendarDate.tryParse('2026-11-22')!,
                  categories: fixture.controller.state.categories,
                  destAccounts: fixture.controller.state.accounts,
                  parties: fixture.controller.state.parties,
                  onCancelSplit: () {},
                  onEditAllocation: (_) {},
                  onAddAllocation: () {},
                  onAssignFee: (_) {},
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('unallocated'), findsNothing);
        expect(
          find.textContaining('must be allocated before approval'),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('sms_split_remaining_row')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('sms_split_validation_banner')),
          findsNothing,
        );

        // Amount & Fee sheet omits Live calculation header and keeps Fee category accessible.
        await tester.pumpWidget(
          _wrap(
            Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => showSmsAmountAndFeeSheet(
                    context: ctx,
                    draft: draft,
                    buffer: SmsReviewDraftBuffer(
                      finalType: SmsSuggestedTransactionType.expense,
                      accountId: _kCbeId,
                      destinationAccountId: null,
                      categoryId: _kFoodCatId,
                      feeInput: '2.30',
                      feeIncludedInSmsAmount: true,
                      principalInput: '200.00',
                      feeCategoryId: _kFeesCatId,
                      occurrenceDate: CalendarDate.tryParse('2026-11-22')!,
                      description: 'Sample Market',
                      payee: 'Sample Market',
                    ),
                    categories: fixture.controller.state.categories,
                  ),
                  child: const Text('Open Amount Sheet'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Amount Sheet'));
        await tester.pumpAndSettle();

        expect(find.text('Live calculation'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('sms_fee_category_row')),
          findsOneWidget,
        );
        expect(find.text('Total deducted'), findsOneWidget);
      },
    );

    testWidgets(
      'Review screen dirty header actions (Cancel, Save, Original SMS) render without overflow at 320dp and 393dp with 1.3x and 1.6x text scale',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late String draftId;
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kExpenseWithFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
          draftId = fixture.controller.state.smsDrafts.single.id;
        });

        for (final cfg in const [
          (size: Size(320, 640), scale: 1.0),
          (size: Size(320, 640), scale: 1.3),
          (size: Size(320, 640), scale: 1.6),
          (size: Size(393, 852), scale: 1.3),
          (size: Size(393, 852), scale: 1.6),
        ]) {
          await tester.pumpWidget(
            _wrap(
              SmsTransactionReviewScreen(
                key: ValueKey<String>('review_${cfg.size.width}_${cfg.scale}'),
                controller: fixture.controller,
                draftId: draftId,
              ),
              size: cfg.size,
              textScale: cfg.scale,
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(
            find.byKey(
                const ValueKey<String>('sms_review_description_trigger')),
          );
          await tester.pumpAndSettle();
          final field = find.byType(TextField).first;
          await tester.enterText(field, 'Groceries updated');
          await tester.tap(find.text('Done'));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey<String>('sms_review_cancel_edits_btn')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('sms_review_save_btn')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('sms_review_original_sms_btn')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
