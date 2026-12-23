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
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';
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
              amountCents: 100575,
              categoryId: 'cat-food',
              description: 'My groceries',
              feeAssigned: true,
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
          expect(approved.entry.entryType, EntryType.standard);
          expect(approved.entry.id, endsWith('-p1'));
          expect(approved.draft.status, SmsDraftStatus.approved);
          expect(approved.draft.allApprovedEntryIds.length, 3);
          expect(approved.draft.principalCents, draft.principalCents);
          expect(approved.draft.rawSmsText, rawSms);

          final approvedIds = approved.draft.allApprovedEntryIds.toSet();
          final allEntries = await f.repo.getJournalEntries();
          final createdEntries = allEntries
              .where((e) => approvedIds.contains(e.id))
              .toList(growable: false);
          expect(createdEntries.length, 3);

          // Each independent transaction posts its own credit on CBE summing to total bank deduction
          final postings = await f.repo.getPostings();
          final entryPostings = postings
              .where((p) => approvedIds.contains(p.entryId))
              .toList(growable: false);
          final bankCredits = entryPostings
              .where((p) => p.accountId == f.cbe.id)
              .toList(growable: false);
          expect(bankCredits.length, 3);
          for (final credit in bankCredits) {
            expect(credit.direction, PostingDirection.credit);
          }
          expect(
            bankCredits.fold<int>(0, (sum, p) => sum + p.amountCents),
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
          expect(exported['databaseSchemaVersion'], 18);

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
          expect(db.schemaVersion, 18);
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
              amountCents: 150575,
              categoryId: 'cat-food',
              description: 'Group dinner',
              feeAssigned: true,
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

          final approvedIds = approved.draft.allApprovedEntryIds.toSet();
          expect(approvedIds.length, 3);
          final allPostings = await f.repo.getPostings();
          final entryPostings = allPostings
              .where((p) => approvedIds.contains(p.entryId))
              .toList(growable: false);
          for (final entryId in approvedIds) {
            DoubleEntryEngine.validateBalancedEntry(
              entryPostings
                  .where((p) => p.entryId == entryId)
                  .toList(growable: false),
            );
          }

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
          expect(saraDebt.originEntryId, endsWith('-p2'));
          expect(dawitDebt.originEntryId, endsWith('-p3'));
          expect(saraDebt.originEntryId, isNot(dawitDebt.originEntryId));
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
              amountCents: 70575,
              categoryId: 'cat-food',
              description: 'Lunch',
              feeAssigned: true,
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
          expect(entry!.entryType, EntryType.standard);
          final approvedDraft =
              controller.state.smsDrafts.firstWhere((d) => d.id == draft.id);
          final approvedIds = approvedDraft.allApprovedEntryIds.toSet();
          expect(approvedIds.length, 4);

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
              .where((p) => approvedIds.contains(p.entryId))
              .toList(growable: false);
          final feePostings = entryPostings
              .where(
                (p) =>
                    p.accountId == SystemControlAccounts.expense &&
                    p.categoryId == SystemControlAccounts.feeCategoryId,
              )
              .toList(growable: false);
          expect(feePostings.length, 1);
          expect(feePostings.single.entryId, entry.id);
          expect(feePostings.single.amountCents, 575);
          expect(feePostings.single.note, contains('Service fee: ETB 5.00'));
          expect(feePostings.single.note, contains('VAT: ETB 0.75'));

          // Receivable issuance reduces liquid cash by full cash outflow (never increases cash),
          // excludes receivables from available-to-spend, and counts receivables once in net position.
          expect(
              controller.state.getAccountBalanceCents(f.cbe), 1000000 - 300575);
          expect(controller.state.liquidCashCents, 1500000 - 300575);
          expect(controller.state.availableToSpendCents, 1500000 - 300575);
          expect(controller.state.totalReceivablesCents, 200000);
          expect(
            controller.state.netFinancialPositionCents,
            (1500000 - 300575) + 200000,
          );

          // Repaying a receivable reduces outstanding receivable & increases receiving account,
          // without classifying repayment as new income or altering net financial position.
          final saraDebt =
              controller.state.debts.firstWhere((d) => d.partyId == f.sara.id);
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
          expect(approvedEntry!.entryType, EntryType.standard);
          expect(controller.state.errorMessage, isNull);
          expect(controller.state.debts.length, 1);
          expect(controller.state.totalReceivablesCents, 90000);
          expect(controller.state.liquidCashCents, 1500000 - 150000);
          final approvedDraft =
              controller.state.smsDrafts.firstWhere((d) => d.id == draft.id);
          expect(approvedDraft.status, SmsDraftStatus.approved);
          expect(approvedDraft.allApprovedEntryIds.length, 2);
          expect(
            controller.state.journalEntries.length,
            entriesBeforeInvalid + 2,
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
          final exportedDebts =
              (decoded['debts'] as List<dynamic>).cast<Map<String, dynamic>>();
          final exportedUnassigned =
              exportedDebts.firstWhere((d) => d['id'] == unassignedBefore.id);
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

          expect(
              (await f.db.select(f.db.tasks).get()).single.id, 'task-keep-1');
          expect(
              (await f.db.select(f.db.notes).get()).single.id, 'note-keep-1');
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

        final nextSplitBtn = find.byWidgetPredicate(
          (w) => w is IconButton && w.tooltip == 'Next split',
        );
        final prevSplitBtn = find.byWidgetPredicate(
          (w) => w is IconButton && w.tooltip == 'Previous split',
        );

        Future<void> goToSplit(int splitNumber) async {
          final headerPattern = RegExp(r'^Split (\d+) of (\d+)$');
          for (var guard = 0; guard < 10; guard++) {
            final headerFinder = find.textContaining(headerPattern);
            if (headerFinder.evaluate().isEmpty) break;
            final headerText =
                tester.widget<Text>(headerFinder.first).data ?? '';
            final match = headerPattern.firstMatch(headerText);
            final current =
                match != null ? int.tryParse(match.group(1)!) : null;
            if (current == splitNumber) return;
            if (current != null &&
                current < splitNumber &&
                nextSplitBtn.evaluate().isNotEmpty) {
              final nextWidget = tester.widget<IconButton>(nextSplitBtn);
              if (nextWidget.onPressed != null) {
                await tester.ensureVisible(nextSplitBtn);
                await tester.pumpAndSettle();
                await tester.tap(nextSplitBtn);
                await tester.pumpAndSettle();
                continue;
              }
            }
            if (current != null &&
                current > splitNumber &&
                prevSplitBtn.evaluate().isNotEmpty) {
              final prevWidget = tester.widget<IconButton>(prevSplitBtn);
              if (prevWidget.onPressed != null) {
                await tester.ensureVisible(prevSplitBtn);
                await tester.pumpAndSettle();
                await tester.tap(prevSplitBtn);
                await tester.pumpAndSettle();
                continue;
              }
            }
            break;
          }
          fail('Could not navigate carousel to split $splitNumber.');
        }

        Finder activeSplitCard() => find.byWidgetPredicate(
              (w) =>
                  w is DaywellCard &&
                  w.key is ValueKey<String> &&
                  (w.key as ValueKey<String>)
                      .value
                      .startsWith('sms-split-card-'),
            );

        Future<void> openSplitEditor(int splitNumber) async {
          await scrollToAndTap(find.text('Edit split').first, delta: 200);
          if (find
              .textContaining(RegExp('^Edit split $splitNumber of '))
              .evaluate()
              .isEmpty) {
            await tester.tap(find.byTooltip('Close').last);
            await tester.pumpAndSettle();
            await goToSplit(splitNumber);
            await scrollToAndTap(find.text('Edit split').first, delta: 200);
          }
          expect(
            find.textContaining(RegExp('^Edit split $splitNumber of ')),
            findsOneWidget,
          );
        }

        Future<void> closeSplitEditor() async {
          final doneBtn = find.text('Done').last;
          await tester.ensureVisible(doneBtn);
          await tester.tap(doneBtn);
          await tester.pumpAndSettle();
        }

        Future<void> enterSheetField(String label, String value) async {
          final field = find.widgetWithText(DaywellTextField, label).last;
          await tester.ensureVisible(field);
          await tester.pumpAndSettle();
          final input = find
              .descendant(of: field, matching: find.byType(TextFormField))
              .first;
          await tester.enterText(input, value);
          await tester.pumpAndSettle();
        }

        Future<void> selectSheetDropdown<T>(
          String label,
          String optionText,
        ) async {
          final dropdown =
              find.widgetWithText(DaywellDropdownField<T>, label).last;
          await tester.ensureVisible(dropdown);
          await tester.pumpAndSettle();
          await tester.tap(dropdown);
          await tester.pumpAndSettle();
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

        expect(find.text('Split transactions (2)'), findsOneWidget);
        expect(find.text('Split 1 of 2'), findsWidgets);
        expect(find.text('Total: 3,005.75 ETB'), findsOneWidget);
        expect(find.text('Allocated: 3,005.75 ETB'), findsOneWidget);
        expect(find.text('Remaining: 0.00 ETB'), findsOneWidget);
        expect(
          find.textContaining(
            'Transaction fee: 5.75 ETB (your personal fee) — Select which single split carries this fee before approving.',
          ),
          findsOneWidget,
        );
        final initialUnselectedApproveBtn = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('Save & Approve'),
            matching: find.byType(FilledButton),
          ),
        );
        expect(initialUnselectedApproveBtn.onPressed, isNull);

        // Editing Split 1 automatically recalculates Split 2 remainder.
        await openSplitEditor(1);
        await enterSheetField('Split amount (ETB)', '705.75');
        await closeSplitEditor();
        expect(find.text('Allocated: 3,005.75 ETB'), findsOneWidget);
        expect(find.text('Remaining: 0.00 ETB'), findsOneWidget);
        await goToSplit(2);
        expect(find.text('Auto remainder'), findsOneWidget);
        await openSplitEditor(2);
        final autoRemainderField = tester.widget<TextFormField>(
          find
              .descendant(
                of: find.widgetWithText(
                  DaywellTextField,
                  'Split amount (ETB)',
                ),
                matching: find.byType(TextFormField),
              )
              .last,
        );
        expect(
          autoRemainderField.controller?.text ??
              autoRemainderField.initialValue,
          '2300.00',
        );
        await closeSplitEditor();

        // Add split and verify Remove control inside focused sheet.
        await scrollToAndTap(find.text('+ Add split'));
        expect(find.text('Split transactions (3)'), findsOneWidget);
        await openSplitEditor(3);
        await tester.ensureVisible(find.text('Remove split'));
        await tester.tap(find.text('Remove split'));
        await tester.pumpAndSettle();
        expect(find.text('Split transactions (2)'), findsOneWidget);

        // Add splits 3..5 to cover personal categories + receivables.
        await scrollToAndTap(find.text('+ Add split'));
        await scrollToAndTap(find.text('+ Add split'));
        await scrollToAndTap(find.text('+ Add split'));
        expect(find.text('Split transactions (5)'), findsOneWidget);

        // Split 1: Personal expense -> Food (705.75 ETB incl. 5.75 fee).
        await goToSplit(1);
        await openSplitEditor(1);
        await selectSheetDropdown<String>('Category', 'Food');
        await enterSheetField('Description (optional)', 'Groceries');
        await closeSplitEditor();

        // Split 2: Personal expense -> Transport (300.00 ETB).
        await goToSplit(2);
        await openSplitEditor(2);
        await enterSheetField('Split amount (ETB)', '300.00');
        await selectSheetDropdown<String>('Category', 'Transport');
        await enterSheetField('Description (optional)', 'Taxi');
        await closeSplitEditor();

        // Split 3: Receivable -> Sara + Due date 2026-04-18 (800.00 ETB).
        await goToSplit(3);
        await openSplitEditor(3);
        await selectSheetDropdown<SmsSplitAllocationType>(
          'Type',
          'Money to collect',
        );
        await enterSheetField('Split amount (ETB)', '800.00');
        await selectSheetDropdown<String>('Person (optional)', 'Sara');
        await tester.ensureVisible(find.text('Set due date'));
        await tester.tap(find.text('Set due date'));
        await tester.pumpAndSettle();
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
        expect(find.text('Due: 2026-04-18'), findsOneWidget);
        await enterSheetField('Description (optional)', 'Sara lunch');
        await closeSplitEditor();

        // Split 4: Receivable -> Inline "+ New person" creating Mekdes.
        await goToSplit(4);
        await openSplitEditor(4);
        await selectSheetDropdown<SmsSplitAllocationType>(
          'Type',
          'Money to collect',
        );
        await enterSheetField('Split amount (ETB)', '700.00');
        await tester.ensureVisible(find.text('+ New person'));
        await tester.tap(find.text('+ New person'));
        await tester.pumpAndSettle();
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
        expect(find.text('Mekdes'), findsWidgets);
        await enterSheetField('Description (optional)', 'Mekdes coffee');
        await closeSplitEditor();

        // Split 5: Unassigned receivable with short amount (400.00 ETB).
        await goToSplit(5);
        await openSplitEditor(5);
        await selectSheetDropdown<SmsSplitAllocationType>(
          'Type',
          'Money to collect',
        );
        await enterSheetField('Split amount (ETB)', '400.00');
        await enterSheetField(
          'Description (optional)',
          'Office supplies (TBD)',
        );
        expect(
          find.text('Leave unassigned (identify later)'),
          findsOneWidget,
        );
        await closeSplitEditor();

        // Verify Total/Allocated/Remaining badges and disabled Save & Approve.
        await tester.scrollUntilVisible(
          find.text('Allocated: 2,905.75 ETB'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Total: 3,005.75 ETB'), findsOneWidget);
        expect(find.text('Allocated: 2,905.75 ETB'), findsOneWidget);
        expect(find.text('Remaining: 100.00 ETB'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Save & Approve'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.textContaining('Remaining ETB 100.00 must be allocated'),
          findsOneWidget,
        );
        final disabledApproveBtn = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('Save & Approve'),
            matching: find.byType(FilledButton),
          ),
        );
        expect(disabledApproveBtn.onPressed, isNull);

        // Fix sum to 3,005.75; approval stays blocked without fee selection.
        await openSplitEditor(5);
        await enterSheetField('Split amount (ETB)', '500.00');
        await closeSplitEditor();
        await tester.scrollUntilVisible(
          find.text('Allocated: 3,005.75 ETB'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Allocated: 3,005.75 ETB'), findsOneWidget);
        expect(find.text('Remaining: 0.00 ETB'), findsOneWidget);
        expect(
          find.text('Select which portion covers the bank transfer fee.'),
          findsOneWidget,
        );
        final feeMissingApproveBtn = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('Save & Approve'),
            matching: find.byType(FilledButton),
          ),
        );
        expect(feeMissingApproveBtn.onPressed, isNull);

        // Quick-assign fee on Split 2 and verify net principal card update.
        await goToSplit(2);
        await scrollToAndTap(
          find.descendant(
            of: activeSplitCard().first,
            matching: find.text('Assign 5.75 ETB fee here'),
          ),
        );
        expect(
          find.text(
            'Transaction fee: 5.75 ETB (your personal fee) reconciled on Split 2.',
          ),
          findsOneWidget,
        );
        expect(find.text('294.25 ETB'), findsWidgets);

        // Switch fee to Split 1 inside focused editor and verify principal.
        await goToSplit(1);
        await openSplitEditor(1);
        await tester.ensureVisible(
          find.text('Assign transaction fee (5.75 ETB) to this split'),
        );
        await tester.tap(
          find.text('Assign transaction fee (5.75 ETB) to this split'),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Principal 700.00 ETB + fee 5.75 ETB = 705.75 ETB'),
          findsOneWidget,
        );
        await closeSplitEditor();
        expect(
          find.text(
            'Transaction fee: 5.75 ETB (your personal fee) reconciled on Split 1.',
          ),
          findsOneWidget,
        );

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
              controller
                  .state.smsDrafts.single.reviewedSplitAllocations?.length ==
              5,
          reason: 'Save did not persist reviewedSplitAllocations locally.',
        );
        expect(controller.state.journalEntries.length, baselineEntryCount);
        expect(controller.state.debts, isEmpty);
        final savedSplit =
            controller.state.smsDrafts.single.reviewedSplitAllocations!;
        expect(savedSplit[0].categoryId, 'cat-food');
        expect(savedSplit[0].feeAssigned, isTrue);
        expect(savedSplit[1].categoryId, 'cat-transport');
        expect(savedSplit[2].dueDate, '2026-04-18');
        expect(savedSplit[3].partyId, isNotNull);
        expect(savedSplit[4].partyId, isNull);
        expect(savedSplit[4].description, 'Office supplies (TBD)');

        // Reopen Edit and Save & Approve to post 5 transactions once.
        await scrollToAndTap(find.text('Edit'));
        expect(find.text('Split transactions (5)'), findsOneWidget);
        await scrollToAndTap(find.text('Save & Approve'));
        await pumpUntil(
          () =>
              controller.state.journalEntries.length ==
                  baselineEntryCount + 5 &&
              controller.state.smsDrafts.single.status ==
                  SmsDraftStatus.approved,
          reason:
              'Save & Approve did not post the 5 independent split entries.',
        );

        expect(controller.state.journalEntries.length, baselineEntryCount + 5);
        final approvedIds =
            controller.state.smsDrafts.single.allApprovedEntryIds;
        expect(approvedIds.length, 5);
        expect(controller.state.debts.length, 3);
        expect(controller.state.debts[0].originEntryId, approvedIds[2]);
        expect(controller.state.debts[1].originEntryId, approvedIds[3]);
        expect(controller.state.debts[2].originEntryId, approvedIds[4]);
        final unassignedDebt =
            controller.state.debts.firstWhere((d) => d.isUnassignedReceivable);
        expect(unassignedDebt.principalCents, 50000);
        expect(unassignedDebt.description, 'Office supplies (TBD)');
      },
    );

    testWidgets(
      'Widget (PeopleBalancesWorkspace): renders Unassigned Receivables, partially settles before assignment, assigns to new and existing people without extra ledger entries, preserves repayment history, and settles after assignment',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 1000));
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
              body: SizedBox(
                width: 1100,
                height: 860,
                child: PeopleBalancesWorkspace(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Unassigned section in People & Balances.
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_nav_unassigned')),
        );
        await tester.pumpAndSettle();

        // Verify Unassigned Receivables section displays unassigned receivables.
        expect(find.text('Unassigned Receivables'), findsOneWidget);
        expect(find.text('Shared taxi (TBD)'), findsOneWidget);
        expect(find.text('800.00 ETB'), findsOneWidget);
        expect(find.text('Team snacks (TBD)'), findsOneWidget);
        expect(find.text('600.00 ETB'), findsOneWidget);

        // Partially settle unassigned receivable 1 (300.00 ETB) BEFORE assignment.
        await tester.tap(
          find.descendant(
            of: debtCardFor('Shared taxi (TBD)'),
            matching: find.text('Cash Settle'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Cash Settlement: Unassigned'), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byKey(
              const ValueKey<String>('pb_cash_settle_principal_field'),
            ),
            matching: find.byType(TextFormField),
          ),
          '300.00',
        );
        await tester.pumpAndSettle();
        final cashSubmit = find.byKey(
          const ValueKey<String>('pb_cash_settle_submit_btn'),
        );
        await tester.ensureVisible(cashSubmit);
        await tester.tap(cashSubmit);
        await pumpUntil(
          () =>
              controller.state.debts
                  .firstWhere((d) => d.id == debtOne.id)
                  .outstandingCents ==
              50000,
          reason:
              'Partial settlement of unassigned receivable did not persist.',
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
            matching: find.text('1 settlement(s)'),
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
            matching: find.text('Assign Person'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_assign_switch_new_btn')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey<String>('pb_assign_new_name_field')),
            matching: find.byType(TextFormField),
          ),
          'Dawit',
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_assign_submit_btn')),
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

        // Assign remaining unassigned debtTwo to EXISTING person ("Sara").
        await tester.tap(
          find.descendant(
            of: debtCardFor('Team snacks (TBD)'),
            matching: find.text('Assign Person'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_assign_existing_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sara').last);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_assign_submit_btn')),
        );
        await pumpUntil(
          () => controller.state.debts
              .where((d) => d.isUnassignedReceivable)
              .isEmpty,
          reason: 'Assigning existing person Sara did not persist.',
        );

        expect(controller.state.journalEntries.length, entriesBeforeAssign);
        expect(controller.state.debts.length, debtsBeforeAssign);
        expect(find.text('No unassigned receivables'), findsOneWidget);

        // Inspect All Records to verify assigned person cards and settle debtTwo.
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_nav_allRecords')),
        );
        await tester.pumpAndSettle();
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
            matching: find.text('1 settlement(s)'),
          ),
          findsOneWidget,
        );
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
            matching: find.text('Cash Settle'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Cash Settlement: Sara'), findsOneWidget);
        final settleSubmit = find.byKey(
          const ValueKey<String>('pb_cash_settle_submit_btn'),
        );
        await tester.ensureVisible(settleSubmit);
        await tester.tap(settleSubmit);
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
                amountCents: 12100,
                categoryId: 'cat-food',
                feeAssigned: true,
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

          final approvedIds = controller.state.smsDrafts
              .firstWhere((d) => d.id == draft.id)
              .allApprovedEntryIds
              .toSet();
          expect(approvedIds.length, 2);

          final entryPostings = controller.state.postings
              .where((p) => approvedIds.contains(p.entryId))
              .toList(growable: false);
          for (final id in approvedIds) {
            DoubleEntryEngine.validateBalancedEntry(
              entryPostings
                  .where((p) => p.entryId == id)
                  .toList(growable: false),
            );
          }

          final bankCredits =
              entryPostings.where((p) => p.accountId == f.cbe.id).toList();
          expect(bankCredits.length, 2);
          for (final c in bankCredits) {
            expect(c.direction, PostingDirection.credit);
          }
          expect(
            bankCredits.fold<int>(0, (sum, p) => sum + p.amountCents),
            20100,
          );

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
          expect(
              controller.state.availableToSpendCents, 1500000 - 20100 + 3000);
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
        final boaOutcome = FinanceSmsParsers.parseFinancialSmsMessage(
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

        final tbOutcome = FinanceSmsParsers.parseFinancialSmsMessage(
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

  group(
      'SMS Splitting Rework: Auto-Allocation, Independent Transactions, Single Fee Assignment & Lifecycle',
      () {
    Future<
        ({
          AppDatabase db,
          DriftFinanceRepository repo,
          AccountModel cbe,
          AccountModel telebirr,
          PartyModel sara,
          PartyModel dawit,
        })> createReworkFixture() async {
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
      'auto-initializes 2 portions (full amount + 0), auto-recalculates final remainder, handles add/remove safely, and preserves manual final-portion override',
      () {
        final initial = FinanceSmsParsers.initializeSmsSplitAllocations(
          totalAmountCents: 20100,
          defaultCategoryId: 'cat-food',
          defaultOccurrenceDate: '2026-12-06',
          feeCents: 100,
        );
        expect(initial.length, 2);
        expect(initial[0].amountCents, 20100);
        expect(initial[0].feeAssigned, isFalse);
        expect(initial[1].amountCents, 0);
        expect(initial[1].feeAssigned, isFalse);
        expect(
          FinanceSmsParsers.validateSmsSplitAllocations(
            originalCents: 20100,
            feeCents: 100,
            allocations: initial,
          ).isValid,
          isFalse,
        );

        // Editing portion 1 to 121.00 auto-recalculates portion 2 to 80.00.
        final step1 = FinanceSmsParsers.recalculateSplitPortionsOnAmountEdit(
          allocations: initial,
          editedIndex: 0,
          newAmountCents: 12100,
          targetTotalCents: 20100,
          finalPortionManualOverride: false,
        );
        expect(step1.finalPortionManualOverride, isFalse);
        expect(step1.allocations[0].amountCents, 12100);
        expect(step1.allocations[1].amountCents, 8000);

        // Adding Portion 3 starts at remaining (0); editing Portion 2 -> Portion 3 absorbs remainder.
        final step2 = FinanceSmsParsers.addSmsSplitPortion(
          allocations: step1.allocations,
          targetTotalCents: 20100,
          defaultCategoryId: 'cat-transport',
          defaultOccurrenceDate: '2026-12-06',
          feeCents: 100,
        );
        expect(step2.allocations.length, 3);
        expect(step2.allocations[2].amountCents, 0);
        expect(step2.finalPortionManualOverride, isFalse);

        final step3 = FinanceSmsParsers.recalculateSplitPortionsOnAmountEdit(
          allocations: step2.allocations,
          editedIndex: 1,
          newAmountCents: 4000,
          targetTotalCents: 20100,
          finalPortionManualOverride: step2.finalPortionManualOverride,
        );
        expect(step3.allocations[2].amountCents, 4000);

        // Explicitly assigning fee to Portion 2 and then removing Portion 2 clears fee assignment so user must re-select.
        final withFeeOnSecond = [
          for (var i = 0; i < step3.allocations.length; i++)
            step3.allocations[i].copyWith(feeAssigned: i == 1),
        ];
        final step4 = FinanceSmsParsers.removeSmsSplitPortion(
          allocations: withFeeOnSecond,
          index: 1,
          targetTotalCents: 20100,
          finalPortionManualOverride: step3.finalPortionManualOverride,
          feeCents: 100,
        );
        expect(step4.allocations.length, 2);
        expect(step4.allocations[1].amountCents, 8000);
        expect(step4.allocations.where((a) => a.feeAssigned), isEmpty);

        // Explicit edit to final portion engages manual override and prevents silent overwrite.
        final manualFinal =
            FinanceSmsParsers.recalculateSplitPortionsOnAmountEdit(
          allocations: step4.allocations,
          editedIndex: 1,
          newAmountCents: 6500,
          targetTotalCents: 20100,
          finalPortionManualOverride: false,
        );
        expect(manualFinal.finalPortionManualOverride, isTrue);

        final afterEarlierEdit =
            FinanceSmsParsers.recalculateSplitPortionsOnAmountEdit(
          allocations: manualFinal.allocations,
          editedIndex: 0,
          newAmountCents: 10100,
          targetTotalCents: 20100,
          finalPortionManualOverride: manualFinal.finalPortionManualOverride,
        );
        expect(afterEarlierEdit.allocations[1].amountCents, 6500);
        final mismatch = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 20100,
          feeCents: 100,
          allocations: afterEarlierEdit.allocations,
        );
        expect(mismatch.isValid, isFalse);
        expect(mismatch.remainingCents, 3500);
      },
    );

    test(
      'rejects invalid single-fee assignments, missing/duplicate fees, and invalid transfer targets',
      () {
        final accounts = [
          AccountModel(
            id: 'acc-cbe',
            name: 'CBE Main',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            currencyCode: 'ETB',
          ),
          AccountModel(
            id: 'acc-telebirr',
            name: 'Telebirr',
            type: AccountType.asset,
            subType: AccountSubType.mobileMoney,
            currencyCode: 'ETB',
          ),
          AccountModel(
            id: 'acc-usd',
            name: 'USD Old',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            currencyCode: 'USD',
          ),
        ];

        final noFeeFlag = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 20100,
          feeCents: 100,
          sourceAccountId: 'acc-cbe',
          accounts: accounts,
          allocations: const [
            SmsSplitAllocationModel(
              id: 'a1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 12100,
              categoryId: 'cat-food',
            ),
            SmsSplitAllocationModel(
              id: 'a2',
              type: SmsSplitAllocationType.receivable,
              amountCents: 8000,
            ),
          ],
        );
        expect(noFeeFlag.isValid, isFalse);

        final multipleFeeFlags = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 20100,
          feeCents: 100,
          sourceAccountId: 'acc-cbe',
          accounts: accounts,
          allocations: const [
            SmsSplitAllocationModel(
              id: 'a1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 12100,
              categoryId: 'cat-food',
              feeAssigned: true,
            ),
            SmsSplitAllocationModel(
              id: 'a2',
              type: SmsSplitAllocationType.receivable,
              amountCents: 8000,
              feeAssigned: true,
            ),
          ],
        );
        expect(multipleFeeFlags.isValid, isFalse);

        final feeExceedsPortion = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 20100,
          feeCents: 100,
          sourceAccountId: 'acc-cbe',
          accounts: accounts,
          allocations: const [
            SmsSplitAllocationModel(
              id: 'a1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 100,
              categoryId: 'cat-food',
              feeAssigned: true,
            ),
            SmsSplitAllocationModel(
              id: 'a2',
              type: SmsSplitAllocationType.receivable,
              amountCents: 20000,
            ),
          ],
        );
        expect(feeExceedsPortion.isValid, isFalse);

        final sameSourceTransfer =
            FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 20100,
          feeCents: 100,
          sourceAccountId: 'acc-cbe',
          accounts: accounts,
          allocations: const [
            SmsSplitAllocationModel(
              id: 'a1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 12100,
              categoryId: 'cat-food',
              feeAssigned: true,
            ),
            SmsSplitAllocationModel(
              id: 'a2',
              type: SmsSplitAllocationType.transfer,
              amountCents: 8000,
              destinationAccountId: 'acc-cbe',
            ),
          ],
        );
        expect(sameSourceTransfer.isValid, isFalse);

        final nonEtbTransfer = FinanceSmsParsers.validateSmsSplitAllocations(
          originalCents: 20100,
          feeCents: 100,
          sourceAccountId: 'acc-cbe',
          accounts: accounts,
          allocations: const [
            SmsSplitAllocationModel(
              id: 'a1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 12100,
              categoryId: 'cat-food',
              feeAssigned: true,
            ),
            SmsSplitAllocationModel(
              id: 'a2',
              type: SmsSplitAllocationType.transfer,
              amountCents: 8000,
              destinationAccountId: 'acc-usd',
            ),
          ],
        );
        expect(nonEtbTransfer.isValid, isFalse);
      },
    );

    test(
      'creates genuinely independent multi-type, multi-date transactions with single-portion fee on transfer/receivable and supports independent edit, void, restore, and settlement',
      () async {
        final f = await createReworkFixture();
        final controller = FinanceController(repository: f.repo);
        try {
          await controller.loadAll();

          const rawSms =
              'Dear Customer, your Account 1000****4567 has been debited with ETB 200.00. '
              'Service charge of ETB 1.00. Total amount deducted: ETB 201.00. Ref FT26120REWORK1.';
          final batch = await controller.importSmsMessages(
            rawMessages: const [rawSms],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 12, 6, 10, 0),
          );
          final draft = batch!.importedDrafts.single;

          // 4 independent portions:
          // p1: personalExpense (Dec 6, Food, ETB 100)
          // p2: personalExpense (Dec 7, Transport, ETB 40)
          // p3: receivable -> Sara (Dec 8, due Dec 20, ETB 35)
          // p4: transfer -> Telebirr carrying ETB 1 fee (Dec 9, gross ETB 26 => net transfer ETB 25 + ETB 1 personal fee)
          final firstEntry = await controller.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: f.cbe.id,
            occurrenceDate: CalendarDate(year: 2026, month: 12, day: 6),
            movementDate: CalendarDate(year: 2026, month: 12, day: 6),
            description: 'Original bank debit',
            splitAllocations: const [
              SmsSplitAllocationModel(
                id: 'p1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 10000,
                occurrenceDate: '2026-12-06',
                categoryId: 'cat-food',
                description: 'Market groceries',
              ),
              SmsSplitAllocationModel(
                id: 'p2',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 4000,
                occurrenceDate: '2026-12-07',
                categoryId: 'cat-transport',
                description: 'Taxi ride',
              ),
              SmsSplitAllocationModel(
                id: 'p3',
                type: SmsSplitAllocationType.receivable,
                amountCents: 3500,
                occurrenceDate: '2026-12-08',
                partyId: 'party-sara',
                dueDate: '2026-12-20',
                description: 'Sara shared lunch',
              ),
              SmsSplitAllocationModel(
                id: 'p4',
                type: SmsSplitAllocationType.transfer,
                amountCents: 2600,
                occurrenceDate: '2026-12-09',
                destinationAccountId: 'acc-telebirr',
                description: 'Top-up Telebirr',
                feeAssigned: true,
              ),
            ],
          );
          expect(firstEntry, isNotNull);

          final approvedDraft =
              controller.state.smsDrafts.firstWhere((d) => d.id == draft.id);
          final ids = approvedDraft.allApprovedEntryIds;
          expect(ids.length, 4);

          final entries = [
            for (final id in ids)
              controller.state.journalEntries.firstWhere((e) => e.id == id),
          ];
          expect(
            entries.map((e) => e.entryType).toList(),
            [
              EntryType.standard,
              EntryType.standard,
              EntryType.debtIssuance,
              EntryType.transfer,
            ],
          );
          expect(
            entries.map((e) => e.occurrenceDate).toList(),
            ['2026-12-06', '2026-12-07', '2026-12-08', '2026-12-09'],
          );

          // Transfer portion (-p4): Telebirr credited net 25.00, fee ETB 1.00 posted as cat-fees expense, CBE credited 26.00.
          expect(
            controller.state.getAccountBalanceCents(f.cbe),
            1000000 - 20100,
          );
          expect(
            controller.state.getAccountBalanceCents(f.telebirr),
            500000 + 2500,
          );

          final saraDebt = controller.state.debts.single;
          expect(saraDebt.originEntryId, ids[2]);
          expect(saraDebt.principalCents, 3500);
          expect(saraDebt.dueDate, '2026-12-20');

          // Bank/asset postings preserve SMS movementDate (2026-12-06).
          final bankPostings = controller.state.postings
              .where(
                (p) =>
                    ids.contains(p.entryId) &&
                    (p.accountId == f.cbe.id || p.accountId == f.telebirr.id),
              )
              .toList(growable: false);
          expect(bankPostings.length, 5);
          for (final p in bankPostings) {
            expect(p.accountMovementDate, '2026-12-06');
          }

          // Edit (-p2) independently via correctJournalEntry: siblings -p1, -p3, -p4 remain active & untouched.
          final replacementP2 = DoubleEntryEngine.buildDirectExpense(
            entryId: '${ids[1]}-corr1',
            paidAccountId: f.cbe.id,
            categoryId: 'cat-utilities',
            amountCents: 4500,
            date: '2026-12-11',
            movementDate: '2026-12-06',
            description: 'Electric bill update',
          );
          final corrected = await controller.correctJournalEntry(
            originalEntryId: ids[1],
            replacementEntry: replacementP2['entry'] as JournalEntryModel,
            replacementPostings:
                replacementP2['postings'] as List<PostingModel>,
            correctionReason: 'Reclassified taxi to utilities',
          );
          expect(corrected, isNotNull);
          expect(
            controller.state.journalEntries
                .firstWhere((e) => e.id == ids[1])
                .isVoided,
            isTrue,
          );
          expect(
            controller.state.journalEntries
                .firstWhere((e) => e.id == ids[0])
                .isVoided,
            isFalse,
          );
          expect(
            controller.state.journalEntries
                .firstWhere((e) => e.id == ids[2])
                .isVoided,
            isFalse,
          );
          expect(
            controller.state.journalEntries
                .firstWhere((e) => e.id == ids[3])
                .isVoided,
            isFalse,
          );

          // Void & restore (-p1) independently without affecting siblings.
          await controller.voidJournalEntry(ids[0], 'Void portion 1 only');
          expect(
            controller.state.journalEntries
                .firstWhere((e) => e.id == ids[0])
                .isVoided,
            isTrue,
          );
          expect(
            controller.state.journalEntries
                .firstWhere((e) => e.id == ids[3])
                .isVoided,
            isFalse,
          );
          await controller.unvoidJournalEntry(ids[0]);
          expect(
            controller.state.journalEntries
                .firstWhere((e) => e.id == ids[0])
                .isVoided,
            isFalse,
          );

          // Settle (-p3) receivable independently.
          await controller.recordDoubleEntrySettlement(
            debt: saraDebt,
            settlementAssetAccountId: f.telebirr.id,
            allocatedCents: 2000,
            settlementDate: '2026-12-12',
            description: 'Sara partial repayment',
          );
          expect(controller.state.debts.single.outstandingCents, 1500);
          expect(
            controller.state.getAccountBalanceCents(f.telebirr),
            500000 + 2500 + 2000,
          );
        } finally {
          controller.dispose();
          await f.db.close();
        }
      },
    );

    test(
      'repository-level accounting proof: ETB 200 split into 4 portions records original bank withdrawal and fee once in aggregate, preserves independent postings, and blocks duplicate approval',
      () async {
        final f = await createReworkFixture();
        try {
          const rawSms =
              'Dear Customer, your Account 1000****4567 has been debited with ETB 195.00. '
              'Service charge of ETB 5.00. Total amount deducted: ETB 200.00. Ref FT26120REP200.';
          final imported = await f.repo.importSmsDrafts(
            rawMessages: const [rawSms],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 12, 6, 10, 0),
          );
          final draft = imported.importedDrafts.single;
          expect(draft.totalAmountCents, 20000);
          expect(draft.totalFeesCents, 500);

          final baselineEntries = await f.repo.getJournalEntries();
          final baselinePostings = await f.repo.getPostings();

          // Repository blocks approval when 0 portions carry the fee or when >1 portions carry the fee.
          await expectLater(
            f.repo.approveSmsDraft(
              draftId: draft.id,
              finalType: SmsSuggestedTransactionType.expense,
              accountId: f.cbe.id,
              occurrenceDate: CalendarDate(year: 2026, month: 12, day: 6),
              movementDate: CalendarDate(year: 2026, month: 12, day: 6),
              description: 'ETB 200 4-way split',
              splitAllocations: const [
                SmsSplitAllocationModel(
                  id: 'p1',
                  type: SmsSplitAllocationType.personalExpense,
                  amountCents: 9000,
                  occurrenceDate: '2026-12-06',
                  categoryId: 'cat-food',
                ),
                SmsSplitAllocationModel(
                  id: 'p2',
                  type: SmsSplitAllocationType.personalExpense,
                  amountCents: 4000,
                  occurrenceDate: '2026-12-07',
                  categoryId: 'cat-transport',
                ),
                SmsSplitAllocationModel(
                  id: 'p3',
                  type: SmsSplitAllocationType.receivable,
                  amountCents: 3500,
                  occurrenceDate: '2026-12-08',
                  partyId: 'party-sara',
                ),
                SmsSplitAllocationModel(
                  id: 'p4',
                  type: SmsSplitAllocationType.transfer,
                  amountCents: 3500,
                  occurrenceDate: '2026-12-09',
                  destinationAccountId: 'acc-telebirr',
                ),
              ],
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
          await expectLater(
            f.repo.approveSmsDraft(
              draftId: draft.id,
              finalType: SmsSuggestedTransactionType.expense,
              accountId: f.cbe.id,
              occurrenceDate: CalendarDate(year: 2026, month: 12, day: 6),
              movementDate: CalendarDate(year: 2026, month: 12, day: 6),
              description: 'ETB 200 4-way split',
              splitAllocations: const [
                SmsSplitAllocationModel(
                  id: 'p1',
                  type: SmsSplitAllocationType.personalExpense,
                  amountCents: 9000,
                  occurrenceDate: '2026-12-06',
                  categoryId: 'cat-food',
                  feeAssigned: true,
                ),
                SmsSplitAllocationModel(
                  id: 'p2',
                  type: SmsSplitAllocationType.personalExpense,
                  amountCents: 4000,
                  occurrenceDate: '2026-12-07',
                  categoryId: 'cat-transport',
                ),
                SmsSplitAllocationModel(
                  id: 'p3',
                  type: SmsSplitAllocationType.receivable,
                  amountCents: 3500,
                  occurrenceDate: '2026-12-08',
                  partyId: 'party-sara',
                  feeAssigned: true,
                ),
                SmsSplitAllocationModel(
                  id: 'p4',
                  type: SmsSplitAllocationType.transfer,
                  amountCents: 3500,
                  occurrenceDate: '2026-12-09',
                  destinationAccountId: 'acc-telebirr',
                ),
              ],
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
          expect((await f.repo.getJournalEntries()).length,
              baselineEntries.length);
          expect((await f.repo.getPostings()).length, baselinePostings.length);

          // Approve ETB 200.00 into 4 independent portions with Portion 3 (receivable) bearing the ETB 5.00 fee.
          await f.repo.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: f.cbe.id,
            occurrenceDate: CalendarDate(year: 2026, month: 12, day: 6),
            movementDate: CalendarDate(year: 2026, month: 12, day: 6),
            description: 'ETB 200 4-way split',
            splitAllocations: const [
              SmsSplitAllocationModel(
                id: 'p1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 9000,
                occurrenceDate: '2026-12-06',
                categoryId: 'cat-food',
                description: 'Market groceries',
              ),
              SmsSplitAllocationModel(
                id: 'p2',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 4000,
                occurrenceDate: '2026-12-07',
                categoryId: 'cat-transport',
                description: 'Bus fare',
              ),
              SmsSplitAllocationModel(
                id: 'p3',
                type: SmsSplitAllocationType.receivable,
                amountCents: 3500,
                occurrenceDate: '2026-12-08',
                partyId: 'party-sara',
                dueDate: '2026-12-20',
                description: 'Sara lunch share',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'p4',
                type: SmsSplitAllocationType.transfer,
                amountCents: 3500,
                occurrenceDate: '2026-12-09',
                destinationAccountId: 'acc-telebirr',
                description: 'Telebirr refill',
              ),
            ],
          );

          final draftsAfter = await f.repo.getSmsDrafts();
          final approvedDraft = draftsAfter.firstWhere((d) => d.id == draft.id);
          final splitIds = approvedDraft.allApprovedEntryIds;
          expect(splitIds.length, 4);

          final allEntries = await f.repo.getJournalEntries();
          final allPostings = await f.repo.getPostings();
          final splitEntries = [
            for (final id in splitIds) allEntries.firstWhere((e) => e.id == id),
          ];
          expect(
            splitEntries.map((e) => e.occurrenceDate).toList(),
            ['2026-12-06', '2026-12-07', '2026-12-08', '2026-12-09'],
          );
          expect(
            splitEntries.map((e) => e.description).toList(),
            [
              'Market groceries',
              'Bus fare',
              'Sara lunch share',
              'Telebirr refill'
            ],
          );
          for (final id in splitIds) {
            DoubleEntryEngine.validateBalancedEntry(
              allPostings.where((p) => p.entryId == id).toList(growable: false),
            );
          }

          // Verify aggregate CBE bank withdrawal postings = exact ETB 200.00 (no per-portion 200.00 duplication).
          final cbeSplitCredits = allPostings
              .where(
                (p) =>
                    splitIds.contains(p.entryId) &&
                    p.accountId == f.cbe.id &&
                    p.direction == PostingDirection.credit,
              )
              .toList(growable: false);
          expect(cbeSplitCredits.length, 4);
          expect(cbeSplitCredits.any((p) => p.amountCents == 20000), isFalse);
          expect(
            cbeSplitCredits.fold<int>(0, (sum, p) => sum + p.amountCents),
            20000,
          );
          expect(
            DoubleEntryEngine.calculateAccountBalance(
              account: f.cbe,
              postings: allPostings,
              entries: allEntries,
            ),
            1000000 - 20000,
          );
          expect(
            DoubleEntryEngine.calculateAccountBalance(
              account: f.telebirr,
              postings: allPostings,
              entries: allEntries,
            ),
            500000 + 3500,
          );

          // Fee recorded once (500 cents on cat-fees) and excluded from receivable principal (3000 cents).
          final feePostings = allPostings
              .where(
                (p) =>
                    splitIds.contains(p.entryId) &&
                    p.categoryId == SystemControlAccounts.feeCategoryId,
              )
              .toList(growable: false);
          expect(feePostings.length, 1);
          expect(feePostings.single.amountCents, 500);
          expect(feePostings.single.entryId, splitIds[2]);
          final saraDebt = (await f.repo.getDebts()).single;
          expect(saraDebt.principalCents, 3000);
          expect(saraDebt.outstandingCents, 3000);

          // Correct p2, void p1, and settle p3 independently at repository level.
          final replacementP2 = DoubleEntryEngine.buildDirectExpense(
            entryId: '${splitIds[1]}-corr',
            paidAccountId: f.cbe.id,
            categoryId: 'cat-utilities',
            amountCents: 4000,
            date: '2026-12-10',
            movementDate: '2026-12-06',
            description: 'Power bill portion',
          );
          await f.repo.correctJournalEntry(
            originalEntryId: splitIds[1],
            replacementEntry: replacementP2['entry'] as JournalEntryModel,
            replacementPostings:
                replacementP2['postings'] as List<PostingModel>,
            correctionReason: 'Reclassify portion 2',
          );
          await f.repo.voidJournalEntry(
            entryId: splitIds[0],
            voidReason: 'Void groceries portion',
          );
          final settlementRes = DoubleEntryEngine.buildDebtSettlement(
            settlementEntryId: 'entry-settle-proof-p3',
            debt: saraDebt,
            settlementAssetAccountId: f.telebirr.id,
            debtAccountId: SystemControlAccounts.receivable,
            allocatedPrincipalCents: 1500,
            settlementDate: '2026-12-11',
            description: 'Sara partial settle',
          );
          await f.repo.recordSettlement(
            allocation:
                settlementRes['allocation'] as SettlementAllocationModel,
            settlementEntry: settlementRes['entry'] as JournalEntryModel,
            settlementPostings: settlementRes['postings'] as List<PostingModel>,
            updatedDebt: settlementRes['updatedDebt'] as DebtModel,
          );

          final entriesFinal = await f.repo.getJournalEntries();
          final postingsFinal = await f.repo.getPostings();
          expect(
            DoubleEntryEngine.calculateAccountBalance(
              account: f.cbe,
              postings: postingsFinal,
              entries: entriesFinal,
            ),
            1000000 - 11000,
          );
          expect(
            DoubleEntryEngine.calculateAccountBalance(
              account: f.telebirr,
              postings: postingsFinal,
              entries: entriesFinal,
            ),
            500000 + 3500 + 1500,
          );
          expect((await f.repo.getDebts()).single.outstandingCents, 1500);
          expect(
            entriesFinal.firstWhere((e) => e.id == splitIds[2]).isVoided,
            isFalse,
          );
          expect(
            entriesFinal.firstWhere((e) => e.id == splitIds[3]).isVoided,
            isFalse,
          );

          // Duplicate approval of the already-approved SMS draft is blocked without mutating postings or balances.
          await expectLater(
            f.repo.approveSmsDraft(
              draftId: draft.id,
              finalType: SmsSuggestedTransactionType.expense,
              accountId: f.cbe.id,
              occurrenceDate: CalendarDate(year: 2026, month: 12, day: 6),
              description: 'Duplicate retry',
              splitAllocations: const [
                SmsSplitAllocationModel(
                  id: 'd1',
                  type: SmsSplitAllocationType.personalExpense,
                  amountCents: 10000,
                  categoryId: 'cat-food',
                  feeAssigned: true,
                ),
                SmsSplitAllocationModel(
                  id: 'd2',
                  type: SmsSplitAllocationType.personalExpense,
                  amountCents: 10000,
                  categoryId: 'cat-transport',
                ),
              ],
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
          expect(
              (await f.repo.getJournalEntries()).length, entriesFinal.length);
          expect((await f.repo.getPostings()).length, postingsFinal.length);
        } finally {
          await f.db.close();
        }
      },
    );
  });
}
