import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/finance_reconciliation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 5 — Finance SMS Draft Foundation & Provider Parsers', () {
    test(
      '1. Pure Dart parsers cover BOA (including POS lock), CBE fee breakdown, and Telebirr UTC+3',
      () {
        final receivedAt = DateTime.utc(2026, 11, 22, 10, 0, 0);
        final accounts = <AccountModel>[
          AccountModel(
            id: 'acc-cbe',
            name: 'CBE Checking 5678',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            openingBalanceCents: 2000000,
          ),
          AccountModel(
            id: 'acc-boa',
            name: 'BOA Savings 4321',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            openingBalanceCents: 1500000,
          ),
          AccountModel(
            id: 'acc-tb',
            name: 'Telebirr Wallet',
            type: AccountType.asset,
            subType: AccountSubType.mobileMoney,
            openingBalanceCents: 500000,
          ),
        ];

        // BOA debit
        final boaDebit = FinanceSmsParsers.parseFinancialSmsMessage(
          'Your account 1****4321 was debited with ETB 450.50 for Coffee Shop. Available Balance: ETB 14,549.50. https://cs.bankofabyssinia.com/slip/?trx=FT26326BOA01',
          receivedAtUtc: receivedAt,
          accounts: accounts,
        );
        expect(boaDebit.isIgnoredNonTransactional, isFalse);
        expect(boaDebit.draft?.provider, SmsProvider.boa);
        expect(boaDebit.draft?.status, SmsDraftStatus.needsReview);
        expect(
          boaDebit.draft?.suggestedType,
          SmsSuggestedTransactionType.expense,
        );
        expect(boaDebit.draft?.principalCents, 45050);
        expect(boaDebit.draft?.reportedBalanceCents, 1454950);
        expect(boaDebit.draft?.transactionReference, 'FT26326BOA01');
        expect(boaDebit.draft?.suggestedAccountId, 'acc-boa');

        // Conflicting trailing digits MUST NOT auto-match single BOA account,
        // while a digitless generic BOA account still matches.
        final boaConflict = FinanceSmsParsers.parseFinancialSmsMessage(
          'Your account 1****4321 was debited with ETB 250.00 for Grocery. Available Balance: ETB 7,750.00.',
          receivedAtUtc: receivedAt,
          accounts: <AccountModel>[
            AccountModel(
              id: 'acc-boa-9999',
              name: 'BOA Savings 9999',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              openingBalanceCents: 800000,
            ),
          ],
        );
        expect(boaConflict.draft?.suggestedAccountId, isNull);

        final boaGenericAccount = FinanceSmsParsers.parseFinancialSmsMessage(
          'Your account 1****4321 was debited with ETB 250.00 for Grocery. Available Balance: ETB 7,750.00.',
          receivedAtUtc: receivedAt,
          accounts: <AccountModel>[
            AccountModel(
              id: 'acc-boa-generic',
              name: 'BOA Savings',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              openingBalanceCents: 800000,
            ),
          ],
        );
        expect(boaGenericAccount.draft?.suggestedAccountId, 'acc-boa-generic');

        // BOA POS lock MUST NOT become an expense draft
        final boaPosLock = FinanceSmsParsers.parseFinancialSmsMessage(
          'ETB 240.00 is Locked From Your Account 1****4321 Due to POS TRANSACTION at KALDIS COFFEE. Your Available Balance is ETB 14,309.50.',
          receivedAtUtc: receivedAt,
          accounts: accounts,
        );
        expect(boaPosLock.isIgnoredNonTransactional, isFalse);
        expect(boaPosLock.draft?.status, SmsDraftStatus.unrecognized);
        expect(boaPosLock.draft?.isNonLedgerNotice, isTrue);
        expect(
          boaPosLock.draft?.suggestedType,
          SmsSuggestedTransactionType.unknown,
        );
        expect(boaPosLock.draft?.canApprove, isFalse);

        // BOA security/promo ignored
        final boaPromo = FinanceSmsParsers.parseFinancialSmsMessage(
          'Bank of Abyssinia security alert: Never share your PIN or password with anyone.',
          receivedAtUtc: receivedAt,
          accounts: accounts,
        );
        expect(boaPromo.isIgnoredNonTransactional, isTrue);

        // CBE outgoing with principal vs fees separation
        final cbeOut = FinanceSmsParsers.parseFinancialSmsMessage(
          'You have successfully transferred ETB 2,000.00 from account 1****5678 to account 1****9900 (Dawit Bekele). Service charge of ETB 0.87 and VAT(15%) of ETB 0.13 and Disaster Recovery(5%) of ETB 0.20 with total of ETB 2,001.20. Your current balance is ETB 17,998.80. https://apps.cbe.com.et:100/?id=FT26326CBE01',
          receivedAtUtc: receivedAt,
          accounts: accounts,
        );
        expect(cbeOut.draft?.provider, SmsProvider.cbe);
        expect(cbeOut.draft?.principalCents, 200000);
        expect(cbeOut.draft?.serviceFeeCents, 87);
        expect(cbeOut.draft?.vatCents, 13);
        expect(cbeOut.draft?.otherChargesCents, 20);
        expect(cbeOut.draft?.totalFeesCents, 120);
        expect(cbeOut.draft?.totalAmountCents, 200120);
        expect(cbeOut.draft?.hasAmountMismatch, isFalse);
        expect(cbeOut.draft?.suggestedAccountId, 'acc-cbe');

        // Telebirr outgoing with Addis Ababa UTC+3 datetime & 15% VAT
        final tbOut = FinanceSmsParsers.parseFinancialSmsMessage(
          'You have paid ETB 500.00 to Ethio Telecom (251911223344) on 22/11/2026 01:30:00. Your transaction number is TB26326XYZ9. Service fee is ETB 2.00 and 15% VAT on service fee is ETB 0.30 with total paid is ETB 502.30. Your current E-Money Account balance is ETB 4,497.70.',
          receivedAtUtc: receivedAt,
          accounts: accounts,
        );
        expect(tbOut.draft?.provider, SmsProvider.telebirr);
        expect(tbOut.draft?.principalCents, 50000);
        expect(tbOut.draft?.totalFeesCents, 230);
        expect(tbOut.draft?.totalAmountCents, 50230);
        expect(tbOut.draft?.transactionDateIso, '2026-11-22');
        expect(
          tbOut.draft?.transactionTimestampUtc,
          DateTime.utc(2026, 11, 21, 22, 30, 0),
        );
        expect(tbOut.draft?.counterpartyHint, '****3344');
        expect(tbOut.draft?.suggestedAccountId, 'acc-tb');

        // Telebirr failed PIN & generic failed PIN messages ignored
        final tbFailedPin = FinanceSmsParsers.parseFinancialSmsMessage(
          'Telebirr: Your PIN is incorrect. Please check and try again.',
          receivedAtUtc: receivedAt,
          accounts: accounts,
        );
        expect(tbFailedPin.isIgnoredNonTransactional, isTrue);

        final genericFailedPin = FinanceSmsParsers.parseFinancialSmsMessage(
          'Your PIN is incorrect. Remaining attempts: 2.',
          receivedAtUtc: receivedAt,
          accounts: accounts,
        );
        expect(genericFailedPin.isIgnoredNonTransactional, isTrue);
      },
    );

    test(
      '2. End-to-end Drift & FinanceController lifecycle: zero auto-posting, deduplication, explicit approval, and privacy boundary',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final repo = DriftFinanceRepository(db);
        final controller = FinanceController(repository: repo);
        await controller.loadAll();

        addTearDown(() async {
          controller.dispose();
          await db.close();
        });

        await controller.completeSetup([
          AccountModel(
            id: 'acc-cbe',
            name: 'CBE Checking 5678',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            openingBalanceCents: 2000000,
            openingBalanceDate: '2026-11-01',
          ),
          AccountModel(
            id: 'acc-vault',
            name: 'Savings Vault',
            type: AccountType.asset,
            subType: AccountSubType.savingsVault,
            openingBalanceCents: 100000,
            openingBalanceDate: '2026-11-01',
          ),
        ]);

        final beforeLiquid = controller.state.liquidCashCents;
        final beforeEntries = controller.state.journalEntries.length;
        final beforePostings = controller.state.postings.length;

        final batchResult = await controller.importSmsMessages(
          rawMessages: <String>[
            'You have successfully transferred ETB 2,000.00 from account 1****5678 to account 1****9900 (Dawit). Service charge of ETB 0.87 and VAT(15%) of ETB 0.13 and Disaster Recovery(5%) of ETB 0.20 with total of ETB 2,001.20. Your current balance is ETB 17,998.80. https://apps.cbe.com.et:100/?id=FT26326HOST1',
            'ETB 240.00 is Locked From Your Account 1****5678 Due to POS TRANSACTION at KALDIS. Your Available Balance is ETB 19,760.00.',
            'Your account 1****5678 was credited with ETB 1,000.00 by Abebe. Available Balance: ETB 21,000.00.',
          ],
          receivedAtUtc: DateTime.utc(2026, 11, 22, 9, 0, 0),
        );

        expect(batchResult, isNotNull);
        expect(batchResult!.importedCount, 2);
        expect(batchResult.unrecognizedCount, 1);
        expect(controller.state.pendingSmsDraftCount, 2);

        // Core invariant: importing SMS drafts NEVER mutates ledger or balances
        expect(controller.state.liquidCashCents, beforeLiquid);
        expect(controller.state.journalEntries.length, beforeEntries);
        expect(controller.state.postings.length, beforePostings);

        // Dismiss credit draft and verify re-import suppresses duplicate
        final creditDraft = controller.state.smsDrafts
            .firstWhere((d) => d.direction == SmsDirection.incoming);
        await controller.dismissSmsDraft(creditDraft.id);
        expect(controller.state.pendingSmsDraftCount, 1);

        final reimport = await controller.importSmsMessages(
          rawMessages: <String>[
            'Your account 1****5678 was credited with ETB 1,000.00 by Abebe. Available Balance: ETB 21,000.00.',
          ],
          receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 0, 0),
        );
        expect(reimport!.importedCount, 0);
        expect(reimport.duplicateCount, 1);

        // Attempting to approve POS lock must fail without mutating ledger
        final posDraft =
            controller.state.smsDrafts.firstWhere((d) => d.isNonLedgerNotice);
        final posRejected = await controller.approveSmsDraft(
          draftId: posDraft.id,
          finalType: SmsSuggestedTransactionType.expense,
          accountId: 'acc-cbe',
          categoryId: 'cat-other-exp',
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 22),
          description: 'POS Hold Attempt',
        );
        expect(posRejected, isNull);
        expect(controller.state.liquidCashCents, beforeLiquid);

        // Explicitly approve CBE outgoing draft as Expense -> deducts 2,001.20 ETB cleanly
        final cbeDraft = controller.state.smsDrafts
            .firstWhere((d) => d.provider == SmsProvider.cbe);
        final approvedEntry = await controller.approveSmsDraft(
          draftId: cbeDraft.id,
          finalType: SmsSuggestedTransactionType.expense,
          accountId: 'acc-cbe',
          categoryId: 'cat-other-exp',
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 22),
          description: 'CBE Payment to Dawit',
        );
        expect(approvedEntry, isNotNull);
        expect(controller.state.liquidCashCents, beforeLiquid - 200120);
        expect(controller.state.pendingSmsDraftCount, 0);

        // Verify fee separation onto cat-fees & zero rawSmsText leakage
        final entryPostings = controller.state.postings
            .where((p) => p.entryId == approvedEntry!.id)
            .toList();
        expect(
          entryPostings
              .firstWhere((p) => p.categoryId == 'cat-other-exp')
              .amountCents,
          200000,
        );
        final feePosting =
            entryPostings.firstWhere((p) => p.categoryId == 'cat-fees');
        expect(feePosting.amountCents, 120);
        expect(feePosting.note, contains('Service fee: ETB 0.87'));
        expect(feePosting.note, contains('VAT: ETB 0.13'));
        expect(
          feePosting.note,
          contains('Disaster Recovery / Other: ETB 0.20'),
        );
        expect(
          approvedEntry!.description.contains('Service charge of ETB'),
          isFalse,
        );

        // Two distinct transactions with identical amounts (500 ETB) are both retained
        final sameAmtBatch = await controller.importSmsMessages(
          rawMessages: <String>[
            'You have paid ETB 500.00 to Cafe One (251911000001) on 22/11/2026 09:00:00. Your transaction number is TB500A. Your current E-Money Account balance is ETB 4,500.00.',
            'You have paid ETB 500.00 to Cafe One (251911000001) on 22/11/2026 14:00:00. Your transaction number is TB500B. Your current E-Money Account balance is ETB 4,000.00.',
          ],
          receivedAtUtc: DateTime.utc(2026, 11, 22, 14, 5, 0),
        );
        expect(sameAmtBatch?.importedCount, 2);
        expect(sameAmtBatch?.duplicateCount, 0);

        // Export Finance-only JSON must NOT include smsDrafts or raw SMS text
        final exportedRaw = await controller.exportFinanceOnlyJson();
        final exportedMap = jsonDecode(exportedRaw) as Map<String, dynamic>;
        expect(exportedMap.containsKey('smsDrafts'), isFalse);
        expect(exportedRaw.contains('Service charge of ETB 0.87'), isFalse);
      },
    );

    test(
      '3. Exact CBE outgoing SMS example parses 145.00 principal, 0.50/0.08/0.03 fees (0.61 total), 145.61 deduction, balanced transfer ledger, and absent fees default to 0',
      () async {
        const cbeExample =
            'Dear Natnael Asaye Techane You have successfully transferred ETB 145.00 from account 1**9737 to account 1**3509 (Nura Adem Mohammed). Service charge of ETB 0.50 and VAT(15%) of 0.08 and Disaster Recovery(5%) of 0.03 with total of ETB 145.61. Your current balance is ETB 6,611.79.';

        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final repo = DriftFinanceRepository(db);
        final controller = FinanceController(repository: repo);
        await controller.loadAll();

        addTearDown(() async {
          controller.dispose();
          await db.close();
        });

        await controller.completeSetup([
          AccountModel(
            id: 'acc-cbe-9737',
            name: 'CBE Main 9737',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            openingBalanceCents: 675740,
            openingBalanceDate: '2026-01-01',
          ),
          AccountModel(
            id: 'acc-cbe-3509',
            name: 'Nura Account 3509',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            openingBalanceCents: 100000,
            openingBalanceDate: '2026-01-01',
          ),
        ]);

        // 2026-11-25 21:30 UTC -> 2026-11-26 00:30 EAT (Addis Ababa)
        final smsReceivedUtc = DateTime.utc(2026, 11, 25, 21, 30, 0);
        final batch = await controller.importSmsMessages(
          rawMessages: const <String>[cbeExample],
          receivedAtUtc: smsReceivedUtc,
        );
        expect(batch, isNotNull);
        expect(batch!.importedCount, 1);

        final draft = controller.state.smsDrafts.single;
        expect(draft.provider, SmsProvider.cbe);
        expect(draft.direction, SmsDirection.outgoing);
        expect(draft.suggestedType, SmsSuggestedTransactionType.transfer);
        expect(draft.principalCents, 14500);
        expect(draft.serviceFeeCents, 50);
        expect(draft.vatCents, 8);
        expect(draft.otherChargesCents, 3);
        expect(draft.totalFeesCents, 61);
        expect(draft.totalAmountCents, 14561);
        expect(draft.hasAmountMismatch, isFalse);
        expect(draft.reportedBalanceCents, 661179);
        expect(draft.accountHint, '****9737');
        expect(draft.counterpartyHint, '****3509');
        expect(draft.counterpartyName, 'Nura Adem Mohammed');
        expect(draft.suggestedAccountId, 'acc-cbe-9737');
        expect(draft.dateSource, SmsDateSource.smsTimestamp);
        expect(
          FinanceSmsParsers.resolveDefaultDraftOccurrenceDate(draft),
          CalendarDate(year: 2026, month: 11, day: 26),
        );

        // Absent fee components default to 0 and are never invented
        final noVat = FinanceSmsParsers.parseFinancialSmsMessage(
          'Dear Natnael Asaye Techane You have successfully transferred ETB 145.00 from account 1**9737 to account 1**3509 (Nura Adem Mohammed). Service charge of ETB 0.50 with total of ETB 145.50. Your current balance is ETB 6,611.90.',
          receivedAtUtc: smsReceivedUtc,
          accounts: controller.state.accounts,
        );
        expect(noVat.draft?.serviceFeeCents, 50);
        expect(noVat.draft?.vatCents, 0);
        expect(noVat.draft?.otherChargesCents, 0);
        expect(noVat.draft?.totalFeesCents, 50);

        // Approve as transfer on draft's resolved SMS timestamp date
        final entry = await controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.transfer,
          accountId: 'acc-cbe-9737',
          destinationAccountId: 'acc-cbe-3509',
          feeCategoryId: 'cat-fees',
          occurrenceDate:
              FinanceSmsParsers.resolveDefaultDraftOccurrenceDate(draft),
          description: 'CBE transfer to Nura Adem Mohammed',
        );
        expect(entry, isNotNull);
        expect(entry!.occurrenceDate, '2026-11-26');

        final postings = controller.state.postings
            .where((p) => p.entryId == entry.id)
            .toList(growable: false);
        DoubleEntryEngine.validateBalancedEntry(postings);

        final srcAcc =
            controller.state.accounts.firstWhere((a) => a.id == 'acc-cbe-9737');
        final destAcc =
            controller.state.accounts.firstWhere((a) => a.id == 'acc-cbe-3509');
        expect(
          DoubleEntryEngine.calculateAccountBalance(
            account: srcAcc,
            postings: controller.state.postings,
          ),
          661179, // 675740 - 14561
        );
        expect(
          DoubleEntryEngine.calculateAccountBalance(
            account: destAcc,
            postings: controller.state.postings,
          ),
          114500, // 100000 + 14500 (NOT 114561)
        );

        final transferSummary = DoubleEntryEngine.summarizeTransferEntry(
          entry: entry,
          postings: postings,
          accounts: controller.state.accounts,
        );
        expect(transferSummary.isTransfer, isTrue);
        expect(transferSummary.principalCents, 14500);
        expect(transferSummary.feeCents, 61);
        expect(transferSummary.totalOutflowCents, 14561);
        expect(transferSummary.feeNote, contains('Service fee: ETB 0.50'));
        expect(transferSummary.feeNote, contains('VAT: ETB 0.08'));
        expect(
          transferSummary.feeNote,
          contains('Disaster Recovery / Other: ETB 0.03'),
        );
      },
    );

    test(
      '4. Existing broken pending drafts auto-repair in place without duplicates, preserving approved/dismissed drafts, corrupt review notes, and explicit Telebirr/BOA dates',
      () async {
        const cbeExample =
            'Dear Natnael Asaye Techane You have successfully transferred ETB 145.00 from account 1**9737 to account 1**3509 (Nura Adem Mohammed). Service charge of ETB 0.50 and VAT(15%) of 0.08 and Disaster Recovery(5%) of 0.03 with total of ETB 145.61. Your current balance is ETB 6,611.79.';

        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final repo = DriftFinanceRepository(db);
        final controller = FinanceController(repository: repo);
        await controller.loadAll();

        addTearDown(() async {
          controller.dispose();
          await db.close();
        });

        await controller.completeSetup([
          AccountModel(
            id: 'acc-cbe-9737',
            name: 'CBE Main 9737',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            openingBalanceCents: 675740,
            openingBalanceDate: '2026-01-01',
          ),
          AccountModel(
            id: 'acc-cbe-3509',
            name: 'Nura Account 3509',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            openingBalanceCents: 100000,
            openingBalanceDate: '2026-01-01',
          ),
        ]);

        final seedTs = DateTime.utc(2026, 11, 25, 10, 0, 0);
        // Insert broken pending draft, approved draft + ledger, dismissed draft, corrupt pending draft directly into Drift
        await db.into(db.smsDraftsTable).insert(
              SmsDraftsTableCompanion.insert(
                id: 'sms-broken-pending',
                provider: 'cbe',
                fingerprint: 'fp-broken-pending',
                suggestedType: const Value('expense'),
                direction: const Value('outgoing'),
                principalCents: const Value(14561),
                serviceFeeCents: const Value(50),
                vatCents: const Value(0),
                otherChargesCents: const Value(0),
                totalAmountCents: const Value(14561),
                hasAmountMismatch: const Value(true),
                accountHint: const Value('****9737'),
                counterpartyHint: const Value('****3509'),
                counterpartyName: const Value('Nura Adem Mohammed'),
                receivedAtUtc: seedTs,
                status: const Value('needs_review'),
                suggestedAccountId: const Value('acc-cbe-9737'),
                suggestedCategoryId: const Value('cat-other-exp'),
                rawSmsText: cbeExample,
                createdAt: seedTs,
                updatedAt: seedTs,
              ),
            );
        await db.into(db.smsDraftsTable).insert(
              SmsDraftsTableCompanion.insert(
                id: 'sms-already-approved',
                provider: 'cbe',
                fingerprint: 'fp-already-approved',
                suggestedType: const Value('expense'),
                direction: const Value('outgoing'),
                principalCents: const Value(14561),
                serviceFeeCents: const Value(50),
                vatCents: const Value(0),
                otherChargesCents: const Value(0),
                totalAmountCents: const Value(14561),
                hasAmountMismatch: const Value(true),
                receivedAtUtc: seedTs,
                status: const Value('approved'),
                approvedEntryId: const Value('entry-locked-1'),
                rawSmsText: cbeExample,
                createdAt: seedTs,
                updatedAt: seedTs,
              ),
            );
        await db.into(db.smsDraftsTable).insert(
              SmsDraftsTableCompanion.insert(
                id: 'sms-dismissed',
                provider: 'cbe',
                fingerprint: 'fp-dismissed',
                suggestedType: const Value('expense'),
                direction: const Value('outgoing'),
                principalCents: const Value(14561),
                serviceFeeCents: const Value(50),
                vatCents: const Value(0),
                otherChargesCents: const Value(0),
                receivedAtUtc: seedTs,
                status: const Value('dismissed'),
                rawSmsText: cbeExample,
                createdAt: seedTs,
                updatedAt: seedTs,
              ),
            );
        await db.into(db.smsDraftsTable).insert(
              SmsDraftsTableCompanion.insert(
                id: 'sms-corrupt-pending',
                provider: 'cbe',
                fingerprint: 'fp-corrupt',
                suggestedType: const Value('expense'),
                direction: const Value('outgoing'),
                principalCents: const Value(5000),
                receivedAtUtc: seedTs,
                status: const Value('needs_review'),
                rawSmsText: 'Corrupted CBE message without amounts',
                createdAt: seedTs,
                updatedAt: seedTs,
              ),
            );

        // Hydrating loads & auto-repairs pending drafts cleanly
        await controller.loadAll();
        final drafts = controller.state.smsDrafts;
        expect(drafts.length, 4);

        final repaired = drafts.firstWhere((d) => d.id == 'sms-broken-pending');
        expect(repaired.fingerprint, 'fp-broken-pending');
        expect(repaired.principalCents, 14500);
        expect(repaired.serviceFeeCents, 50);
        expect(repaired.vatCents, 8);
        expect(repaired.otherChargesCents, 3);
        expect(repaired.totalAmountCents, 14561);
        expect(repaired.hasAmountMismatch, isFalse);
        expect(repaired.suggestedType, SmsSuggestedTransactionType.transfer);

        final approvedUntouched =
            drafts.firstWhere((d) => d.id == 'sms-already-approved');
        expect(approvedUntouched.principalCents, 14561);
        expect(approvedUntouched.vatCents, 0);

        final dismissedUntouched =
            drafts.firstWhere((d) => d.id == 'sms-dismissed');
        expect(dismissedUntouched.status, SmsDraftStatus.dismissed);
        expect(dismissedUntouched.principalCents, 14561);

        final corrupt = drafts.firstWhere((d) => d.id == 'sms-corrupt-pending');
        expect(corrupt.status, SmsDraftStatus.needsReview);
        expect(corrupt.principalCents, 5000);
        expect(corrupt.parseNotes, contains('manual'));

        // Explicit body dates in Telebirr & BOA take precedence over SMS receipt timestamps
        final laterReceipt = DateTime.utc(2026, 11, 27, 12, 0, 0);
        final tbBodyDate = FinanceSmsParsers.parseFinancialSmsMessage(
          'You have paid ETB 500.00 to Ethio Telecom (251911223344) on 18/11/2026 23:45:00. Your transaction number is TB26322DATE1. Service fee is ETB 2.00 and 15% VAT on service fee is ETB 0.30 with total paid is ETB 502.30. Your current E-Money Account balance is ETB 4,497.70.',
          receivedAtUtc: laterReceipt,
        );
        expect(tbBodyDate.draft?.transactionDateIso, '2026-11-18');
        expect(tbBodyDate.draft?.dateSource, SmsDateSource.smsBody);
        final tbDraft = tbBodyDate.draft!;
        expect(
          FinanceSmsParsers.resolveDefaultDraftOccurrenceDate(tbDraft),
          CalendarDate(year: 2026, month: 11, day: 18),
        );

        final boaBodyDate = FinanceSmsParsers.parseFinancialSmsMessage(
          'Your account 1****4321 was debited with ETB 350.00 for Coffee Shop on 19/11/2026 at 14:20:00. Available Balance: ETB 4,650.00. https://cs.bankofabyssinia.com/slip/?trx=FT26323BOA1',
          receivedAtUtc: laterReceipt,
        );
        expect(boaBodyDate.draft?.transactionDateIso, '2026-11-19');
        expect(boaBodyDate.draft?.dateSource, SmsDateSource.smsBody);

        // Import without receivedAtUtc flags estimated import fallback clearly
        final estBatch = await controller.importSmsMessages(
          rawMessages: const <String>[
            'You have received ETB 200.00 from account 1**1111 (Test) to your account 1**9737. Your current balance is ETB 6,811.79.',
          ],
        );
        expect(
          estBatch?.importedDrafts.single.dateSource,
          SmsDateSource.importFallback,
        );
      },
    );

    test(
      'FinanceReconciliationHelper distinguishes matched transfer pairs from genuine duplicates and already-approved pairs',
      () {
        final ts = DateTime.utc(2026, 11, 25, 10, 0, 0);
        final outTransfer = FinanceSmsDraftModel(
          id: 'sms-pair-out',
          provider: SmsProvider.cbe,
          fingerprint: 'fp-out',
          suggestedType: SmsSuggestedTransactionType.transfer,
          direction: SmsDirection.outgoing,
          principalCents: 60000,
          currencyCode: 'ETB',
          transactionTimestampUtc: ts,
          transactionDateIso: '2026-11-25',
          receivedAtUtc: ts,
          confidence: SmsParseConfidence.high,
          status: SmsDraftStatus.needsReview,
          suggestedAccountId: 'acc-cbe',
          rawSmsText: 'Debited ETB 600.00',
          createdAt: ts,
          updatedAt: ts,
        );
        final inCounterpart = FinanceSmsDraftModel(
          id: 'sms-pair-in',
          provider: SmsProvider.telebirr,
          fingerprint: 'fp-in',
          suggestedType: SmsSuggestedTransactionType.income,
          direction: SmsDirection.incoming,
          principalCents: 60000,
          currencyCode: 'ETB',
          transactionTimestampUtc: ts.add(const Duration(minutes: 2)),
          transactionDateIso: '2026-11-25',
          receivedAtUtc: ts.add(const Duration(minutes: 2)),
          confidence: SmsParseConfidence.high,
          status: SmsDraftStatus.needsReview,
          suggestedAccountId: 'acc-telebirr',
          rawSmsText: 'Received ETB 600.00',
          createdAt: ts,
          updatedAt: ts,
        );

        final matched = FinanceReconciliationHelper.classifyDraftIssues(
          draft: outTransfer,
          allDrafts: [outTransfer, inCounterpart],
          selectedType: SmsSuggestedTransactionType.transfer,
          selectedAccountId: 'acc-cbe',
          selectedDestinationAccountId: 'acc-telebirr',
        );
        expect(matched.isUncertain, isFalse);
        expect(matched.canQuickApprove, isTrue);
        expect(matched.possiblePairOrDuplicateTitle, isNull);
        expect(matched.warnings, isEmpty);

        final sameProviderDuplicate = FinanceSmsDraftModel(
          id: 'sms-dup-out',
          provider: outTransfer.provider,
          fingerprint: 'fp-dup-out',
          suggestedType: outTransfer.suggestedType,
          direction: outTransfer.direction,
          principalCents: outTransfer.principalCents,
          currencyCode: outTransfer.currencyCode,
          transactionTimestampUtc: ts.add(const Duration(minutes: 3)),
          transactionDateIso: outTransfer.transactionDateIso,
          receivedAtUtc: ts.add(const Duration(minutes: 3)),
          confidence: outTransfer.confidence,
          status: outTransfer.status,
          suggestedAccountId: outTransfer.suggestedAccountId,
          rawSmsText: outTransfer.rawSmsText,
          createdAt: ts,
          updatedAt: ts,
        );
        final dupIssues = FinanceReconciliationHelper.classifyDraftIssues(
          draft: outTransfer,
          allDrafts: [outTransfer, sameProviderDuplicate],
          selectedType: SmsSuggestedTransactionType.transfer,
          selectedAccountId: 'acc-cbe',
          selectedDestinationAccountId: 'acc-telebirr',
        );
        expect(dupIssues.isUncertain, isTrue);
        expect(
          dupIssues.possiblePairOrDuplicateTitle,
          contains('Check for duplicates'),
        );

        final approvedCounterpart = outTransfer.copyWith(
          status: SmsDraftStatus.approved,
          approvedEntryId: 'je-transfer-1',
        );
        final secondLegAfterApproval =
            FinanceReconciliationHelper.classifyDraftIssues(
          draft: inCounterpart,
          allDrafts: [approvedCounterpart, inCounterpart],
          selectedType: SmsSuggestedTransactionType.income,
          selectedAccountId: 'acc-telebirr',
        );
        expect(secondLegAfterApproval.isUncertain, isTrue);
        expect(
          secondLegAfterApproval.possiblePairOrDuplicateTitle,
          contains('already-approved'),
        );
      },
    );

    test(
      '3. Stage SMS-UX-B domain & repository contracts: safe account fallback, matched transfer pairing, local review edits, and reversible ignore/restore',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final repo = DriftFinanceRepository(db);
        addTearDown(() async => await db.close());

        final accounts = <AccountModel>[
          AccountModel(
            id: 'acc-cbe',
            name: 'CBE Checking 5678',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            openingBalanceCents: 2000000,
            openingBalanceDate: '2026-11-01',
          ),
          AccountModel(
            id: 'acc-tb',
            name: 'Telebirr Wallet',
            type: AccountType.asset,
            subType: AccountSubType.mobileMoney,
            openingBalanceCents: 500000,
            openingBalanceDate: '2026-11-01',
          ),
          AccountModel(
            id: 'acc-boa',
            name: 'BOA Savings 4321',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            openingBalanceCents: 900000,
            openingBalanceDate: '2026-11-01',
          ),
        ];
        await repo.completeFinanceSetup(accounts);
        final baselineEntries = await repo.getJournalEntries();
        final baselineEntryIds = baselineEntries.map((e) => e.id).toSet();

        final ts = DateTime.utc(2026, 12, 1, 9, 0, 0);
        final unmappedDraft = FinanceSmsDraftModel(
          id: 'sms-unmapped-1',
          provider: SmsProvider.boa,
          fingerprint: 'fp-unmapped-1',
          suggestedType: SmsSuggestedTransactionType.expense,
          direction: SmsDirection.outgoing,
          principalCents: 25000,
          currencyCode: 'ETB',
          receivedAtUtc: ts,
          confidence: SmsParseConfidence.high,
          status: SmsDraftStatus.needsReview,
          rawSmsText: 'Debited ETB 250.00',
          createdAt: ts,
          updatedAt: ts,
        );

        // Safe account selection NEVER silently defaults to accounts.first
        expect(
          FinanceReconciliationHelper.resolveSafeDraftAccountSelection(
            unmappedDraft,
            accounts,
          ),
          isNull,
        );
        expect(
          FinanceReconciliationHelper.resolveSafeDraftAccountSelection(
            unmappedDraft.copyWith(suggestedAccountId: 'acc-missing'),
            accounts,
          ),
          isNull,
        );
        expect(
          FinanceReconciliationHelper.resolveSafeDraftAccountSelection(
            unmappedDraft.copyWith(suggestedAccountId: 'acc-boa'),
            accounts,
          ),
          'acc-boa',
        );

        // Changing transfer source clears equal/invalid destination
        expect(
          FinanceReconciliationHelper.resolveTransferDestinationOnSourceChange(
            draft: unmappedDraft,
            nextSourceAccountId: 'acc-tb',
            currentDestinationAccountId: 'acc-tb',
            accounts: accounts,
            transferableAccounts: accounts,
          ),
          isNull,
        );
        expect(
          FinanceReconciliationHelper.resolveTransferDestinationOnSourceChange(
            draft: unmappedDraft,
            nextSourceAccountId: 'acc-cbe',
            currentDestinationAccountId: 'acc-tb',
            accounts: accounts,
            transferableAccounts: accounts,
          ),
          'acc-tb',
        );

        // Issue classification: never auto-expand; estimated date alone is info and does not block approval
        final estOnlyDraft = FinanceSmsDraftModel(
          id: 'sms-est-1',
          provider: SmsProvider.cbe,
          fingerprint: 'fp-est-1',
          suggestedType: SmsSuggestedTransactionType.expense,
          direction: SmsDirection.outgoing,
          principalCents: 30000,
          currencyCode: 'ETB',
          receivedAtUtc: ts,
          isDateEstimated: true,
          confidence: SmsParseConfidence.medium,
          status: SmsDraftStatus.needsReview,
          suggestedAccountId: 'acc-cbe',
          rawSmsText: 'Debited ETB 300.00',
          createdAt: ts,
          updatedAt: ts,
        );
        final estIssues = FinanceReconciliationHelper.classifyDraftIssues(
          draft: estOnlyDraft,
          allDrafts: [estOnlyDraft],
        );
        expect(estIssues.severity, SmsDraftReviewSeverity.info);
        expect(estIssues.shouldAutoExpandEdit, isFalse);
        expect(estIssues.canQuickApprove, isTrue);

        // 1-to-1 matched transfer pairing vs unrelated equal-amount debit
        final outCbe = FinanceSmsDraftModel(
          id: 'sms-pair-out',
          provider: SmsProvider.cbe,
          fingerprint: 'fp-pair-out',
          suggestedType: SmsSuggestedTransactionType.transfer,
          direction: SmsDirection.outgoing,
          principalCents: 100000,
          currencyCode: 'ETB',
          receivedAtUtc: ts,
          confidence: SmsParseConfidence.high,
          status: SmsDraftStatus.needsReview,
          suggestedAccountId: 'acc-cbe',
          counterpartyName: 'Telebirr Wallet',
          counterpartyHint: 'telebirr',
          rawSmsText: 'Transferred ETB 1,000.00 to Telebirr',
          createdAt: ts,
          updatedAt: ts,
        );
        final inTb = FinanceSmsDraftModel(
          id: 'sms-pair-in',
          provider: SmsProvider.telebirr,
          fingerprint: 'fp-pair-in',
          suggestedType: SmsSuggestedTransactionType.income,
          direction: SmsDirection.incoming,
          principalCents: 100000,
          currencyCode: 'ETB',
          receivedAtUtc: ts.add(const Duration(minutes: 2)),
          confidence: SmsParseConfidence.high,
          status: SmsDraftStatus.needsReview,
          suggestedAccountId: 'acc-tb',
          counterpartyHint: '1****5678',
          rawSmsText: 'Received ETB 1,000.00 from 1****5678',
          createdAt: ts,
          updatedAt: ts,
        );
        final unrelatedBoa = FinanceSmsDraftModel(
          id: 'sms-boa-same-amt',
          provider: SmsProvider.boa,
          fingerprint: 'fp-boa-same-amt',
          suggestedType: SmsSuggestedTransactionType.expense,
          direction: SmsDirection.outgoing,
          principalCents: 100000,
          currencyCode: 'ETB',
          receivedAtUtc: ts.add(const Duration(minutes: 4)),
          confidence: SmsParseConfidence.high,
          status: SmsDraftStatus.needsReview,
          suggestedAccountId: 'acc-boa',
          rawSmsText: 'Debited ETB 1,000.00 for Market',
          createdAt: ts,
          updatedAt: ts,
        );
        final matched =
            FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [outCbe, inTb, unrelatedBoa],
          accounts: accounts,
        );
        expect(matched.pairs.length, 1);
        expect(matched.pairs.single.primaryDraft.id, 'sms-pair-out');
        expect(matched.pairs.single.counterpartDraft.id, 'sms-pair-in');
        expect(matched.pairedDraftIds.contains('sms-boa-same-amt'), isFalse);

        // Repository persistence of local review edits & reversible ignore/restore without ledger mutation
        final imp = await repo.importSmsDrafts(
          rawMessages: const <String>[
            'You have successfully transferred ETB 1,000.00 from account 1****5678 to account 1****8888 (My Wallet). Service charge of ETB 0.50 and VAT(15%) of ETB 0.08 with total of ETB 1,000.58. Your current balance is ETB 18,999.42. https://apps.cbe.com.et:100/?id=FT26326UXD1',
            'You have received ETB 1,000.00 from Wallet Transfer (1****5678) on 22/11/2026 12:02:00. Your transaction number is TB26326UXD2. Your current E-Money Account balance is ETB 6,000.00.',
          ],
          receivedAtUtc: DateTime.utc(2026, 11, 22, 9, 5, 0),
        );
        expect(imp.importedCount, 2);
        final cbeLeg =
            imp.importedDrafts.firstWhere((d) => d.provider == SmsProvider.cbe);
        final tbLeg = imp.importedDrafts
            .firstWhere((d) => d.provider == SmsProvider.telebirr);
        final autoPairedImported =
            FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [cbeLeg, tbLeg],
          accounts: accounts,
        );
        expect(autoPairedImported.pairs.length, 1);
        expect(autoPairedImported.pairs.single.sourceAccountId, 'acc-cbe');
        expect(autoPairedImported.pairs.single.destinationAccountId, 'acc-tb');

        await repo.updateSmsDraftReview(
          draftId: cbeLeg.id,
          suggestedType: SmsSuggestedTransactionType.transfer,
          suggestedAccountId: 'acc-cbe',
          reviewedDestinationAccountId: 'acc-tb',
          reviewedFeeCategoryId: 'cat-fees',
          reviewedOccurrenceDateIso: '2026-11-22',
          reviewedDescription: 'Fund Telebirr wallet',
          reviewedPayee: 'Telebirr',
        );
        final entriesAfterReview = await repo.getJournalEntries();
        expect(entriesAfterReview.length, baselineEntries.length);
        expect(
          entriesAfterReview.where((e) => !baselineEntryIds.contains(e.id)),
          isEmpty,
        );

        final afterSave =
            (await repo.getSmsDrafts()).firstWhere((d) => d.id == cbeLeg.id);
        expect(afterSave.reviewedDestinationAccountId, 'acc-tb');
        expect(afterSave.reviewedFeeCategoryId, 'cat-fees');
        expect(afterSave.reviewedOccurrenceDateIso, '2026-11-22');
        expect(afterSave.reviewedDescription, 'Fund Telebirr wallet');
        expect(afterSave.reviewedPayee, 'Telebirr');
        expect(afterSave.serviceFeeCents, 50);
        expect(afterSave.vatCents, 8);
        expect(afterSave.totalAmountCents, 100058);

        // Local review edits excluded from canonical backups
        final preApprovalSnapshot =
            await DatabasePersistenceCoordinator(db).exportSnapshot();
        final snapshotJson = jsonEncode(preApprovalSnapshot);
        expect(snapshotJson.contains('device_sms_draft_review_edits'), isFalse);
        expect(snapshotJson.contains('Fund Telebirr wallet'), isFalse);

        // Dismiss -> restore back to needsReview preserving original SMS, fees & edits with zero duplicates
        await repo.dismissSmsDraft(cbeLeg.id);
        final dismissed =
            (await repo.getSmsDrafts()).firstWhere((d) => d.id == cbeLeg.id);
        expect(dismissed.status, SmsDraftStatus.dismissed);

        final restored = await repo.restoreSmsDraft(cbeLeg.id);
        expect(restored.status, SmsDraftStatus.needsReview);
        expect(restored.rawSmsText, cbeLeg.rawSmsText);
        expect(restored.fingerprint, cbeLeg.fingerprint);
        expect(restored.serviceFeeCents, 50);
        expect(restored.vatCents, 8);
        expect(restored.reviewedDescription, 'Fund Telebirr wallet');
        expect((await repo.getSmsDrafts()).length, 2);
        final entriesAfterRestore = await repo.getJournalEntries();
        expect(entriesAfterRestore.length, baselineEntries.length);
        expect(
          entriesAfterRestore.where((e) => !baselineEntryIds.contains(e.id)),
          isEmpty,
        );

        // Approving one matched transfer leg creates 1 transfer entry while counterpart remains needsReview
        await repo.approveSmsDraft(
          draftId: restored.id,
          finalType: SmsSuggestedTransactionType.transfer,
          accountId: 'acc-cbe',
          destinationAccountId: 'acc-tb',
          feeCategoryId: 'cat-fees',
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 22),
          description: restored.reviewedDescription!,
        );
        final draftsAfterApprove = await repo.getSmsDrafts();
        final approvedCbe =
            draftsAfterApprove.firstWhere((d) => d.id == cbeLeg.id);
        final pendingCounterpart =
            draftsAfterApprove.firstWhere((d) => d.id == tbLeg.id);
        expect(approvedCbe.status, SmsDraftStatus.approved);
        expect(pendingCounterpart.status, SmsDraftStatus.needsReview);
        final ledgerEntriesAfterApprove = await repo.getJournalEntries();
        final ledgerPostingsAfterApprove = await repo.getPostings();
        final accountsAfterApprove = await repo.getAccounts();
        final newEntriesAfterApprove = ledgerEntriesAfterApprove
            .where((e) => !baselineEntryIds.contains(e.id))
            .toList(growable: false);
        expect(newEntriesAfterApprove.length, 1);
        expect(newEntriesAfterApprove.single.entryType, EntryType.transfer);

        // Counterpart is explicitly marked as already represented and cannot create a duplicate transfer
        final counterpartIssues =
            FinanceReconciliationHelper.classifyDraftIssues(
          draft: pendingCounterpart,
          allDrafts: draftsAfterApprove,
          accounts: accountsAfterApprove,
          entries: ledgerEntriesAfterApprove,
          postings: ledgerPostingsAfterApprove,
        );
        expect(counterpartIssues.isMatchedApprovedTransferCounterpart, isTrue);
        expect(
          counterpartIssues.linkedApprovedEntryId,
          newEntriesAfterApprove.single.id,
        );
        expect(counterpartIssues.canQuickApprove, isFalse);

        await expectLater(
          () => repo.approveSmsDraft(
            draftId: tbLeg.id,
            finalType: SmsSuggestedTransactionType.income,
            accountId: 'acc-tb',
            categoryId: 'cat-salary',
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 22),
            description: 'Bypass duplicate income',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );
        final entriesAfterDupAttempt = await repo.getJournalEntries();
        expect(
          entriesAfterDupAttempt
              .where((e) => !baselineEntryIds.contains(e.id))
              .length,
          1,
        );

        // Ignoring & restoring counterpart preserves duplicate protection against the approved transfer
        await repo.dismissSmsDraft(tbLeg.id);
        final restoredCounterpart = await repo.restoreSmsDraft(tbLeg.id);
        expect(restoredCounterpart.status, SmsDraftStatus.needsReview);
        final restoredCounterpartIssues =
            FinanceReconciliationHelper.classifyDraftIssues(
          draft: restoredCounterpart,
          allDrafts: await repo.getSmsDrafts(),
          accounts: accountsAfterApprove,
          entries: ledgerEntriesAfterApprove,
          postings: ledgerPostingsAfterApprove,
        );
        expect(
          restoredCounterpartIssues.isMatchedApprovedTransferCounterpart,
          isTrue,
        );
        await expectLater(
          () => repo.approveSmsDraft(
            draftId: tbLeg.id,
            finalType: SmsSuggestedTransactionType.income,
            accountId: 'acc-tb',
            categoryId: 'cat-salary',
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 22),
            description: 'Restore then bypass duplicate',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Approved drafts cannot be restored
        await expectLater(
          () => repo.restoreSmsDraft(cbeLeg.id),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Restoring an older canonical snapshot clears ledger without being corrupted by local SMS draft state
        await DatabasePersistenceCoordinator(db).importSnapshotDetailed(
          preApprovalSnapshot,
        );
        final entriesAfterSnapshotRestore = await repo.getJournalEntries();
        expect(
          entriesAfterSnapshotRestore.map((e) => e.id).toSet(),
          baselineEntryIds,
        );
        final issuesAfterSnapshotRestore =
            FinanceReconciliationHelper.classifyDraftIssues(
          draft: restoredCounterpart,
          allDrafts: await repo.getSmsDrafts(),
          accounts: await repo.getAccounts(),
          entries: entriesAfterSnapshotRestore,
          postings: await repo.getPostings(),
        );
        expect(
          issuesAfterSnapshotRestore.isMatchedApprovedTransferCounterpart,
          isFalse,
        );
      },
    );

    testWidgets(
      '4. FinanceSmsDraftsSheet UX: explicit unmatched account guard, buffered Cancel/Save/Save & Approve, Undo/Restore, and grouped matched transfer card',
      (WidgetTester tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        final controller = FinanceController(
          repository: DriftFinanceRepository(db),
        );
        await tester.runAsync(() async {
          await db.ensureInitialized();
          await controller.completeSetup([
            AccountModel(
              id: 'acc-cbe',
              name: 'CBE Checking 5678',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              openingBalanceCents: 2000000,
              openingBalanceDate: '2026-11-01',
            ),
            AccountModel(
              id: 'acc-tb',
              name: 'Telebirr Wallet',
              type: AccountType.asset,
              subType: AccountSubType.mobileMoney,
              openingBalanceCents: 500000,
              openingBalanceDate: '2026-11-01',
            ),
            AccountModel(
              id: 'acc-boa',
              name: 'BOA Savings 9999',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              openingBalanceCents: 800000,
              openingBalanceDate: '2026-11-01',
            ),
          ]);
          await controller.importSmsMessages(
            rawMessages: const <String>[
              // 1. Unmatched BOA account (hint 4321 != 9999) + 2. Matched CBE -> Telebirr pair
              'Your account 1****4321 was debited with ETB 250.00 for Grocery. Available Balance: ETB 7,750.00. https://cs.bankofabyssinia.com/slip/?trx=FT26330UNMATCHED',
              'You have successfully transferred ETB 1,000.00 from account 1****5678 to account 1****8888 (My Wallet). Service charge of ETB 0.50 and VAT(15%) of ETB 0.08 with total of ETB 1,000.58. Your current balance is ETB 18,999.42. https://apps.cbe.com.et:100/?id=FT26330PAIR1',
              'You have received ETB 1,000.00 from Wallet Transfer (1****5678) on 22/11/2026 12:02:00. Your transaction number is TB26330PAIR2. Your current E-Money Account balance is ETB 6,000.00.',
            ],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 9, 5, 0),
          );
        });
        final baselineEntryIds =
            controller.state.journalEntries.map((e) => e.id).toSet();
        final expectedApprovedCount = baselineEntryIds.length + 1;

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

        bool hasDismissedDraft() {
          for (final d in controller.state.smsDrafts) {
            if (d.status == SmsDraftStatus.dismissed) return true;
          }
          return false;
        }

        bool allNeedReview() {
          for (final d in controller.state.smsDrafts) {
            if (d.status != SmsDraftStatus.needsReview) return false;
          }
          return true;
        }

        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 20));
          controller.dispose();
          await tester.runAsync(
            () => db.close().timeout(const Duration(seconds: 10)),
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinanceSmsDraftsSheet(controller: controller),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();

        // Grouped matched transfer card & Check first unmatched account rendered cleanly
        expect(find.text('Inbox (3)'), findsOneWidget);
        expect(find.text('CHECK FIRST (1)'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('MATCHED TRANSFERS (1)'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('MATCHED TRANSFERS (1)'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Matched Transfer'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Matched Transfer'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Approve Transfer'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Approve Transfer'), findsOneWidget);

        // Unmatched BOA draft MUST NOT silently pick acc-cbe; shows Select account & disables Approve
        await tester.scrollUntilVisible(
          find.text('CHECK FIRST (1)'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Select account'), findsWidgets);

        // Reversible Ignore -> Undo -> Ignore -> Restore to Inbox
        await tester.scrollUntilVisible(
          find.text('Ignore').first,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Ignore').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ignore').first);
        await pumpUntil(
          hasDismissedDraft,
          reason: 'Draft ignore did not persist.',
        );
        await tester.scrollUntilVisible(
          find.text('Undo'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(find.text('Undo'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await pumpUntil(
          allNeedReview,
          reason: 'Draft undo restore did not persist.',
        );
        expect(find.text('Inbox (3)'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Ignore').first,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Ignore').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ignore').first);
        await pumpUntil(
          hasDismissedDraft,
          reason: 'Second draft ignore did not persist.',
        );
        await tester.scrollUntilVisible(
          find.text('Ignored (1)'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Ignored (1)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ignored (1)'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Restore to Inbox'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Restore to Inbox'), findsOneWidget);
        await tester.ensureVisible(find.text('Restore to Inbox'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Restore to Inbox'));
        await pumpUntil(
          allNeedReview,
          reason: 'Restore to Inbox did not persist.',
        );

        await tester.scrollUntilVisible(
          find.text('Inbox (3)'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Inbox (3)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Inbox (3)'));
        await tester.pumpAndSettle();

        // Buffered editing: Cancel discards; Save persists locally without ledger posting
        await tester.scrollUntilVisible(
          find.text('Edit').first,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Edit').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit').first);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Select account...'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Select account...'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Cancel'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(controller.state.journalEntries.length, baselineEntryIds.length);
        expect(
          controller.state.journalEntries
              .where((e) => !baselineEntryIds.contains(e.id)),
          isEmpty,
        );

        // Approving matched transfer records 1 transfer entry while leaving counterpart pending in Inbox
        await tester.scrollUntilVisible(
          find.text('Approve Transfer'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Approve Transfer'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Approve Transfer'));
        await pumpUntil(
          () => controller.state.journalEntries.length == expectedApprovedCount,
          reason: 'Approving matched transfer did not create ledger entry.',
        );

        final newEntries = controller.state.journalEntries
            .where((e) => !baselineEntryIds.contains(e.id))
            .toList(growable: false);
        expect(newEntries.length, 1);
        expect(newEntries.single.entryType, EntryType.transfer);
        // Counterpart Telebirr alert stays in Inbox (needsReview), visibly linked & locked as Already recorded
        expect(
          controller.state.smsDrafts
              .where((d) => d.status == SmsDraftStatus.needsReview)
              .length,
          2,
        );
        await tester.scrollUntilVisible(
          find.text('CHECK FIRST (2)'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('CHECK FIRST (2)'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Already recorded'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Already recorded'));
        await tester.pumpAndSettle();
        expect(find.text('Already recorded'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Already recorded by an approved transfer'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.text('Already recorded by an approved transfer'),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Already recorded by an approved transfer'),
          findsOneWidget,
        );
      },
    );
  });
}
