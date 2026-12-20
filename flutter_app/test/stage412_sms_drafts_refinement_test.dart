import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';

import 'support/sqlite_test_helper.dart';

Future<
    ({
      AppDatabase db,
      DriftFinanceRepository repo,
      FinanceController controller,
      PartyModel sara,
    })> _createFixture(WidgetTester tester) async {
  final result = await tester.runAsync(() async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized();
    final repo = DriftFinanceRepository(db);
    final controller = FinanceController(repository: repo);
    await controller.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'Commercial Bank Checking Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2500000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-telebirr',
        name: 'Personal Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 800000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    final sara = await controller.createParty(
      name: 'Sara Tadesse Bekele',
    );
    return (
      db: db,
      repo: repo,
      controller: controller,
      sara: sara!,
    );
  });

  final fixture = result!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    fixture.controller.dispose();
    await tester.runAsync(
      () => fixture.db.close().timeout(const Duration(seconds: 10)),
    );
  });
  return fixture;
}

Future<void> _pumpNarrowReview(
  WidgetTester tester, {
  required FinanceController controller,
  required String draftId,
  double textScale = 2.0,
}) async {
  tester.view.physicalSize = const Size(320, 840);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: DaywellTheme.light,
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(320, 840),
          textScaler: TextScaler.linear(textScale),
        ),
        child: FinanceSmsDraftsSheet(
          controller: controller,
          presentationMode: FinanceSmsDraftsPresentationMode.fullScreen,
          initialInspectDraftId: draftId,
          startInSingleDraftReview: true,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 4.12 — SMS Drafts Workspace Refinement', () {
    testWidgets(
      '1. Full-screen review simplifies hierarchy, shows approval effect summary, and avoids overflow at 320dp + 2.0x text scale',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late String draftId;

        await tester.runAsync(() async {
          const msg = 'You have transferred ETB 250.00 to Bole Artisan Bakery '
              '(0911000099) on 12/11/2026 09:00:00. The service fee is '
              'ETB 5.00. Total paid is ETB 255.00. Your transaction number '
              'is TB412HIER.';
          final imported = await fixture.controller.importSmsMessages(
            rawMessages: const [msg],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 11, 12, 9, 5),
          );
          draftId = imported!.importedDrafts.single.id;
        });

        await _pumpNarrowReview(
          tester,
          controller: fixture.controller,
          draftId: draftId,
        );

        expect(tester.takeException(), isNull);
        // Single calm lifecycle badge, no duplicate top status banner.
        expect(find.text('Pending · Not in balances'), findsOneWidget);
        expect(
          find.text('Suggested from SMS · Not in balances until approved.'),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text('On approval'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('On approval'), findsOneWidget);
        expect(
          find.textContaining('Records expense from'),
          findsOneWidget,
        );

        // Open inline editor at 320dp + 2.0x and confirm fee helper message.
        final reviewScrollable = find.byType(Scrollable).first;
        final editBtn = find.text('Edit');
        await tester.scrollUntilVisible(
          editBtn,
          200,
          scrollable: reviewScrollable,
        );
        await tester.ensureVisible(editBtn);
        await tester.pumpAndSettle();
        await tester.tap(editBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final recordedTotal = find.textContaining('Recorded total');
        await tester.scrollUntilVisible(
          recordedTotal,
          200,
          scrollable: reviewScrollable,
        );
        await tester.pumpAndSettle();
        expect(recordedTotal, findsOneWidget);

        final amountField = find.widgetWithText(TextFormField, '250.00');
        await tester.scrollUntilVisible(
          amountField,
          200,
          scrollable: reviewScrollable,
        );
        await tester.ensureVisible(amountField);
        await tester.pumpAndSettle();
        await tester.enterText(amountField, '275.00');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final feeHelper = find.textContaining('Your fee stays at 5.00 ETB');
        await tester.scrollUntilVisible(
          feeHelper,
          200,
          scrollable: reviewScrollable,
        );
        await tester.pumpAndSettle();
        expect(feeHelper, findsOneWidget);
      },
    );

    testWidgets(
      '2. Split preview displays obligation note, user-only fee, and SMS total reconciliation cleanly at 320dp + 2.0x text scale',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late String draftId;

        await tester.runAsync(() async {
          const msg = 'You have transferred ETB 1,000.00 to Shared Dinner '
              '(0911000011) on 12/11/2026 20:00:00. '
              'The service fee is ETB 10.00. Total paid is ETB 1,010.00. '
              'Your transaction number is TB412SPLT.';
          final imported = await fixture.controller.importSmsMessages(
            rawMessages: const [msg],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 11, 12, 20, 5),
          );
          draftId = imported!.importedDrafts.single.id;
          await fixture.controller.updateSmsDraftReview(
            draftId: draftId,
            suggestedType: SmsSuggestedTransactionType.expense,
            reviewedClassification: SmsApprovalClassification.expense,
            suggestedAccountId: 'acc-telebirr',
            reviewedFeeCents: 1000,
            reviewedSplitAllocations: [
              const SmsSplitAllocationModel(
                id: 'split-412-personal',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 51000,
                categoryId: 'cat-food',
                description: 'My personal dinner share',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'split-412-sara',
                type: SmsSplitAllocationType.receivable,
                amountCents: 50000,
                partyId: fixture.sara.id,
                description: 'Sara Tadesse dinner share',
                feeAssigned: true,
              ),
            ],
          );
        });

        await _pumpNarrowReview(
          tester,
          controller: fixture.controller,
          draftId: draftId,
        );

        expect(tester.takeException(), isNull);
        expect(find.text('Split (2)'), findsOneWidget);
        final splitScrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('Split Portions (2)'),
          200,
          scrollable: splitScrollable,
        );
        expect(find.text('Split Portions (2)'), findsOneWidget);
        final createsReceivable = find.textContaining('Creates receivable');
        await tester.scrollUntilVisible(
          createsReceivable,
          200,
          scrollable: splitScrollable,
        );
        expect(createsReceivable, findsOneWidget);
        final bankFeeNote = find.text('Includes your bank fee (10.00 ETB)');
        await tester.scrollUntilVisible(
          bankFeeNote,
          200,
          scrollable: splitScrollable,
        );
        expect(bankFeeNote, findsOneWidget);
        final splitTotal = find.textContaining('Split total · 1,010.00 ETB');
        await tester.scrollUntilVisible(
          splitTotal,
          200,
          scrollable: splitScrollable,
        );
        expect(splitTotal, findsOneWidget);
        final matchesSms =
            find.textContaining('Matches SMS total (1,010.00 ETB)');
        await tester.scrollUntilVisible(
          matchesSms,
          200,
          scrollable: splitScrollable,
        );
        expect(matchesSms, findsOneWidget);
      },
    );

    testWidgets(
      '3. Matched approved transfer hides disabled Approve CTA while preserving Open Approved Transfer & Ignore, and Needs Review distinguishes notices and fees',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late String tbCounterpartId;

        await tester.runAsync(() async {
          const cbeMsg =
              'You have successfully transferred ETB 1,000.00 from account '
              '1****5678 to account 1****8888 (My Wallet). Service charge of '
              'ETB 0.50 and VAT(15%) of ETB 0.08 with total of ETB 1,000.58. '
              'Your current balance is ETB 18,999.42. '
              'https://apps.cbe.com.et:100/?id=FT26326S412';
          const tbMsg = 'You have received ETB 1,000.00 from Wallet Transfer '
              '(1****5678) on 22/11/2026 12:02:00. Your transaction number '
              'is TB26326S412. Your current E-Money Account balance is '
              'ETB 6,000.00.';
          final imp = await fixture.repo.importSmsDrafts(
            rawMessages: const [cbeMsg, tbMsg],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 9, 5),
          );
          final cbeDraft = imp.importedDrafts
              .firstWhere((d) => d.provider == SmsProvider.cbe);
          tbCounterpartId = imp.importedDrafts
              .firstWhere((d) => d.provider == SmsProvider.telebirr)
              .id;
          await fixture.controller.approveSmsDraft(
            draftId: cbeDraft.id,
            finalType: SmsSuggestedTransactionType.transfer,
            finalClassification: SmsApprovalClassification.transfer,
            accountId: 'acc-cbe',
            destinationAccountId: 'acc-telebirr',
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 22),
            description: 'Fund Telebirr wallet',
          );

          const feeMsg =
              'You have transferred ETB 200.00 to Cafe Lucia (0911000044) '
              'on 22/11/2026 14:00:00. The service fee is ETB 3.00. '
              'Total paid is ETB 203.00. Your transaction number is TB412FEE.';
          await fixture.controller.importSmsMessages(
            rawMessages: const [feeMsg],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 11, 22, 14, 5),
          );

          final ts = DateTime.utc(2026, 11, 22, 15, 0);
          await fixture.db.into(fixture.db.smsDraftsTable).insert(
                SmsDraftsTableCompanion.insert(
                  id: 'sms-notice-412',
                  provider: 'cbe',
                  fingerprint: 'fp-sms-notice-412',
                  suggestedType: const Value('unknown'),
                  direction: const Value('uncertain'),
                  principalCents: const Value(0),
                  serviceFeeCents: const Value(0),
                  vatCents: const Value(0),
                  otherChargesCents: const Value(0),
                  receivedAtUtc: ts,
                  status: const Value('needs_review'),
                  isNonLedgerNotice: const Value(true),
                  rawSmsText: 'Security OTP 654321.',
                  createdAt: ts,
                  updatedAt: ts,
                ),
              );
          await fixture.controller.loadAll();
        });

        await _pumpNarrowReview(
          tester,
          controller: fixture.controller,
          draftId: tbCounterpartId,
          textScale: 1.0,
        );
        expect(find.text('Open Approved Transfer'), findsOneWidget);
        expect(find.text('Approve & Record Transaction'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Ignore'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Ignore'), findsOneWidget);
        expect(find.text('Approve & Record Transaction'), findsNothing);

        // Verify Transactions -> Needs Review badge and fee context.
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinanceTransactionsTab(
                controller: fixture.controller,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final txScrollable = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        );
        await tester.scrollUntilVisible(
          find.text('Notice'),
          200,
          scrollable: txScrollable,
        );
        expect(find.text('Notice'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.textContaining('+3.00 ETB fee'),
          200,
          scrollable: txScrollable,
        );
        expect(find.textContaining('+3.00 ETB fee'), findsOneWidget);
      },
    );
  });
}
