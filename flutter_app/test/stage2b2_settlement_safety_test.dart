import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/application/finance/finance_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_formatters.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_sheets.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

typedef _Stage2B2Fixture = ({
  AppDatabase db,
  DriftFinanceRepository repo,
  FinanceController controller,
});

/// Controller allowing tests to emit deterministic state snapshots (including
/// corrupted ledger records) to verify live UI integrity guards.
class _OverrideStateController extends FinanceController {
  FinanceModuleState? _override;
  bool failVoidWithFalse = false;
  bool failVoidWithThrow = false;
  int voidCalls = 0;

  _OverrideStateController({required super.repository});

  @override
  FinanceModuleState get state => _override ?? super.state;

  void emitOverride(FinanceModuleState next) {
    _override = next;
    notifyListeners();
  }

  void clearOverride() {
    _override = null;
    notifyListeners();
  }

  @override
  Future<bool> voidDebtSettlement({
    required String settlementEntryId,
    required String voidReason,
  }) async {
    voidCalls += 1;
    if (failVoidWithThrow) {
      throw StateError('Simulated void exception');
    }
    if (failVoidWithFalse) {
      return false;
    }
    return super.voidDebtSettlement(
      settlementEntryId: settlementEntryId,
      voidReason: voidReason,
    );
  }
}

/// Controller that holds [recordMultiDebtSettlement] open on a [Completer] so
/// tests can verify all form controls remain disabled while `isSaving` is true.
class _HoldingMultiSettleController extends FinanceController {
  Completer<MultiDebtSettlementBuildResult?>? pending;
  int multiSettleCalls = 0;

  _HoldingMultiSettleController({required super.repository});

  @override
  Future<MultiDebtSettlementBuildResult?> recordMultiDebtSettlement({
    required String partyId,
    required DebtType debtType,
    required String settlementAssetAccountId,
    required int repaymentPrincipalCents,
    DebtAllocationStrategy strategy = DebtAllocationStrategy.oldestFirst,
    List<ManualDebtAllocationInput>? manualAllocations,
    int interestCents = 0,
    int feeCents = 0,
    String? feeCategoryId,
    String? feeNote,
    required String settlementDate,
    required String description,
    DateTime? createdAt,
  }) async {
    multiSettleCalls += 1;
    final gate = pending;
    if (gate != null) {
      return gate.future;
    }
    return super.recordMultiDebtSettlement(
      partyId: partyId,
      debtType: debtType,
      settlementAssetAccountId: settlementAssetAccountId,
      repaymentPrincipalCents: repaymentPrincipalCents,
      strategy: strategy,
      manualAllocations: manualAllocations,
      interestCents: interestCents,
      feeCents: feeCents,
      feeCategoryId: feeCategoryId,
      feeNote: feeNote,
      settlementDate: settlementDate,
      description: description,
      createdAt: createdAt,
    );
  }
}

/// Test-only [PostingModel] subclass simulating a corrupted non-positive
/// posting amount without weakening [PostingModel]'s constructor guard.
class _CorruptPostingModel extends PostingModel {
  final int _rawAmountCents;
  bool _corruptActive = false;

  _CorruptPostingModel({
    required super.id,
    required super.entryId,
    required super.accountId,
    required int rawAmountCents,
    required super.direction,
    required super.accountMovementDate,
  })  : _rawAmountCents = rawAmountCents,
        super(amountCents: 1) {
    _corruptActive = true;
  }

  @override
  int get amountCents => _corruptActive ? _rawAmountCents : super.amountCents;
}

Future<_Stage2B2Fixture> _createFixture(
  WidgetTester tester, {
  FinanceController Function(DriftFinanceRepository repo)? controllerFactory,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final repo = DriftFinanceRepository(db);
  final controller = controllerFactory != null
      ? controllerFactory(repo)
      : FinanceController(repository: repo);

  addTearDown(() async {
    tester.view.reset();
    controller.dispose();
    await tester.runAsync(
      () => db.close().timeout(const Duration(seconds: 10)),
    );
  });

  await tester.runAsync(() async {
    await db.ensureInitialized();
    await controller.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2000000,
        openingBalanceDate: '2026-10-01',
      ),
      AccountModel(
        id: 'acc-cash',
        name: 'Cash Wallet',
        type: AccountType.asset,
        subType: AccountSubType.cash,
        currencyCode: 'ETB',
        openingBalanceCents: 1000000,
        openingBalanceDate: '2026-10-01',
      ),
    ]);
  });

  return (db: db, repo: repo, controller: controller);
}

Widget _wrapChild(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(1100, 900),
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  return MaterialApp(
    theme: DaywellTheme.light,
    home: Scaffold(body: child),
  );
}

Future<void> _tapAndWait(
  WidgetTester tester,
  Finder finder, {
  required bool Function() isDone,
}) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  final watch = Stopwatch()..start();
  while (!isDone()) {
    if (watch.elapsed > const Duration(seconds: 10)) {
      fail('Timed out waiting for async UI action.');
    }
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await tester.pumpAndSettle();
}

