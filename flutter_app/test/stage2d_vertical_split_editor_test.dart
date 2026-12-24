import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/sms_transaction_review_screen.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_sms_split_carousel.dart';
import 'package:personal_management_app/ui/widgets/finance/sms_vertical_split_editor.dart';

import 'support/sqlite_test_helper.dart';

const String _kCbeId = 'acc-cbe';
const String _kTelebirrId = 'acc-telebirr';

// Synthetic anonymized SMS fixtures.
const String _kExpenseWithFeeSms =
    'Dear Customer, You have transferred ETB 200.00 to Sample Market on 2026-11-22 10:15:00. '
    'Service charge ETB 2.00 and VAT ETB 0.30. Total amount debited ETB 202.30. '
    'Current Balance is ETB 19,797.70. Ref: FT26330S2DSPL1';

const String _kSimpleExpenseSms =
    'Dear Customer, You have transferred ETB 300.00 to Sample Store on 2026-11-22 11:00:00. '
    'Current Balance is ETB 19,497.70. Ref: FT26330S2DSPL2';

Future<
    ({
      AppDatabase db,
      FinanceController controller,
      PartyModel sara,
      String expenseCategoryId,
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

  final expenseCatId = controller.state.categories
      .firstWhere((c) => !c.isArchived && c.type == 'expense')
      .id;

  return (
    db: db,
    controller: controller,
    sara: sara,
    expenseCategoryId: expenseCatId,
  );
}

Widget _wrap(
  Widget child, {
  Size size = const Size(412, 915),
  double textScale = 1.0,
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
        viewInsets: viewInsets,
      ),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 2D — Vertical Split Editor & Final SMS UI Cleanup', () {
    testWidgets(
      '1–5. Review screen uses SmsVerticalSplitEditor (not carousel), rejects zero-value initial split, and displays multiple allocations vertically',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kSimpleExpenseSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5),
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('sms_review_split_toggle_row')),
          150,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_split_toggle_row')),
        );
        await tester.pumpAndSettle();

        // Trying to save empty/zero amount fails and creates no 0.00 placeholder.
        await tester.enterText(
          find.byKey(const ValueKey<String>('sms_split_sheet_amount_field')),
          '0',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_save_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('sms_split_sheet_error_banner')),
          findsOneWidget,
        );

        // Save valid second allocation (100.00 -> splits into 200.00 + 100.00).
        await tester.enterText(
          find.byKey(const ValueKey<String>('sms_split_sheet_amount_field')),
          '100',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('sms_split_sheet_desc_field')),
          'Coffee share',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_save_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(SmsVerticalSplitEditor), findsOneWidget);
        expect(find.byType(FinanceSmsSplitCarousel), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('sms_review_split_parent_summary')),
          findsOneWidget,
        );
        expect(find.text('Split transaction · 2 allocations'), findsOneWidget);
        // Trailing chevron replaces redundant 'Edit' subtitle on standard rows.
        expect(find.text('Edit'), findsNothing);
        expect(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-2')),
          findsOneWidget,
        );
        expect(find.text('Coffee share'), findsOneWidget);
        // Compact reconciliation summary toggle is rendered collapsed by default.
        expect(
          find.byKey(const ValueKey<String>('sms_split_reconciliation_toggle')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '3–4, 6–7. Adding, editing, and removing allocations do not silently redistribute, show unallocated remaining, offer Undo, and block approval until balanced',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final baselineEntryIds =
            fixture.controller.state.journalEntries.map((e) => e.id).toSet();
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kSimpleExpenseSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5),
          );
          final imported = fixture.controller.state.smsDrafts.single;
          await fixture.controller.updateSmsDraftReview(
            draftId: imported.id,
            reviewedSplitAllocations: [
              SmsSplitAllocationModel(
                id: 'split-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 10000,
                occurrenceDate: '2026-11-22',
                categoryId: fixture.expenseCategoryId,
                description: 'Groceries',
              ),
              SmsSplitAllocationModel(
                id: 'split-2',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 12000,
                occurrenceDate: '2026-11-22',
                categoryId: fixture.expenseCategoryId,
                description: 'Supplies',
              ),
              SmsSplitAllocationModel(
                id: 'split-3',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 8000,
                occurrenceDate: '2026-11-22',
                categoryId: fixture.expenseCategoryId,
                description: 'Snacks',
              ),
            ],
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Remove Snacks (80.00) -> 220.00 remains allocated, 80.00 unallocated.
        await tester.scrollUntilVisible(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-3')),
          150,
        );
        await tester.tap(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-3')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_remove_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Split transaction · 2 allocations'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('sms_split_remaining_row')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('sms_split_undo_banner')),
          findsOneWidget,
        );

        // Approval is blocked while unallocated amount remains.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_approve_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          fixture.controller.state.journalEntries.map((e) => e.id).toSet(),
          baselineEntryIds,
        );

        // Undo restores Snacks and balances back to 300.00.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('sms_split_undo_banner')),
          -150,
        );
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(find.text('Split transaction · 3 allocations'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('sms_split_remaining_row')),
          findsNothing,
        );
      },
    );

    testWidgets(
      '8–11. Fee-inclusive / fee-on-top reconciliation keeps fees personal, and removing fee-assigned allocation requires explicit reassignment',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kExpenseWithFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
          final imported = fixture.controller.state.smsDrafts.single;
          await fixture.controller.updateSmsDraftReview(
            draftId: imported.id,
            reviewedSplitAllocations: [
              SmsSplitAllocationModel(
                id: 'split-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 10230,
                occurrenceDate: '2026-11-22',
                categoryId: fixture.expenseCategoryId,
                description: 'My groceries',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'split-2',
                type: SmsSplitAllocationType.receivable,
                amountCents: 6000,
                occurrenceDate: '2026-11-22',
                partyId: fixture.sara.id,
                description: 'Sara lunch',
              ),
              SmsSplitAllocationModel(
                id: 'split-3',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 4000,
                occurrenceDate: '2026-11-22',
                categoryId: fixture.expenseCategoryId,
                description: 'Taxi',
              ),
            ],
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('personal expense'), findsWidgets);
        // Compact reconciliation summary starts collapsed and expands on tap.
        expect(find.text('Original SMS amount'), findsNothing);
        final reconToggle = find
            .byKey(const ValueKey<String>('sms_split_reconciliation_toggle'));
        await tester.ensureVisible(reconToggle);
        await tester.pumpAndSettle();
        await tester.tap(reconToggle);
        await tester.pumpAndSettle();
        expect(find.text('Original SMS amount'), findsOneWidget);
        expect(find.text('Total deducted'), findsOneWidget);

        // Remove fee-assigned allocation -> remaining rows prompt explicit reassignment.
        await tester.scrollUntilVisible(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-1')),
          150,
        );
        await tester.tap(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-1')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_remove_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('sms_split_assign_fee_split-3')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('sms_split_validation_banner')),
          findsOneWidget,
        );

        // Domain invariant: fee assignment never increases receivable principal.
        final val = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 20230,
          feeCents: 230,
          allocations: [
            SmsSplitAllocationModel(
              id: 'a1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 10000,
              categoryId: fixture.expenseCategoryId,
            ),
            SmsSplitAllocationModel(
              id: 'a2',
              type: SmsSplitAllocationType.receivable,
              amountCents: 10230,
              partyId: fixture.sara.id,
              feeAssigned: true,
            ),
          ],
        );
        expect(val.receivablePrincipalCents, 10000);
        expect(val.feeCents, 230);
        expect(val.totalPersonalExpenseCents, 10230);
      },
    );

    testWidgets(
      '12. One ordinary personal-expense allocation remaining automatically turns split off and preserves its data',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kSimpleExpenseSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5),
          );
          final imported = fixture.controller.state.smsDrafts.single;
          await fixture.controller.updateSmsDraftReview(
            draftId: imported.id,
            reviewedSplitAllocations: [
              SmsSplitAllocationModel(
                id: 'split-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 22000,
                occurrenceDate: '2026-11-22',
                categoryId: fixture.expenseCategoryId,
                description: 'Kept groceries',
              ),
              SmsSplitAllocationModel(
                id: 'split-2',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 8000,
                occurrenceDate: '2026-11-22',
                categoryId: fixture.expenseCategoryId,
                description: 'Removed item',
              ),
            ],
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-2')),
          150,
        );
        await tester.tap(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-2')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_remove_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(SmsVerticalSplitEditor), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('sms_split_auto_collapse_banner')),
          findsOneWidget,
        );
        expect(find.text('Kept groceries'), findsWidgets);
        expect(find.textContaining('220.00'), findsWidgets);
      },
    );

    testWidgets(
      '13. One receivable allocation remaining keeps its purpose and requires explicit resolution before approval',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final baselineEntryIds =
            fixture.controller.state.journalEntries.map((e) => e.id).toSet();
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kSimpleExpenseSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5),
          );
          final imported = fixture.controller.state.smsDrafts.single;
          await fixture.controller.updateSmsDraftReview(
            draftId: imported.id,
            reviewedSplitAllocations: [
              SmsSplitAllocationModel(
                id: 'split-1',
                type: SmsSplitAllocationType.receivable,
                amountCents: 30000,
                occurrenceDate: '2026-11-22',
                partyId: fixture.sara.id,
                description: 'Loan to Sara',
              ),
              SmsSplitAllocationModel(
                id: 'split-2',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 5000,
                occurrenceDate: '2026-11-22',
                categoryId: fixture.expenseCategoryId,
                description: 'Extra',
              ),
            ],
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-2')),
          150,
        );
        await tester.tap(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-2')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_remove_btn')),
        );
        await tester.pumpAndSettle();

        // Remains in split editor with explicit Switch to Lend banner.
        expect(find.byType(SmsVerticalSplitEditor), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('sms_split_single_special_banner')),
          findsOneWidget,
        );
        expect(find.text('Switch to Lend'), findsOneWidget);

        // Approval is blocked until resolved explicitly.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_approve_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          fixture.controller.state.journalEntries.map((e) => e.id).toSet(),
          baselineEntryIds,
        );

        // Explicit Switch to Lend preserves person and amount.
        await tester.tap(find.text('Switch to Lend'));
        await tester.pumpAndSettle();
        expect(find.byType(SmsVerticalSplitEditor), findsNothing);
        expect(
          find.text('${draft.provider.displayName} · Lend'),
          findsOneWidget,
        );
        expect(find.text('Sara Tadesse'), findsOneWidget);
      },
    );

    testWidgets(
      '14. One transfer allocation remaining keeps its purpose and requires explicit resolution before approval',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final baselineEntryIds =
            fixture.controller.state.journalEntries.map((e) => e.id).toSet();
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kSimpleExpenseSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5),
          );
          final imported = fixture.controller.state.smsDrafts.single;
          await fixture.controller.updateSmsDraftReview(
            draftId: imported.id,
            reviewedSplitAllocations: [
              const SmsSplitAllocationModel(
                id: 'split-1',
                type: SmsSplitAllocationType.transfer,
                amountCents: 30000,
                occurrenceDate: '2026-11-22',
                destinationAccountId: _kTelebirrId,
                description: 'Top up Telebirr',
              ),
              SmsSplitAllocationModel(
                id: 'split-2',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 5000,
                occurrenceDate: '2026-11-22',
                categoryId: fixture.expenseCategoryId,
                description: 'Extra',
              ),
            ],
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-2')),
          150,
        );
        await tester.tap(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-2')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_remove_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(SmsVerticalSplitEditor), findsOneWidget);
        expect(find.text('Switch to Transfer'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_approve_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          fixture.controller.state.journalEntries.map((e) => e.id).toSet(),
          baselineEntryIds,
        );

        await tester.tap(find.text('Switch to Transfer'));
        await tester.pumpAndSettle();
        expect(find.byType(SmsVerticalSplitEditor), findsNothing);
        expect(
          find.text('${draft.provider.displayName} · Transfer'),
          findsOneWidget,
        );
        expect(find.text('Telebirr 0001'), findsOneWidget);
      },
    );

    testWidgets(
      '15–18. Cancel discards split edits, and editor renders cleanly at 320dp, 960dp wide embedded, keyboard insets, and 1.6x text scale',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kExpenseWithFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
          final imported = fixture.controller.state.smsDrafts.single;
          await fixture.controller.updateSmsDraftReview(
            draftId: imported.id,
            reviewedSplitAllocations: [
              SmsSplitAllocationModel(
                id: 'split-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 12230,
                occurrenceDate: '2026-11-22',
                categoryId: fixture.expenseCategoryId,
                description: 'Market',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'split-2',
                type: SmsSplitAllocationType.receivable,
                amountCents: 8000,
                occurrenceDate: '2026-11-22',
                partyId: fixture.sara.id,
                description: 'Sara share',
              ),
            ],
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        // 393x852 with 1.0x text scale.
        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
            size: const Size(393, 852),
            textScale: 1.0,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SmsVerticalSplitEditor), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 360x800 + 1.3x text scale + keyboard inset inside allocation sheet.
        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
            size: const Size(360, 800),
            textScale: 1.3,
            viewInsets: const EdgeInsets.only(bottom: 240),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SmsVerticalSplitEditor), findsOneWidget);
        final splitRow1 =
            find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-1'));
        await tester.ensureVisible(splitRow1);
        await tester.pumpAndSettle();
        await tester.tap(splitRow1);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('sms_split_sheet_pinned_footer')),
          findsOneWidget,
        );
        expect(
          find.ancestor(
            of: find.byKey(const ValueKey<String>('sms_split_sheet_save_btn')),
            matching: find.byType(ListView),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_cancel_btn')),
        );
        await tester.pumpAndSettle();

        // 320dp + 1.6x text scale + 240px keyboard inset.
        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
            size: const Size(320, 720),
            textScale: 1.6,
            viewInsets: const EdgeInsets.only(bottom: 240),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SmsVerticalSplitEditor), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 960dp wide embedded workspace mode.
        await tester.pumpWidget(
          _wrap(
            FinanceSmsDraftsSheet(
              controller: fixture.controller,
              presentationMode: FinanceSmsDraftsPresentationMode.embedded,
            ),
            size: const Size(960, 800),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(ValueKey<String>('sms_inbox_row_${draft.id}')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SmsVerticalSplitEditor), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Cancel split triggers dirty Cancel button discarding split changes back to baseline.
        await tester.tap(find.text('Cancel split'));
        await tester.pumpAndSettle();
        expect(find.byType(SmsVerticalSplitEditor), findsNothing);
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_cancel_edits_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SmsVerticalSplitEditor), findsOneWidget);
      },
    );

    test(
      'Unit: nextSmsSplitAllocationId avoids collisions after removal',
      () {
        const rows = [
          SmsSplitAllocationModel(
            id: 'split-1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 10000,
          ),
          SmsSplitAllocationModel(
            id: 'split-4',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 5000,
          ),
        ];
        expect(nextSmsSplitAllocationId(rows), 'split-5');
        expect(
          CalendarDate.tryParse('2026-11-22'),
          isNotNull,
        );
      },
    );
  });
}
