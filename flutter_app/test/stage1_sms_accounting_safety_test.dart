import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_sms_split_carousel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

/// All SMS bodies, masked numbers, balances, timestamps, and references in this
/// test suite are strictly synthetic and anonymized.

Future<
    ({
      AppDatabase db,
      DriftFinanceRepository repo,
      FinanceController controller,
      PartyModel sara,
      String expenseCategoryId,
      String feeCategoryId,
    })> _createDbFixture({WidgetTester? tester}) async {
  Future<
      ({
        AppDatabase db,
        DriftFinanceRepository repo,
        FinanceController controller,
        PartyModel sara,
        String expenseCategoryId,
        String feeCategoryId,
      })> build() async {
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
    final expenseCats = controller.state.categories
        .where((c) => c.type == 'expense' && !c.isArchived)
        .toList();
    final expenseCatId = expenseCats.first.id;
    final feeCatId = expenseCats
        .firstWhere(
          (c) => c.name.toLowerCase().contains('fee'),
          orElse: () => expenseCats.first,
        )
        .id;
    return (
      db: db,
      repo: repo,
      controller: controller,
      sara: sara!,
      expenseCategoryId: expenseCatId,
      feeCategoryId: feeCatId,
    );
  }

  final fixture =
      tester != null ? (await tester.runAsync(build))! : await build();
  addTearDown(() async {
    if (tester != null) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
      }
      fixture.controller.dispose();
      await tester.runAsync(
        () => fixture.db.close().timeout(const Duration(seconds: 10)),
      );
    } else {
      fixture.controller.dispose();
      await fixture.db.close().timeout(const Duration(seconds: 10));
    }
  });
  return fixture;
}