Future<void> _openMultiSettleSheet(
  WidgetTester tester, {
  required FinanceController controller,
  required String partyId,
  required bool isReceivable,
}) async {
  await tester.pumpWidget(
    _wrapChild(tester, PeopleBalancesWorkspace(controller: controller)),
  );
  await tester.pumpAndSettle();

  await tester.tap(
    find.byKey(ValueKey<String>('pb_person_tile_$partyId')).first,
  );
  await tester.pumpAndSettle();

  await tester.tap(
    find.byKey(
      ValueKey<String>(
        isReceivable ? 'pb_collect_repayment_btn' : 'pb_pay_back_debt_btn',
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openSingleCashSheet(
  WidgetTester tester, {
  required FinanceController controller,
  required DebtModel debt,
  required PartyModel party,
}) async {
  final item = DebtTimelineItem(
    debt: debt,
    party: party,
    isEligibleEtb: true,
    isExcludedHistoricalOrNonEtb: false,
    isOverdue: false,
    activeSettledCents: debt.principalCents - debt.outstandingCents,
  );
  await tester.pumpWidget(
    _wrapChild(
      tester,
      Builder(
        builder: (ctx) => ElevatedButton(
          onPressed: () => PeopleBalancesSheets.showCashSettlementSheet(
            ctx,
            controller: controller,
            item: item,
          ),
          child: const Text('Open Single Cash'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open Single Cash'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 2B.2 — Strict ETB monetary input parser', () {
    test('accepts well-formed ETB inputs and rejects malformed/overflow inputs',
        () {
      expect(FinanceUiFormatters.parseEtbToCents('10'), 1000);
      expect(FinanceUiFormatters.parseEtbToCents('10.0'), 1000);
      expect(FinanceUiFormatters.parseEtbToCents('10.00'), 1000);
      expect(FinanceUiFormatters.parseEtbToCents('0'), 0);
      expect(FinanceUiFormatters.parseEtbToCents('0.50'), 50);
      expect(FinanceUiFormatters.parseEtbToCents('1,000'), 100000);
      expect(FinanceUiFormatters.parseEtbToCents('1,000.50'), 100050);
      expect(
        FinanceUiFormatters.parseEtbToCents('999,999,999,999.99'),
        FinanceUiFormatters.maxSafeEtbCents,
      );

      // Rejected grammar & edge cases
      expect(FinanceUiFormatters.parseEtbToCents('10.'), isNull);
      expect(FinanceUiFormatters.parseEtbToCents('.5'), isNull);
      expect(FinanceUiFormatters.parseEtbToCents('1,2'), isNull);
      expect(FinanceUiFormatters.parseEtbToCents('1,00,000'), isNull);
      expect(FinanceUiFormatters.parseEtbToCents('10.123'), isNull);
      expect(FinanceUiFormatters.parseEtbToCents('-5'), isNull);
      expect(FinanceUiFormatters.parseEtbToCents('-0.01'), isNull);
      expect(FinanceUiFormatters.parseEtbToCents(''), isNull);
      expect(FinanceUiFormatters.parseEtbToCents('   '), isNull);
      expect(FinanceUiFormatters.parseEtbToCents('abc'), isNull);
      expect(
        FinanceUiFormatters.parseEtbToCents('1000000000000.00'),
        isNull,
      );
      expect(
        FinanceUiFormatters.parseEtbToCents('1' * 40),
        isNull,
      );
    });
  });

  group('Stage 2B.2 — Receivable net-cash fee validation (domain + repo)', () {
    test('rejects zero and negative net incoming cash and allows positive',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      final repo = DriftFinanceRepository(db);
      final controller = FinanceController(repository: repo);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      await db.ensureInitialized();
      await controller.completeSetup([
        AccountModel(
          id: 'acc-cbe',
          name: 'CBE Main',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 2000000,
          openingBalanceDate: '2026-10-01',
        ),
      ]);

      final party = (await controller.createParty(name: 'Saba'))!;
      final recDebt = (await controller.lendMoney(
        partyId: party.id,
        sourceAccountId: 'acc-cbe',
        amountCents: 10000,
        date: CalendarDate(year: 2026, month: 10, day: 1),
        description: 'Receivable loan',
      ))!;

      // Zero net incoming cash (fee == principal + interest)
      expect(
        () => DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'entry-zero-net',
          debt: recDebt,
          settlementAssetAccountId: 'acc-cbe',
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 10000,
          interestCents: 500,
          interestAccountId: SystemControlAccounts.income,
          feeCents: 10500,
          feeAccountId: SystemControlAccounts.expense,
          settlementDate: '2026-10-02',
          description: 'Zero net cash',
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      // Negative net incoming cash (fee > principal + interest)
      expect(
        () => DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'entry-neg-net',
          debt: recDebt,
          settlementAssetAccountId: 'acc-cbe',
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 10000,
          feeCents: 12000,
          feeAccountId: SystemControlAccounts.expense,
          settlementDate: '2026-10-02',
          description: 'Negative net cash',
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      // Multi-debt path also rejects fee >= principal + interest
      expect(
        () => DoubleEntryEngine.buildMultiDebtSettlement(
          settlementEntryId: 'entry-multi-zero',
          partyId: party.id,
          debtType: DebtType.receivable,
          settlementAssetAccountId: 'acc-cbe',
          repaymentPrincipalCents: 10000,
          debts: controller.state.debts,
          entries: controller.state.journalEntries,
          postings: controller.state.postings,
          accounts: controller.state.accounts,
          existingAllocations: controller.state.settlementAllocations,
          feeCents: 10000,
          feeAccountId: SystemControlAccounts.expense,
          settlementDate: '2026-10-02',
          description: 'Multi zero net cash',
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      // Repository direct posting-level guard rejects zero/negative net cash
      final badEntry = JournalEntryModel(
        id: 'entry-repo-bad-fee',
        entryType: EntryType.settlement,
        description: 'Repo bad fee',
        occurrenceDate: '2026-10-02',
      );
      final badPostings = [
        PostingModel(
          id: 'p1',
          entryId: badEntry.id,
          accountId: 'acc-cbe',
          amountCents: 5000,
          direction: PostingDirection.debit,
          accountMovementDate: '2026-10-02',
        ),
        PostingModel(
          id: 'p2',
          entryId: badEntry.id,
          accountId: SystemControlAccounts.receivable,
          amountCents: 5000,
          direction: PostingDirection.credit,
          accountMovementDate: '2026-10-02',
        ),
        PostingModel(
          id: 'p3',
          entryId: badEntry.id,
          accountId: SystemControlAccounts.expense,
          amountCents: 5000,
          direction: PostingDirection.debit,
          accountMovementDate: '2026-10-02',
          categoryId: SystemControlAccounts.feeCategoryId,
        ),
        PostingModel(
          id: 'p4',
          entryId: badEntry.id,
          accountId: 'acc-cbe',
          amountCents: 5000,
          direction: PostingDirection.credit,
          accountMovementDate: '2026-10-02',
        ),
      ];
      final badAlloc = SettlementAllocationModel(
        id: 'alloc-bad-fee',
        settlementEntryId: badEntry.id,
        debtId: recDebt.id,
        allocatedCents: 5000,
        settlementDate: '2026-10-02',
      );
      await expectLater(
        repo.recordSettlement(
          allocation: badAlloc,
          settlementEntry: badEntry,
          settlementPostings: badPostings,
          updatedDebt: recDebt.copyWith(outstandingCents: 5000),
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      // Positive net incoming cash succeeds and persists fee category
      final feeCatId = controller.state.categories
          .firstWhere((c) => c.type == 'expense' && !c.isArchived)
          .id;
      await controller.recordDoubleEntrySettlement(
        debt: recDebt,
        settlementAssetAccountId: 'acc-cbe',
        allocatedCents: 5000,
        interestCents: 1000,
        feeCents: 500,
        feeCategoryId: feeCatId,
        settlementDate: '2026-10-02',
        description: 'Valid net positive',
      );
      expect(controller.state.errorMessage, isNull);
      final feePosting = controller.state.postings.firstWhere(
        (p) => p.categoryId == feeCatId && p.amountCents == 500,
      );
      expect(feePosting.direction, PostingDirection.debit);
    });
  });

  group('Stage 2B.2 — Void settlement dialog integrity & live refresh', () {
    Future<void> openVoidDialog(
      WidgetTester tester, {
      required FinanceController controller,
      required DebtTimelineSettlementRecord record,
      String? expectedDebtId,
      String? expectedPartyId,
    }) async {
      await tester.pumpWidget(
        _wrapChild(
          tester,
          Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => PeopleBalancesSheets.showVoidSettlementDialog(
                ctx,
                controller: controller,
                record: record,
                expectedDebtId: expectedDebtId,
                expectedPartyId: expectedPartyId,
              ),
              child: const Text('Open Void'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Void'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'blocks duplicate debtId, duplicate allocId, missing debt without guessing Receivable, blank entryId, non-positive amount, missing entry, posting mismatch, and cross-person mismatch',
      (WidgetTester tester) async {
        final f = await _createFixture(
          tester,
          controllerFactory: (repo) =>
              _OverrideStateController(repository: repo),
        );
        final ctrl = f.controller as _OverrideStateController;
        late final String p1Id;
        late final String p2Id;
        late final DebtModel loan1;
        late final DebtModel loan2;
        late final SettlementAllocationModel alloc;
        late final FinanceModuleState validState;

        await tester.runAsync(() async {
          p1Id = (await ctrl.createParty(name: 'Selam'))!.id;
          p2Id = (await ctrl.createParty(name: 'Yonatan'))!.id;
          loan1 = (await ctrl.lendMoney(
            partyId: p1Id,
            sourceAccountId: 'acc-cbe',
            amountCents: 20000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Loan 1',
          ))!;
          loan2 = (await ctrl.lendMoney(
            partyId: p2Id,
            sourceAccountId: 'acc-cbe',
            amountCents: 15000,
            date: CalendarDate(year: 2026, month: 10, day: 2),
            description: 'Other person loan',
          ))!;
          await ctrl.recordDoubleEntrySettlement(
            debt: loan1,
            settlementAssetAccountId: 'acc-cbe',
            allocatedCents: 10000,
            settlementDate: '2026-10-03',
            description: 'Partial payment',
          );
          alloc = ctrl.state.settlementAllocations.single;
          validState = ctrl.state;
        });

        final record = DebtTimelineSettlementRecord(
          allocation: alloc,
          isVoided: false,
          isNonCash: false,
        );

        Future<void> expectBlocked(
          FinanceModuleState badState,
          String expectedIssueText,
        ) async {
          ctrl.emitOverride(badState);
          await tester.pumpAndSettle();
          expect(
            find.byKey(
                const ValueKey<String>('pb_void_integrity_error_banner')),
            findsOneWidget,
          );
          expect(find.textContaining(expectedIssueText), findsOneWidget);
          expect(
            tester
                .widget<DaywellButton>(
                  find.byKey(
                      const ValueKey<String>('pb_void_settlement_confirm_btn')),
                )
                .onPressed,
            isNull,
          );
        }

        // Open dialog in valid state first
        await openVoidDialog(
          tester,
          controller: ctrl,
          record: record,
          expectedDebtId: loan1.id,
          expectedPartyId: p1Id,
        );
        expect(find.text('Void Settlement?'), findsOneWidget);
        expect(
          tester
              .widget<DaywellButton>(
                find.byKey(
                    const ValueKey<String>('pb_void_settlement_confirm_btn')),
              )
              .onPressed,
          isNotNull,
        );

        // 1. Live refresh: duplicate debtId rows detected & aggregated
        await expectBlocked(
          validState.copyWith(
            settlementAllocations: [
              alloc,
              SettlementAllocationModel(
                id: 'alloc-dup-debt',
                settlementEntryId: alloc.settlementEntryId,
                debtId: alloc.debtId,
                allocatedCents: 4000,
                settlementDate: alloc.settlementDate,
              ),
            ],
          ),
          'Duplicate allocation rows reference the same loan',
        );
        expect(find.textContaining('2 rows'), findsOneWidget);

        // 2. Duplicate allocation ID
        await expectBlocked(
          validState.copyWith(
            settlementAllocations: [alloc, alloc],
          ),
          'Duplicate settlement allocation IDs',
        );

        // 3. Missing / dangling debt reference — must NOT guess Receivable
        await expectBlocked(
          validState.copyWith(debts: [loan2]),
          'could not be found',
        );
        expect(find.text('Receivable'), findsNothing);
        expect(find.text('Payable'), findsNothing);

        // 4. Zero/negative allocated amount
        await expectBlocked(
          validState.copyWith(
            settlementAllocations: [
              SettlementAllocationModel(
                id: alloc.id,
                settlementEntryId: alloc.settlementEntryId,
                debtId: alloc.debtId,
                allocatedCents: 0,
                settlementDate: alloc.settlementDate,
              ),
            ],
          ),
          'zero or negative amount',
        );

        // 5. Missing settlement journal entry
        await expectBlocked(
          validState.copyWith(
            journalEntries: validState.journalEntries
                .where((e) => e.id != alloc.settlementEntryId)
                .toList(),
          ),
          'journal entry could not be found',
        );

        // 6. Posting-total mismatch
        await expectBlocked(
          validState.copyWith(
            settlementAllocations: [
              SettlementAllocationModel(
                id: alloc.id,
                settlementEntryId: alloc.settlementEntryId,
                debtId: alloc.debtId,
                allocatedCents: 9999,
                settlementDate: alloc.settlementDate,
              ),
            ],
          ),
          'does not match ledger principal postings',
        );

        // 7. Cross-person mismatch
        await expectBlocked(
          validState.copyWith(
            debts: [
              loan1.copyWith(partyId: p2Id),
              loan2,
            ],
          ),
          'do not belong to the same person',
        );

        // Close dialog and verify blank settlementEntryId is blocked too
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        final blankRecord = DebtTimelineSettlementRecord(
          allocation: SettlementAllocationModel(
            id: 'alloc-blank-entry',
            settlementEntryId: '   ',
            debtId: loan1.id,
            allocatedCents: 1000,
            settlementDate: '2026-10-03',
          ),
          isVoided: false,
          isNonCash: false,
        );
        await openVoidDialog(tester, controller: ctrl, record: blankRecord);
        expect(
          find.byKey(const ValueKey<String>('pb_void_integrity_error_banner')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Settlement entry ID is missing or blank'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<DaywellButton>(
                find.byKey(
                    const ValueKey<String>('pb_void_settlement_confirm_btn')),
              )
              .onPressed,
          isNull,
        );
        expect(ctrl.voidCalls, 0);
      },
    );

    testWidgets(
      'keeps void dialog open on false return and thrown failure, and restores all multi-loan debts on success',
      (WidgetTester tester) async {
        final f = await _createFixture(
          tester,
          controllerFactory: (repo) =>
              _OverrideStateController(repository: repo),
        );
        final ctrl = f.controller as _OverrideStateController;
        late final String pId;
        late final String d1Id;
        late final String d2Id;
        late final SettlementAllocationModel firstAlloc;

        await tester.runAsync(() async {
          pId = (await ctrl.createParty(name: 'Mekdes'))!.id;
          d1Id = (await ctrl.lendMoney(
            partyId: pId,
            sourceAccountId: 'acc-cbe',
            amountCents: 10000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Multi A',
          ))!
              .id;
          d2Id = (await ctrl.lendMoney(
            partyId: pId,
            sourceAccountId: 'acc-cash',
            amountCents: 20000,
            date: CalendarDate(year: 2026, month: 10, day: 2),
            description: 'Multi B',
          ))!
              .id;
          final saved = await ctrl.recordMultiDebtSettlement(
            partyId: pId,
            debtType: DebtType.receivable,
            settlementAssetAccountId: 'acc-cbe',
            repaymentPrincipalCents: 15000,
            settlementDate: '2026-10-05',
            description: 'Combined repayment',
          );
          firstAlloc = saved!.allocations.first;
        });

        await tester.pumpWidget(
          _wrapChild(
            tester,
            Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => PeopleBalancesSheets.showVoidSettlementDialog(
                  ctx,
                  controller: ctrl,
                  record: DebtTimelineSettlementRecord(
                    allocation: firstAlloc,
                    isVoided: false,
                    isNonCash: false,
                  ),
                  expectedDebtId: firstAlloc.debtId,
                  expectedPartyId: pId,
                ),
                child: const Text('Open Multi Void'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Multi Void'));
        await tester.pumpAndSettle();

        expect(find.text('Void Entire Settlement?'), findsOneWidget);
        final checkbox = find.byKey(
          const ValueKey<String>('pb_void_multi_loan_confirm_checkbox'),
        );
        await tester.tap(checkbox);
        await tester.pumpAndSettle();

        // Fail with false
        ctrl.failVoidWithFalse = true;
        final confirmBtn = find.byKey(
          const ValueKey<String>('pb_void_settlement_confirm_btn'),
        );
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();
        expect(find.text('Void Entire Settlement?'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('pb_void_settlement_error_banner')),
          findsOneWidget,
        );

        // Fail with throw
        ctrl.failVoidWithFalse = false;
        ctrl.failVoidWithThrow = true;
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();
        expect(find.text('Void Entire Settlement?'), findsOneWidget);
        expect(find.textContaining('Simulated void exception'), findsOneWidget);

        // Succeed and restore both loans
        ctrl.failVoidWithThrow = false;
        await _tapAndWait(
          tester,
          confirmBtn,
          isDone: () =>
              ctrl.state.debts
                  .firstWhere((d) => d.id == d1Id)
                  .outstandingCents ==
              10000,
        );
        expect(
          ctrl.state.debts.firstWhere((d) => d.id == d1Id).outstandingCents,
          10000,
        );
        expect(
          ctrl.state.debts.firstWhere((d) => d.id == d2Id).outstandingCents,
          20000,
        );
      },
    );
  });

  group('Stage 2B.2 — Multi-loan controls lockout & account unarchive safety',
      () {
    testWidgets(
      'disables all mutating controls while multi-loan save is in flight',
      (WidgetTester tester) async {
        final f = await _createFixture(
          tester,
          controllerFactory: (repo) =>
              _HoldingMultiSettleController(repository: repo),
        );
        final ctrl = f.controller as _HoldingMultiSettleController;
        late final String pId;

        await tester.runAsync(() async {
          pId = (await ctrl.createParty(name: 'Bilen'))!.id;
          await ctrl.lendMoney(
            partyId: pId,
            sourceAccountId: 'acc-cbe',
            amountCents: 30000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Loan One',
          );
          await ctrl.lendMoney(
            partyId: pId,
            sourceAccountId: 'acc-cash',
            amountCents: 20000,
            date: CalendarDate(year: 2026, month: 10, day: 2),
            description: 'Loan Two',
          );
        });

        await _openMultiSettleSheet(
          tester,
          controller: ctrl,
          partyId: pId,
          isReceivable: true,
        );

        ctrl.pending = Completer<MultiDebtSettlementBuildResult?>();
        final submitBtn = find.byKey(
          const ValueKey<String>('pb_multi_settle_submit_btn'),
        );
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pump();

        expect(ctrl.multiSettleCalls, 1);
        expect(
          tester
              .widget<DaywellDropdownField<String>>(
                find.byKey(
                    const ValueKey<String>('pb_multi_settle_account_field')),
              )
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<DaywellButton>(
                find.byKey(const ValueKey<String>('pb_multi_settle_full_btn')),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<DaywellButton>(
                find.byKey(const ValueKey<String>('pb_multi_settle_half_btn')),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<DaywellTextField>(
                find.byKey(
                    const ValueKey<String>('pb_multi_settle_amount_field')),
              )
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(
                    const ValueKey<String>('pb_multi_strategy_oldest_chip')),
              )
              .onSelected,
          isNull,
        );
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(
                    const ValueKey<String>('pb_multi_strategy_manual_chip')),
              )
              .onSelected,
          isNull,
        );
        expect(
          tester
              .widget<DaywellTextField>(
                find.byKey(
                    const ValueKey<String>('pb_multi_settle_interest_field')),
              )
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<DaywellTextField>(
                find.byKey(const ValueKey<String>('pb_multi_settle_fee_field')),
              )
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<DaywellTextField>(
                find.byKey(
                    const ValueKey<String>('pb_multi_settle_note_field')),
              )
              .enabled,
          isFalse,
        );

        // Complete with null so error banner appears and controls re-enable
        ctrl.pending!.complete(null);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<DaywellTextField>(
                find.byKey(
                    const ValueKey<String>('pb_multi_settle_amount_field')),
              )
              .enabled,
          isTrue,
        );
      },
    );

    testWidgets(
      'archiving then unarchiving selected account keeps selection cleared until explicit re-selection',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String pId;

        await tester.runAsync(() async {
          pId = (await f.controller.createParty(name: 'Rahel'))!.id;
          await f.controller.lendMoney(
            partyId: pId,
            sourceAccountId: 'acc-cbe',
            amountCents: 20000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Account test loan',
          );
        });

        await _openMultiSettleSheet(
          tester,
          controller: f.controller,
          partyId: pId,
          isReceivable: true,
        );

        // Archive selected account (acc-cbe)
        await tester.runAsync(() => f.controller.archiveAccount('acc-cbe'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const ValueKey<String>('pb_multi_account_unavailable_banner'),
          ),
          findsOneWidget,
        );

        // Unarchive acc-cbe — MUST NOT silently re-select it
        await tester.runAsync(() => f.controller.unarchiveAccount('acc-cbe'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const ValueKey<String>('pb_multi_account_unavailable_banner'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<DaywellButton>(
                find.byKey(
                    const ValueKey<String>('pb_multi_settle_submit_btn')),
              )
              .onPressed,
          isNull,
        );

        // Fee >= incoming amount also disables multi-loan submit
        final feeField = find.byKey(
          const ValueKey<String>('pb_multi_settle_fee_field'),
        );
        await tester.ensureVisible(feeField);
        await tester.enterText(feeField, '200');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('pb_multi_fee_exceeds_banner')),
          findsOneWidget,
        );
      },
    );
  });

  group('Stage 2B.2 — Single-loan cash settlement sheet hardening', () {
    testWidgets(
      'rejects malformed inputs without coercing to 0, rejects fee >= incoming, guards account archive/unarchive, and reacts to loan becoming ineligible',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final PartyModel party;
        late final DebtModel debt;

        await tester.runAsync(() async {
          party = (await f.controller.createParty(name: 'Elias'))!;
          debt = (await f.controller.lendMoney(
            partyId: party.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 20000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Single loan',
          ))!;
        });

        await _openSingleCashSheet(
          tester,
          controller: f.controller,
          debt: debt,
          party: party,
        );

        final principalField = find.byKey(
          const ValueKey<String>('pb_cash_settle_principal_field'),
        );
        final feeField = find.byKey(
          const ValueKey<String>('pb_cash_settle_fee_field'),
        );
        final submitBtn = find.byKey(
          const ValueKey<String>('pb_cash_settle_submit_btn'),
        );

        // Malformed principal ("10.") never shows as 0.00 ETB
        await tester.enterText(principalField, '10.');
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find
                .byKey(const ValueKey<String>('pb_cash_settle_breakdown_card')),
            matching: find.text('Invalid amount'),
          ),
          findsOneWidget,
        );
        expect(tester.widget<DaywellButton>(submitBtn).onPressed, isNull);

        // Valid principal, fee == principal -> blocked
        await tester.enterText(principalField, '100');
        await tester.ensureVisible(feeField);
        await tester.enterText(feeField, '100');
        await tester.pumpAndSettle();
        expect(
          find.byKey(
              const ValueKey<String>('pb_cash_settle_fee_exceeds_banner')),
          findsOneWidget,
        );
        expect(tester.widget<DaywellButton>(submitBtn).onPressed, isNull);

        // Clear fee, archive & unarchive selected account -> remains cleared
        await tester.enterText(feeField, '');
        await tester.runAsync(() => f.controller.archiveAccount('acc-cbe'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const ValueKey<String>('pb_cash_settle_account_unavailable_banner'),
          ),
          findsOneWidget,
        );
        await tester.runAsync(() => f.controller.unarchiveAccount('acc-cbe'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const ValueKey<String>('pb_cash_settle_account_unavailable_banner'),
          ),
          findsOneWidget,
        );
        expect(tester.widget<DaywellButton>(submitBtn).onPressed, isNull);

        // Settle debt externally -> sheet flags ineligible
        await tester.runAsync(() async {
          await f.controller.recordDoubleEntrySettlement(
            debt: debt,
            settlementAssetAccountId: 'acc-cash',
            allocatedCents: 20000,
            settlementDate: '2026-10-05',
            description: 'External full settle',
          );
        });
        await tester.pumpAndSettle();
        expect(
          find.byKey(
              const ValueKey<String>('pb_cash_settle_ineligible_banner')),
          findsOneWidget,
        );
        expect(tester.widget<DaywellButton>(submitBtn).onPressed, isNull);
      },
    );
  });

  group(
    'Stage 2B.2.1 — Complete ledger integrity, diagnostics, and live new-loan warning',
    () {
      Future<void> openVoid(
        WidgetTester tester, {
        required FinanceController controller,
        required DebtTimelineSettlementRecord record,
        String? expectedDebtId,
        String? expectedPartyId,
      }) async {
        await tester.pumpWidget(
          _wrapChild(
            tester,
            Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => PeopleBalancesSheets.showVoidSettlementDialog(
                  ctx,
                  controller: controller,
                  record: record,
                  expectedDebtId: expectedDebtId,
                  expectedPartyId: expectedPartyId,
                ),
                child: const Text('Open Void'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Void'));
        await tester.pumpAndSettle();
      }

      testWidgets(
        'blocks unbalanced, opposing control, wrong-side control, invalid non-control amount, unexpected account, negative allocation display, legacy offset, and whitespace IDs',
        (WidgetTester tester) async {
          final f = await _createFixture(
            tester,
            controllerFactory: (repo) =>
                _OverrideStateController(repository: repo),
          );
          final ctrl = f.controller as _OverrideStateController;
          late final String pId;
          late final DebtModel recLoan;
          late final DebtModel payLoan;
          late final SettlementAllocationModel recAlloc;
          late final SettlementAllocationModel payAlloc;
          late final FinanceModuleState validState;

          await tester.runAsync(() async {
            pId = (await ctrl.createParty(name: 'Tewodros'))!.id;
            recLoan = (await ctrl.lendMoney(
              partyId: pId,
              sourceAccountId: 'acc-cbe',
              amountCents: 30000,
              date: CalendarDate(year: 2026, month: 10, day: 1),
              description: 'Rec loan',
            ))!;
            payLoan = (await ctrl.borrowMoney(
              partyId: pId,
              destinationAccountId: 'acc-cbe',
              amountCents: 20000,
              date: CalendarDate(year: 2026, month: 10, day: 1),
              description: 'Pay loan',
            ))!;
            await ctrl.recordDoubleEntrySettlement(
              debt: recLoan,
              settlementAssetAccountId: 'acc-cbe',
              allocatedCents: 10000,
              settlementDate: '2026-10-03',
              description: 'Rec settle',
            );
            await ctrl.recordDoubleEntrySettlement(
              debt: payLoan,
              settlementAssetAccountId: 'acc-cbe',
              allocatedCents: 5000,
              settlementDate: '2026-10-04',
              description: 'Pay settle',
            );
            recAlloc = ctrl.state.settlementAllocations
                .firstWhere((a) => a.debtId == recLoan.id);
            payAlloc = ctrl.state.settlementAllocations
                .firstWhere((a) => a.debtId == payLoan.id);
            validState = ctrl.state;
          });

          final recRecord = DebtTimelineSettlementRecord(
            allocation: recAlloc,
            isVoided: false,
            isNonCash: false,
          );
          final payRecord = DebtTimelineSettlementRecord(
            allocation: payAlloc,
            isVoided: false,
            isNonCash: false,
          );
          final confirmBtn = find.byKey(
            const ValueKey<String>('pb_void_settlement_confirm_btn'),
          );

          Future<void> expectBlockedText(
            FinanceModuleState badState,
            String issueSubstring,
          ) async {
            ctrl.emitOverride(badState);
            await tester.pumpAndSettle();
            expect(
              find.byKey(
                  const ValueKey<String>('pb_void_integrity_error_banner')),
              findsOneWidget,
            );
            expect(find.textContaining(issueSubstring), findsOneWidget);
            expect(tester.widget<DaywellButton>(confirmBtn).onPressed, isNull);
          }

          await openVoid(
            tester,
            controller: ctrl,
            record: recRecord,
            expectedDebtId: recLoan.id,
            expectedPartyId: pId,
          );
          expect(tester.widget<DaywellButton>(confirmBtn).onPressed, isNotNull);

          final recPostings = validState.postings
              .where((p) => p.entryId == recAlloc.settlementEntryId)
              .toList();
          final otherPostings = validState.postings
              .where((p) => p.entryId != recAlloc.settlementEntryId)
              .toList();

          // 1. Unbalanced entry (debits != credits)
          await expectBlockedText(
            validState.copyWith(
              postings: [
                ...otherPostings,
                ...recPostings,
                PostingModel(
                  id: '${recAlloc.settlementEntryId}-stray-dr',
                  entryId: recAlloc.settlementEntryId,
                  accountId: 'acc-cbe',
                  amountCents: 2500,
                  direction: PostingDirection.debit,
                  accountMovementDate: '2026-10-03',
                ),
              ],
            ),
            'Ledger entry is unbalanced',
          );

          // 2. Opposing receivable control postings (balanced via offsetting Dr + Cr)
          await expectBlockedText(
            validState.copyWith(
              postings: [
                ...otherPostings,
                ...recPostings,
                PostingModel(
                  id: '${recAlloc.settlementEntryId}-opp-dr-rec',
                  entryId: recAlloc.settlementEntryId,
                  accountId: SystemControlAccounts.receivable,
                  amountCents: 2000,
                  direction: PostingDirection.debit,
                  accountMovementDate: '2026-10-03',
                ),
                PostingModel(
                  id: '${recAlloc.settlementEntryId}-opp-cr-asset',
                  entryId: recAlloc.settlementEntryId,
                  accountId: 'acc-cbe',
                  amountCents: 2000,
                  direction: PostingDirection.credit,
                  accountMovementDate: '2026-10-03',
                ),
              ],
            ),
            'opposing debit postings on the receivable control account',
          );

          // 3. Wrong-side payable control posting inside receivable settlement
          await expectBlockedText(
            validState.copyWith(
              postings: [
                ...otherPostings,
                ...recPostings,
                PostingModel(
                  id: '${recAlloc.settlementEntryId}-wrong-dr-pay',
                  entryId: recAlloc.settlementEntryId,
                  accountId: SystemControlAccounts.payable,
                  amountCents: 1000,
                  direction: PostingDirection.debit,
                  accountMovementDate: '2026-10-03',
                ),
                PostingModel(
                  id: '${recAlloc.settlementEntryId}-wrong-cr-asset',
                  entryId: recAlloc.settlementEntryId,
                  accountId: 'acc-cbe',
                  amountCents: 1000,
                  direction: PostingDirection.credit,
                  accountMovementDate: '2026-10-03',
                ),
              ],
            ),
            'unexpected payable control postings',
          );

          // 4. Zero/negative non-control asset posting
          await expectBlockedText(
            validState.copyWith(
              postings: [
                ...otherPostings,
                for (final p in recPostings)
                  if (p.accountId == 'acc-cbe')
                    _CorruptPostingModel(
                      id: p.id,
                      entryId: p.entryId,
                      accountId: p.accountId,
                      rawAmountCents: -10000,
                      direction: p.direction,
                      accountMovementDate: p.accountMovementDate,
                    )
                  else
                    p,
              ],
            ),
            'zero or negative amount',
          );

          // 5. Unexpected/missing ledger account
          await expectBlockedText(
            validState.copyWith(
              postings: [
                ...otherPostings,
                ...recPostings,
                PostingModel(
                  id: '${recAlloc.settlementEntryId}-unk-dr',
                  entryId: recAlloc.settlementEntryId,
                  accountId: 'acc-unknown-99',
                  amountCents: 500,
                  direction: PostingDirection.debit,
                  accountMovementDate: '2026-10-03',
                ),
                PostingModel(
                  id: '${recAlloc.settlementEntryId}-unk-cr',
                  entryId: recAlloc.settlementEntryId,
                  accountId: 'acc-cbe',
                  amountCents: 500,
                  direction: PostingDirection.credit,
                  accountMovementDate: '2026-10-03',
                ),
              ],
            ),
            'unexpected or missing ledger account',
          );

          // 6. Negative allocation displays actual negative value (never 0.00 ETB)
          await expectBlockedText(
            validState.copyWith(
              settlementAllocations: [
                for (final a in validState.settlementAllocations)
                  if (a.id == recAlloc.id)
                    SettlementAllocationModel(
                      id: a.id,
                      settlementEntryId: a.settlementEntryId,
                      debtId: a.debtId,
                      allocatedCents: -5000,
                      settlementDate: a.settlementDate,
                    )
                  else
                    a,
              ],
            ),
            'zero or negative amount',
          );
          expect(
            find.descendant(
              of: find.byKey(
                const ValueKey<String>('pb_void_integrity_summary_card'),
              ),
              matching: find.textContaining('-50.00 ETB (invalid)'),
            ),
            findsWidgets,
          );

          // 7. Legitimate historical legacyOffset settlement is blocked as read-only
          await expectBlockedText(
            validState.copyWith(
              accounts: [
                ...validState.accounts,
                if (!validState.accounts
                    .any((a) => a.id == SystemControlAccounts.legacyOffset))
                  AccountModel(
                    id: SystemControlAccounts.legacyOffset,
                    name: 'Legacy Clearing Offset',
                    type: AccountType.equity,
                    subType: AccountSubType.legacyClearing,
                    currencyCode: 'ETB',
                    isSystem: true,
                    openingBalanceCents: 0,
                    openingBalanceDate: '2026-01-01',
                  ),
              ],
              postings: [
                ...otherPostings,
                PostingModel(
                  id: '${recAlloc.settlementEntryId}-dr-legacy',
                  entryId: recAlloc.settlementEntryId,
                  accountId: SystemControlAccounts.legacyOffset,
                  amountCents: 10000,
                  direction: PostingDirection.debit,
                  accountMovementDate: '2026-10-03',
                ),
                PostingModel(
                  id: '${recAlloc.settlementEntryId}-cr-rec',
                  entryId: recAlloc.settlementEntryId,
                  accountId: SystemControlAccounts.receivable,
                  amountCents: 10000,
                  direction: PostingDirection.credit,
                  accountMovementDate: '2026-10-03',
                ),
              ],
            ),
            'Legacy clearing offset entries are read-only and cannot be voided',
          );
          expect(
            find.textContaining('unexpected or missing ledger account'),
            findsNothing,
          );

          // 8. Opposing payable control postings blocked
          await tester.tap(find.text('Close'));
          await tester.pumpAndSettle();
          final payPostings = validState.postings
              .where((p) => p.entryId == payAlloc.settlementEntryId)
              .toList();
          final nonPayPostings = validState.postings
              .where((p) => p.entryId != payAlloc.settlementEntryId)
              .toList();
          await openVoid(
            tester,
            controller: ctrl,
            record: payRecord,
            expectedDebtId: payLoan.id,
            expectedPartyId: pId,
          );
          await expectBlockedText(
            validState.copyWith(
              postings: [
                ...nonPayPostings,
                ...payPostings,
                PostingModel(
                  id: '${payAlloc.settlementEntryId}-opp-cr-pay',
                  entryId: payAlloc.settlementEntryId,
                  accountId: SystemControlAccounts.payable,
                  amountCents: 1000,
                  direction: PostingDirection.credit,
                  accountMovementDate: '2026-10-04',
                ),
                PostingModel(
                  id: '${payAlloc.settlementEntryId}-opp-dr-asset',
                  entryId: payAlloc.settlementEntryId,
                  accountId: 'acc-cbe',
                  amountCents: 1000,
                  direction: PostingDirection.debit,
                  accountMovementDate: '2026-10-04',
                ),
              ],
            ),
            'opposing credit postings on the payable control account',
          );

          // 9. Identifier whitespace inconsistencies flagged without silent trim
          await tester.tap(find.text('Close'));
          await tester.pumpAndSettle();
          ctrl.emitOverride(validState);
          await openVoid(
            tester,
            controller: ctrl,
            record: recRecord,
            expectedDebtId: '${recLoan.id} ',
            expectedPartyId: '$pId ',
          );
          expect(
            find.textContaining(
                'Expected loan ID contains leading or trailing whitespace'),
            findsOneWidget,
          );
          expect(
            find.textContaining(
                'Expected person ID contains leading or trailing whitespace'),
            findsOneWidget,
          );
          expect(tester.widget<DaywellButton>(confirmBtn).onPressed, isNull);
          expect(ctrl.voidCalls, 0);
        },
      );

      testWidgets(
        'allows legitimate interest, fee, non-cash equity, and receivable-funded expense offset settlements',
        (WidgetTester tester) async {
          final f = await _createFixture(
            tester,
            controllerFactory: (repo) =>
                _OverrideStateController(repository: repo),
          );
          final ctrl = f.controller as _OverrideStateController;
          late final String pId;
          late final DebtModel recLoan;
          late final DebtModel payLoan;
          late final SettlementAllocationModel recIntFeeAlloc;
          late final SettlementAllocationModel payIntFeeAlloc;
          late final SettlementAllocationModel nonCashAlloc;
          late final SettlementAllocationModel expOffsetAlloc;

          await tester.runAsync(() async {
            pId = (await ctrl.createParty(name: 'Hanna'))!.id;
            recLoan = (await ctrl.lendMoney(
              partyId: pId,
              sourceAccountId: 'acc-cbe',
              amountCents: 50000,
              date: CalendarDate(year: 2026, month: 10, day: 1),
              description: 'Rec interest+fee',
            ))!;
            payLoan = (await ctrl.borrowMoney(
              partyId: pId,
              destinationAccountId: 'acc-cbe',
              amountCents: 30000,
              date: CalendarDate(year: 2026, month: 10, day: 1),
              description: 'Pay interest+fee',
            ))!;
            final feeCatId = ctrl.state.categories
                .firstWhere((c) => c.type == 'expense' && !c.isArchived)
                .id;

            await ctrl.recordDoubleEntrySettlement(
              debt: recLoan,
              settlementAssetAccountId: 'acc-cbe',
              allocatedCents: 10000,
              interestCents: 1000,
              feeCents: 500,
              feeCategoryId: feeCatId,
              settlementDate: '2026-10-02',
              description: 'Rec int fee settle',
            );
            await ctrl.recordDoubleEntrySettlement(
              debt: payLoan,
              settlementAssetAccountId: 'acc-cbe',
              allocatedCents: 10000,
              interestCents: 800,
              feeCents: 300,
              feeCategoryId: feeCatId,
              settlementDate: '2026-10-03',
              description: 'Pay int fee settle',
            );
            await ctrl.recordNonCashSettlement(
              debt: recLoan,
              allocatedCents: 5000,
              settlementDate: '2026-10-04',
              description: 'Non-cash offset',
            );
            final offsetRes = await ctrl.recordReceivableFundedExpense(
              partyId: pId,
              expenseAmountCents: 4000,
              expenseDate: '2026-10-05',
              description: 'Expense offset',
              categoryId: feeCatId,
            );
            final allocs = ctrl.state.settlementAllocations;
            recIntFeeAlloc = allocs.firstWhere(
              (a) => a.debtId == recLoan.id && a.allocatedCents == 10000,
            );
            payIntFeeAlloc = allocs.firstWhere(
              (a) => a.debtId == payLoan.id && a.allocatedCents == 10000,
            );
            nonCashAlloc = allocs.firstWhere(
              (a) => a.debtId == recLoan.id && a.allocatedCents == 5000,
            );
            expOffsetAlloc = offsetRes!.allocations.single;
          });

          final confirmBtn = find.byKey(
            const ValueKey<String>('pb_void_settlement_confirm_btn'),
          );

          for (final caseData in [
            (recIntFeeAlloc, recLoan.id, false, false),
            (payIntFeeAlloc, payLoan.id, false, false),
            (nonCashAlloc, recLoan.id, true, false),
            (expOffsetAlloc, recLoan.id, false, true),
          ]) {
            await tester.pumpWidget(
              _wrapChild(
                tester,
                Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () =>
                        PeopleBalancesSheets.showVoidSettlementDialog(
                      ctx,
                      controller: ctrl,
                      record: DebtTimelineSettlementRecord(
                        allocation: caseData.$1,
                        isVoided: false,
                        isNonCash: caseData.$3,
                      ),
                      isExpenseOffset: caseData.$4,
                      expectedDebtId: caseData.$2,
                      expectedPartyId: pId,
                    ),
                    child: Text('Open ${caseData.$1.id}'),
                  ),
                ),
              ),
            );
            await tester.tap(find.text('Open ${caseData.$1.id}'));
            await tester.pumpAndSettle();
            expect(
              find.byKey(
                  const ValueKey<String>('pb_void_integrity_error_banner')),
              findsNothing,
            );
            expect(
                tester.widget<DaywellButton>(confirmBtn).onPressed, isNotNull);
            await tester.tap(find.text('Cancel'));
            await tester.pumpAndSettle();
          }

          // Expense offset assigned specifically to SystemControlAccounts.feeCategoryId
          // must still be recognized as a valid expense offset (not a bank fee).
          final baseState = ctrl.state;
          ctrl.emitOverride(
            baseState.copyWith(
              postings: [
                for (final p in baseState.postings)
                  if (p.entryId == expOffsetAlloc.settlementEntryId &&
                      p.direction == PostingDirection.debit)
                    PostingModel(
                      id: p.id,
                      entryId: p.entryId,
                      accountId: p.accountId,
                      amountCents: p.amountCents,
                      direction: p.direction,
                      accountMovementDate: p.accountMovementDate,
                      categoryId: SystemControlAccounts.feeCategoryId,
                    )
                  else
                    p,
              ],
            ),
          );
          await tester.tap(find.text('Open ${expOffsetAlloc.id}'));
          await tester.pumpAndSettle();
          expect(
            find.byKey(
                const ValueKey<String>('pb_void_integrity_error_banner')),
            findsNothing,
          );
          expect(tester.widget<DaywellButton>(confirmBtn).onPressed, isNotNull);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        },
      );

      testWidgets(
        'shows warning when a new eligible loan appears while multi-loan sheet is open without auto-allocating in manual mode',
        (WidgetTester tester) async {
          final f = await _createFixture(tester);
          late final String pId;
          late final DebtModel initialLoan;
          late final DebtModel addedLoan;

          await tester.runAsync(() async {
            pId = (await f.controller.createParty(name: 'Dawit'))!.id;
            initialLoan = (await f.controller.lendMoney(
              partyId: pId,
              sourceAccountId: 'acc-cbe',
              amountCents: 20000,
              date: CalendarDate(year: 2026, month: 10, day: 1),
              description: 'Initial loan',
            ))!;
          });

          await _openMultiSettleSheet(
            tester,
            controller: f.controller,
            partyId: pId,
            isReceivable: true,
          );

          final manualChip = find.byKey(
            const ValueKey<String>('pb_multi_strategy_manual_chip'),
          );
          await tester.ensureVisible(manualChip);
          await tester.tap(manualChip);
          await tester.pumpAndSettle();

          final initialField = find.byKey(
            ValueKey<String>('pb_manual_alloc_field_${initialLoan.id}'),
          );
          await tester.ensureVisible(initialField);
          await tester.enterText(initialField, '100');
          await tester.pumpAndSettle();

          await tester.runAsync(() async {
            addedLoan = (await f.controller.lendMoney(
              partyId: pId,
              sourceAccountId: 'acc-cash',
              amountCents: 15000,
              date: CalendarDate(year: 2026, month: 10, day: 2),
              description: 'Added mid-session loan',
            ))!;
          });
          await tester.pumpAndSettle();

          expect(
            find.byKey(
                const ValueKey<String>('pb_multi_live_state_warning_banner')),
            findsOneWidget,
          );
          expect(
            find.textContaining('A new eligible loan was added'),
            findsOneWidget,
          );

          final addedField = find.byKey(
            ValueKey<String>('pb_manual_alloc_field_${addedLoan.id}'),
          );
          expect(addedField, findsOneWidget);
          expect(
            tester.widget<DaywellTextField>(addedField).controller?.text,
            isEmpty,
          );
          expect(
            tester.widget<DaywellTextField>(initialField).controller?.text,
            '100',
          );
        },
      );
    },
  );
}
