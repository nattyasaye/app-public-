import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/sms_transaction_review_screen.dart';
import 'package:personal_management_app/ui/widgets/finance/sms_vertical_split_editor.dart';

import 'support/sqlite_test_helper.dart';

const String _kCbeId = 'acc-cbe';
const String _kFoodCatId = 'cat-food';
const String _kTransportCatId = 'cat-transport';
const String _kFeeSms =
    'Dear Customer, your account 1****5678 has been debited with ETB 300.00 '
    'to Sample Cafe. Service charge ETB 2.00 and VAT(15%) of ETB 0.30. '
    'Total debited ETB 302.30. On 22/11/2026 10:20:00. '
    'Your current balance is ETB 9,697.70. '
    'https://apps.cbe.com.et:100/?id=FT26326SPLIT1';
const String _kNoFeeSms =
    'Dear Customer, your account 1****5678 has been debited with ETB 300.00 '
    'to Corner Market. On 22/11/2026 11:05:00. '
    'Your current balance is ETB 9,397.70. '
    'https://apps.cbe.com.et:100/?id=FT26326SPLIT2';

Widget _wrap(
  Widget child, {
  Size size = const Size(393, 852),
  double textScale = 1.0,
  EdgeInsets viewInsets = EdgeInsets.zero,
  bool dark = false,
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: size,
      textScaler: TextScaler.linear(textScale),
      viewInsets: viewInsets,
    ),
    child: MaterialApp(
      theme: dark ? DaywellTheme.dark : DaywellTheme.light,
      home: child,
    ),
  );
}

