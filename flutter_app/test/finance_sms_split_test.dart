import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/ui/screens/finance/finance_plan_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Flexible SMS Transaction Splitting & Optional Receivables', () {
    Future<
        ({
          AppDatabase db,
          DriftFinanceRepository repo,
          AccountModel cbe,
          AccountModel telebirr,
          PartyModel sara,
          PartyModel dawit,
        })> createFixture() async {
      final db = AppDatabase(NativeDatabase.memory());
      final repo = DriftFinanceRepository(db);
      final cbe = AccountModel(
        id: 'acc-cbe',
        name: 'CBE Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 1000000,
      );
      final telebirr = AccountModel(
        id: 'acc-telebirr',
        name: 'Telebirr',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 500000,
      );
      await repo.completeFinanceSetup([cbe, telebirr]);
      final sara = await repo.createParty(
        PartyModel(id: 'party-sara', name: 'Sara'),
      );
      final dawit = await repo.createParty(
        PartyModel(id: 'party-dawit', name: 'Dawit'),
      );
      return (
        db: db,
        repo: repo,
        cbe: cbe,
        telebirr: telebirr,
        sara: sara,
        dawit: dawit,
      );
    }

    test(
      'validates exact integer cents sum, positive amounts, categories, and optional partyId',
      () {
        final categories = [
          TransactionCategoryModel(
            id: 'cat-food',
            name: 'Food',
            type: 'expense',
            colorHex: '#1B4D3E',
          ),
          TransactionCategoryModel(
            id: 'cat-salary',
            name: 'Salary',
            type: 'income',
            colorHex: '#16A34A',
          ),
        ];
        final parties = [
          PartyModel(id: 'party-sara', name: 'Sara'),
          PartyModel(id: 'party-old', name: 'Old', isArchived: true),
        ];

        final under = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 100000,
          allocations: const [
            SmsSplitAllocationModel(
              id: 'a1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 60000,
              categoryId: 'cat-food',
            ),
          ],
          categories: categories,
          parties: parties,
        );
        expect(under.isValid, isFalse);
        expect(under.remainingCents, 40000);

        final over = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 100000,
          allocations: const [
            SmsSplitAllocationModel(
              id: 'a1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 110000,
              categoryId: 'cat-food',
            ),
          ],
          categories: categories,
          parties: parties,
        );
        expect(over.isValid, isFalse);
        expect(over.remainingCents, -10000);

        final zero = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 100000,
          allocations: const [
            SmsSplitAllocationModel(
              id: 'a1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 100000,
              categoryId: 'cat-food',
            ),
            SmsSplitAllocationModel(
              id: 'a2',
              type: SmsSplitAllocationType.receivable,
              amountCents: 0,
            ),
          ],
          categories: categories,
          parties: parties,
        );
        expect(zero.isValid, isFalse);

        final archivedParty = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 100000,
          allocations: const [
            SmsSplitAllocationModel(
              id: 'a1',
              type: SmsSplitAllocationType.receivable,
              amountCents: 100000,
              partyId: 'party-old',
            ),
          ],
          categories: categories,
          parties: parties,
        );
        expect(archivedParty.isValid, isFalse);

        final valid = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 100000,
          allocations: const [
            SmsSplitAllocationModel(
              id: 'a1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 40000,
              categoryId: 'cat-food',
            ),
            SmsSplitAllocationModel(
              id: 'a2',
              type: SmsSplitAllocationType.receivable,
              amountCents: 60000,
              description: 'To identify later',
            ),
          ],
          categories: categories,
          parties: parties,
        );
        expect(valid.isValid, isTrue);
        expect(valid.remainingCents, 0);
      },
    );

    test(
      'saves pending split review without mutating ledger, posts mixed split with single bank credit, settles unassigned receivable, and assigns person later without extra entries',
      () async {
        final f = await createFixture();
        try {
          const rawSms =
              'Dear Customer, your Account 1000****4567 has been debited with ETB 3,000.00. '
              'Service charge of ETB 5.00 and VAT of ETB 0.75. Ref FT26099SPLIT1.';
          final imported = await f.repo.importSmsDrafts(
            rawMessages: [rawSms],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 4, 5, 9, 0),
          );
          expect(imported.importedCount, 1);
          final draft = imported.importedDrafts.first;

          final entriesBeforeSave = await f.repo.getJournalEntries();
          final debtsBeforeSave = await f.repo.getDebts();

          const splitRows = [
            SmsSplitAllocationModel(
              id: 's1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 100000,
              categoryId: 'cat-food',
              description: 'My groceries',
            ),
            SmsSplitAllocationModel(
              id: 's2',
              type: SmsSplitAllocationType.receivable,
              amountCents: 120000,
              partyId: 'party-sara',
              dueDate: '2026-04-20',
              description: 'Sara items',
            ),
            SmsSplitAllocationModel(
              id: 's3',
              type: SmsSplitAllocationType.receivable,
              amountCents: 80000,
              description: 'Office snacks (TBD)',
            ),
          ];

          // Pending save does not touch ledger or debts
          final savedDraft = await f.repo.updateSmsDraftReview(
            draftId: draft.id,
            reviewedSplitAllocations: splitRows,
          );
          expect(savedDraft.reviewedSplitAllocations?.length, 3);
          expect(
            (await f.repo.getJournalEntries()).length,
            entriesBeforeSave.length,
          );
          expect((await f.repo.getDebts()).length, debtsBeforeSave.length);

          // Approve split draft
          final approved = await f.repo.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: f.cbe.id,
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 5),
            description: 'Group supermarket run',
            splitAllocations: splitRows,
          );
          expect(approved.entry.entryType, EntryType.splitExpense);
          expect(approved.draft.status, SmsDraftStatus.approved);
          expect(approved.draft.principalCents, draft.principalCents);
          expect(approved.draft.rawSmsText, rawSms);

          // Single credit posting on CBE account
          final postings = await f.repo.getPostings();
          final entryPostings =
              postings.where((p) => p.entryId == approved.entry.id).toList();
          final bankCredits =
              entryPostings.where((p) => p.accountId == f.cbe.id).toList();
          expect(bankCredits.length, 1);
          expect(bankCredits.first.direction, PostingDirection.credit);
          expect(
            bankCredits.first.amountCents,
            draft.principalCents + draft.totalFeesCents,
          );

          // Two receivable debts created; unassigned has null partyId (no fake party)
          final debts = await f.repo.getDebts();
          expect(debts.length, 2);
          expect((await f.repo.getParties()).length, 2);
          final unassigned = debts.firstWhere((d) => d.isUnassignedReceivable);
          expect(unassigned.partyId, isNull);
          expect(unassigned.principalCents, 80000);
          expect(unassigned.outstandingCents, 80000);
          expect(unassigned.description, 'Office snacks (TBD)');

          // Partial repayment before assigning a person
          final settleBuilt = DoubleEntryEngine.buildDebtSettlement(
            settlementEntryId: 'entry-settle-unassigned',
            debt: unassigned,
            settlementAssetAccountId: f.telebirr.id,
            debtAccountId: SystemControlAccounts.receivable,
            allocatedPrincipalCents: 30000,
            settlementDate: '2026-04-07',
            description: 'Partial repayment',
          );
          await f.repo.recordSettlement(
            allocation: settleBuilt['allocation'] as SettlementAllocationModel,
            settlementEntry: settleBuilt['entry'] as JournalEntryModel,
            settlementPostings: settleBuilt['postings'] as List<PostingModel>,
            updatedDebt: settleBuilt['updatedDebt'] as DebtModel,
          );

          final entryCountBeforeAssign =
              (await f.repo.getJournalEntries()).length;
          final assigned = await f.repo.assignDebtParty(
            debtId: unassigned.id,
            partyId: f.dawit.id,
          );
          expect(assigned.partyId, f.dawit.id);
          expect(assigned.principalCents, 80000);
          expect(assigned.outstandingCents, 50000);
          expect(assigned.description, 'Office snacks (TBD)');
          expect(
            (await f.repo.getJournalEntries()).length,
            entryCountBeforeAssign,
          );

          // Export & restore round-trip via DatabasePersistenceCoordinator
          final coordinator = DatabasePersistenceCoordinator(f.db);
          final exported = await coordinator.exportSnapshot();
          expect(exported['databaseSchemaVersion'], 16);

          final restoredDb = AppDatabase(NativeDatabase.memory());
          try {
            final restoredCoordinator =
                DatabasePersistenceCoordinator(restoredDb);
            await restoredCoordinator.importSnapshot(exported);
            final restoredRepo = DriftFinanceRepository(restoredDb);
            final restoredDebts = await restoredRepo.getDebts();
            expect(restoredDebts.length, 2);
            final restoredDawit =
                restoredDebts.firstWhere((d) => d.id == unassigned.id);
            expect(restoredDawit.partyId, f.dawit.id);
            expect(restoredDawit.outstandingCents, 50000);
            expect(restoredDawit.description, 'Office snacks (TBD)');
          } finally {
            await restoredDb.close();
          }
        } finally {
          await f.db.close();
        }
      },
    );

    test(
      'schema v16 creates nullable debts_table.party_id and optional description column',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        try {
          expect(db.schemaVersion, 16);
          final cols =
              await db.customSelect("PRAGMA table_info('debts_table')").get();
          final partyCol =
              cols.firstWhere((r) => r.read<String>('name') == 'party_id');
          expect(partyCol.read<int>('notnull'), 0);
          expect(
            cols.any((r) => r.read<String>('name') == 'description'),
            isTrue,
          );
        } finally {
          await db.close();
        }
      },
    );

    test(
      'persists SMS split with receivables linked to multiple distinct people, balanced postings, and People/Debts state',
      () async {
        final f = await createFixture();
        try {
          const rawSms =
              'Dear Customer, your Account 1000****4567 has been debited with ETB 4,500.00. '
              'Service charge of ETB 5.00 and VAT of ETB 0.75. Ref FT26099MULTIPPL.';
          final imported = await f.repo.importSmsDrafts(
            rawMessages: [rawSms],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 4, 6, 10, 0),
          );
          final draft = imported.importedDrafts.single;

          const allocations = [
            SmsSplitAllocationModel(
              id: 'm1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 150000,
              categoryId: 'cat-food',
              description: 'Group dinner',
            ),
            SmsSplitAllocationModel(
              id: 'm2',
              type: SmsSplitAllocationType.receivable,
              amountCents: 180000,
              partyId: 'party-sara',
              dueDate: '2026-04-20',
              description: 'Sara flight ticket',
            ),
            SmsSplitAllocationModel(
              id: 'm3',
              type: SmsSplitAllocationType.receivable,
              amountCents: 120000,
              partyId: 'party-dawit',
              dueDate: '2026-04-25',
              description: 'Dawit hotel share',
            ),
          ];

          final approved = await f.repo.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: f.cbe.id,
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 6),
            description: 'Team trip booking',
            splitAllocations: allocations,
          );

          final entryPostings = (await f.repo.getPostings())
              .where((p) => p.entryId == approved.entry.id)
              .toList(growable: false);
          DoubleEntryEngine.validateBalancedEntry(entryPostings);

          final totalDebits = entryPostings
              .where((p) => p.direction == PostingDirection.debit)
              .fold<int>(0, (sum, p) => sum + p.amountCents);
          final totalCredits = entryPostings
              .where((p) => p.direction == PostingDirection.credit)
              .fold<int>(0, (sum, p) => sum + p.amountCents);
          expect(totalDebits, 450575);
          expect(totalCredits, 450575);

          final debts = await f.repo.getDebts();
          expect(debts.length, 2);
          final saraDebt = debts.firstWhere((d) => d.partyId == f.sara.id);
          final dawitDebt = debts.firstWhere((d) => d.partyId == f.dawit.id);
          expect(saraDebt.id, isNot(dawitDebt.id));
          expect(saraDebt.originEntryId, approved.entry.id);
          expect(dawitDebt.originEntryId, approved.entry.id);
          expect(saraDebt.principalCents, 180000);
          expect(saraDebt.outstandingCents, 180000);
          expect(saraDebt.dueDate, '2026-04-20');
          expect(saraDebt.description, 'Sara flight ticket');
          expect(dawitDebt.principalCents, 120000);
          expect(dawitDebt.outstandingCents, 120000);
          expect(dawitDebt.dueDate, '2026-04-25');
          expect(dawitDebt.description, 'Dawit hotel share');

          final controller = FinanceController(repository: f.repo);
          try {
            await controller.loadAll();
            expect(controller.state.debts.length, 2);
            expect(controller.state.totalReceivablesCents, 300000);
            expect(
              controller.state.debts
                  .where((d) => d.isUnassignedReceivable)
                  .isEmpty,
              isTrue,
            );
          } finally {
            controller.dispose();
          }
        } finally {
          await f.db.close();
        }
      },
    );

    test(
      'expense reporting, category spend, liquid cash, net position, and fee accounting exclude receivable allocations and repayments from P&L',
      () async {
        final f = await createFixture();
        final controller = FinanceController(repository: f.repo);
        try {
          await controller.loadAll();
          expect(controller.state.liquidCashCents, 1500000);
          expect(controller.state.netFinancialPositionCents, 1500000);

          const rawSms =
              'Dear Customer, your Account 1000****4567 has been debited with ETB 3,000.00. '
              'Service charge of ETB 5.00 and VAT of ETB 0.75. Ref FT26099PNL1.';
          final batch = await controller.importSmsMessages(
            rawMessages: const [rawSms],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 4, 5, 9, 0),
          );
          final draft = batch!.importedDrafts.single;

          const allocations = [
            SmsSplitAllocationModel(
              id: 'p1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 70000,
              categoryId: 'cat-food',
              description: 'Lunch',
            ),
            SmsSplitAllocationModel(
              id: 'p2',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 30000,
              categoryId: 'cat-transport',
              description: 'Taxi',
            ),
            SmsSplitAllocationModel(
              id: 'r1',
              type: SmsSplitAllocationType.receivable,
              amountCents: 120000,
              partyId: 'party-sara',
              dueDate: '2026-04-20',
              description: 'Sara tickets',
            ),
            SmsSplitAllocationModel(
              id: 'r2',
              type: SmsSplitAllocationType.receivable,
              amountCents: 80000,
              description: 'Unassigned coffee run',
            ),
          ];

          final entry = await controller.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: f.cbe.id,
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 5),
            description: 'Mixed outing with fees',
            splitAllocations: allocations,
          );
          expect(entry, isNotNull);
          expect(entry!.entryType, EntryType.splitExpense);

          final aprilStart = CalendarDate(year: 2026, month: 4, day: 1);
          final aprilEnd = CalendarDate(year: 2026, month: 4, day: 30);

          // Personal expenses (70,000 + 30,000) + fees (575) appear in expense totals;
          // receivables (200,000) do not appear as expenses or income.
          final pnlAfterIssue =
              controller.state.occurrencePnlForRange(aprilStart, aprilEnd);
          expect(pnlAfterIssue.incomeCents, 0);
          expect(pnlAfterIssue.expenseCents, 100575);

          // Each personal allocation appears under its exact category; fee retains fee-accounting.
          final spendByCat = controller.state.categorySpendForMonth('2026-04');
          expect(spendByCat['cat-food'], 70000);
          expect(spendByCat['cat-transport'], 30000);
          expect(spendByCat[SystemControlAccounts.feeCategoryId], 575);
          expect(
            spendByCat.values.fold<int>(0, (sum, v) => sum + v),
            100575,
          );

          final entryPostings = controller.state.postings
              .where((p) => p.entryId == entry.id)
              .toList(growable: false);
          final feePostings = entryPostings
              .where(
                (p) =>
                    p.accountId == SystemControlAccounts.expense &&
                    p.categoryId == SystemControlAccounts.feeCategoryId,
              )
              .toList(growable: false);
          expect(feePostings.length, 1);
          expect(feePostings.single.amountCents, 575);
          expect(feePostings.single.note, contains('Service charge'));

          // Receivable issuance reduces liquid cash by full cash outflow (never increases cash),
          // excludes receivables from available-to-spend, and counts receivables once in net position.
          expect(controller.state.getAccountBalanceCents(f.cbe), 1000000 - 300575);
          expect(controller.state.liquidCashCents, 1500000 - 300575);
          expect(controller.state.availableToSpendCents, 1500000 - 300575);
          expect(controller.state.totalReceivablesCents, 200000);
          expect(
            controller.state.netFinancialPositionCents,
            (1500000 - 300575) + 200000,
          );

          // Repaying a receivable reduces outstanding receivable & increases receiving account,
          // without classifying repayment as new income or altering net financial position.
          final saraDebt = controller.state.debts
              .firstWhere((d) => d.partyId == f.sara.id);
          await controller.recordDoubleEntrySettlement(
            debt: saraDebt,
            settlementAssetAccountId: f.telebirr.id,
            allocatedCents: 60000,
            settlementDate: '2026-04-10',
            description: 'Sara partial repayment',
          );
          expect(controller.state.errorMessage, isNull);
          expect(controller.state.totalReceivablesCents, 140000);
          expect(controller.state.getAccountBalanceCents(f.telebirr), 560000);
          expect(
            controller.state.liquidCashCents,
            1500000 - 300575 + 60000,
          );

          final pnlAfterRepay =
              controller.state.occurrencePnlForRange(aprilStart, aprilEnd);
          expect(pnlAfterRepay.incomeCents, 0);
          expect(pnlAfterRepay.expenseCents, 100575);
          expect(
            controller.state.netFinancialPositionCents,
            (1500000 - 300575) + 200000,
          );
        } finally {
          controller.dispose();
          await f.db.close();
        }
      },
    );

    test(
      'rejects duplicate split approval on the same draft without creating extra entries, postings, debts, or balance changes while preserving matched-transfer protection',
      () async {
        final f = await createFixture();
        try {
          const splitSms =
              'Dear Customer, your Account 1000****4567 has been debited with ETB 2,000.00. '
              'Ref FT26099DUP1.';
          final splitImported = await f.repo.importSmsDrafts(
            rawMessages: const [splitSms],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 4, 8, 9, 0),
          );
          final splitDraft = splitImported.importedDrafts.single;
          const allocations = [
            SmsSplitAllocationModel(
              id: 'd1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 120000,
              categoryId: 'cat-food',
            ),
            SmsSplitAllocationModel(
              id: 'd2',
              type: SmsSplitAllocationType.receivable,
              amountCents: 80000,
              partyId: 'party-sara',
              description: 'Sara duplicate check',
            ),
          ];

          await f.repo.approveSmsDraft(
            draftId: splitDraft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: f.cbe.id,
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 8),
            description: 'Initial split approval',
            splitAllocations: allocations,
          );

          final entriesBefore = (await f.repo.getJournalEntries()).length;
          final postingsBefore = (await f.repo.getPostings()).length;
          final debtsBefore = (await f.repo.getDebts()).length;
          final cbeBalanceBefore = DoubleEntryEngine.calculateAccountBalance(
            account: f.cbe,
            postings: await f.repo.getPostings(),
            entries: await f.repo.getJournalEntries(),
          );

          await expectLater(
            () => f.repo.approveSmsDraft(
              draftId: splitDraft.id,
              finalType: SmsSuggestedTransactionType.expense,
              accountId: f.cbe.id,
              occurrenceDate: CalendarDate(year: 2026, month: 4, day: 8),
              description: 'Duplicate split approval',
              splitAllocations: allocations,
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );

          expect((await f.repo.getJournalEntries()).length, entriesBefore);
          expect((await f.repo.getPostings()).length, postingsBefore);
          expect((await f.repo.getDebts()).length, debtsBefore);
          final cbeBalanceAfter = DoubleEntryEngine.calculateAccountBalance(
            account: f.cbe,
            postings: await f.repo.getPostings(),
            entries: await f.repo.getJournalEntries(),
          );
          expect(cbeBalanceAfter, cbeBalanceBefore);

          // Matched-transfer counterpart protection remains active alongside split approvals.
          const cbeTransferSms =
              'You have successfully transferred ETB 1,000.00 from account 1****4567 to account 1****8888 (My Wallet). '
              'Your current balance is ETB 7,000.00. https://apps.cbe.com.et:100/?id=FT26330SPLITXFER';
          const telebirrCounterpartSms =
              'You have received ETB 1,000.00 from Wallet Transfer (1****4567) on 08/04/2026 12:02:00. '
              'Your transaction number is TB26330SPLITXFER. Your current E-Money Account balance is ETB 6,000.00.';
          final transferBatch = await f.repo.importSmsDrafts(
            rawMessages: const [cbeTransferSms, telebirrCounterpartSms],
            receivedAtUtc: DateTime.utc(2026, 4, 8, 9, 5),
          );
          final cbeLeg = transferBatch.importedDrafts
              .firstWhere((d) => d.provider == SmsProvider.cbe);
          final tbLeg = transferBatch.importedDrafts
              .firstWhere((d) => d.provider == SmsProvider.telebirr);

          await f.repo.approveSmsDraft(
            draftId: cbeLeg.id,
            finalType: SmsSuggestedTransactionType.transfer,
            accountId: f.cbe.id,
            destinationAccountId: f.telebirr.id,
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 8),
            description: 'Transfer to Telebirr',
          );

          await expectLater(
            () => f.repo.approveSmsDraft(
              draftId: tbLeg.id,
              finalType: SmsSuggestedTransactionType.income,
              accountId: f.telebirr.id,
              categoryId: 'cat-salary',
              occurrenceDate: CalendarDate(year: 2026, month: 4, day: 8),
              description: 'Counterpart duplicate',
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
        } finally {
          await f.db.close();
        }
      },
    );

    test(
      'FinanceController approveSmsDraft(splitAllocations) and assignDebtParty update state on success and fail cleanly without corrupting state on invalid inputs',
      () async {
        final f = await createFixture();
        final controller = FinanceController(repository: f.repo);
        try {
          await controller.loadAll();
          final archivedParty = await f.repo.createParty(
            PartyModel(
              id: 'party-archived',
              name: 'Archived Person',
              isArchived: true,
            ),
          );
          await controller.loadAll();

          const rawSms =
              'Dear Customer, your Account 1000****4567 has been debited with ETB 1,500.00. '
              'Ref FT26099CTRL1.';
          final batch = await controller.importSmsMessages(
            rawMessages: const [rawSms],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 4, 9, 9, 0),
          );
          final draft = batch!.importedDrafts.single;

          // Invalid split allocation failure leaves state untouched and sets errorMessage.
          final entriesBeforeInvalid = controller.state.journalEntries.length;
          final invalidEntry = await controller.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: f.cbe.id,
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 9),
            description: 'Invalid split sum',
            splitAllocations: const [
              SmsSplitAllocationModel(
                id: 'bad1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 100000,
                categoryId: 'cat-food',
              ),
            ],
          );
          expect(invalidEntry, isNull);
          expect(controller.state.errorMessage, isNotNull);
          expect(controller.state.journalEntries.length, entriesBeforeInvalid);
          expect(controller.state.debts, isEmpty);
          expect(
            controller.state.smsDrafts
                .firstWhere((d) => d.id == draft.id)
                .status,
            SmsDraftStatus.needsReview,
          );

          // Valid split approval updates entries, postings, debts, drafts, and receivables.
          final approvedEntry = await controller.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: f.cbe.id,
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 9),
            description: 'Valid controller split',
            splitAllocations: const [
              SmsSplitAllocationModel(
                id: 'ok1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 60000,
                categoryId: 'cat-food',
              ),
              SmsSplitAllocationModel(
                id: 'ok2',
                type: SmsSplitAllocationType.receivable,
                amountCents: 90000,
                description: 'Unassigned coffee tab',
              ),
            ],
          );
          expect(approvedEntry, isNotNull);
          expect(approvedEntry!.entryType, EntryType.splitExpense);
          expect(controller.state.errorMessage, isNull);
          expect(controller.state.debts.length, 1);
          expect(controller.state.totalReceivablesCents, 90000);
          expect(controller.state.liquidCashCents, 1500000 - 150000);
          expect(
            controller.state.smsDrafts
                .firstWhere((d) => d.id == draft.id)
                .status,
            SmsDraftStatus.approved,
          );

          final unassigned = controller.state.debts.single;
          expect(unassigned.partyId, isNull);

          // Duplicate approval through controller returns null, sets errorMessage, leaves counts intact.
          final countAfterApprove = controller.state.journalEntries.length;
          final dupResult = await controller.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: f.cbe.id,
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 9),
            description: 'Duplicate attempt',
            splitAllocations: const [
              SmsSplitAllocationModel(
                id: 'ok1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 150000,
                categoryId: 'cat-food',
              ),
            ],
          );
          expect(dupResult, isNull);
          expect(controller.state.errorMessage, isNotNull);
          expect(controller.state.journalEntries.length, countAfterApprove);
          expect(controller.state.debts.length, 1);

          // Invalid assignDebtParty (missing or archived party) fails cleanly without changing debt.
          final missingAssign = await controller.assignDebtParty(
            debtId: unassigned.id,
            partyId: 'party-does-not-exist',
          );
          expect(missingAssign, isNull);
          expect(controller.state.errorMessage, isNotNull);
          expect(controller.state.debts.single.partyId, isNull);

          final archivedAssign = await controller.assignDebtParty(
            debtId: unassigned.id,
            partyId: archivedParty.id,
          );
          expect(archivedAssign, isNull);
          expect(controller.state.errorMessage, isNotNull);
          expect(controller.state.debts.single.partyId, isNull);

          // Valid assignDebtParty updates controller state cleanly with zero extra entries.
          final assignedDebt = await controller.assignDebtParty(
            debtId: unassigned.id,
            partyId: f.dawit.id,
          );
          expect(assignedDebt, isNotNull);
          expect(assignedDebt!.partyId, f.dawit.id);
          expect(controller.state.errorMessage, isNull);
          expect(controller.state.debts.single.partyId, f.dawit.id);
          expect(controller.state.journalEntries.length, countAfterApprove);
        } finally {
          controller.dispose();
          await f.db.close();
        }
      },
    );

    test(
      'Finance-only backup and restore preserves unassigned receivables, due dates, descriptions, and settlement history while keeping non-Finance tables and local SMS drafts untouched',
      () async {
        final f = await createFixture();
        final controller = FinanceController(repository: f.repo);
        try {
          await controller.loadAll();

          final nowUtc = DateTime.utc(2026, 4, 10, 12, 0);
          await f.db.into(f.db.tasks).insert(
                TasksCompanion.insert(
                  id: 'task-keep-1',
                  title: 'Keep existing task',
                  createdAt: nowUtc,
                  updatedAt: nowUtc,
                ),
              );
          await f.db.into(f.db.notes).insert(
                NotesCompanion.insert(
                  id: 'note-keep-1',
                  title: 'Keep existing note',
                  content: '{"document":{"type":"page","children":[]}}',
                  createdAt: nowUtc,
                  updatedAt: nowUtc,
                ),
              );
          await f.db.into(f.db.appSettings).insert(
                AppSettingsCompanion.insert(
                  key: 'theme_mode',
                  value: 'dark',
                  updatedAt: nowUtc,
                ),
              );

          const splitSms =
              'Dear Customer, your Account 1000****4567 has been debited with ETB 1,800.00. '
              'Ref FT26099FINONLY.';
          final batch = await controller.importSmsMessages(
            rawMessages: const [splitSms],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: nowUtc,
          );
          final splitDraft = batch!.importedDrafts.single;

          await controller.approveSmsDraft(
            draftId: splitDraft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: f.cbe.id,
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 10),
            description: 'Team lunch',
            splitAllocations: const [
              SmsSplitAllocationModel(
                id: 'f1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 80000,
                categoryId: 'cat-food',
              ),
              SmsSplitAllocationModel(
                id: 'f2',
                type: SmsSplitAllocationType.receivable,
                amountCents: 100000,
                dueDate: '2026-04-28',
                description: 'Guest meal to identify',
              ),
            ],
          );

          final unassignedBefore = controller.state.debts
              .firstWhere((d) => d.isUnassignedReceivable);
          await controller.recordDoubleEntrySettlement(
            debt: unassignedBefore,
            settlementAssetAccountId: f.telebirr.id,
            allocatedCents: 35000,
            settlementDate: '2026-04-12',
            description: 'Partial unassigned repayment',
          );
          expect(controller.state.errorMessage, isNull);

          final exportedJson = await controller.exportFinanceOnlyJson();
          final decoded = jsonDecode(exportedJson) as Map<String, dynamic>;
          expect(decoded['financeOnly'], isTrue);
          expect(decoded.containsKey('smsDrafts'), isFalse);
          expect(decoded.containsKey('tasks'), isFalse);
          expect(decoded.containsKey('notes'), isFalse);
          final exportedDebts = (decoded['debts'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
          final exportedUnassigned = exportedDebts
              .firstWhere((d) => d['id'] == unassignedBefore.id);
          expect(exportedUnassigned['partyId'], isNull);
          expect(exportedUnassigned['principalCents'], 100000);
          expect(exportedUnassigned['outstandingCents'], 65000);
          expect(exportedUnassigned['description'], 'Guest meal to identify');
          expect(exportedUnassigned['dueDate'], '2026-04-28');

          // Mutate local state & add a separate local-only SMS draft before restoring.
          await controller.recordDirectExpense(
            accountId: f.cbe.id,
            categoryId: 'cat-transport',
            amountCents: 25000,
            date: CalendarDate(year: 2026, month: 4, day: 13),
            description: 'Post-export ephemeral expense',
          );
          await controller.importSmsMessages(
            rawMessages: const [
              'Dear Customer, your Account 1000****4567 has been debited with ETB 99.00. Ref FT26099LOCALONLY.',
            ],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: nowUtc.add(const Duration(hours: 1)),
          );
          expect(controller.state.smsDrafts.length, 2);

          final importedOk =
              await controller.importFinanceOnlyJson(exportedJson);
          expect(importedOk, isTrue);
          expect(controller.state.errorMessage, isNull);
          expect(
            controller.state.journalEntries.any(
              (e) => e.description == 'Post-export ephemeral expense',
            ),
            isFalse,
          );

          // Verify unassigned receivable, settlement history, non-Finance data, and local SMS drafts.
          final restoredDebt = controller.state.debts
              .firstWhere((d) => d.id == unassignedBefore.id);
          expect(restoredDebt.partyId, isNull);
          expect(restoredDebt.principalCents, 100000);
          expect(restoredDebt.outstandingCents, 65000);
          expect(restoredDebt.description, 'Guest meal to identify');
          expect(restoredDebt.dueDate, '2026-04-28');
          expect(restoredDebt.status, DebtStatus.active);

          final restoredAllocs = controller.state.settlementAllocations
              .where((a) => a.debtId == unassignedBefore.id)
              .toList(growable: false);
          expect(restoredAllocs.length, 1);
          expect(restoredAllocs.single.allocatedCents, 35000);
          expect(restoredAllocs.single.settlementDate, '2026-04-12');

          expect((await f.db.select(f.db.tasks).get()).single.id, 'task-keep-1');
          expect((await f.db.select(f.db.notes).get()).single.id, 'note-keep-1');
          final themeSetting = await (f.db.select(f.db.appSettings)
                ..where((t) => t.key.equals('theme_mode')))
              .getSingle();
          expect(themeSetting.value, 'dark');
          expect(controller.state.smsDrafts.length, 2);
          expect(
            await f.db.customSelect('PRAGMA foreign_key_check').get(),
            isEmpty,
          );

          // Post-restore person assignment works cleanly without extra journal entries.
          final entriesBeforeAssign = controller.state.journalEntries.length;
          final postRestoreAssigned = await controller.assignDebtParty(
            debtId: restoredDebt.id,
            partyId: f.sara.id,
          );
          expect(postRestoreAssigned, isNotNull);
          expect(postRestoreAssigned!.partyId, f.sara.id);
          expect(postRestoreAssigned.outstandingCents, 65000);
          expect(controller.state.journalEntries.length, entriesBeforeAssign);
        } finally {
          controller.dispose();
          await f.db.close();
        }
      },
    );

    testWidgets(
      'Widget (FinanceSmsDraftsSheet): split transaction editor supports adding/removing portions, multi-category expenses, multiple assigned & unassigned receivables, inline new person, due date, live badges, invalid-sum lock, buffered Save, and one-time Save & Approve',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final db = AppDatabase(NativeDatabase.memory());
        final controller = FinanceController(
          repository: DriftFinanceRepository(db),
        );

        await tester.runAsync(() async {
          await db.ensureInitialized();
          await controller.completeSetup([
            AccountModel(
              id: 'acc-cbe',
              name: 'CBE Checking 4567',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              currencyCode: 'ETB',
              openingBalanceCents: 2000000,
              openingBalanceDate: '2026-04-01',
            ),
            AccountModel(
              id: 'acc-tb',
              name: 'Telebirr Wallet',
              type: AccountType.asset,
              subType: AccountSubType.mobileMoney,
              currencyCode: 'ETB',
              openingBalanceCents: 500000,
              openingBalanceDate: '2026-04-01',
            ),
          ]);
          await controller.createParty(name: 'Sara');
          await controller.createParty(name: 'Dawit');
          await controller.importSmsMessages(
            rawMessages: const [
              'Dear Customer, your Account 1000****4567 has been debited with ETB 3,000.00. '
                  'Service charge of ETB 5.00 and VAT of ETB 0.75. Ref FT26099WIDGETA.',
            ],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 4, 5, 9, 0),
          );
        });

        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 20));
          controller.dispose();
          await tester.runAsync(
            () => db.close().timeout(const Duration(seconds: 10)),
          );
        });

        Future<void> pumpUntil(
          bool Function() condition, {
          required String reason,
        }) async {
          final watch = Stopwatch()..start();
          while (!condition()) {
            if (watch.elapsed > const Duration(seconds: 10)) {
              fail(reason);
            }
            await tester.pump(const Duration(milliseconds: 20));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
          }
          await tester.pumpAndSettle();
        }

        Future<void> scrollToAndTap(
          Finder finder, {
          double delta = 200,
        }) async {
          await tester.scrollUntilVisible(
            finder,
            delta,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        Finder portionCard(int portionNumber) => find
            .ancestor(
              of: find.text('Portion $portionNumber'),
              matching: find.byType(DaywellCard),
            )
            .first;

        Future<void> enterPortionField(
          int portionNumber,
          String label,
          String value,
        ) async {
          final field = find.descendant(
            of: portionCard(portionNumber),
            matching: find.widgetWithText(DaywellTextField, label),
          );
          await tester.scrollUntilVisible(
            field,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(field);
          await tester.pumpAndSettle();
          final input = find.descendant(
            of: field,
            matching: find.byType(TextFormField),
          );
          await tester.enterText(input, value);
          await tester.pumpAndSettle();
        }

        Future<void> selectPortionDropdown<T>(
          int portionNumber,
          String label,
          String optionText,
        ) async {
          final dropdown = find.descendant(
            of: portionCard(portionNumber),
            matching: find.widgetWithText(DaywellDropdownField<T>, label),
          );
          await scrollToAndTap(dropdown);
          await tester.tap(find.text(optionText).last);
          await tester.pumpAndSettle();
        }

        final baselineEntryCount = controller.state.journalEntries.length;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinanceSmsDraftsSheet(controller: controller),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open editor and enable Split transaction.
        await scrollToAndTap(find.text('Edit'));
        await scrollToAndTap(find.text('Split transaction'));

        expect(find.text('Split portions (1)'), findsOneWidget);
        expect(find.text('Original: 3,000.00 ETB'), findsOneWidget);
        expect(find.text('Allocated: 3,000.00 ETB'), findsOneWidget);
        expect(find.text('Remaining: 0.00 ETB'), findsOneWidget);

        // Add portions and verify Remove control works cleanly.
        await scrollToAndTap(find.text('+ Add portion'));
        expect(find.text('Split portions (2)'), findsOneWidget);
        await scrollToAndTap(find.text('+ Add portion'));
        expect(find.text('Split portions (3)'), findsOneWidget);
        final removePortion3 = find.descendant(
          of: portionCard(3),
          matching: find.text('Remove'),
        );
        await scrollToAndTap(removePortion3);
        expect(find.text('Split portions (2)'), findsOneWidget);
        expect(find.text('Portion 3'), findsNothing);

        // Add portions 3..5 to cover multiple personal categories + assigned/new/unassigned receivables.
        await scrollToAndTap(find.text('+ Add portion'));
        await scrollToAndTap(find.text('+ Add portion'));
        await scrollToAndTap(find.text('+ Add portion'));
        expect(find.text('Split portions (5)'), findsOneWidget);

        // Scroll back to top of edit panel before filling Portion 1..5 in order.
        await tester.scrollUntilVisible(
          find.text('Portion 1'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );

        // Portion 1: Personal expense -> Food (700.00 ETB)
        await enterPortionField(1, 'Amount (ETB)', '700.00');
        await selectPortionDropdown<String>(1, 'Category', 'Food');
        await enterPortionField(1, 'Portion note (optional)', 'Groceries');

        // Portion 2: Personal expense -> Transport (300.00 ETB)
        await enterPortionField(2, 'Amount (ETB)', '300.00');
        await selectPortionDropdown<String>(2, 'Category', 'Transport');
        await enterPortionField(2, 'Portion note (optional)', 'Taxi');

        // Portion 3: Receivable -> Existing person Sara + Due date 2026-04-18 (800.00 ETB)
        await selectPortionDropdown<SmsSplitAllocationType>(
          3,
          'Type',
          'Money to collect',
        );
        await enterPortionField(3, 'Amount (ETB)', '800.00');
        await selectPortionDropdown<String>(3, 'Person (optional)', 'Sara');
        await scrollToAndTap(
          find.descendant(
            of: portionCard(3),
            matching: find.text('Set due date'),
          ),
        );
        await tester.tap(
          find.descendant(
            of: find.byType(DatePickerDialog),
            matching: find.text('18'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(DatePickerDialog),
            matching: find.text('OK'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: portionCard(3),
            matching: find.text('Due: 2026-04-18'),
          ),
          findsOneWidget,
        );
        await enterPortionField(3, 'Portion note (optional)', 'Sara lunch');

        // Portion 4: Receivable -> Inline "+ New person" flow creating Mekdes (700.00 ETB)
        await selectPortionDropdown<SmsSplitAllocationType>(
          4,
          'Type',
          'Money to collect',
        );
        await enterPortionField(4, 'Amount (ETB)', '700.00');
        await scrollToAndTap(
          find.descendant(
            of: portionCard(4),
            matching: find.text('+ New person'),
          ),
        );
        expect(find.text('New person'), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextFormField),
          ),
          'Mekdes',
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Add'),
          ),
        );
        await pumpUntil(
          () => controller.state.parties.any((p) => p.name == 'Mekdes'),
          reason: 'Inline + New person dialog did not create Mekdes.',
        );
        expect(
          find.descendant(
            of: portionCard(4),
            matching: find.text('Mekdes'),
          ),
          findsWidgets,
        );
        await enterPortionField(4, 'Portion note (optional)', 'Mekdes coffee');

        // Portion 5: Unassigned receivable with intentionally short amount first -> 400.00 ETB
        await selectPortionDropdown<SmsSplitAllocationType>(
          5,
          'Type',
          'Money to collect',
        );
        await enterPortionField(5, 'Amount (ETB)', '400.00');
        await enterPortionField(
          5,
          'Portion note (optional)',
          'Office supplies (TBD)',
        );
        expect(
          find.descendant(
            of: portionCard(5),
            matching: find.text('Leave unassigned (identify later)'),
          ),
          findsOneWidget,
        );

        // Verify live Original/Allocated/Remaining badges and disabled Save & Approve on invalid sum.
        await tester.scrollUntilVisible(
          find.text('Allocated: 2,900.00 ETB'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Original: 3,000.00 ETB'), findsOneWidget);
        expect(find.text('Allocated: 2,900.00 ETB'), findsOneWidget);
        expect(find.text('Remaining: 100.00 ETB'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Save & Approve'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.textContaining('remaining 100.00 ETB'), findsOneWidget);
        final disabledApproveBtn = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('Save & Approve'),
            matching: find.byType(FilledButton),
          ),
        );
        expect(disabledApproveBtn.onPressed, isNull);

        // Fix Portion 5 to 500.00 ETB -> exact 3,000.00 ETB allocation.
        await enterPortionField(5, 'Amount (ETB)', '500.00');
        await tester.scrollUntilVisible(
          find.text('Allocated: 3,000.00 ETB'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Allocated: 3,000.00 ETB'), findsOneWidget);
        expect(find.text('Remaining: 0.00 ETB'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Save & Approve'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        final enabledApproveBtn = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('Save & Approve'),
            matching: find.byType(FilledButton),
          ),
        );
        expect(enabledApproveBtn.onPressed, isNotNull);

        // Save preserves edits without creating ledger entries or debts.
        await scrollToAndTap(find.text('Save'));
        await pumpUntil(
          () =>
              controller.state.smsDrafts.single.reviewedSplitAllocations
                  ?.length ==
              5,
          reason: 'Save did not persist reviewedSplitAllocations locally.',
        );
        expect(controller.state.journalEntries.length, baselineEntryCount);
        expect(controller.state.debts, isEmpty);
        final savedSplit =
            controller.state.smsDrafts.single.reviewedSplitAllocations!;
        expect(savedSplit[0].categoryId, 'cat-food');
        expect(savedSplit[1].categoryId, 'cat-transport');
        expect(savedSplit[2].dueDate, '2026-04-18');
        expect(savedSplit[3].partyId, isNotNull);
        expect(savedSplit[4].partyId, isNull);
        expect(savedSplit[4].description, 'Office supplies (TBD)');

        // Reopen Edit and Save & Approve to post valid split exactly once.
        await scrollToAndTap(find.text('Edit'));
        expect(find.text('Split portions (5)'), findsOneWidget);
        await scrollToAndTap(find.text('Save & Approve'));
        await pumpUntil(
          () =>
              controller.state.journalEntries.length ==
                  baselineEntryCount + 1 &&
              controller.state.smsDrafts.single.status ==
                  SmsDraftStatus.approved,
          reason: 'Save & Approve did not post the split entry.',
        );

        expect(controller.state.journalEntries.length, baselineEntryCount + 1);
        final postedEntry = controller.state.journalEntries
            .firstWhere((e) => e.entryType == EntryType.splitExpense);
        expect(controller.state.debts.length, 3);
        expect(
          controller.state.debts
              .where((d) => d.originEntryId == postedEntry.id)
              .length,
          3,
        );
        final unassignedDebt = controller.state.debts
            .firstWhere((d) => d.isUnassignedReceivable);
        expect(unassignedDebt.principalCents, 50000);
        expect(unassignedDebt.description, 'Office supplies (TBD)');
      },
    );

    testWidgets(
      'Widget (FinancePlanTab): People/Debts renders Unassigned / To Identify, partially settles before assignment, assigns to new and existing people without extra ledger entries, preserves repayment history, and settles after assignment',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final db = AppDatabase(NativeDatabase.memory());
        final controller = FinanceController(
          repository: DriftFinanceRepository(db),
        );

        late DebtModel debtOne;
        late DebtModel debtTwo;

        await tester.runAsync(() async {
          await db.ensureInitialized();
          await controller.completeSetup([
            AccountModel(
              id: 'acc-cbe',
              name: 'CBE Checking 4567',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              currencyCode: 'ETB',
              openingBalanceCents: 2000000,
              openingBalanceDate: '2026-04-01',
            ),
            AccountModel(
              id: 'acc-tb',
              name: 'Telebirr Wallet',
              type: AccountType.asset,
              subType: AccountSubType.mobileMoney,
              currencyCode: 'ETB',
              openingBalanceCents: 500000,
              openingBalanceDate: '2026-04-01',
            ),
          ]);
          await controller.createParty(name: 'Sara');
          final batch = await controller.importSmsMessages(
            rawMessages: const [
              'Dear Customer, your Account 1000****4567 has been debited with ETB 2,400.00. '
                  'Ref FT26099PLAN1.',
            ],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 4, 5, 9, 0),
          );
          final draft = batch!.importedDrafts.single;
          await controller.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: 'acc-cbe',
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 5),
            description: 'Shared outing',
            splitAllocations: const [
              SmsSplitAllocationModel(
                id: 'p1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 100000,
                categoryId: 'cat-food',
              ),
              SmsSplitAllocationModel(
                id: 'u1',
                type: SmsSplitAllocationType.receivable,
                amountCents: 80000,
                dueDate: '2026-04-18',
                description: 'Shared taxi (TBD)',
              ),
              SmsSplitAllocationModel(
                id: 'u2',
                type: SmsSplitAllocationType.receivable,
                amountCents: 60000,
                dueDate: '2026-04-22',
                description: 'Team snacks (TBD)',
              ),
            ],
          );
          debtOne = controller.state.debts
              .firstWhere((d) => d.description == 'Shared taxi (TBD)');
          debtTwo = controller.state.debts
              .firstWhere((d) => d.description == 'Team snacks (TBD)');
        });

        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 20));
          controller.dispose();
          await tester.runAsync(
            () => db.close().timeout(const Duration(seconds: 10)),
          );
        });

        Future<void> pumpUntil(
          bool Function() condition, {
          required String reason,
        }) async {
          final watch = Stopwatch()..start();
          while (!condition()) {
            if (watch.elapsed > const Duration(seconds: 10)) {
              fail(reason);
            }
            await tester.pump(const Duration(milliseconds: 20));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
          }
          await tester.pumpAndSettle();
        }

        Finder debtCardFor(String description) => find
            .ancestor(
              of: find.text(description),
              matching: find.byType(DaywellCard),
            )
            .first;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: ListenableBuilder(
                listenable: controller,
                builder: (BuildContext _, Widget? __) =>
                    FinancePlanTab(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Filter to Debts & Parties.
        await tester.tap(find.text('Debts & Parties'));
        await tester.pumpAndSettle();

        // Verify Unassigned / To Identify section displays unassigned receivables and balances.
        expect(find.text('Unassigned / To Identify (2)'), findsOneWidget);
        expect(find.text('1,400.00 ETB'), findsOneWidget);
        expect(find.text('Shared taxi (TBD)'), findsOneWidget);
        expect(find.text('800.00 ETB'), findsOneWidget);
        expect(find.text('Team snacks (TBD)'), findsOneWidget);
        expect(find.text('600.00 ETB'), findsOneWidget);

        // Partially settle unassigned receivable 1 (300.00 ETB) BEFORE assignment.
        await tester.tap(
          find.descendant(
            of: debtCardFor('Shared taxi (TBD)'),
            matching: find.text('Settle'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Settle Debt: Unassigned'), findsOneWidget);
        final principalField = find.widgetWithText(
          DaywellTextField,
          'Principal Payment (ETB) *',
        );
        await tester.enterText(
          find.descendant(
            of: principalField,
            matching: find.byType(TextFormField),
          ),
          '300.00',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Post Settlement'));
        await pumpUntil(
          () =>
              controller.state.debts
                  .firstWhere((d) => d.id == debtOne.id)
                  .outstandingCents ==
              50000,
          reason: 'Partial settlement of unassigned receivable did not persist.',
        );

        expect(
          find.descendant(
            of: debtCardFor('Shared taxi (TBD)'),
            matching: find.text('500.00 ETB'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: debtCardFor('Shared taxi (TBD)'),
            matching: find.textContaining('Repayments (1): 300.00 ETB'),
          ),
          findsOneWidget,
        );

        // Capture ledger & debt counts before assigning people.
        final entriesBeforeAssign = controller.state.journalEntries.length;
        final debtsBeforeAssign = controller.state.debts.length;

        // Assign debtOne to a NEWLY created person ("Dawit").
        await tester.tap(
          find.descendant(
            of: debtCardFor('Shared taxi (TBD)'),
            matching: find.text('Assign person'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Assign person'), findsWidgets);
        await tester.tap(find.text('+ Create new person'));
        await tester.pumpAndSettle();
        final newPersonField = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(DaywellTextField, 'New person name'),
        );
        await tester.enterText(
          find.descendant(
            of: newPersonField,
            matching: find.byType(TextFormField),
          ),
          'Dawit',
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Assign'),
          ),
        );
        await pumpUntil(
          () =>
              controller.state.debts
                  .firstWhere((d) => d.id == debtOne.id)
                  .partyId !=
              null,
          reason: 'Assigning new person Dawit did not persist.',
        );

        // Confirm assignment created zero new debts or journal entries and preserved balance/history.
        expect(controller.state.journalEntries.length, entriesBeforeAssign);
        expect(controller.state.debts.length, debtsBeforeAssign);
        final updatedOne =
            controller.state.debts.firstWhere((d) => d.id == debtOne.id);
        expect(updatedOne.outstandingCents, 50000);
        expect(find.text('Unassigned / To Identify (1)'), findsOneWidget);
        expect(
          find.descendant(
            of: debtCardFor('Shared taxi (TBD)'),
            matching: find.text('Dawit'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: debtCardFor('Shared taxi (TBD)'),
            matching: find.text('500.00 ETB'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: debtCardFor('Shared taxi (TBD)'),
            matching: find.textContaining('Repayments (1): 300.00 ETB'),
          ),
          findsOneWidget,
        );

        // Assign debtTwo to EXISTING person ("Sara").
        await tester.tap(
          find.descendant(
            of: debtCardFor('Team snacks (TBD)'),
            matching: find.text('Assign person'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(DaywellDropdownField<String>, 'Person'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sara').last);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Assign'),
          ),
        );
        await pumpUntil(
          () => controller.state.debts
              .where((d) => d.isUnassignedReceivable)
              .isEmpty,
          reason: 'Assigning existing person Sara did not persist.',
        );

        expect(controller.state.journalEntries.length, entriesBeforeAssign);
        expect(controller.state.debts.length, debtsBeforeAssign);
        expect(find.textContaining('Unassigned / To Identify'), findsNothing);
        expect(
          find.descendant(
            of: debtCardFor('Team snacks (TBD)'),
            matching: find.text('Sara'),
          ),
          findsOneWidget,
        );

        // Settle the assigned receivable AFTER assignment.
        await tester.tap(
          find.descendant(
            of: debtCardFor('Team snacks (TBD)'),
            matching: find.text('Settle'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Settle Debt: Sara'), findsOneWidget);
        await tester.tap(find.text('Post Settlement'));
        await pumpUntil(
          () =>
              controller.state.debts
                  .firstWhere((d) => d.id == debtTwo.id)
                  .status ==
              DebtStatus.settled,
          reason: 'Post-assignment settlement did not complete.',
        );
        expect(
          controller.state.debts
              .firstWhere((d) => d.id == debtTwo.id)
              .outstandingCents,
          0,
        );
      },
    );

    test(
      'transfer fee allocation rule: personal expense (120) + bank fee (1) + receivable (80) keeps receivable at 80, deducts bank once, and updates reports/Available-to-Spend',
      () async {
        final f = await createFixture();
        final controller = FinanceController(repository: f.repo);
        try {
          await controller.loadAll();

          // Case 1: Additive fee (120 personal + 80 receivable + 1 fee = 201 bank deduction)
          const rawAdditive =
              'Dear Customer, your Account 1000****4567 has been debited with ETB 200.00. '
              'Service charge of ETB 1.00. Total amount deducted: ETB 201.00. Ref FT26100ADD1.';
          final batch = await controller.importSmsMessages(
            rawMessages: const [rawAdditive],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 4, 12, 9, 0),
          );
          final draft = batch!.importedDrafts.single;
          expect(draft.principalCents, 20000);
          expect(draft.totalFeesCents, 100);
          expect(draft.totalAmountCents, 20100);

          final entry = await controller.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: f.cbe.id,
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 12),
            description: 'ETB 200 split + ETB 1 fee',
            splitAllocations: const [
              SmsSplitAllocationModel(
                id: 'p1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 12000,
                categoryId: 'cat-food',
              ),
              SmsSplitAllocationModel(
                id: 'r1',
                type: SmsSplitAllocationType.receivable,
                amountCents: 8000,
                partyId: 'party-sara',
                description: 'Sara share',
              ),
            ],
          );
          expect(entry, isNotNull);

          final entryPostings = controller.state.postings
              .where((p) => p.entryId == entry!.id)
              .toList(growable: false);
          DoubleEntryEngine.validateBalancedEntry(entryPostings);

          final bankCredits =
              entryPostings.where((p) => p.accountId == f.cbe.id).toList();
          expect(bankCredits.length, 1);
          expect(bankCredits.single.direction, PostingDirection.credit);
          expect(bankCredits.single.amountCents, 20100);

          final spend = controller.state.categorySpendForMonth('2026-04');
          expect(spend['cat-food'], 12000);
          expect(spend[SystemControlAccounts.feeCategoryId], 100);
          expect(
            spend.values.fold<int>(0, (sum, v) => sum + v),
            12100,
          );
          expect(controller.state.totalReceivablesCents, 8000);
          expect(controller.state.availableToSpendCents, 1500000 - 20100);

          // Partial repayment of ETB 80 receivable (ETB 30 repaid -> ETB 50 owed)
          final saraDebt = controller.state.debts.single;
          await controller.recordDoubleEntrySettlement(
            debt: saraDebt,
            settlementAssetAccountId: f.telebirr.id,
            allocatedCents: 3000,
            settlementDate: '2026-04-14',
            description: 'Partial repayment',
          );
          expect(controller.state.totalReceivablesCents, 5000);
          expect(controller.state.availableToSpendCents, 1500000 - 20100 + 3000);
        } finally {
          controller.dispose();
          await f.db.close();
        }
      },
    );

    test(
      'fee-included SMS parsing and review resolution prevent double counting across unstated-total BOA debits and inclusive Telebirr payments',
      () {
        final now = DateTime.utc(2026, 4, 12, 10, 0);
        final boaOutcome = FinanceSmsParsers.parseMessage(
          'Your account 1****4321 was debited with ETB 200.00 for Coffee House. Service charge of ETB 1.00.',
          providerHint: SmsProvider.boa,
          receivedAtUtc: now,
        );
        expect(boaOutcome.draft, isNotNull);
        final boaDraft = boaOutcome.draft!;
        expect(boaDraft.principalCents, 20000);
        expect(boaDraft.totalFeesCents, 100);
        expect(FinanceSmsParsers.resolveFeeIncludedBaseCents(boaDraft), 20000);
        expect(FinanceSmsParsers.wasParsedFeeIncluded(boaDraft), isFalse);

        final toggled = FinanceSmsParsers.resolveReviewedFeeAndPrincipal(
          draft: boaDraft,
          reviewedFeeCents: 100,
          feeIncludedInSmsAmount: true,
        );
        expect(toggled.valid, isTrue);
        expect(toggled.principalCents, 19900);
        expect(toggled.feeCents, 100);
        expect(toggled.totalOutflowCents, 20000);

        final tbOutcome = FinanceSmsParsers.parseMessage(
          'You have transferred ETB 200.00 to Merchant (0911000001) on 12/04/2026 14:00:00. '
          'The service fee is ETB 1.00. Total paid is ETB 200.00. Your transaction number is TB26100INC1.',
          receivedAtUtc: now,
        );
        final tbDraft = tbOutcome.draft!;
        expect(tbDraft.principalCents, 19900);
        expect(tbDraft.totalFeesCents, 100);
        expect(tbDraft.totalAmountCents, 20000);
        expect(FinanceSmsParsers.wasParsedFeeIncluded(tbDraft), isTrue);
        expect(
          FinanceSmsParsers.shouldInitialFeeIncludedInSmsAmount(tbDraft),
          isTrue,
        );

        final editedFee = FinanceSmsParsers.resolveReviewedFeeAndPrincipal(
          draft: tbDraft,
          reviewedFeeCents: 200,
          feeIncludedInSmsAmount: true,
        );
        expect(editedFee.valid, isTrue);
        expect(editedFee.principalCents, 19800);
        expect(editedFee.feeCents, 200);
        expect(editedFee.totalOutflowCents, 20000);
      },
    );
  });
}