Future<void> _pumpReviewScreen(
  WidgetTester tester, {
  required FinanceController controller,
  required String draftId,
  bool startInSingleDraftReview = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: DaywellTheme.light,
      home: FinanceSmsDraftsSheet(
        controller: controller,
        presentationMode: FinanceSmsDraftsPresentationMode.fullScreen,
        initialInspectDraftId: draftId,
        startInSingleDraftReview: startInSingleDraftReview,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectEntryBalanced(
  String entryId,
  List<PostingModel> allPostings,
) {
  final postings = allPostings.where((p) => p.entryId == entryId).toList();
  expect(postings, isNotEmpty, reason: 'Entry $entryId must have postings');
  var debits = 0;
  var credits = 0;
  for (final p in postings) {
    expect(p.amountCents, greaterThan(0));
    if (p.direction == PostingDirection.debit) {
      debits += p.amountCents;
    } else {
      credits += p.amountCents;
    }
  }
  expect(
    debits,
    credits,
    reason: 'Entry $entryId must balance (debits=$debits, credits=$credits)',
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  final syntheticNow = DateTime.utc(2026, 11, 15, 10, 0);

  group('Stage 1 — Principal, Fee Basis & Parser Correctness', () {
    test('1. ETB 70 principal + ETB 1 fee = ETB 71 total (fee-inclusive)', () {
      const sms = 'You have transferred ETB 71.00 to Cafe Corner (0911000011) '
          'on 15/11/2026 09:00:00. The service fee is ETB 1.00. '
          'Total paid is ETB 71.00. Your transaction number is SYNTB71INC.';

      final outcome = FinanceSmsParsers.parseTelebirrSms(
        sms,
        receivedAtUtc: syntheticNow,
      );
      expect(outcome.isIgnoredNonTransactional, isFalse);
      final draft = outcome.draft!;
      expect(draft.principalCents, 7000);
      expect(draft.totalFeesCents, 100);
      expect(draft.totalAmountCents, 7100);
      expect(draft.hasAmountMismatch, isFalse);
      expect(
        FinanceSmsParsers.classifySourceSmsFeeBasis(draft),
        SmsFeeBasis.includedInSmsTotal,
      );

      final resolved = FinanceSmsParsers.resolveReviewedFeeAndPrincipal(
        draft: draft,
        feeIncludedInSmsAmount: true,
      );
      expect(resolved.valid, isTrue);
      expect(resolved.principalCents, 7000);
      expect(resolved.feeCents, 100);
      expect(resolved.totalOutflowCents, 7100);
      expect(resolved.differsFromSmsTotal, isFalse);
      expect(resolved.smsTotalCents, 7100);
    });

    test(
        '2. ETB 71 principal + ETB 1 additional fee = ETB 72 total (charged on top)',
        () {
      const sms = 'You have transferred ETB 71.00 to Cafe Corner (0911000011) '
          'on 15/11/2026 09:05:00. The service fee is ETB 1.00. '
          'Total paid is ETB 72.00. Your transaction number is SYNTB72TOP.';

      final outcome = FinanceSmsParsers.parseTelebirrSms(
        sms,
        receivedAtUtc: syntheticNow,
      );
      final draft = outcome.draft!;
      expect(draft.principalCents, 7100);
      expect(draft.totalFeesCents, 100);
      expect(draft.totalAmountCents, 7200);
      expect(draft.hasAmountMismatch, isFalse);
      expect(
        FinanceSmsParsers.classifySourceSmsFeeBasis(draft),
        SmsFeeBasis.chargedOnTop,
      );

      final resolved = FinanceSmsParsers.resolveReviewedFeeAndPrincipal(
        draft: draft,
        feeIncludedInSmsAmount: false,
      );
      expect(resolved.valid, isTrue);
      expect(resolved.principalCents, 7100);
      expect(resolved.feeCents, 100);
      expect(resolved.totalOutflowCents, 7200);
      expect(resolved.differsFromSmsTotal, isFalse);
    });

    testWidgets(
      '3. Fee-inclusive mode stays checked while editing Principal (ETB) and warns on mismatch',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fixture = await _createDbFixture(tester: tester);
        late String draftId;
        await tester.runAsync(() async {
          const sms =
              'You have transferred ETB 71.00 to Cafe Corner (0911000011) '
              'on 15/11/2026 09:10:00. The service fee is ETB 1.00. '
              'Total paid is ETB 71.00. Your transaction number is SYNTBED71.';
          final imported = await fixture.controller.importSmsMessages(
            rawMessages: const [sms],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: syntheticNow,
          );
          draftId = imported!.importedDrafts.single.id;
        });

        await _pumpReviewScreen(
          tester,
          controller: fixture.controller,
          draftId: draftId,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_amount_trigger')),
        );
        await tester.pumpAndSettle();

        final modeControlBefore = tester.widget<DaywellSegmentedControl<bool>>(
          find.byType(DaywellSegmentedControl<bool>),
        );
        expect(modeControlBefore.selectedValue, isTrue);

        final principalField = find.descendant(
          of: find.byKey(
            const ValueKey<String>('sms_fee_sheet_principal_field'),
          ),
          matching: find.byType(TextFormField),
        );
        await tester.ensureVisible(principalField);
        await tester.enterText(principalField, '65.00');
        await tester.pumpAndSettle();

        // Must NOT silently flip feeIncludedInSmsAmount to false.
        final modeControlAfter = tester.widget<DaywellSegmentedControl<bool>>(
          find.byType(DaywellSegmentedControl<bool>),
        );
        expect(modeControlAfter.selectedValue, isTrue);
        expect(
          find.text('Principal + fee differs from the SMS total (71.00 ETB).'),
          findsOneWidget,
        );

        // Domain resolver marks differsFromSmsTotal when 65 + 1 != 71.
        final draft = fixture.controller.state.smsDrafts.single;
        final manualRes = FinanceSmsParsers.resolveReviewedFeeAndPrincipal(
          draft: draft,
          reviewedPrincipalCents: 6500,
          reviewedFeeCents: 100,
          feeIncludedInSmsAmount: true,
        );
        expect(manualRes.valid, isTrue);
        expect(manualRes.principalCents, 6500);
        expect(manualRes.feeCents, 100);
        expect(manualRes.totalOutflowCents, 6600);
        expect(manualRes.differsFromSmsTotal, isTrue);
        expect(manualRes.smsTotalCents, 7100);
      },
    );

    testWidgets(
      '4. Manually entering a fee on an ambiguous debit SMS fails closed until explicit choice',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fixture = await _createDbFixture(tester: tester);
        late FinanceSmsDraftModel draft;
        await tester.runAsync(() async {
          const sms =
              'You have transferred ETB 71.00 to Corner Shop (0911000022) '
              'on 15/11/2026 09:20:00. Your transaction number is SYNTBAMB71.';
          final imported = await fixture.controller.importSmsMessages(
            rawMessages: const [sms],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: syntheticNow,
          );
          draft = imported!.importedDrafts.single;
        });

        expect(
          FinanceSmsParsers.classifySourceSmsFeeBasis(draft),
          SmsFeeBasis.ambiguous,
        );

        final unconfirmed = FinanceSmsParsers.resolveReviewedFeeAndPrincipal(
          draft: draft,
          reviewedFeeCents: 100,
          feeIncludedInSmsAmount: false,
          feeModeExplicitlyChosen: false,
        );
        expect(unconfirmed.valid, isFalse);

        await _pumpReviewScreen(
          tester,
          controller: fixture.controller,
          draftId: draft.id,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_amount_trigger')),
        );
        await tester.pumpAndSettle();

        final feeField = find.descendant(
          of: find.byKey(const ValueKey<String>('sms_fee_sheet_fee_field')),
          matching: find.byType(TextFormField),
        );
        await tester.ensureVisible(feeField);
        await tester.enterText(feeField, '1.00');
        await tester.pumpAndSettle();

        // Explicit choice must be required (neither option selected) and Done must fail closed.
        expect(find.text('Included in SMS total'), findsOneWidget);
        expect(find.text('Charged on top'), findsOneWidget);
        expect(
          tester
              .widget<DaywellSegmentedControl<bool>>(
                find.byType(DaywellSegmentedControl<bool>),
              )
              .selectedValue,
          isNull,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_fee_sheet_done_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Amount & Fee'), findsOneWidget);

        // Choosing "Included in SMS total" resolves to 70.00 principal + 1.00 fee = 71.00.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('sms_fee_mode_included')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_fee_mode_included')),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<DaywellSegmentedControl<bool>>(
                find.byType(DaywellSegmentedControl<bool>),
              )
              .selectedValue,
          isTrue,
        );
        final principalField = find.descendant(
          of: find.byKey(
            const ValueKey<String>('sms_fee_sheet_principal_field'),
          ),
          matching: find.byType(TextFormField),
        );
        expect(
          tester.widget<TextFormField>(principalField).controller?.text,
          '70.00',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_fee_sheet_done_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Amount & Fee'), findsNothing);
      },
    );

    test(
        '10. Telebirr extracts service fee, VAT, and Disaster Recovery without double-counting; BOA & CBE preserved',
        () {
      const telebirrSms =
          'You have transferred ETB 1,012.00 to Test Merchant (0911000033) '
          'on 15/11/2026 09:30:00. Service charge of ETB 10.00, '
          'VAT(15%) of ETB 1.50 and Disaster Recovery Fund of ETB 0.50. '
          'Total debited ETB 1,012.00. Your transaction number is SYNTBDRF1.';
      final tb = FinanceSmsParsers.parseTelebirrSms(
        telebirrSms,
        receivedAtUtc: syntheticNow,
      ).draft!;
      expect(tb.principalCents, 100000);
      expect(tb.serviceFeeCents, 1000);
      expect(tb.vatCents, 150);
      expect(tb.otherChargesCents, 50);
      expect(tb.totalFeesCents, 1200);
      expect(tb.totalAmountCents, 101200);
      expect(tb.hasAmountMismatch, isFalse);

      const cbeSms =
          'Dear Customer, your account 1****2345 has been debited with ETB 1,000.00. '
          'Service charge of ETB 10.00, VAT(15%) of ETB 1.50 and '
          'Disaster Recovery(5%) of ETB 0.50 with total of ETB 1,012.00. '
          'Your current balance is ETB 4,988.00.';
      final cbe = FinanceSmsParsers.parseCbeSms(
        cbeSms,
        receivedAtUtc: syntheticNow,
      ).draft!;
      expect(cbe.principalCents, 100000);
      expect(cbe.totalFeesCents, 1200);
      expect(cbe.totalAmountCents, 101200);

      const boaSms =
          'Your account 1****5678 was debited with ETB 150.00 for Coffee. '
          'Available Balance: ETB 19,850.00. '
          'https://cs.bankofabyssinia.com/slip/?trx=FT26330SYNBOA1';
      final boa = FinanceSmsParsers.parseBoaSms(
        boaSms,
        receivedAtUtc: syntheticNow,
      ).draft!;
      expect(boa.principalCents, 15000);
      expect(boa.totalFeesCents, 0);
      expect(boa.provider, SmsProvider.boa);
    });

    test(
        '11. Telebirr supports inclusive of / incl. and Total debited / total debit wording',
        () {
      const inclusiveSms =
          'You have transferred ETB 71.00 incl. service fee of ETB 1.00 '
          'to Mini Mart (0911000044) on 15/11/2026 09:40:00. '
          'Total debit ETB 71.00. Your transaction number is SYNTBINCL1.';
      final d1 = FinanceSmsParsers.parseTelebirrSms(
        inclusiveSms,
        receivedAtUtc: syntheticNow,
      ).draft!;
      expect(d1.principalCents, 7000);
      expect(d1.totalFeesCents, 100);
      expect(d1.totalAmountCents, 7100);
      expect(d1.hasAmountMismatch, isFalse);

      const unstatedTotalInclusiveSms =
          'You have transferred ETB 71.00 inclusive of service fee of ETB 1.00 '
          'to Mini Mart (0911000044) on 15/11/2026 09:45:00. '
          'Your transaction number is SYNTBINCL2.';
      final d2 = FinanceSmsParsers.parseTelebirrSms(
        unstatedTotalInclusiveSms,
        receivedAtUtc: syntheticNow,
      ).draft!;
      expect(d2.principalCents, 7000);
      expect(d2.totalFeesCents, 100);
      expect(d2.totalAmountCents, 7100);
      expect(FinanceSmsParsers.resolveFeeIncludedBaseCents(d2), 7100);
    });
  });

  group('Stage 1 — Split Reconciliation & Input Validation', () {
    test(
        '5, 6, 7, 8. Split fee assignment never double-counts 71 + 1 = 72, tracks moves/removals, rejects fee >= split',
        () {
      final initial = FinanceSmsParsers.initializeSmsSplitAllocations(
        totalAmountCents: 7100,
        defaultCategoryId: 'cat-food',
        feeCents: 100,
      );
      expect(initial.every((s) => !s.feeAssigned), isTrue);

      // 5. Unassigned fee fails closed with zeroed personal/total expense (never 7200).
      final unassigned = FinanceSmsParsers.validateSmsSplitAllocations(
        originalCents: 7100,
        feeCents: 100,
        allocations: const [
          SmsSplitAllocationModel(
            id: 's1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 5100,
            categoryId: 'cat-food',
          ),
          SmsSplitAllocationModel(
            id: 's2',
            type: SmsSplitAllocationType.receivable,
            amountCents: 2000,
          ),
        ],
      );
      expect(unassigned.isValid, isFalse);
      expect(unassigned.isFeeAssignmentValid, isFalse);
      expect(unassigned.feeAssignedCount, 0);
      expect(unassigned.personalPrincipalCents, 0);
      expect(unassigned.receivablePrincipalCents, 0);
      expect(unassigned.totalPersonalExpenseCents, 0);

      // Valid assignment on split 1 -> personal 50.00 + fee 1.00 = 51.00; receivable 20.00; total deduction = 71.00.
      final onFirst = FinanceSmsParsers.validateSmsSplitAllocations(
        originalCents: 7100,
        feeCents: 100,
        allocations: const [
          SmsSplitAllocationModel(
            id: 's1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 5100,
            categoryId: 'cat-food',
            feeAssigned: true,
          ),
          SmsSplitAllocationModel(
            id: 's2',
            type: SmsSplitAllocationType.receivable,
            amountCents: 2000,
          ),
        ],
      );
      expect(onFirst.isValid, isTrue);
      expect(onFirst.isFeeAssignmentValid, isTrue);
      expect(onFirst.personalPrincipalCents, 5000);
      expect(onFirst.receivablePrincipalCents, 2000);
      expect(onFirst.feeCents, 100);
      expect(onFirst.totalPersonalExpenseCents, 5100);
      expect(
        onFirst.personalPrincipalCents +
            onFirst.receivablePrincipalCents +
            onFirst.feeCents,
        7100,
      );

      // 6. Moving fee to split 2 preserves exact 7100 deduction and excludes fee from receivable principal.
      final onSecond = FinanceSmsParsers.validateSmsSplitAllocations(
        originalCents: 7100,
        feeCents: 100,
        allocations: const [
          SmsSplitAllocationModel(
            id: 's1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 5000,
            categoryId: 'cat-food',
          ),
          SmsSplitAllocationModel(
            id: 's2',
            type: SmsSplitAllocationType.receivable,
            amountCents: 2100,
            feeAssigned: true,
          ),
        ],
      );
      expect(onSecond.isValid, isTrue);
      expect(onSecond.personalPrincipalCents, 5000);
      expect(onSecond.receivablePrincipalCents, 2000);
      expect(onSecond.feeCents, 100);
      expect(onSecond.totalPersonalExpenseCents, 5100);
      expect(
        onSecond.personalPrincipalCents +
            onSecond.receivablePrincipalCents +
            onSecond.feeCents,
        7100,
      );

      // 7. Removing the fee-carrying split leaves fee unassigned without double-counting.
      final removed = FinanceSmsParsers.removeSmsSplitPortion(
        allocations: const [
          SmsSplitAllocationModel(
            id: 's1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 5100,
            categoryId: 'cat-food',
            feeAssigned: true,
          ),
          SmsSplitAllocationModel(
            id: 's2',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 2000,
            categoryId: 'cat-food',
          ),
        ],
        index: 0,
        targetTotalCents: 7100,
        finalPortionManualOverride: false,
        feeCents: 100,
      );
      final afterRemove = FinanceSmsParsers.validateSmsSplitAllocations(
        originalCents: 7100,
        feeCents: 100,
        allocations: removed.allocations,
      );
      expect(afterRemove.isValid, isFalse);
      expect(afterRemove.isFeeAssignmentValid, isFalse);
      expect(afterRemove.totalPersonalExpenseCents, 0);

      // 8. Split smaller than or equal to assigned fee is rejected with unresolved totals.
      final feeExceeds = FinanceSmsParsers.validateSmsSplitAllocations(
        originalCents: 7100,
        feeCents: 100,
        allocations: const [
          SmsSplitAllocationModel(
            id: 's1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 100,
            categoryId: 'cat-food',
            feeAssigned: true,
          ),
          SmsSplitAllocationModel(
            id: 's2',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 7000,
            categoryId: 'cat-food',
          ),
        ],
      );
      expect(feeExceeds.isValid, isFalse);
      expect(feeExceeds.personalPrincipalCents, 0);
      expect(feeExceeds.totalPersonalExpenseCents, 0);
    });

    testWidgets(
      '9. Invalid/empty/zero split amount input sets inline error, disables Done, and never coerces to 0',
      (WidgetTester tester) async {
        var rows = <SmsSplitAllocationModel>[
          const SmsSplitAllocationModel(
            id: 's1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 5100,
            categoryId: 'cat-food',
            feeAssigned: true,
          ),
          const SmsSplitAllocationModel(
            id: 's2',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 2000,
            categoryId: 'cat-food',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () {
                    showFinanceSmsSplitPortionSheet(
                      context: ctx,
                      draftId: 'syn-split-1',
                      initialIndex: 0,
                      readAllocations: () => rows,
                      readFinalPortionManualOverride: () => false,
                      totalReportedCents: 7100,
                      feeCents: 100,
                      feeCategoryName: 'Bank Fees',
                      defaultOccurrenceDate:
                          CalendarDate(year: 2026, month: 11, day: 15),
                      categoryItems: const [
                        DropdownMenuItem(
                            value: 'cat-food', child: Text('Food')),
                      ],
                      destAccounts: const [],
                      activeParties: const [],
                      onUpdateAllocations: (next,
                          {finalPortionManualOverride}) {
                        rows = next;
                      },
                      onCreateParty: () async => null,
                      onRemovedIndex: (_) {},
                    );
                  },
                  child: const Text('Open Split Sheet'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Split Sheet'));
        await tester.pumpAndSettle();

        final amountInput = find.descendant(
          of: find.byKey(const ValueKey('sheet-split-amt-syn-split-1-s1')),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(amountInput, '0');
        await tester.pumpAndSettle();

        expect(
          find.text('Enter a valid amount greater than zero in ETB.'),
          findsOneWidget,
        );
        expect(rows[0].amountCents, 5100);

        final doneButton = tester.widget<DaywellButton>(
          find.widgetWithText(DaywellButton, 'Done'),
        );
        expect(doneButton.onPressed, isNull);

        await tester.enterText(amountInput, 'abc');
        await tester.pumpAndSettle();
        expect(rows[0].amountCents, 5100);
      },
    );
  });

  group('Stage 1 — Approval Safety, Atomic Pair Dismiss & Accounting Integrity',
      () {
    testWidgets(
      '12. Inline Save & Approve enforces duplicate/pair confirmation dialog without losing edits on Cancel',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fixture = await _createDbFixture(tester: tester);
        final baselineEntryIds =
            fixture.controller.state.journalEntries.map((e) => e.id).toSet();
        late String cbeDraftId;
        await tester.runAsync(() async {
          const cbeMsg =
              'Dear Customer, your account 1****2345 has been debited with ETB 500.00. '
              'Service charge of ETB 5.00. Total debited ETB 505.00. '
              'Your current balance is ETB 24,495.00.';
          const tbMsg =
              'You have received ETB 500.00 from Commercial Bank of Ethiopia '
              'on 2026-11-15 10:00:00. Your transaction number is SYNPAIRTB1.';
          final imported = await fixture.controller.importSmsMessages(
            rawMessages: const [cbeMsg, tbMsg],
            receivedAtUtc: syntheticNow,
          );
          cbeDraftId = imported!.importedDrafts
              .firstWhere((d) => d.provider == SmsProvider.cbe)
              .id;
        });

        await _pumpReviewScreen(
          tester,
          controller: fixture.controller,
          draftId: cbeDraftId,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_description_trigger')),
        );
        await tester.pumpAndSettle();

        final descField = find.descendant(
          of: find.byKey(const ValueKey<String>('sms_text_edit_field')),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(descField, 'Edited description kept on cancel');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_approve_btn')),
        );
        await tester.pumpAndSettle();

        // Confirmation dialog must appear before posting.
        expect(find.text('Possible duplicate or match'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_dup_cancel_btn')),
        );
        await tester.pumpAndSettle();

        // No new entries posted (only baseline opening-balance entries remain);
        // review screen stays open with edits preserved.
        expect(
          fixture.controller.state.journalEntries.map((e) => e.id).toSet(),
          baselineEntryIds,
        );
        expect(
          find.text('Edited description kept on cancel'),
          findsOneWidget,
        );
      },
    );

    test(
        '13. Matched transfer pair cannot be posted twice via repository guard',
        () async {
      final fixture = await _createDbFixture();
      const cbeMsg =
          'Dear Customer, your account 1****2345 has been debited with ETB 1,000.00. '
          'Service charge of ETB 10.00, VAT(15%) of ETB 1.50 and '
          'Disaster Recovery(5%) of ETB 0.50 with total of ETB 1,012.00. '
          'Your current balance is ETB 23,988.00.';
      const tbMsg =
          'You have received ETB 1,000.00 from Commercial Bank of Ethiopia '
          'on 2026-11-15 10:02:00. Your transaction number is SYNPAIRTB2.';
      final imported = await fixture.controller.importSmsMessages(
        rawMessages: const [cbeMsg, tbMsg],
        receivedAtUtc: syntheticNow,
      );
      final cbeDraft = imported!.importedDrafts
          .firstWhere((d) => d.provider == SmsProvider.cbe);
      final tbDraft = imported.importedDrafts
          .firstWhere((d) => d.provider == SmsProvider.telebirr);

      final firstEntry = await fixture.controller.approveSmsDraft(
        draftId: cbeDraft.id,
        finalType: SmsSuggestedTransactionType.transfer,
        finalClassification: SmsApprovalClassification.transfer,
        accountId: 'acc-cbe',
        destinationAccountId: 'acc-telebirr',
        feeCategoryId: fixture.feeCategoryId,
        occurrenceDate: CalendarDate(year: 2026, month: 11, day: 15),
        description: 'CBE to Telebirr synthetic transfer',
      );
      expect(firstEntry, isNotNull);

      // Re-approving the matched counterpart must be rejected cleanly.
      await expectLater(
        () => fixture.repo.approveSmsDraft(
          draftId: tbDraft.id,
          finalType: SmsSuggestedTransactionType.transfer,
          finalClassification: SmsApprovalClassification.transfer,
          accountId: 'acc-telebirr',
          destinationAccountId: 'acc-cbe',
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 15),
          description: 'Duplicate counterpart attempt',
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );
    });

    test(
        '14. Atomic dismissSmsDrafts and restoreSmsDrafts protect all-or-nothing pair Ignore both + Undo',
        () async {
      final fixture = await _createDbFixture();
      const sms1 = 'You have transferred ETB 100.00 to Shop One (0911000051) '
          'on 15/11/2026 10:10:00. Your transaction number is SYNPAIRIG1.';
      const sms2 = 'You have transferred ETB 200.00 to Shop Two (0911000052) '
          'on 15/11/2026 10:11:00. Your transaction number is SYNPAIRIG2.';
      final imported = await fixture.controller.importSmsMessages(
        rawMessages: const [sms1, sms2],
        providerHint: SmsProvider.telebirr,
        receivedAtUtc: syntheticNow,
      );
      final d1 = imported!.importedDrafts[0];
      final d2 = imported.importedDrafts[1];

      // Invalid second ID must fail atomically and leave d1 in needsReview.
      await expectLater(
        () => fixture.repo.dismissSmsDrafts([d1.id, 'missing-draft-id']),
        throwsA(isA<DoubleEntryValidationError>()),
      );
      final stillNeedsReview = await fixture.repo.getSmsDrafts();
      expect(
        stillNeedsReview.firstWhere((d) => d.id == d1.id).status,
        SmsDraftStatus.needsReview,
      );

      // Valid pair dismisses both atomically.
      final dismissed =
          await fixture.controller.dismissSmsDrafts([d1.id, d2.id]);
      expect(dismissed, isNotNull);
      expect(
        dismissed!.every((d) => d.status == SmsDraftStatus.dismissed),
        isTrue,
      );

      // Undo restores both atomically back to needsReview.
      final restored =
          await fixture.controller.restoreSmsDrafts([d1.id, d2.id]);
      expect(restored, isNotNull);
      expect(
        restored!.every((d) => d.status == SmsDraftStatus.needsReview),
        isTrue,
      );
    });

    test(
        '15 & 16. Fees never inflate debt principal, income clamps fee to 0, and all entries balance',
        () async {
      final fixture = await _createDbFixture();
      final occDate = CalendarDate(year: 2026, month: 11, day: 15);

      const expenseSms =
          'You have transferred ETB 71.00 to Cafe Corner (0911000061) '
          'on 15/11/2026 10:20:00. The service fee is ETB 1.00. '
          'Total paid is ETB 71.00. Your transaction number is SYNBALEXP1.';
      const lendSms =
          'You have transferred ETB 505.00 to Sara Tadesse (0911000062) '
          'on 15/11/2026 10:21:00. The service fee is ETB 5.00. '
          'Total paid is ETB 505.00. Your transaction number is SYNBALLND1.';
      const splitSms =
          'You have transferred ETB 71.00 to Shared Lunch (0911000063) '
          'on 15/11/2026 10:22:00. The service fee is ETB 1.00. '
          'Total paid is ETB 71.00. Your transaction number is SYNBALSPL1.';
      const incomeSms = 'You have received ETB 250.00 from Client Synthetic '
          'on 2026-11-15 10:25:00. Your transaction number is SYNBALINC1.';

      final imported = await fixture.controller.importSmsMessages(
        rawMessages: const [expenseSms, lendSms, splitSms, incomeSms],
        providerHint: SmsProvider.telebirr,
        receivedAtUtc: syntheticNow,
      );
      final byRef = {
        for (final d in imported!.importedDrafts) d.transactionReference!: d,
      };

      final expEntry = await fixture.controller.approveSmsDraft(
        draftId: byRef['SYNBALEXP1']!.id,
        finalType: SmsSuggestedTransactionType.expense,
        finalClassification: SmsApprovalClassification.expense,
        accountId: 'acc-telebirr',
        categoryId: fixture.expenseCategoryId,
        feeCategoryId: fixture.feeCategoryId,
        occurrenceDate: occDate,
        description: 'Synthetic fee-inclusive cafe expense',
      );
      expect(expEntry, isNotNull);

      final lendEntry = await fixture.controller.approveSmsDraft(
        draftId: byRef['SYNBALLND1']!.id,
        finalType: SmsSuggestedTransactionType.expense,
        finalClassification: SmsApprovalClassification.lend,
        accountId: 'acc-telebirr',
        partyId: fixture.sara.id,
        feeCategoryId: fixture.feeCategoryId,
        occurrenceDate: occDate,
        description: 'Synthetic lend to Sara with fee',
      );
      expect(lendEntry, isNotNull);
      final lentDebt = fixture.controller.state.debts.single;
      // Debt principal must strictly exclude the ETB 5.00 transfer fee.
      expect(lentDebt.principalCents, 50000);

      final splitEntry = await fixture.controller.approveSmsDraft(
        draftId: byRef['SYNBALSPL1']!.id,
        finalType: SmsSuggestedTransactionType.expense,
        finalClassification: SmsApprovalClassification.expense,
        accountId: 'acc-telebirr',
        feeCategoryId: fixture.feeCategoryId,
        occurrenceDate: occDate,
        description: 'Synthetic split lunch with fee',
        splitAllocations: [
          SmsSplitAllocationModel(
            id: 's1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 5100,
            categoryId: fixture.expenseCategoryId,
            feeAssigned: true,
          ),
          SmsSplitAllocationModel(
            id: 's2',
            type: SmsSplitAllocationType.receivable,
            amountCents: 2000,
            partyId: fixture.sara.id,
          ),
        ],
      );
      expect(splitEntry, isNotNull);
      // Split receivable debt principal must strictly be 20.00 (no fee added).
      final splitDebt =
          fixture.controller.state.debts.firstWhere((d) => d.id != lentDebt.id);
      expect(splitDebt.principalCents, 2000);

      // Income must clamp any fee override to 0.
      final incEntry = await fixture.controller.approveSmsDraft(
        draftId: byRef['SYNBALINC1']!.id,
        finalType: SmsSuggestedTransactionType.income,
        finalClassification: SmsApprovalClassification.income,
        accountId: 'acc-telebirr',
        occurrenceDate: occDate,
        description: 'Synthetic income fee clamp check',
        feeCentsOverride: 500,
      );
      expect(incEntry, isNotNull);
      final incPostings = fixture.controller.state.postings
          .where((p) => p.entryId == incEntry!.id)
          .toList();
      expect(
        incPostings
            .where((p) => p.direction == PostingDirection.debit)
            .fold<int>(0, (sum, p) => sum + p.amountCents),
        25000,
      );

      // Every approved entry must be strictly balanced in integer cents.
      for (final entry in fixture.controller.state.journalEntries) {
        _expectEntryBalanced(entry.id, fixture.controller.state.postings);
      }
    });
  });
}
