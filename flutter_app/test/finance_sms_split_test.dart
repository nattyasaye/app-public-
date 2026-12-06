import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_sms_models.dart';
import 'package:personal_management_app/domain/finance/finance_sms_parsers.dart';

void main() {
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
          final rawSms =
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

          final splitRows = const [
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
            occurrenceDate: CalendarDate(2026, 4, 5),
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
  });
}
