import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/learning/canonical_training_extractor.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  final receivedAt = DateTime.utc(2026, 12, 22, 10, 0, 0);
  final accounts = <AccountModel>[
    AccountModel(
      id: 'acc-tb',
      name: 'Telebirr Wallet',
      type: AccountType.asset,
      subType: AccountSubType.mobileMoney,
      openingBalanceCents: 1000000,
      openingBalanceDate: '2026-12-01',
    ),
    AccountModel(
      id: 'acc-cbe',
      name: 'CBE Checking 5678',
      type: AccountType.asset,
      subType: AccountSubType.bank,
      openingBalanceCents: 2000000,
      openingBalanceDate: '2026-12-01',
    ),
  ];
  final categories = <TransactionCategoryModel>[
    TransactionCategoryModel(
      id: 'cat-other-exp',
      name: 'Other Expense',
      type: 'expense',
    ),
    TransactionCategoryModel(
      id: 'cat-other-inc',
      name: 'Other Income',
      type: 'income',
    ),
  ];

  SmsParseOutcome evaluateFrom127(String body, {String sender = '127'}) {
    return FinanceSmsInboxScanner.evaluateInboxMessage(
      SmsInboxMessage(
        deviceMessageId: 'msg-127',
        senderAddress: sender,
        body: body,
        receivedAtUtc: receivedAt,
      ),
      accounts: accounts,
      categories: categories,
    );
  }

  group('Telebirr sender 127 additive expense recognition', () {
    test(
      'recognizes exact sender 127 while keeping existing aliases intact',
      () {
        expect(
          FinanceSmsInboxScanner.detectProviderFromCanonicalSenderName('127'),
          SmsProvider.telebirr,
        );
        expect(
          FinanceSmsInboxScanner.detectProviderFromCanonicalSenderName(' 127 '),
          SmsProvider.telebirr,
        );
        expect(
          FinanceSmsInboxScanner.detectProviderFromCanonicalSenderName(
            'telebirr',
          ),
          SmsProvider.telebirr,
        );
        expect(
          FinanceSmsInboxScanner.detectProviderFromCanonicalSenderName(
            'ethiotelecom',
          ),
          SmsProvider.telebirr,
        );
        expect(
          FinanceSmsInboxScanner.detectProviderFromCanonicalSenderName('1270'),
          isNull,
        );

        final conflict = FinanceSmsInboxScanner.identifyTargetSenderAndProvider(
          '127',
          'Dear Customer, your account 1****5678 has been debited with '
              'ETB 100.00. https://apps.cbe.com.et:100/?id=FT26356ABC',
        );
        expect(conflict.isTargetFinancialMessage, isFalse);
      },
    );

    test('parses Fixture 1 internet package and excludes recipient number', () {
      const syntheticRecipient = '0900000001';
      const body =
          'You have paid ETB 15.00 for package Daily Internet Package 360MB '
          'purchase made for $syntheticRecipient on 20/12/2026 14:30:00';
      final outcome = evaluateFrom127(body);

      expect(outcome.isIgnoredNonTransactional, isFalse);
      final draft = outcome.draft!;
      expect(draft.provider, SmsProvider.telebirr);
      expect(draft.status, SmsDraftStatus.needsReview);
      expect(draft.isNonLedgerNotice, isFalse);
      expect(draft.suggestedType, SmsSuggestedTransactionType.expense);
      expect(draft.direction, SmsDirection.outgoing);
      expect(draft.principalCents, 1500);
      expect(draft.totalAmountCents, 1500);
      expect(draft.counterpartyName, 'Daily Internet Package 360MB');
      expect(draft.counterpartyHint, isNull);
      expect(draft.parseNotes, isNull);
      expect(draft.transactionDateIso, '2026-12-20');
      expect(
        draft.transactionTimestampUtc,
        DateTime.utc(2026, 12, 20, 11, 30, 0),
      );
      expect(draft.suggestedAccountId, 'acc-tb');
      expect(draft.suggestedCategoryId, 'cat-other-exp');
      expect(draft.rawSmsText, body);
      expect(draft.counterpartyName, isNot(contains(syntheticRecipient)));
    });

    test('parses Fixture 2 student package with full description intact', () {
      const syntheticRecipient = '+251900000002';
      const expectedDesc =
          'Monthly student pack 1.2GB + 120SMS + 1.2GB night bonus '
          'plus 250MB welcome back bonus';
      const body = 'You have paid ETB 35.00 for package $expectedDesc '
          'purchase made for $syntheticRecipient on 20/12/2026 15:00';
      final outcome = evaluateFrom127(body);
      final draft = outcome.draft!;

      expect(draft.provider, SmsProvider.telebirr);
      expect(draft.status, SmsDraftStatus.needsReview);
      expect(draft.suggestedType, SmsSuggestedTransactionType.expense);
      expect(draft.principalCents, 3500);
      expect(draft.totalAmountCents, 3500);
      expect(draft.counterpartyName, expectedDesc);
      expect(draft.counterpartyHint, isNull);
      expect(draft.transactionDateIso, '2026-12-20');
      expect(
        draft.transactionTimestampUtc,
        DateTime.utc(2026, 12, 20, 12, 0, 0),
      );
      expect(draft.rawSmsText, body);
      expect(draft.counterpartyName, isNot(contains(syntheticRecipient)));
    });

    test('parses Fixture 3 ticket purchase with comma-separated amount', () {
      const body =
          'You have paid ETB 5,000.00 for Kuriftu Waterparks ticket purchase '
          'on 21/12/2026 09:15:00';
      final outcome = evaluateFrom127(body);
      final draft = outcome.draft!;

      expect(draft.provider, SmsProvider.telebirr);
      expect(draft.status, SmsDraftStatus.needsReview);
      expect(draft.suggestedType, SmsSuggestedTransactionType.expense);
      expect(draft.principalCents, 500000);
      expect(draft.totalAmountCents, 500000);
      expect(draft.counterpartyName, 'Kuriftu Waterparks ticket');
      expect(draft.counterpartyHint, isNull);
      expect(draft.transactionDateIso, '2026-12-21');
      expect(
        draft.transactionTimestampUtc,
        DateTime.utc(2026, 12, 21, 6, 15, 0),
      );
      expect(draft.rawSmsText, body);
    });

    test('handles formatted recipients, placeholder, ISO dates, and "to"', () {
      const recipients = <String>[
        '[recipient number]',
        '+251 900 000 003',
        '251-900-000-004',
      ];
      for (final recipient in recipients) {
        final outcome = evaluateFrom127(
          'You have paid ETB 25.00 for package Night to Morning Data '
          'purchase made for $recipient on 2026-12-20 14:00',
        );
        final draft = outcome.draft!;
        expect(draft.suggestedType, SmsSuggestedTransactionType.expense);
        expect(draft.principalCents, 2500);
        expect(draft.counterpartyName, 'Night to Morning Data');
        expect(draft.counterpartyHint, isNull);
        expect(draft.transactionDateIso, '2026-12-20');
        expect(
          draft.transactionTimestampUtc,
          DateTime.utc(2026, 12, 20, 11, 0, 0),
        );
      }

      final dateOnly = evaluateFrom127(
        'You have paid ETB 15.00 for package Daily Pack purchase made for '
        '0900000001 on 20/12/2026',
      );
      expect(dateOnly.draft?.transactionDateIso, '2026-12-20');
      expect(dateOnly.draft?.transactionTimestampUtc, isNull);
      expect(dateOnly.draft?.isDateEstimated, isFalse);
    });

    test('reuses fee, balance, and deduplication helpers', () {
      const body =
          'You have paid ETB 15.00 for package Daily Internet Package 360MB '
          'purchase made for 0900000001 on 20/12/2026 14:30:00. '
          'Your transaction number is TB26354PKG1. Service fee is ETB 0.50 '
          'and 15% VAT on service fee is ETB 0.08. Your current E-Money '
          'Account balance is ETB 9,984.42.';
      final first = evaluateFrom127(body).draft!;
      final second = evaluateFrom127(body).draft!;

      expect(first.transactionReference, 'TB26354PKG1');
      expect(first.principalCents, 1500);
      expect(first.serviceFeeCents, 50);
      expect(first.vatCents, 8);
      expect(first.totalAmountCents, 1558);
      expect(first.reportedBalanceCents, 998442);
      expect(first.confidence, SmsParseConfidence.high);
      expect(
        FinanceSmsParsers.findDuplicateDraft(second, [first]).isDuplicate,
        isTrue,
      );
    });

    test('does not misclassify unrelated or invalid sender 127 messages', () {
      final midBody = evaluateFrom127(
        'Reminder: You have paid ETB 500.00 for Kuriftu Waterparks ticket '
        'purchase on 21/12/2026 09:15:00',
      );
      expect(midBody.draft?.status, SmsDraftStatus.unrecognized);
      expect(midBody.draft?.isNonLedgerNotice, isTrue);
      expect(
        midBody.draft?.suggestedType,
        SmsSuggestedTransactionType.unknown,
      );

      final missingStructure = evaluateFrom127(
        'You have paid ETB 45.00 for an unformatted message.',
      );
      expect(missingStructure.draft?.status, SmsDraftStatus.unrecognized);
      expect(missingStructure.draft?.isNonLedgerNotice, isTrue);

      final zeroAmount = evaluateFrom127(
        'You have paid ETB 0.00 for package Zero Test purchase on '
        '20/12/2026 10:00:00',
      );
      expect(zeroAmount.draft?.status, SmsDraftStatus.unrecognized);
      expect(zeroAmount.draft?.isNonLedgerNotice, isTrue);

      final promo = evaluateFrom127(
        'Special offer: Win a bonus package today. Dial *999#.',
      );
      expect(promo.isIgnoredNonTransactional, isTrue);

      final declined = evaluateFrom127(
        'You have paid ETB 15.00 for package Test purchase on '
        '20/12/2026 10:00:00. Transaction declined due to insufficient balance.',
      );
      expect(declined.isIgnoredNonTransactional, isTrue);
    });

    test('preserves existing Telebirr outgoing and incoming parsing', () {
      final tbOut = FinanceSmsParsers.parseFinancialSmsMessage(
        'You have paid ETB 500.00 to Ethio Telecom (251900000099) on '
        '22/11/2026 01:30:00. Your transaction number is TB26326XYZ9. '
        'Service fee is ETB 2.00 and 15% VAT on service fee is ETB 0.30 '
        'with total paid is ETB 502.30. Your current E-Money Account balance '
        'is ETB 4,497.70.',
        receivedAtUtc: receivedAt,
        accounts: accounts,
        categories: categories,
      );
      expect(tbOut.draft?.provider, SmsProvider.telebirr);
      expect(tbOut.draft?.principalCents, 50000);
      expect(tbOut.draft?.totalFeesCents, 230);
      expect(tbOut.draft?.totalAmountCents, 50230);
      expect(tbOut.draft?.counterpartyHint, '****0099');

      final tbIn = FinanceSmsParsers.parseFinancialSmsMessage(
        'You have received ETB 250.00 from Abebe Kebede (251900000088) on '
        '22/11/2026 09:00:00. Your transaction number is TB26326INC1. '
        'Your current E-Money Account balance is ETB 4,747.70.',
        receivedAtUtc: receivedAt,
        accounts: accounts,
        categories: categories,
      );
      expect(tbIn.draft?.provider, SmsProvider.telebirr);
      expect(tbIn.draft?.suggestedType, SmsSuggestedTransactionType.income);
      expect(tbIn.draft?.principalCents, 25000);
      expect(tbIn.draft?.suggestedCategoryId, 'cat-other-inc');
    });

    test(
      'creates unapproved draft without auto-posting to account balance',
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

        await controller.completeSetup(accounts);
        final beforeLiquid = controller.state.liquidCashCents;
        final beforeEntries = controller.state.journalEntries.length;
        final beforePostings = controller.state.postings.length;
        const body =
            'You have paid ETB 15.00 for package Daily Internet Package 360MB '
            'purchase made for 0900000001 on 20/12/2026 14:30:00';
        final batch = await controller.importSmsMessages(
          rawMessages: const <String>[body],
          providerHint: SmsProvider.telebirr,
          receivedAtUtc: receivedAt,
        );

        expect(batch, isNotNull);
        expect(batch!.importedCount, 1);
        final stored = controller.state.smsDrafts.single;
        expect(stored.status, SmsDraftStatus.needsReview);
        expect(stored.suggestedType, SmsSuggestedTransactionType.expense);
        expect(stored.principalCents, 1500);
        expect(stored.counterpartyName, 'Daily Internet Package 360MB');
        expect(stored.rawSmsText, body);
        expect(stored.counterpartyHint, isNull);
        expect(controller.state.liquidCashCents, beforeLiquid);
        expect(controller.state.journalEntries.length, beforeEntries);
        expect(controller.state.postings.length, beforePostings);

        final reimport = await controller.importSmsMessages(
          rawMessages: const <String>[body],
          providerHint: SmsProvider.telebirr,
          receivedAtUtc: receivedAt,
        );
        expect(reimport!.importedCount, 0);
        expect(reimport.duplicateCount, 1);
      },
    );

    test(
      'parses greeted sender 127 package purchase as needsReview expense',
      () {
        const syntheticName = 'Abebe Kebede';
        const syntheticPhone = '251900000011';
        const syntheticRef = 'TB26362SYN1';
        const syntheticUrl =
            'https://transactioninfo.ethiotelecom.et/receipt/$syntheticRef';
        const body = '  \nDear $syntheticName\n\n'
            'You have paid ETB 13.00 for package Weekly SMS Package 220 SMS '
            'purchase made for $syntheticPhone on 28/12/2026 17:53:25. '
            'Your transaction number is $syntheticRef. '
            'Your current balance is ETB 233.64. '
            'To download your payment information please click this link: '
            '$syntheticUrl\n\n'
            'Thank you for using telebirr\n'
            'Ethio telecom\n  ';

        final outcome = evaluateFrom127(body);

        expect(outcome.isIgnoredNonTransactional, isFalse);
        final draft = outcome.draft!;
        expect(draft.provider, SmsProvider.telebirr);
        expect(draft.status, SmsDraftStatus.needsReview);
        expect(draft.isNonLedgerNotice, isFalse);
        expect(draft.suggestedType, SmsSuggestedTransactionType.expense);
        expect(draft.direction, SmsDirection.outgoing);
        expect(draft.principalCents, 1300);
        expect(draft.totalAmountCents, 1300);
        expect(draft.reportedBalanceCents, 23364);
        expect(draft.counterpartyName, 'Weekly SMS Package 220 SMS');
        expect(draft.counterpartyHint, isNull);
        expect(draft.parseNotes, isNull);
        expect(draft.transactionDateIso, '2026-12-28');
        expect(
          draft.transactionTimestampUtc,
          DateTime.utc(2026, 12, 28, 14, 53, 25),
        );
        expect(draft.suggestedAccountId, 'acc-tb');
        expect(draft.suggestedCategoryId, 'cat-other-exp');
        expect(draft.confidence, SmsParseConfidence.high);
        expect(draft.rawSmsText, body);

        // Existing metadata fields remain populated for dedup/receipt display,
        // but stay out of description and counterparty fields.
        expect(draft.transactionReference, syntheticRef);
        expect(draft.receiptUrl, syntheticUrl);
        final defaultDesc =
            FinanceSmsParsers.buildDefaultDraftDescription(draft);
        expect(defaultDesc, 'Telebirr to Weekly SMS Package 220 SMS');
        expect(defaultDesc, isNot(contains(syntheticName)));
        expect(defaultDesc, isNot(contains(syntheticPhone)));
        expect(defaultDesc, isNot(contains(syntheticRef)));
        expect(defaultDesc, isNot(contains(syntheticUrl)));
        expect(defaultDesc, isNot(contains('233.64')));

        expect(draft.counterpartyName, isNot(contains(syntheticName)));
        expect(draft.counterpartyName, isNot(contains(syntheticPhone)));
        expect(draft.counterpartyName, isNot(contains(syntheticRef)));
        expect(draft.counterpartyName, isNot(contains(syntheticUrl)));
        expect(draft.counterpartyName, isNot(contains('purchase made for')));
        expect(draft.counterpartyName, isNot(contains('transaction number')));
        expect(draft.counterpartyName, isNot(contains('current balance')));
        expect(draft.counterpartyName, isNot(contains('download')));
        expect(draft.counterpartyName, isNot(contains('telebirr')));
        expect(draft.counterpartyName, isNot(contains('Ethio telecom')));

        final reevaluated = evaluateFrom127(body.trim()).draft!;
        expect(
          FinanceSmsParsers.findDuplicateDraft(
            reevaluated,
            [draft],
          ).isDuplicate,
          isTrue,
        );
        expect(
          FinanceSmsParsers.findDuplicateDraft(
            reevaluated,
            [draft],
          ).matchedBy,
          'provider_reference',
        );
      },
    );

    test(
      'supports greeting variants and rejects incomplete or notice formats',
      () {
        const greetings = <String>[
          'Dear [recipient name]\n\n',
          'Dear [recipient name],\n',
          'Dear Customer, ',
          'Dear Customer:\n\n',
          'Dear Abebe Kebede\r\n\r\n',
        ];
        for (final greeting in greetings) {
          final outcome = evaluateFrom127(
            '${greeting}You have paid ETB 13.00 for package Weekly SMS Package '
            '220 SMS purchase made for [recipient phone] on '
            '28/12/2026 17:53:25. Your transaction number is TB26362VAR1. '
            'Your current balance is ETB 233.64.',
          );
          final draft = outcome.draft!;
          expect(draft.status, SmsDraftStatus.needsReview);
          expect(draft.isNonLedgerNotice, isFalse);
          expect(draft.suggestedType, SmsSuggestedTransactionType.expense);
          expect(draft.principalCents, 1300);
          expect(draft.counterpartyName, 'Weekly SMS Package 220 SMS');
          expect(draft.counterpartyHint, isNull);
          expect(draft.transactionDateIso, '2026-12-28');
        }

        final greetedIncomplete = evaluateFrom127(
          'Dear Abebe Kebede\n\nYou have paid ETB 13.00 for an unformatted '
          'package message.',
        );
        expect(greetedIncomplete.draft?.status, SmsDraftStatus.unrecognized);
        expect(greetedIncomplete.draft?.isNonLedgerNotice, isTrue);

        final greetedZero = evaluateFrom127(
          'Dear Abebe Kebede\n\nYou have paid ETB 0.00 for package Zero Pack '
          'purchase made for 0900000011 on 28/12/2026 17:53:25.',
        );
        expect(greetedZero.draft?.status, SmsDraftStatus.unrecognized);
        expect(greetedZero.draft?.isNonLedgerNotice, isTrue);

        final greetedPromo = evaluateFrom127(
          'Dear Customer\n\nSpecial offer: Win a bonus package today.',
        );
        expect(greetedPromo.isIgnoredNonTransactional, isTrue);

        final greetedDeclined = evaluateFrom127(
          'Dear Abebe Kebede\n\nYou have paid ETB 13.00 for package Test '
          'purchase made for 0900000011 on 28/12/2026 17:53:25. '
          'Transaction declined due to insufficient balance.',
        );
        expect(greetedDeclined.isIgnoredNonTransactional, isTrue);
      },
    );

    test(
      'imports greeted sender 127 draft into Needs Review without posting',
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

        await controller.completeSetup(accounts);
        final beforeLiquid = controller.state.liquidCashCents;
        final beforeEntries = controller.state.journalEntries.length;
        final beforePostings = controller.state.postings.length;
        const body = 'Dear Abebe Kebede\n\n'
            'You have paid ETB 13.00 for package Weekly SMS Package 220 SMS '
            'purchase made for 251900000011 on 28/12/2026 17:53:25. '
            'Your transaction number is TB26362IMP1. '
            'Your current balance is ETB 233.64. '
            'To download your payment information please click this link: '
            'https://transactioninfo.ethiotelecom.et/receipt/TB26362IMP1\n\n'
            'Thank you for using telebirr\n'
            'Ethio telecom';

        final batch = await controller.importSmsMessages(
          rawMessages: const <String>[body],
          providerHint: SmsProvider.telebirr,
          receivedAtUtc: receivedAt,
        );

        expect(batch, isNotNull);
        expect(batch!.importedCount, 1);
        final stored = controller.state.smsDrafts.single;
        expect(stored.provider, SmsProvider.telebirr);
        expect(stored.status, SmsDraftStatus.needsReview);
        expect(stored.isNonLedgerNotice, isFalse);
        expect(stored.suggestedType, SmsSuggestedTransactionType.expense);
        expect(stored.principalCents, 1300);
        expect(stored.totalAmountCents, 1300);
        expect(stored.reportedBalanceCents, 23364);
        expect(stored.counterpartyName, 'Weekly SMS Package 220 SMS');
        expect(stored.counterpartyHint, isNull);
        expect(stored.transactionDateIso, '2026-12-28');
        expect(stored.rawSmsText, body);
        expect(controller.state.liquidCashCents, beforeLiquid);
        expect(controller.state.journalEntries.length, beforeEntries);
        expect(controller.state.postings.length, beforePostings);

        final reimport = await controller.importSmsMessages(
          rawMessages: const <String>[body],
          providerHint: SmsProvider.telebirr,
          receivedAtUtc: receivedAt,
        );
        expect(reimport!.importedCount, 0);
        expect(reimport.duplicateCount, 1);
      },
    );

    test(
      'keeps raw SMS exact and excludes metadata from learning on approval',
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

        await controller.completeSetup(accounts);
        // Short alphabetic ref ensures exclusion comes from description, not
        // only from the tokenizer's alphanumeric reference regex.
        const syntheticName = 'Abebe Kebede';
        const syntheticPhone = '251900000011';
        const syntheticRef = 'TBREF';
        const syntheticUrl =
            'https://transactioninfo.ethiotelecom.et/receipt/$syntheticRef';
        const body = '  \nDear $syntheticName\n\n'
            'You have paid ETB 13.00 for package Weekly SMS Package 220 SMS '
            'purchase made for $syntheticPhone on 28/12/2026 17:53:25. '
            'Your transaction number is $syntheticRef. '
            'Your current balance is ETB 233.64. '
            'To download your payment information please click this link: '
            '$syntheticUrl\n\n'
            'Thank you for using telebirr\n'
            'Ethio telecom\n  ';

        final batch = await controller.importSmsMessages(
          rawMessages: const <String>[body],
          providerHint: SmsProvider.telebirr,
          receivedAtUtc: receivedAt,
        );
        expect(batch?.importedCount, 1);

        final draft = controller.state.smsDrafts.single;
        expect(draft.rawSmsText, body);
        expect(draft.transactionReference, syntheticRef);
        expect(draft.receiptUrl, syntheticUrl);
        expect(draft.reportedBalanceCents, 23364);
        expect(draft.counterpartyHint, isNull);

        // Preserve non-Telebirr default description contract unchanged.
        final cbeDraft = draft.copyWith(
          provider: SmsProvider.cbe,
          transactionReference: 'FT26362SYN9',
        );
        expect(
          FinanceSmsParsers.buildDefaultDraftDescription(cbeDraft),
          'CBE to Weekly SMS Package 220 SMS (FT26362SYN9)',
        );

        final entry = await controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.expense,
          accountId: 'acc-tb',
          categoryId: 'cat-other-exp',
          occurrenceDate: CalendarDate(year: 2026, month: 12, day: 28),
          description: '',
        );
        expect(entry, isNotNull);
        expect(entry!.description, 'Telebirr to Weekly SMS Package 220 SMS');
        expect(entry.description, isNot(contains(syntheticRef)));
        expect(entry.description, isNot(contains(syntheticUrl)));
        expect(entry.description, isNot(contains(syntheticPhone)));
        expect(entry.description, isNot(contains(syntheticName)));
        expect(entry.description, isNot(contains('233.64')));

        final approvedDraft = controller.state.smsDrafts.single;
        expect(approvedDraft.rawSmsText, body);

        final extraction = FinanceCanonicalTrainingExtractor.extract(
          entries: controller.state.journalEntries,
          postings: controller.state.postings,
          accounts: controller.state.accounts,
          smsDrafts: controller.state.smsDrafts,
        );
        expect(extraction.trainingRecords.length, 1);
        final keys =
            extraction.trainingRecords.single.featureVector.weights.keys;
        expect(keys, contains('w:weekly'));
        expect(keys, contains('w:package'));
        expect(keys, isNot(contains('w:tbref')));
        expect(keys, isNot(contains('w:abebe')));
        expect(keys, isNot(contains('w:kebede')));
        expect(keys, isNot(contains('w:transactioninfo')));
        expect(keys, isNot(contains('w:233')));
        expect(keys, isNot(contains('w:251900000011')));
      },
    );
  });
}
