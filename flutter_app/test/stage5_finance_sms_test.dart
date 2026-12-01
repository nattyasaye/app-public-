import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/finance_reconciliation.dart';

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
  });
}
