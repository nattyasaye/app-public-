import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/services/backup/daywell_backup_service.dart';
import 'package:personal_management_app/services/export/finance_export_service.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  configureSqliteForHostTests();

  group(
    'Stage P3: People & Balances Schema v18 Domain, Repository, Backup & Export',
    () {
      test(
        'PartyModel & DebtModel JSON serialization preserves v18 fields and never backfills ETB',
        () {
          final created = DateTime.utc(2026, 11, 20, 8, 30);
          final updated = DateTime.utc(2026, 11, 21, 9, 45);

          final defaultParty = PartyModel(
            id: 'party-def',
            name: 'Default Person',
            createdAt: created,
          );
          expect(defaultParty.partyType, 'person');
          expect(defaultParty.updatedAt, isNull);

          final merchantParty = PartyModel(
            id: 'party-merch',
            name: 'Selam Mart',
            partyType: 'merchant',
            phone: '+251911000111',
            notes: 'Neighborhood shop',
            createdAt: created,
            updatedAt: updated,
          );
          final partyRoundTrip = PartyModel.fromJson(merchantParty.toJson());
          expect(partyRoundTrip.partyType, 'merchant');
          expect(partyRoundTrip.updatedAt, updated);
          expect(partyRoundTrip.phone, '+251911000111');
          expect(partyRoundTrip.notes, 'Neighborhood shop');

          final historicalDebt = DebtModel(
            id: 'debt-hist',
            originEntryId: 'je-hist',
            partyId: null,
            debtType: DebtType.receivable,
            principalCents: 25000,
            outstandingCents: 25000,
            description: 'Historical unassigned loan',
            currencyCode: '   ',
            createdAt: created,
          );
          expect(historicalDebt.currencyCode, isNull);
          expect(historicalDebt.sourceType, isNull);
          expect(historicalDebt.sourceRef, isNull);
          expect(historicalDebt.notes, isNull);
          expect(historicalDebt.updatedAt, isNull);
          expect(historicalDebt.isUnassignedReceivable, isTrue);

          final v18Debt = DebtModel(
            id: 'debt-v18',
            originEntryId: 'je-v18',
            partyId: merchantParty.id,
            debtType: DebtType.payable,
            principalCents: 40000,
            outstandingCents: 15000,
            dueDate: '2026-12-15',
            description: 'Monthly supply credit',
            sourceType: 'manual_entry',
            sourceRef: 'inv-2026-09',
            notes: 'Pay on next delivery',
            currencyCode: 'etb',
            status: DebtStatus.active,
            createdAt: created,
            updatedAt: updated,
          );
          final debtRoundTrip = DebtModel.fromJson(v18Debt.toJson());
          expect(debtRoundTrip.sourceType, 'manual_entry');
          expect(debtRoundTrip.sourceRef, 'inv-2026-09');
          expect(debtRoundTrip.notes, 'Pay on next delivery');
          expect(debtRoundTrip.currencyCode, 'ETB');
          expect(debtRoundTrip.updatedAt, updated);
        },
      );

      test(
        'Drift v18 schema indexes, duplicate party names, provenance, unassigned receivables, settlement & write-off',
        () async {
          final db = AppDatabase(NativeDatabase.memory());
          await db.ensureInitialized();
          addTearDown(db.close);

          expect(db.schemaVersion, 18);

          final indexes = await db
              .customSelect(
                "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = 'settlement_allocations'",
              )
              .get();
          expect(
            indexes.map((r) => r.read<String>('name')),
            contains('idx_settlement_allocations_debt_id'),
          );

          final repo = DriftFinanceRepository(db);
          await repo.completeFinanceSetup([
            AccountModel(
              id: 'acc-cash',
              name: 'Cash Wallet',
              type: AccountType.asset,
              subType: AccountSubType.cash,
              openingBalanceCents: 500000,
              openingBalanceDate: '2026-11-01',
            ),
          ]);

          final t0 = DateTime.utc(2026, 11, 20, 8, 0);
          final t1 = DateTime.utc(2026, 11, 22, 10, 0);

          // Duplicate party names must remain allowed (no unique name constraint).
          final p1 = await repo.createParty(
            PartyModel(
              id: 'party-a1',
              name: 'Abebe',
              partyType: 'person',
              phone: '+251911111111',
              createdAt: t0,
            ),
          );
          final p2 = await repo.createParty(
            PartyModel(
              id: 'party-a2',
              name: 'Abebe',
              partyType: 'merchant',
              notes: 'Hardware store',
              createdAt: t0,
              updatedAt: t1,
            ),
          );
          expect(p1.updatedAt, t0);
          expect(p2.partyType, 'merchant');
          expect(p2.updatedAt, t1);

          final updatedP1 = await repo.updateParty(
            p1.copyWith(partyType: 'colleague', updatedAt: t1),
          );
          expect(updatedP1.partyType, 'colleague');
          expect(updatedP1.updatedAt, t1);

          // Assigned receivable with provenance and ETB currency + partial settlement.
          final debtAssigned = await repo.recordDebtWithEntry(
            entry: JournalEntryModel(
              id: 'je-rec-1',
              entryType: EntryType.debtIssuance,
              description: 'Lent cash to Abebe',
              occurrenceDate: '2026-11-20',
              createdAt: t0,
            ),
            postings: [
              PostingModel(
                id: 'post-rec-1-dr',
                entryId: 'je-rec-1',
                accountId: SystemControlAccounts.receivable,
                amountCents: 30000,
                direction: PostingDirection.debit,
                accountMovementDate: '2026-11-20',
              ),
              PostingModel(
                id: 'post-rec-1-cr',
                entryId: 'je-rec-1',
                accountId: 'acc-cash',
                amountCents: 30000,
                direction: PostingDirection.credit,
                accountMovementDate: '2026-11-20',
              ),
            ],
            debt: DebtModel(
              id: 'debt-assigned',
              originEntryId: 'je-rec-1',
              partyId: p1.id,
              debtType: DebtType.receivable,
              principalCents: 30000,
              outstandingCents: 30000,
              dueDate: '2026-12-01',
              description: 'Taxi advance',
              sourceType: 'split_expense',
              sourceRef: 'je-split-1',
              notes: 'Split 50/50',
              currencyCode: 'ETB',
              createdAt: t0,
              updatedAt: t1,
            ),
          );
          expect(debtAssigned.sourceType, 'split_expense');
          expect(debtAssigned.sourceRef, 'je-split-1');
          expect(debtAssigned.notes, 'Split 50/50');
          expect(debtAssigned.currencyCode, 'ETB');

          await repo.recordSettlement(
            allocation: SettlementAllocationModel(
              id: 'alloc-part-1',
              settlementEntryId: 'je-settle-1',
              debtId: debtAssigned.id,
              allocatedCents: 10000,
              settlementDate: '2026-11-21',
            ),
            settlementEntry: JournalEntryModel(
              id: 'je-settle-1',
              entryType: EntryType.settlement,
              description: 'Partial repayment from Abebe',
              occurrenceDate: '2026-11-21',
            ),
            settlementPostings: [
              PostingModel(
                id: 'post-s1-dr',
                entryId: 'je-settle-1',
                accountId: 'acc-cash',
                amountCents: 10000,
                direction: PostingDirection.debit,
                accountMovementDate: '2026-11-21',
              ),
              PostingModel(
                id: 'post-s1-cr',
                entryId: 'je-settle-1',
                accountId: SystemControlAccounts.receivable,
                amountCents: 10000,
                direction: PostingDirection.credit,
                accountMovementDate: '2026-11-21',
              ),
            ],
            updatedDebt: debtAssigned.copyWith(outstandingCents: 20000),
          );

          // Unassigned receivable with null currencyCode preserved (never inferred as ETB).
          final unassignedDebt = await repo.recordDebtWithEntry(
            entry: JournalEntryModel(
              id: 'je-rec-unassigned',
              entryType: EntryType.debtIssuance,
              description: 'Unassigned group bill receivable',
              occurrenceDate: '2026-11-20',
              createdAt: t0,
            ),
            postings: [
              PostingModel(
                id: 'post-unassigned-dr',
                entryId: 'je-rec-unassigned',
                accountId: SystemControlAccounts.receivable,
                amountCents: 15000,
                direction: PostingDirection.debit,
                accountMovementDate: '2026-11-20',
              ),
              PostingModel(
                id: 'post-unassigned-cr',
                entryId: 'je-rec-unassigned',
                accountId: 'acc-cash',
                amountCents: 15000,
                direction: PostingDirection.credit,
                accountMovementDate: '2026-11-20',
              ),
            ],
            debt: DebtModel(
              id: 'debt-unassigned',
              originEntryId: 'je-rec-unassigned',
              partyId: null,
              debtType: DebtType.receivable,
              principalCents: 15000,
              outstandingCents: 15000,
              description: 'Dinner split',
              currencyCode: null,
              createdAt: t0,
            ),
          );
          expect(unassignedDebt.partyId, isNull);
          expect(unassignedDebt.currencyCode, isNull);

          // Separate debt for write-off and party assignment coverage.
          await repo.recordDebtWithEntry(
            entry: JournalEntryModel(
              id: 'je-rec-wo',
              entryType: EntryType.debtIssuance,
              description: 'Small loan to write off',
              occurrenceDate: '2026-11-20',
              createdAt: t0,
            ),
            postings: [
              PostingModel(
                id: 'post-wo-dr',
                entryId: 'je-rec-wo',
                accountId: SystemControlAccounts.receivable,
                amountCents: 5000,
                direction: PostingDirection.debit,
                accountMovementDate: '2026-11-20',
              ),
              PostingModel(
                id: 'post-wo-cr',
                entryId: 'je-rec-wo',
                accountId: 'acc-cash',
                amountCents: 5000,
                direction: PostingDirection.credit,
                accountMovementDate: '2026-11-20',
              ),
            ],
            debt: DebtModel(
              id: 'debt-writeoff',
              originEntryId: 'je-rec-wo',
              partyId: p2.id,
              debtType: DebtType.receivable,
              principalCents: 5000,
              outstandingCents: 5000,
              currencyCode: 'ETB',
              createdAt: t0,
            ),
          );
          final writtenOff = await repo.writeOffDebt(
            debtId: 'debt-writeoff',
            reason: 'Forgiven balance',
            date: CalendarDate(2026, 11, 22),
          );
          expect(writtenOff.status, DebtStatus.writtenOff);
          expect(writtenOff.writeOffEntryId, isNotNull);
          expect(writtenOff.updatedAt, isNotNull);

          final debts = await repo.getDebts();
          final persistedUnassigned =
              debts.firstWhere((d) => d.id == 'debt-unassigned');
          expect(persistedUnassigned.partyId, isNull);
          expect(persistedUnassigned.currencyCode, isNull);

          final persistedAssigned =
              debts.firstWhere((d) => d.id == 'debt-assigned');
          expect(persistedAssigned.outstandingCents, 20000);
          expect(persistedAssigned.sourceType, 'split_expense');
          expect(persistedAssigned.sourceRef, 'je-split-1');
          expect(persistedAssigned.notes, 'Split 50/50');
        },
      );

      test(
        'Backup/Restore round-trip, Finance-only round-trip, v17 backward compatibility & fail-closed validation',
        () async {
          final dbSource = AppDatabase(NativeDatabase.memory());
          await dbSource.ensureInitialized();
          addTearDown(dbSource.close);

          final repoSource = DriftFinanceRepository(dbSource);
          await repoSource.completeFinanceSetup([
            AccountModel(
              id: 'acc-cash',
              name: 'Cash Wallet',
              type: AccountType.asset,
              subType: AccountSubType.cash,
              openingBalanceCents: 200000,
              openingBalanceDate: '2026-11-01',
            ),
          ]);

          final created = DateTime.utc(2026, 11, 18, 7, 15);
          final updated = DateTime.utc(2026, 11, 19, 14, 30);

          await repoSource.createParty(
            PartyModel(
              id: 'party-org',
              name: 'Addis Co-op',
              partyType: 'organization',
              phone: '+251922334455',
              notes: 'Office vendor',
              createdAt: created,
              updatedAt: updated,
            ),
          );
          await repoSource.recordDebtWithEntry(
            entry: JournalEntryModel(
              id: 'je-origin-null-ccy',
              entryType: EntryType.debtIssuance,
              description: 'Unassigned historical claim',
              occurrenceDate: '2026-11-18',
              createdAt: created,
            ),
            postings: [
              PostingModel(
                id: 'p-1',
                entryId: 'je-origin-null-ccy',
                accountId: SystemControlAccounts.receivable,
                amountCents: 12000,
                direction: PostingDirection.debit,
                accountMovementDate: '2026-11-18',
              ),
              PostingModel(
                id: 'p-2',
                entryId: 'je-origin-null-ccy',
                accountId: 'acc-cash',
                amountCents: 12000,
                direction: PostingDirection.credit,
                accountMovementDate: '2026-11-18',
              ),
            ],
            debt: DebtModel(
              id: 'debt-unassigned-null',
              originEntryId: 'je-origin-null-ccy',
              partyId: null,
              debtType: DebtType.receivable,
              principalCents: 12000,
              outstandingCents: 12000,
              description: 'Shared bill',
              sourceType: 'sms_split',
              sourceRef: 'sms-77',
              notes: 'Waiting on friend',
              currencyCode: null,
              createdAt: created,
              updatedAt: updated,
            ),
          );

          final sourceCoordinator = DatabasePersistenceCoordinator(dbSource);
          final fullSnapshot = await sourceCoordinator.exportSnapshot();
          expect(fullSnapshot['schemaVersion'], 5);
          expect(fullSnapshot['snapshotFormatVersion'], 2);
          expect(fullSnapshot['databaseSchemaVersion'], 18);

          final backupService = DaywellBackupService();
          final fullEnvelope = await backupService.createBackupPayload(
            rawDatabaseJson: jsonEncode(fullSnapshot),
            schemaVersion: fullSnapshot['schemaVersion'] as int,
          );

          // Restore into target DB twice to verify round-trip fidelity + idempotency.
          final dbTarget = AppDatabase(NativeDatabase.memory());
          await dbTarget.ensureInitialized();
          addTearDown(dbTarget.close);
          final targetCoordinator = DatabasePersistenceCoordinator(dbTarget);

          final validated =
              DaywellBackupService.validateAndParseEnvelope(fullEnvelope);
          await targetCoordinator.importSnapshotDetailed(validated.snapshot);
          await targetCoordinator.importSnapshotDetailed(validated.snapshot);

          final targetRepo = DriftFinanceRepository(dbTarget);
          final restoredParties =
              await targetRepo.getParties(includeArchived: true);
          final restoredDebts = await targetRepo.getDebts();
          expect(restoredParties.length, 1);
          expect(restoredParties.first.partyType, 'organization');
          expect(restoredParties.first.updatedAt, updated);

          expect(restoredDebts.length, 1);
          expect(restoredDebts.first.partyId, isNull);
          expect(restoredDebts.first.sourceType, 'sms_split');
          expect(restoredDebts.first.sourceRef, 'sms-77');
          expect(restoredDebts.first.notes, 'Waiting on friend');
          expect(restoredDebts.first.currencyCode, isNull);
          expect(restoredDebts.first.updatedAt, updated);

          // Finance-only snapshot round-trip.
          final financeOnly =
              await sourceCoordinator.exportFinanceOnlySnapshot();
          expect(financeOnly['financeOnly'], isTrue);
          expect(financeOnly['databaseSchemaVersion'], 18);
          await targetCoordinator.importFinanceOnlySnapshot(financeOnly);
          final afterFinOnlyDebts = await targetRepo.getDebts();
          expect(afterFinOnlyDebts.single.currencyCode, isNull);
          expect(afterFinOnlyDebts.single.sourceRef, 'sms-77');

          // Backward compatibility: restore valid v17 snapshot missing v18 fields.
          final v17Created = '2026-10-05T09:00:00.000Z';
          final v17Snapshot = <String, dynamic>{
            'schemaVersion': 5,
            'snapshotFormatVersion': 2,
            'databaseSchemaVersion': 17,
            'financeSchemaVersion': 7,
            'isFinanceSetupCompleted': true,
            'openingBalanceCents': 50000,
            'accounts': [
              {
                'id': 'acc-v17-cash',
                'name': 'V17 Cash',
                'type': 'asset',
                'subType': 'cash',
                'isSystem': false,
                'currencyCode': 'ETB',
                'isArchived': false,
                'openingBalanceCents': 50000,
                'openingBalanceDate': '2026-10-01',
                'createdAt': v17Created,
              },
            ],
            'categories': [
              {
                'id': 'cat-other-exp',
                'name': 'Other',
                'type': 'expense',
                'colorHex': '#64748B',
                'isDefault': true,
                'isArchived': false,
              },
            ],
            'parties': [
              {
                'id': 'party-v17',
                'name': 'Legacy Contact',
                'phone': '+251900112233',
                'notes': 'No partyType or updatedAt in v17',
                'isArchived': false,
                'createdAt': v17Created,
              },
            ],
            'journalEntries': [
              {
                'id': 'je-v17-open',
                'entryType': 'adjustment',
                'description': 'Opening',
                'occurrenceDate': '2026-10-01',
                'isVoided': false,
                'legacySourceTxId': 'open:acc-v17-cash',
                'createdAt': v17Created,
              },
              {
                'id': 'je-v17-debt',
                'entryType': 'debt_issuance',
                'description': 'V17 Debt',
                'occurrenceDate': '2026-10-05',
                'isVoided': false,
                'createdAt': v17Created,
              },
            ],
            'postings': [
              {
                'id': 'p-v17-o1',
                'entryId': 'je-v17-open',
                'accountId': 'acc-v17-cash',
                'amountCents': 50000,
                'direction': 'debit',
                'accountMovementDate': '2026-10-01',
              },
              {
                'id': 'p-v17-o2',
                'entryId': 'je-v17-open',
                'accountId': 'acc-sys-equity',
                'amountCents': 50000,
                'direction': 'credit',
                'accountMovementDate': '2026-10-01',
              },
              {
                'id': 'p-v17-d1',
                'entryId': 'je-v17-debt',
                'accountId': 'acc-sys-receivable',
                'amountCents': 10000,
                'direction': 'debit',
                'accountMovementDate': '2026-10-05',
              },
              {
                'id': 'p-v17-d2',
                'entryId': 'je-v17-debt',
                'accountId': 'acc-v17-cash',
                'amountCents': 10000,
                'direction': 'credit',
                'accountMovementDate': '2026-10-05',
              },
            ],
            'debts': [
              {
                'id': 'debt-v17',
                'originEntryId': 'je-v17-debt',
                'partyId': null,
                'debtType': 'receivable',
                'principalCents': 10000,
                'outstandingCents': 10000,
                'description': 'Legacy v17 receivable',
                'status': 'active',
                'createdAt': v17Created,
              },
            ],
            'settlementAllocations': [],
            'transactions': [],
            'commitments': [],
            'commitmentSettlements': [],
            'savingsGoals': [],
            'budgets': [],
            'recurringRules': [],
            'goals': [],
            'projects': [],
            'milestones': [],
            'tasks': [],
            'notes': [],
            'inboxItems': [],
            'calendarEvents': [],
            'reminders': [],
            'appSettings': [],
          };
          final v17Envelope = await backupService.createBackupPayload(
            rawDatabaseJson: jsonEncode(v17Snapshot),
            schemaVersion: 5,
          );
          final parsedV17 =
              DaywellBackupService.validateAndParseEnvelope(v17Envelope);
          await targetCoordinator.importSnapshotDetailed(parsedV17.snapshot);

          final v17Parties = await targetRepo.getParties(includeArchived: true);
          expect(v17Parties.single.partyType, 'person');
          expect(
            EthiopiaClock.toUtcIsoString(v17Parties.single.updatedAt!),
            v17Created,
          );

          final v17Debts = await targetRepo.getDebts();
          expect(v17Debts.single.partyId, isNull);
          expect(v17Debts.single.currencyCode, isNull);
          expect(v17Debts.single.sourceType, isNull);
          expect(v17Debts.single.sourceRef, isNull);
          expect(v17Debts.single.notes, isNull);
          expect(
            EthiopiaClock.toUtcIsoString(v17Debts.single.updatedAt!),
            v17Created,
          );

          // Fail-closed: future databaseSchemaVersion: 19 and invalid non-empty currencyCode.
          final futureSnapshot = Map<String, dynamic>.from(fullSnapshot)
            ..['databaseSchemaVersion'] = 19;
          final futureEnvelope = await backupService.createBackupPayload(
            rawDatabaseJson: jsonEncode(futureSnapshot),
            schemaVersion: 5,
          );
          expect(
            () => DaywellBackupService.validateAndParseEnvelope(futureEnvelope),
            throwsA(
              isA<BackupValidationException>().having(
                (e) => e.kind,
                'kind',
                BackupFailureKind.unsupportedFutureSchema,
              ),
            ),
          );

          final invalidCurrencySnapshot =
              jsonDecode(jsonEncode(fullSnapshot)) as Map<String, dynamic>;
          final invalidDebts =
              invalidCurrencySnapshot['debts'] as List<dynamic>;
          (invalidDebts[0] as Map<String, dynamic>)['currencyCode'] = 'ZZZ';
          await expectLater(
            () => targetCoordinator.importSnapshotDetailed(
              invalidCurrencySnapshot,
            ),
            throwsA(
              isA<BackupValidationException>().having(
                (e) => e.kind,
                'kind',
                BackupFailureKind.invalidPayload,
              ),
            ),
          );
          // Verify live v17 data remained completely intact after rejected invalid import.
          final postFailureDebts = await targetRepo.getDebts();
          expect(postFailureDebts.single.id, 'debt-v17');
        },
      );

      test(
        'FinanceExportService exports v18 Parties/Debts CSV and SQLite analytical script without ETB inference',
        () {
          final created = DateTime.utc(2026, 11, 20, 8, 0);
          final parties = [
            PartyModel(
              id: 'p-1',
              name: 'Hanna',
              partyType: 'merchant',
              phone: '+251933445566',
              notes: 'Coffee supplier',
              createdAt: created,
            ),
          ];
          final debts = [
            DebtModel(
              id: 'd-null-ccy',
              originEntryId: 'je-1',
              partyId: null,
              debtType: DebtType.receivable,
              principalCents: 8000,
              outstandingCents: 8000,
              description: 'Unassigned claim',
              sourceType: 'manual_entry',
              sourceRef: 'ref-9',
              notes: 'Keep null currency',
              currencyCode: null,
              createdAt: created,
            ),
          ];
          final entries = [
            JournalEntryModel(
              id: 'je-1',
              entryType: EntryType.debtIssuance,
              description: 'Debt origin',
              occurrenceDate: '2026-11-20',
              createdAt: created,
            ),
          ];
          final accounts = [
            AccountModel(
              id: SystemControlAccounts.receivable,
              name: 'Receivables',
              type: AccountType.asset,
              subType: AccountSubType.receivable,
              isSystem: true,
            ),
            AccountModel(
              id: 'acc-cash',
              name: 'Cash',
              type: AccountType.asset,
              subType: AccountSubType.cash,
            ),
          ];
          final postings = [
            PostingModel(
              id: 'p1',
              entryId: 'je-1',
              accountId: SystemControlAccounts.receivable,
              amountCents: 8000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-11-20',
            ),
            PostingModel(
              id: 'p2',
              entryId: 'je-1',
              accountId: 'acc-cash',
              amountCents: 8000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-11-20',
            ),
          ];

          final partiesCsv = FinanceExportService.exportPartiesCsv(parties);
          expect(
            partiesCsv,
            contains(
              '"Party ID","Party Name","Party Type","Phone","Notes","Is Archived","Created At","Updated At"',
            ),
          );
          expect(partiesCsv, contains('"merchant"'));

          final debtsCsv = FinanceExportService.exportDebtsCsv(
            debts,
            entries: entries,
            postings: postings,
            accounts: accounts,
          );
          expect(
            debtsCsv,
            contains(
              '"Due Date","Description","Source Type","Source Ref","Notes","Recorded Currency","Status","Created At","Updated At"',
            ),
          );
          // Recorded Currency cell is empty "" (never ETB) when DebtModel.currencyCode is null.
          expect(
            debtsCsv,
            contains('"manual_entry","ref-9","Keep null currency","","active"'),
          );

          final sql = FinanceExportService.exportSqliteAnalyticalScript(
            accounts: accounts,
            parties: parties,
            entries: entries,
            postings: postings,
            debts: debts,
            allocations: const [],
          );
          expect(sql, contains("party_type TEXT NOT NULL DEFAULT 'person'"));
          expect(
            sql,
            contains(
              'source_type TEXT, source_ref TEXT, notes TEXT, currency_code TEXT',
            ),
          );
          expect(
            sql,
            contains(
              'CREATE INDEX IF NOT EXISTS idx_settlement_allocations_debt_id ON settlement_allocations(debt_id);',
            ),
          );
          // SQLite INSERT keeps party_id NULL and currency_code NULL.
          expect(
            sql,
            contains(
              "INSERT INTO debts VALUES ('d-null-ccy', 'je-1', NULL, 'receivable', 8000, 8000, NULL, 'Unassigned claim', 'manual_entry', 'ref-9', 'Keep null currency', NULL, 'active', NULL,",
            ),
          );
        },
      );
    },
  );
}
