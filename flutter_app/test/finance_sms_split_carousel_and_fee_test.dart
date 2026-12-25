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

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('FinanceSmsSplitCarousel — UX, Accessibility & Narrow Screens', () {
    final defaultDate = CalendarDate(year: 2026, month: 4, day: 5);
    final categories = [
      TransactionCategoryModel(
        id: 'cat-food',
        name: 'Food',
        type: 'expense',
      ),
      TransactionCategoryModel(
        id: 'cat-transport',
        name: 'Transport',
        type: 'expense',
      ),
    ];
    final destAccounts = [
      AccountModel(
        id: 'acc-tb',
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 0,
        openingBalanceDate: '2026-04-01',
      ),
    ];
    final parties = [
      PartyModel(id: 'party-sara', name: 'Sara'),
    ];

    testWidgets(
      '1. Single split hides carousel arrows and pagination indicators',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinanceSmsSplitCarousel(
                draftId: 'draft-1',
                allocations: const [
                  SmsSplitAllocationModel(
                    id: 's1',
                    type: SmsSplitAllocationType.personalExpense,
                    amountCents: 1200,
                    categoryId: 'cat-food',
                    description: 'Coffee',
                    feeAssigned: true,
                  ),
                ],
                feeCents: 200,
                feeCategoryName: 'Bank Fees',
                finalPortionManualOverride: false,
                sourceAccountName: 'CBE Checking',
                defaultOccurrenceDate: defaultDate,
                categories: categories,
                destAccounts: destAccounts,
                parties: parties,
                selectedIndex: 0,
                onSelectedIndexChanged: (_) {},
                onInspectEdit: (_) {},
                onQuickAssignFee: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Previous split'), findsNothing);
        expect(find.byTooltip('Next split'), findsNothing);
        expect(find.byType(PageView), findsNothing);
        expect(find.text('Coffee'), findsOneWidget);
        expect(find.text('10.00 ETB'), findsOneWidget);
        expect(find.textContaining('+ 2.00 ETB your fee'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Multi-split carousel supports horizontal swipe, Prev/Next 48dp '
      'targets, dot jump, and zero overflow at 320dp + 1.6x text scale',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var selectedIdx = 0;
        int? inspectedIdx;
        int? feeAssignedIdx;
        const splits = [
          SmsSplitAllocationModel(
            id: 's1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 800,
            categoryId: 'cat-food',
            description: 'Groceries share',
            feeAssigned: true,
          ),
          SmsSplitAllocationModel(
            id: 's2',
            type: SmsSplitAllocationType.receivable,
            amountCents: 400,
            partyId: 'party-sara',
            description: 'Sara coffee',
          ),
          SmsSplitAllocationModel(
            id: 's3',
            type: SmsSplitAllocationType.transfer,
            amountCents: 500,
            destinationAccountId: 'acc-tb',
            description: 'Top-up',
          ),
        ];

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              return MaterialApp(
                theme: DaywellTheme.light,
                builder: (ctx, child) => MediaQuery(
                  data: MediaQuery.of(ctx).copyWith(
                    textScaler: const TextScaler.linear(1.6),
                  ),
                  child: child!,
                ),
                home: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: FinanceSmsSplitCarousel(
                      draftId: 'draft-multi',
                      allocations: splits,
                      feeCents: 200,
                      feeCategoryName: 'Bank Fees',
                      finalPortionManualOverride: false,
                      sourceAccountName: 'CBE Checking',
                      defaultOccurrenceDate: defaultDate,
                      categories: categories,
                      destAccounts: destAccounts,
                      parties: parties,
                      selectedIndex: selectedIdx,
                      onSelectedIndexChanged: (i) =>
                          setState(() => selectedIdx = i),
                      onInspectEdit: (i) => inspectedIdx = i,
                      onQuickAssignFee: (i) => feeAssignedIdx = i,
                    ),
                  ),
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Verify 48dp accessible hit targets on Prev/Next buttons.
        final prevSize = tester.getSize(find.byTooltip('Previous split'));
        final nextSize = tester.getSize(find.byTooltip('Next split'));
        expect(prevSize.width, greaterThanOrEqualTo(48));
        expect(prevSize.height, greaterThanOrEqualTo(48));
        expect(nextSize.width, greaterThanOrEqualTo(48));
        expect(nextSize.height, greaterThanOrEqualTo(48));

        expect(find.text('Split 1 of 3'), findsWidgets);
        expect(find.text('6.00 ETB'), findsOneWidget);

        // Horizontal swipe left moves to Split 2 without mutating values.
        await tester.drag(
          find.byType(PageView),
          const Offset(-280, 0),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(selectedIdx, 1);
        expect(find.text('Split 2 of 3'), findsWidgets);
        expect(find.text('Sara coffee'), findsOneWidget);
        expect(find.text('4.00 ETB'), findsOneWidget);

        // Quick fee action targets current split index cleanly.
        await tester.tap(find.text('Assign 2.00 ETB fee here'));
        await tester.pumpAndSettle();
        expect(feeAssignedIdx, 1);

        // Next button advances to Split 3; Edit split opens selected index.
        await tester.tap(find.byTooltip('Next split'));
        await tester.pumpAndSettle();
        expect(selectedIdx, 2);
        expect(find.text('Split 3 of 3'), findsWidgets);
        expect(find.text('Auto remainder'), findsOneWidget);
        final editSplitFinder = find.text('Edit split');
        await tester.ensureVisible(editSplitFinder);
        await tester.pumpAndSettle();
        final pageViewRect = tester.getRect(find.byType(PageView));
        final editSplitRect = tester.getRect(editSplitFinder);
        expect(editSplitRect.bottom, lessThanOrEqualTo(pageViewRect.bottom));
        await tester.tap(editSplitFinder);
        await tester.pumpAndSettle();
        expect(inspectedIdx, 2);

        // Horizontal swipe right moves back to Split 2.
        await tester.drag(
          find.byType(PageView),
          const Offset(280, 0),
        );
        await tester.pumpAndSettle();
        expect(selectedIdx, 1);
        expect(find.text('Split 2 of 3'), findsWidgets);
      },
    );
  });

  group('Fee Labels, Fee-Inclusive SMS & Accounting Examples A-E', () {
    Future<
        ({
          AppDatabase db,
          DriftFinanceRepository repo,
          FinanceController controller,
          PartyModel sara,
        })> createFixture(WidgetTester tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final repo = DriftFinanceRepository(db);
      final controller = FinanceController(repository: repo);
      late PartyModel sara;

      await tester.runAsync(() async {
        await db.ensureInitialized();
        await controller.completeSetup([
          AccountModel(
            id: 'acc-cbe',
            name: 'CBE Checking',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            currencyCode: 'ETB',
            openingBalanceCents: 100000,
            openingBalanceDate: '2026-04-01',
          ),
        ]);
        sara = (await controller.createParty(name: 'Sara'))!;
      });

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 20));
        controller.dispose();
        await tester.runAsync(
          () => db.close().timeout(const Duration(seconds: 10)),
        );
      });

      return (db: db, repo: repo, controller: controller, sara: sara);
    }

    testWidgets(
      'Examples A & D & E: SMS review clearly displays Principal, '
      'Transaction fee, Total deducted, SMS breakdown, manual badge, '
      'fee-inclusive no-double-count, and no-fee mode',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fixture = await createFixture(tester);

        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [
              // Fee-inclusive SMS: Principal 10 + Fee 2 = Total 12 (Ex D / A).
              'You have transferred ETB 10.00 to Cafe (0911000001) on '
                  '05/04/2026 10:00:00. The service fee is ETB 2.00. '
                  'Total paid is ETB 12.00. Your transaction number is '
                  'TBEXD01.',
              // No fee SMS (Ex E).
              'Dear Customer, your Account 1000****1111 has been debited with '
                  'ETB 50.00. Ref FT26099NOFEE.',
            ],
            receivedAtUtc: DateTime.utc(2026, 4, 5, 10, 5),
          );
        });

        final feeDraft = fixture.controller.state.smsDrafts.firstWhere(
          (d) => d.totalFeesCents == 200,
        );
        final noFeeDraft = fixture.controller.state.smsDrafts.firstWhere(
          (d) => d.totalFeesCents == 0,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinanceSmsDraftsSheet(controller: fixture.controller),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Stage 2C review screen for the fee-inclusive draft (Ex D / A).
        final feeRow = find.byKey(
          ValueKey<String>('sms_inbox_row_${feeDraft.id}'),
        );
        await tester.ensureVisible(feeRow);
        await tester.pumpAndSettle();
        await tester.tap(feeRow);
        await tester.pumpAndSettle();

        final amountTrigger = find.byKey(
          const ValueKey<String>('sms_review_amount_trigger'),
        );
        final feeRowFinder = find.byKey(
          const ValueKey<String>('sms_review_fee_row'),
        );
        expect(amountTrigger, findsOneWidget);
        expect(feeRowFinder, findsOneWidget);
        expect(
          find.text(
            'Fee 2.00 ETB (Charged on top) · Total deducted 12.00 ETB',
          ),
          findsOneWidget,
        );

        // Open Amount & Fee sheet to inspect breakdown and live calculation.
        await tester.tap(amountTrigger);
        await tester.pumpAndSettle();

        final sheetScrollable = find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first;
        final includedModeOption = find.byKey(
          const ValueKey<String>('sms_fee_mode_included'),
        );
        expect(includedModeOption, findsOneWidget);
        await tester.tap(includedModeOption);
        await tester.pumpAndSettle();

        final breakdownHeader = find.text('Detected SMS breakdown');
        await tester.scrollUntilVisible(
          breakdownHeader,
          200,
          scrollable: sheetScrollable,
        );
        expect(find.text('Service charge'), findsOneWidget);

        final totalDeductedLabel = find.text('Total deducted');
        await tester.scrollUntilVisible(
          totalDeductedLabel,
          200,
          scrollable: sheetScrollable,
        );
        expect(totalDeductedLabel, findsOneWidget);
        expect(find.text('2.00 ETB'), findsWidgets);
        expect(find.text('12.00 ETB'), findsWidgets);

        // Editing fee recalculates derived principal while keeping SMS total.
        final feeField = find.descendant(
          of: find.byKey(const ValueKey<String>('sms_fee_sheet_fee_field')),
          matching: find.byType(TextFormField),
        );
        final principalField = find.descendant(
          of: find.byKey(
            const ValueKey<String>('sms_fee_sheet_principal_field'),
          ),
          matching: find.byType(TextFormField),
        );
        await tester.scrollUntilVisible(
          feeField,
          -200,
          scrollable: sheetScrollable,
        );
        await tester.ensureVisible(feeField);
        await tester.pumpAndSettle();
        expect(find.text('Principal (ETB)'), findsOneWidget);
        expect(find.text('Transaction fee (ETB)'), findsOneWidget);
        expect(
          tester.widget<TextFormField>(principalField).controller?.text,
          '10.00',
        );
        expect(
          tester.widget<TextFormField>(feeField).controller?.text,
          '2.00',
        );
        await tester.enterText(feeField, '3.00');
        await tester.pumpAndSettle();

        expect(
          tester.widget<TextFormField>(principalField).controller?.text,
          '9.00',
        );
        await tester.scrollUntilVisible(
          totalDeductedLabel,
          200,
          scrollable: sheetScrollable,
        );
        expect(totalDeductedLabel, findsOneWidget);
        expect(find.text('12.00 ETB'), findsWidgets);

        // Close Amount & Fee sheet and review screen, then verify no-fee mode.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_fee_sheet_cancel_btn')),
        );
        await tester.pumpAndSettle();
        Navigator.of(tester.element(amountTrigger)).pop();
        await tester.pumpAndSettle();

        final noFeeRow = find.byKey(
          ValueKey<String>('sms_inbox_row_${noFeeDraft.id}'),
        );
        await tester.ensureVisible(noFeeRow);
        await tester.pumpAndSettle();
        await tester.tap(noFeeRow);
        await tester.pumpAndSettle();

        expect(feeRowFinder, findsNothing);
        expect(
          find.byKey(const ValueKey<String>('sms_review_more_details_toggle')),
          findsOneWidget,
        );
      },
    );

    test(
      'Examples B & C: Split transaction with fee & receivable preserves '
      'exact deduction, balanced ledger, and zero fee charged to person',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        final repo = DriftFinanceRepository(db);
        final controller = FinanceController(repository: repo);
        await db.ensureInitialized();
        addTearDown(() async {
          controller.dispose();
          await db.close();
        });

        await controller.completeSetup([
          AccountModel(
            id: 'acc-cbe',
            name: 'CBE Checking',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            currencyCode: 'ETB',
            openingBalanceCents: 100000,
            openingBalanceDate: '2026-04-01',
          ),
        ]);
        final sara = (await controller.createParty(name: 'Sara'))!;

        final imported = await controller.importSmsMessages(
          rawMessages: const [
            'You have transferred ETB 10.00 to Shared Shop (0911000002) on '
                '05/04/2026 11:00:00. The service fee is ETB 2.00. '
                'Total paid is ETB 12.00. Your transaction number is TBEXBC01.',
          ],
          receivedAtUtc: DateTime.utc(2026, 4, 5, 11, 5),
        );
        final draft = imported!.importedDrafts.single;

        // Fee is reconciled on Sara's split (gross 600 = 400 receivable + 200
        // user fee); Sara must owe strictly 400 cents (ETB 4.00).
        const splits = [
          SmsSplitAllocationModel(
            id: 'split-personal',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 600,
            categoryId: 'cat-food',
            description: 'My share',
          ),
          SmsSplitAllocationModel(
            id: 'split-sara',
            type: SmsSplitAllocationType.receivable,
            amountCents: 600,
            partyId: 'PLACEHOLDER',
            description: 'Sara share',
            feeAssigned: true,
          ),
        ];
        final resolvedSplits = [
          splits[0],
          splits[1].copyWith(partyId: sara.id),
        ];

        final validation = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 1200,
          feeCents: 200,
          allocations: resolvedSplits,
          sourceAccountId: 'acc-cbe',
          accounts: controller.state.accounts,
          categories: controller.state.categories,
          parties: controller.state.parties,
        );
        expect(validation.isValid, isTrue);
        expect(validation.personalPrincipalCents, 600);
        expect(validation.receivablePrincipalCents, 400);
        expect(validation.totalPersonalExpenseCents, 800);

        final entry = await controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.expense,
          accountId: 'acc-cbe',
          occurrenceDate: CalendarDate(year: 2026, month: 4, day: 5),
          description: 'Shared shop',
          principalCentsOverride: 1000,
          feeCentsOverride: 200,
          splitAllocations: resolvedSplits,
        );
        expect(entry, isNotNull);

        // Sara owes strictly ETB 4.00 (zero fee added to receivable).
        final saraDebt = controller.state.debts.single;
        expect(saraDebt.principalCents, 400);
        expect(saraDebt.partyId, sara.id);

        // Total account deduction is strictly ETB 12.00 (100000 -> 98800).
        final cbe = controller.state.accounts.firstWhere(
          (a) => a.id == 'acc-cbe',
        );
        expect(controller.state.getAccountBalanceCents(cbe), 98800);
      },
    );
  });
}