Future<
    ({
      AppDatabase db,
      FinanceController controller,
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

  await tester.runAsync(() async {
    await db.ensureInitialized();
    await controller.completeSetup([
      AccountModel(
        id: _kCbeId,
        name: 'CBE Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 1000000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
  });

  return (db: db, controller: controller);
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Principal-only SMS split domain helpers (integer cents)', () {
    const feeCents = 230;

    List<SmsSplitAllocationModel> sampleTwoSplits({int ownerIdx = 0}) {
      return FinanceSmsParsers.buildSplitAllocationsFromPrincipals(
        allocations: const [
          SmsSplitAllocationModel(
            id: 'split-1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 0,
            categoryId: _kFoodCatId,
          ),
          SmsSplitAllocationModel(
            id: 'split-2',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 0,
            categoryId: _kTransportCatId,
          ),
        ],
        principalCentsList: const [20000, 10000],
        feeCents: feeCents,
        feeOwnerIndex: ownerIdx,
      );
    }

    test('2-split: editing Split 1 or Split 2 keeps exact integer sum', () {
      final initial = sampleTwoSplits(ownerIdx: 0);

      final editFirst = FinanceSmsParsers.applyPrincipalEditToSplitAllocations(
        allocations: initial,
        editedIndex: 0,
        newPrincipalCents: 17550,
        principalTotalCents: 30000,
        feeCents: feeCents,
      );
      expect(editFirst.error, isNull);
      expect(
        FinanceSmsParsers.extractSplitPrincipalCents(
          editFirst.allocations[0],
          feeCents,
        ),
        17550,
      );
      expect(
        FinanceSmsParsers.extractSplitPrincipalCents(
          editFirst.allocations[1],
          feeCents,
        ),
        12450,
      );

      final editSecond = FinanceSmsParsers.applyPrincipalEditToSplitAllocations(
        allocations: editFirst.allocations,
        editedIndex: 1,
        newPrincipalCents: 12000,
        principalTotalCents: 30000,
        feeCents: feeCents,
      );
      expect(editSecond.error, isNull);
      expect(
        FinanceSmsParsers.extractSplitPrincipalCents(
          editSecond.allocations[0],
          feeCents,
        ),
        18000,
      );
      expect(
        FinanceSmsParsers.extractSplitPrincipalCents(
          editSecond.allocations[1],
          feeCents,
        ),
        12000,
      );
    });

    test('Rejects <= 0 and >= principalTotal values', () {
      final initial = sampleTwoSplits();

      final zero = FinanceSmsParsers.applyPrincipalEditToSplitAllocations(
        allocations: initial,
        editedIndex: 0,
        newPrincipalCents: 0,
        principalTotalCents: 30000,
        feeCents: feeCents,
      );
      expect(zero.error, isNotNull);

      final equal = FinanceSmsParsers.applyPrincipalEditToSplitAllocations(
        allocations: initial,
        editedIndex: 0,
        newPrincipalCents: 30000,
        principalTotalCents: 30000,
        feeCents: feeCents,
      );
      expect(equal.error, isNotNull);

      final over = FinanceSmsParsers.applyPrincipalEditToSplitAllocations(
        allocations: initial,
        editedIndex: 1,
        newPrincipalCents: 35000,
        principalTotalCents: 30000,
        feeCents: feeCents,
      );
      expect(over.error, isNotNull);
    });

    test('3- and 4-split: final split auto-calculates and caps edits > 0', () {
      final fourSplits = FinanceSmsParsers.buildSplitAllocationsFromPrincipals(
        allocations: const [
          SmsSplitAllocationModel(
            id: 'split-1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 0,
            categoryId: _kFoodCatId,
          ),
          SmsSplitAllocationModel(
            id: 'split-2',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 0,
            categoryId: _kTransportCatId,
          ),
          SmsSplitAllocationModel(
            id: 'split-3',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 0,
            categoryId: _kFoodCatId,
          ),
          SmsSplitAllocationModel(
            id: 'split-4',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 0,
            categoryId: _kTransportCatId,
          ),
        ],
        principalCentsList: const [10000, 8000, 7000, 5000],
        feeCents: feeCents,
        feeOwnerIndex: 1,
      );

      final capped = FinanceSmsParsers.applyPrincipalEditToSplitAllocations(
        allocations: fourSplits,
        editedIndex: 2,
        newPrincipalCents: 12000,
        principalTotalCents: 30000,
        feeCents: feeCents,
      );
      expect(capped.error, isNotNull);
      expect(
        FinanceSmsParsers.extractSplitPrincipalCents(
          capped.allocations[0],
          feeCents,
        ),
        10000,
      );

      final ok = FinanceSmsParsers.applyPrincipalEditToSplitAllocations(
        allocations: fourSplits,
        editedIndex: 2,
        newPrincipalCents: 9000,
        principalTotalCents: 30000,
        feeCents: feeCents,
      );
      expect(ok.error, isNull);
      expect(
        FinanceSmsParsers.extractSplitPrincipalCents(
          ok.allocations[3],
          feeCents,
        ),
        3000,
      );
    });

    test('Moving fee ownership never alters any principal amount', () {
      final start = sampleTwoSplits(ownerIdx: 0);
      final moved = FinanceSmsParsers.normalizeSplitFeeOwnership(
        allocations: start,
        feeCents: feeCents,
        preferredOwnerIndex: 1,
      );

      expect(moved.where((a) => a.feeAssigned).length, 1);
      expect(moved[0].feeAssigned, isFalse);
      expect(moved[1].feeAssigned, isTrue);
      expect(
        FinanceSmsParsers.extractSplitPrincipalCents(moved[0], feeCents),
        20000,
      );
      expect(
        FinanceSmsParsers.extractSplitPrincipalCents(moved[1], feeCents),
        10000,
      );
      expect(moved[0].amountCents, 20000);
      expect(moved[1].amountCents, 10230);

      final val = FinanceSmsParsers.validateSmsSplitAllocations(
        originalCents: 30230,
        feeCents: feeCents,
        allocations: moved,
      );
      expect(val.isValid, isTrue);
      expect(val.isFeeAssignmentValid, isTrue);
    });

    test('Removing fee-bearing allocation reassigns fee deterministically', () {
      final three = FinanceSmsParsers.buildSplitAllocationsFromPrincipals(
        allocations: const [
          SmsSplitAllocationModel(
            id: 'split-1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 0,
            categoryId: _kFoodCatId,
          ),
          SmsSplitAllocationModel(
            id: 'split-2',
            type: SmsSplitAllocationType.receivable,
            amountCents: 0,
          ),
          SmsSplitAllocationModel(
            id: 'split-3',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 0,
            categoryId: _kTransportCatId,
          ),
        ],
        principalCentsList: const [12000, 10000, 8000],
        feeCents: feeCents,
        feeOwnerIndex: 1,
      );

      final removed = FinanceSmsParsers.removePrincipalSplitAllocation(
        allocations: three,
        index: 1,
        principalTotalCents: 30000,
        feeCents: feeCents,
      );
      expect(removed.length, 2);
      expect(removed.where((a) => a.feeAssigned).length, 1);
      expect(removed[0].feeAssigned, isTrue);
      expect(
        FinanceSmsParsers.extractSplitPrincipalCents(removed[0], feeCents),
        12000,
      );
      expect(
        FinanceSmsParsers.extractSplitPrincipalCents(removed[1], feeCents),
        18000,
      );
    });

    test('Zero-fee normalization clears feeAssigned flags', () {
      final cleared = FinanceSmsParsers.normalizeSplitFeeOwnership(
        allocations: sampleTwoSplits(ownerIdx: 1),
        feeCents: 0,
      );
      expect(cleared.any((a) => a.feeAssigned), isFalse);
    });
  });

  group('SmsTransactionReviewScreen principal-only split & swipe UI', () {
    testWidgets(
      'Split 2 edit confirmation wording, Cancel vs Confirm, and swipe rail',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
          final imported = fixture.controller.state.smsDrafts.single;
          await fixture.controller.updateSmsDraftReview(
            draftId: imported.id,
            reviewedSplitAllocations: const [
              SmsSplitAllocationModel(
                id: 'split-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 20230,
                occurrenceDate: '2026-11-22',
                categoryId: _kFoodCatId,
                description: 'Lunch',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'split-2',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 10000,
                occurrenceDate: '2026-11-22',
                categoryId: _kTransportCatId,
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

        final pageView = find.byKey(
          ValueKey<String>('sms_split_pageview_${draft.id}'),
        );
        expect(pageView, findsOneWidget);
        expect(find.text('1 of 2'), findsOneWidget);
        expect(find.text('Fee included'), findsOneWidget);
        expect(find.textContaining('Reconcile'), findsNothing);
        expect(find.textContaining('Assign 2.30'), findsNothing);

        // Horizontal swipe moves to Split 2 without popping review screen.
        final pageDrag = -tester.getSize(pageView).width * 0.6;
        await tester.drag(pageView, Offset(pageDrag, 0));
        await tester.pumpAndSettle();
        expect(find.text('2 of 2'), findsOneWidget);
        expect(find.byType(SmsVerticalSplitEditor), findsOneWidget);

        // Tap Split 2 -> verify principal-only label and fee toggle copy.
        final split2Row = find.byKey(
          ValueKey<String>('sms_split_row_${draft.id}_split-2'),
        );
        await tester.ensureVisible(split2Row);
        await tester.pumpAndSettle();
        await tester.tap(split2Row);
        await tester.pumpAndSettle();
        expect(find.text('Principal amount (ETB)'), findsOneWidget);
        expect(find.text('Include transaction fee'), findsOneWidget);
        expect(find.textContaining('incl. your fee'), findsNothing);

        // Change Split 2 to 120.00 -> exact confirmation dialog wording.
        await tester.enterText(
          find.byKey(const ValueKey<String>('sms_split_sheet_amount_field')),
          '120.00',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_save_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Changing Split 2 to 120.00 ETB will update Split 1 to '
            '180.00 ETB so the total equals 300.00 ETB.',
          ),
          findsOneWidget,
        );

        // Cancel restores original amount (100.00) with no partial edit.
        await tester.tap(find.text('Cancel').last);
        await tester.pumpAndSettle();
        final amountField = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(
              const ValueKey<String>('sms_split_sheet_amount_field'),
            ),
            matching: find.byType(TextField),
          ),
        );
        expect(amountField.controller?.text, '100.00');

        // Re-enter 120.00 and Confirm -> updates Split 2 & Split 1 atomically.
        await tester.enterText(
          find.byKey(const ValueKey<String>('sms_split_sheet_amount_field')),
          '120.00',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_save_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();

        // Active card index stays on Split 2 after returning from Edit sheet.
        expect(find.text('2 of 2'), findsOneWidget);
        expect(find.text('120.00 ETB'), findsWidgets);
        expect(find.text('180.00 ETB'), findsWidgets);

        // Verify sole fee owner cannot be turned off directly.
        final indicator0 = find.byKey(
          const ValueKey<String>('sms_split_indicator_0'),
        );
        await tester.ensureVisible(indicator0);
        await tester.pumpAndSettle();
        await tester.tap(indicator0);
        await tester.pumpAndSettle();
        final split1Row = find.byKey(
          ValueKey<String>('sms_split_row_${draft.id}_split-1'),
        );
        await tester.ensureVisible(split1Row);
        await tester.pumpAndSettle();
        await tester.tap(split1Row);
        await tester.pumpAndSettle();
        final feeToggle = find.byKey(
          const ValueKey<String>('sms_split_sheet_fee_toggle'),
        );
        await Scrollable.ensureVisible(
          tester.element(feeToggle),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(feeToggle);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('sms_split_sheet_fee_hint')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Zero-fee SMS hides fee toggle and 3-split final card is read-only',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kNoFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5),
          );
          final imported = fixture.controller.state.smsDrafts.single;
          await fixture.controller.updateSmsDraftReview(
            draftId: imported.id,
            reviewedSplitAllocations: const [
              SmsSplitAllocationModel(
                id: 'split-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 10000,
                occurrenceDate: '2026-11-22',
                categoryId: _kFoodCatId,
                description: 'Item 1',
              ),
              SmsSplitAllocationModel(
                id: 'split-2',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 12000,
                occurrenceDate: '2026-11-22',
                categoryId: _kTransportCatId,
                description: 'Item 2',
              ),
              SmsSplitAllocationModel(
                id: 'split-3',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 8000,
                occurrenceDate: '2026-11-22',
                categoryId: _kFoodCatId,
                description: 'Item 3',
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
            size: const Size(320, 720),
            textScale: 1.4,
            viewInsets: const EdgeInsets.only(bottom: 240),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Fee included'), findsNothing);
        expect(find.byKey(const ValueKey<String>('sms_review_approve_btn')),
            findsOneWidget);
        expect(tester.takeException(), isNull);

        final split3Dot = find.byKey(
          const ValueKey<String>('sms_split_indicator_2'),
        );
        await tester.ensureVisible(split3Dot);
        await tester.pumpAndSettle();
        await tester.tap(split3Dot);
        await tester.pumpAndSettle();
        final split3Row = find.byKey(
          ValueKey<String>('sms_split_row_${draft.id}_split-3'),
        );
        await tester.ensureVisible(split3Row);
        await tester.pumpAndSettle();
        await tester.tap(split3Row);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('sms_split_auto_calculated_box')),
          findsOneWidget,
        );
        expect(find.text('Auto-calculated'), findsWidgets);
        expect(
          find.text('Remaining principal from the other allocations.'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('sms_split_sheet_fee_toggle')),
          findsNothing,
        );
        final sheetScrollable = find
            .descendant(
              of: find.byType(DraggableScrollableSheet),
              matching: find.byType(Scrollable),
            )
            .first;
        final descField = find.byKey(
          const ValueKey<String>('sms_split_sheet_desc_field'),
        );
        await tester.scrollUntilVisible(
          descField,
          120,
          scrollable: sheetScrollable,
        );
        expect(descField, findsOneWidget);
        final categoryRow = find.byKey(
          const ValueKey<String>('sms_split_sheet_category_row'),
        );
        await tester.scrollUntilVisible(
          categoryRow,
          120,
          scrollable: sheetScrollable,
        );
        expect(categoryRow, findsOneWidget);
        expect(tester.takeException(), isNull);

        // Save description change on read-only final split still works.
        await tester.scrollUntilVisible(
          descField,
          -120,
          scrollable: sheetScrollable,
        );
        await tester.pumpAndSettle();
        await tester.enterText(descField, 'Updated final');
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_save_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Updated final'), findsOneWidget);
      },
    );

    testWidgets(
      'Inline validation rejects > principal with exact copy, hides ordinary '
      'mismatch banners, and keeps Account row read-only',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
          final imported = fixture.controller.state.smsDrafts.single;
          await fixture.controller.updateSmsDraftReview(
            draftId: imported.id,
            reviewedSplitAllocations: const [
              SmsSplitAllocationModel(
                id: 'split-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 10230,
                occurrenceDate: '2026-11-22',
                categoryId: _kFoodCatId,
                description: 'Part 1',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'split-2',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 12000,
                occurrenceDate: '2026-11-22',
                categoryId: _kTransportCatId,
                description: 'Part 2',
              ),
              SmsSplitAllocationModel(
                id: 'split-3',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 8000,
                occurrenceDate: '2026-11-22',
                categoryId: _kFoodCatId,
                description: 'Part 3',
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

        // Split-mode parent summary displays parsed principal read-only.
        expect(
          find.byKey(
            const ValueKey<String>('sms_review_split_amount_summary'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('sms_review_amount_trigger')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('sms_split_validation_banner')),
          findsNothing,
        );

        // Open Split 1 and enter > principal total (350.00 > 300.00).
        await tester.tap(
          find.byKey(ValueKey<String>('sms_split_row_${draft.id}_split-1')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('sms_split_sheet_account_row')),
          findsOneWidget,
        );
        expect(find.text('CBE Main'), findsWidgets);

        await tester.enterText(
          find.byKey(const ValueKey<String>('sms_split_sheet_amount_field')),
          '350.00',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_save_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Amount must be less than the available principal.'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('sms_split_sheet_error_banner')),
          findsNothing,
        );

        // Enter value making Split 3 <= 0 (180.00 + 120.00 = 300.00).
        await tester.enterText(
          find.byKey(const ValueKey<String>('sms_split_sheet_amount_field')),
          '180.00',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_save_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'Amount must be less than the available principal',
          ),
          findsOneWidget,
        );

        // Cancel preserves previous valid values (100.00 / 120.00 / 80.00).
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_cancel_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('100.00 ETB'), findsWidgets);
        expect(find.text('120.00 ETB'), findsWidgets);
        final indicator2 = find.byKey(
          const ValueKey<String>('sms_split_indicator_2'),
        );
        await tester.ensureVisible(indicator2);
        await tester.pumpAndSettle();
        await tester.tap(indicator2);
        await tester.pumpAndSettle();
        expect(find.text('80.00 ETB'), findsWidgets);
      },
    );

    testWidgets(
      '4-split horizontal swipe works and Save/Reopen preserves fee ownership '
      'and principal values',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
          final imported = fixture.controller.state.smsDrafts.single;
          await fixture.controller.updateSmsDraftReview(
            draftId: imported.id,
            reviewedSplitAllocations: const [
              SmsSplitAllocationModel(
                id: 'split-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 6230,
                occurrenceDate: '2026-11-22',
                categoryId: _kFoodCatId,
                description: 'One',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'split-2',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 7000,
                occurrenceDate: '2026-11-22',
                categoryId: _kTransportCatId,
                description: 'Two',
              ),
              SmsSplitAllocationModel(
                id: 'split-3',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 8000,
                occurrenceDate: '2026-11-22',
                categoryId: _kFoodCatId,
                description: 'Three',
              ),
              SmsSplitAllocationModel(
                id: 'split-4',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 9000,
                occurrenceDate: '2026-11-22',
                categoryId: _kTransportCatId,
                description: 'Four',
              ),
            ],
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              key: const ValueKey<String>('review_open_1'),
              controller: fixture.controller,
              draftId: draft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 of 4'), findsOneWidget);
        expect(find.text('Max 4 splits'), findsOneWidget);

        final pageView =
            find.byKey(ValueKey<String>('sms_split_pageview_${draft.id}'));
        final pageDrag = -tester.getSize(pageView).width * 0.6;
        await tester.drag(pageView, Offset(pageDrag, 0));
        await tester.pumpAndSettle();
        expect(find.text('2 of 4'), findsOneWidget);

        // Move fee toggle onto Split 2 without changing principals.
        final split2Row = find.byKey(
          ValueKey<String>('sms_split_row_${draft.id}_split-2'),
        );
        await tester.ensureVisible(split2Row);
        await tester.pumpAndSettle();
        await tester.tap(split2Row);
        await tester.pumpAndSettle();
        final feeToggle = find.byKey(
          const ValueKey<String>('sms_split_sheet_fee_toggle'),
        );
        await Scrollable.ensureVisible(
          tester.element(feeToggle),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(feeToggle);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_save_btn')),
        );
        await tester.pumpAndSettle();

        // Active card stays on Split 2.
        expect(find.text('2 of 4'), findsOneWidget);

        // Save edits to SQLite.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_save_btn')),
        );
        bool savePersisted() {
          final current = fixture.controller.state.smsDrafts.single;
          final splits = current.reviewedSplitAllocations;
          return splits != null && splits.length == 4 && splits[1].feeAssigned;
        }

        final watch = Stopwatch()..start();
        while (watch.elapsed < const Duration(seconds: 15)) {
          await tester.pump(const Duration(milliseconds: 25));
          if (savePersisted() &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty) {
            break;
          }
          if (fixture.controller.state.errorMessage != null) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        final savedDraft = fixture.controller.state.smsDrafts.single;
        final savedFlags = savedDraft.reviewedSplitAllocations
            ?.map((a) => '${a.id}:${a.amountCents}:${a.feeAssigned}')
            .join(', ');
        final spinnerCount =
            find.byType(CircularProgressIndicator).evaluate().length;
        expect(
          savePersisted(),
          isTrue,
          reason: 'Save did not persist split fee ownership within '
              '${watch.elapsed.inMilliseconds}ms. '
              'error=${fixture.controller.state.errorMessage}, '
              'spinners=$spinnerCount, splits=[$savedFlags]',
        );
        expect(
          spinnerCount,
          0,
          reason: 'Save spinner remained active after persistence '
              '(${watch.elapsed.inMilliseconds}ms). '
              'error=${fixture.controller.state.errorMessage}, '
              'splits=[$savedFlags]',
        );
        await tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 5),
        );

        // Mount fresh review screen (reopen) and verify persisted values & fee
        // owner.
        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              key: const ValueKey<String>('review_open_2'),
              controller: fixture.controller,
              draftId: draft.id,
            ),
          ),
        );
        await tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 5),
        );

        final reopened = fixture.controller.state.smsDrafts.single;
        final savedSplits = reopened.reviewedSplitAllocations!;
        expect(savedSplits.length, 4);
        expect(savedSplits[0].feeAssigned, isFalse);
        expect(savedSplits[1].feeAssigned, isTrue);
        expect(
          FinanceSmsParsers.extractSplitPrincipalCents(savedSplits[0], 230),
          6000,
        );
        expect(
          FinanceSmsParsers.extractSplitPrincipalCents(savedSplits[1], 230),
          7000,
        );
        expect(
          FinanceSmsParsers.extractSplitPrincipalCents(savedSplits[2], 230),
          8000,
        );
        expect(
          FinanceSmsParsers.extractSplitPrincipalCents(savedSplits[3], 230),
          9000,
        );
      },
    );

    testWidgets(
      'Split-mode More details hides editable fee row, 2-split Split 1 '
      'auto-balances without dialog, indicator dots meet 48dp targets, '
      'and negative/invalid input shows immediate inline error',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
          final imported = fixture.controller.state.smsDrafts.single;
          await fixture.controller.updateSmsDraftReview(
            draftId: imported.id,
            reviewedSplitAllocations: const [
              SmsSplitAllocationModel(
                id: 'split-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 18230,
                occurrenceDate: '2026-11-22',
                categoryId: _kFoodCatId,
                description: 'Lunch',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'split-2',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 12000,
                occurrenceDate: '2026-11-22',
                categoryId: _kTransportCatId,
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
            dark: true,
          ),
        );
        await tester.pumpAndSettle();

        // Indicator dot touch targets must be >= 48x48dp.
        final dot0Size = tester.getSize(
          find.byKey(const ValueKey<String>('sms_split_indicator_0')),
        );
        final dot1Size = tester.getSize(
          find.byKey(const ValueKey<String>('sms_split_indicator_1')),
        );
        expect(dot0Size.width, greaterThanOrEqualTo(48));
        expect(dot0Size.height, greaterThanOrEqualTo(48));
        expect(dot1Size.width, greaterThanOrEqualTo(48));
        expect(dot1Size.height, greaterThanOrEqualTo(48));

        // Expand More details in split mode -> editable fee row must be hidden.
        final outerScrollable = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first;
        final moreDetails = find.byKey(
          const ValueKey<String>('sms_review_more_details_toggle'),
        );
        await tester.scrollUntilVisible(
          moreDetails,
          120,
          scrollable: outerScrollable,
        );
        await tester.tap(moreDetails);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('sms_review_fee_row')),
          findsNothing,
        );

        // Open Split 1, test immediate inline error on negative and non-numeric.
        final split1Row = find.byKey(
          ValueKey<String>('sms_split_row_${draft.id}_split-1'),
        );
        await tester.scrollUntilVisible(
          split1Row,
          -120,
          scrollable: outerScrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(split1Row);
        await tester.pumpAndSettle();
        final amountField = find.byKey(
          const ValueKey<String>('sms_split_sheet_amount_field'),
        );
        await tester.enterText(amountField, '-50');
        await tester.pumpAndSettle();
        expect(
          find.text('Enter a principal amount greater than zero.'),
          findsOneWidget,
        );
        await tester.enterText(amountField, 'abc');
        await tester.pumpAndSettle();
        expect(
          find.text('Enter a principal amount greater than zero.'),
          findsOneWidget,
        );

        // Enter valid Split 1 amount (110.00) -> updates Split 2 to 190.00
        // without showing a confirmation dialog.
        await tester.enterText(amountField, '110.00');
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_split_sheet_save_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Update Split 1?'), findsNothing);
        expect(find.text('110.00 ETB'), findsWidgets);
        expect(find.text('190.00 ETB'), findsWidgets);
        expect(
          find.byKey(const ValueKey<String>('sms_review_approve_btn')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    test(
      '3-split editing Split 1 or Split 2 recalculates Split 3 accurately and '
      'approval creates balanced ledger entries without adding fee to receivable',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        final controller = FinanceController(
          repository: DriftFinanceRepository(db),
        );
        await db.ensureInitialized();
        addTearDown(() async {
          controller.dispose();
          await db.close();
        });

        await controller.completeSetup([
          AccountModel(
            id: _kCbeId,
            name: 'CBE Main',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            currencyCode: 'ETB',
            openingBalanceCents: 1000000,
            openingBalanceDate: '2026-11-01',
          ),
        ]);
        final friend = (await controller.createParty(name: 'Abel'))!;
        final imported = await controller.importSmsMessages(
          rawMessages: const [_kFeeSms],
          receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
        );
        final draft = imported!.importedDrafts.single;

        final base = FinanceSmsParsers.buildSplitAllocationsFromPrincipals(
          allocations: [
            const SmsSplitAllocationModel(
              id: 'split-1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 0,
              occurrenceDate: '2026-11-22',
              categoryId: _kFoodCatId,
              description: 'Meal',
            ),
            SmsSplitAllocationModel(
              id: 'split-2',
              type: SmsSplitAllocationType.receivable,
              amountCents: 0,
              occurrenceDate: '2026-11-22',
              partyId: friend.id,
              description: 'Abel share',
            ),
            const SmsSplitAllocationModel(
              id: 'split-3',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 0,
              occurrenceDate: '2026-11-22',
              categoryId: _kTransportCatId,
              description: 'Cab',
            ),
          ],
          principalCentsList: const [10000, 12000, 8000],
          feeCents: 230,
          feeOwnerIndex: 1,
        );

        final edit1 = FinanceSmsParsers.applyPrincipalEditToSplitAllocations(
          allocations: base,
          editedIndex: 0,
          newPrincipalCents: 11500,
          principalTotalCents: 30000,
          feeCents: 230,
        );
        expect(edit1.error, isNull);
        expect(
          FinanceSmsParsers.extractSplitPrincipalCents(
            edit1.allocations[2],
            230,
          ),
          6500,
        );

        final edit2 = FinanceSmsParsers.applyPrincipalEditToSplitAllocations(
          allocations: edit1.allocations,
          editedIndex: 1,
          newPrincipalCents: 13500,
          principalTotalCents: 30000,
          feeCents: 230,
        );
        expect(edit2.error, isNull);
        expect(
          FinanceSmsParsers.extractSplitPrincipalCents(
            edit2.allocations[2],
            230,
          ),
          5000,
        );

        final entry = await controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.expense,
          accountId: _kCbeId,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 22),
          description: 'Shared bill',
          principalCentsOverride: 30000,
          feeCentsOverride: 230,
          splitAllocations: edit2.allocations,
        );
        expect(entry, isNotNull);

        // Receivable must strictly equal Abel's principal (135.00 ETB), zero fee.
        final debt = controller.state.debts.single;
        expect(debt.principalCents, 13500);
        expect(debt.partyId, friend.id);

        // Account balance decreases by exact principal + fee (302.30 ETB).
        final cbe = controller.state.accounts.firstWhere(
          (a) => a.id == _kCbeId,
        );
        expect(controller.state.getAccountBalanceCents(cbe), 969770);
      },
    );
  });
}
