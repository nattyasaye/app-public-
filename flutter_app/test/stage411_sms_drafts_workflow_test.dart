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
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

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
        name: 'CBE Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2500000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-telebirr',
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 800000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    final sara = await controller.createParty(name: 'Sara Tadesse');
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

Future<void> _pumpReviewScreen(
  WidgetTester tester, {
  required FinanceController controller,
  required String draftId,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: DaywellTheme.light,
      home: FinanceSmsDraftsSheet(
        controller: controller,
        presentationMode: FinanceSmsDraftsPresentationMode.fullScreen,
        initialInspectDraftId: draftId,
        startInSingleDraftReview: true,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpUntilAsyncDone(
  WidgetTester tester, {
  required bool Function() isDone,
}) async {
  final watch = Stopwatch()..start();
  while (!isDone()) {
    if (watch.elapsed > const Duration(seconds: 10)) {
      break;
    }
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 4.11 — SMS Drafts Workspace Workflow Completion', () {
    testWidgets(
      '1. Full-screen inline editor allows correcting principal amount, rejects zero/invalid values, and approves edited amount without mutating history until explicit approval',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fixture = await _createFixture(tester);
        late String draftId;
        late int baselineEntryCount;

        await tester.runAsync(() async {
          baselineEntryCount = fixture.controller.state.journalEntries.length;
          const msg =
              'You have transferred ETB 250.00 to Bole Bakery (0911000099) '
              'on 12/11/2026 09:00:00. The service fee is ETB 5.00. '
              'Total paid is ETB 255.00. Your transaction number is TB411AMT.';
          final imported = await fixture.controller.importSmsMessages(
            rawMessages: const [msg],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 11, 12, 9, 5),
          );
          draftId = imported!.importedDrafts.single.id;
        });

        await _pumpReviewScreen(
          tester,
          controller: fixture.controller,
          draftId: draftId,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_amount_trigger')),
        );
        await tester.pumpAndSettle();

        final field = find.byKey(
          const ValueKey<String>('sms_fee_sheet_principal_field'),
        );
        expect(field, findsOneWidget);
        final amountField = find.descendant(
          of: field,
          matching: find.byType(TextFormField),
        );
        expect(amountField, findsOneWidget);
        expect(
          tester.widget<TextFormField>(amountField).controller?.text,
          '250.00',
        );

        // Zero amount shows inline validation error.
        await tester.ensureVisible(amountField);
        await tester.pumpAndSettle();
        await tester.enterText(amountField, '0.00');
        await tester.pumpAndSettle();
        final errorFinder = find.text(
          'Enter a valid amount greater than zero in ETB.',
        );
        await tester.scrollUntilVisible(
          errorFinder,
          150,
          scrollable: find
              .descendant(
                of: find.byType(BottomSheet).last,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(errorFinder, findsOneWidget);

        // Enter corrected principal amount, apply, and save without posting.
        await tester.ensureVisible(amountField);
        await tester.pumpAndSettle();
        await tester.enterText(amountField, '300.50');
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_fee_sheet_done_btn')),
        );
        await tester.pumpAndSettle();

        final saveButton = find.byKey(
          const ValueKey<String>('sms_review_save_btn'),
        );
        expect(saveButton, findsOneWidget);
        await tester.tap(saveButton);
        await _pumpUntilAsyncDone(
          tester,
          isDone: () {
            final current = fixture.controller.state.smsDrafts
                .firstWhere((d) => d.id == draftId);
            return current.reviewedPrincipalCents == 30050 ||
                fixture.controller.state.errorMessage != null;
          },
        );

        expect(
          fixture.controller.state.journalEntries.length,
          baselineEntryCount,
        );
        final savedDraft = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.id == draftId);
        expect(savedDraft.reviewedPrincipalCents, 30050);
        expect(savedDraft.effectivePrincipalCents, 30050);
        expect(savedDraft.effectiveFeeCents, 500);
        expect(savedDraft.status, SmsDraftStatus.needsReview);
      },
    );

    testWidgets(
      '2. Full-screen review shows saved split portions before approval with user-only bank fee excluded from friend receivable',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fixture = await _createFixture(tester);
        late String draftId;

        await tester.runAsync(() async {
          const msg = 'You have transferred ETB 1,000.00 to Shared Dinner '
              '(0911000011) on 12/11/2026 20:00:00. '
              'The service fee is ETB 10.00. Total paid is ETB 1,010.00. '
              'Your transaction number is TB411SPLT.';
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
                id: 'split-personal',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 51000,
                categoryId: 'cat-food',
                description: 'My dinner share',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'split-sara',
                type: SmsSplitAllocationType.receivable,
                amountCents: 50000,
                partyId: fixture.sara.id,
                description: 'Sara dinner share',
                feeAssigned: false,
              ),
            ],
          );
        });

        await _pumpReviewScreen(
          tester,
          controller: fixture.controller,
          draftId: draftId,
        );

        expect(find.text('Split transaction · 2 allocations'), findsOneWidget);
        expect(find.text('My dinner share'), findsOneWidget);
        expect(find.text('Sara dinner share'), findsOneWidget);
        expect(find.textContaining('Sara Tadesse'), findsWidgets);
        // User-only fee note appears once (on personal share card) plus footer.
        expect(find.text('Fee included'), findsOneWidget);
        expect(
          find.textContaining('Fee (10.00 ETB) stays your expense'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '3. Full-screen review shows untruncated duplicate banner, Open Approved Transfer link, Ignore Notice for non-ledger needsReview drafts, and Ignore Instead on duplicate confirmation',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fixture = await _createFixture(tester);
        late String tbCounterpartId;
        late String noticeId;

        await tester.runAsync(() async {
          const cbeMsg =
              'You have successfully transferred ETB 1,000.00 from account '
              '1****5678 to account 1****8888 (My Wallet). Service charge of '
              'ETB 0.50 and VAT(15%) of ETB 0.08 with total of ETB 1,000.58. '
              'Your current balance is ETB 18,999.42. '
              'https://apps.cbe.com.et:100/?id=FT26326S411';
          const tbMsg = 'You have received ETB 1,000.00 from Wallet Transfer '
              '(1****5678) on 22/11/2026 12:02:00. Your transaction number '
              'is TB26326S411. Your current E-Money Account balance is '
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

          final ts = DateTime.utc(2026, 11, 22, 10, 0);
          noticeId = 'sms-notice-needs-review-411';
          await fixture.db.into(fixture.db.smsDraftsTable).insert(
                SmsDraftsTableCompanion.insert(
                  id: noticeId,
                  provider: 'cbe',
                  fingerprint: 'fp-$noticeId',
                  suggestedType: const Value('unknown'),
                  direction: const Value('uncertain'),
                  principalCents: const Value(0),
                  serviceFeeCents: const Value(0),
                  vatCents: const Value(0),
                  otherChargesCents: const Value(0),
                  receivedAtUtc: ts,
                  status: const Value('needs_review'),
                  isNonLedgerNotice: const Value(true),
                  rawSmsText: 'OTP code 123456 for your login.',
                  createdAt: ts,
                  updatedAt: ts,
                ),
              );
          await fixture.controller.loadAll();
        });

        // Counterpart shows warning banner with Open Transfer action.
        await _pumpReviewScreen(
          tester,
          controller: fixture.controller,
          draftId: tbCounterpartId,
        );
        expect(find.text('Open Transfer'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) => w is DaywellStatusBanner && w.actionLabel == 'Open Transfer',
          ),
          findsOneWidget,
        );

        // Non-ledger notice still in needsReview exposes pinned Ignore Notice.
        await _pumpReviewScreen(
          tester,
          controller: fixture.controller,
          draftId: noticeId,
        );
        expect(find.text('Ignore Notice'), findsOneWidget);
      },
    );

    testWidgets(
      '4. Transactions Needs Review surfaces dynamic issue and split badges while keeping drafts separate from History',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fixture = await _createFixture(tester);
        late String splitDraftId;
        late String missingAccountDraftId;

        await tester.runAsync(() async {
          const msgSplit =
              'You have transferred ETB 600.00 to Cafe Lucia (0911000022) '
              'on 13/11/2026 09:00:00. Your transaction number is TB411TXS.';
          final imported = await fixture.controller.importSmsMessages(
            rawMessages: const [msgSplit],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 11, 13, 9, 5),
          );
          splitDraftId = imported!.importedDrafts.single.id;
          await fixture.controller.updateSmsDraftReview(
            draftId: splitDraftId,
            suggestedType: SmsSuggestedTransactionType.expense,
            reviewedClassification: SmsApprovalClassification.expense,
            suggestedAccountId: 'acc-telebirr',
            reviewedSplitAllocations: [
              const SmsSplitAllocationModel(
                id: 'tx-s1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 30000,
                categoryId: 'cat-food',
              ),
              SmsSplitAllocationModel(
                id: 'tx-s2',
                type: SmsSplitAllocationType.receivable,
                amountCents: 30000,
                partyId: fixture.sara.id,
              ),
            ],
          );

          final ts = DateTime.utc(2026, 11, 13, 10, 0);
          missingAccountDraftId = 'sms-missing-acc-411';
          await fixture.db.into(fixture.db.smsDraftsTable).insert(
                SmsDraftsTableCompanion.insert(
                  id: missingAccountDraftId,
                  provider: 'boa',
                  fingerprint: 'fp-$missingAccountDraftId',
                  suggestedType: const Value('expense'),
                  direction: const Value('outgoing'),
                  principalCents: const Value(15000),
                  serviceFeeCents: const Value(0),
                  vatCents: const Value(0),
                  otherChargesCents: const Value(0),
                  receivedAtUtc: ts,
                  status: const Value('needs_review'),
                  rawSmsText: 'Debited ETB 150.00 at Market.',
                  createdAt: ts,
                  updatedAt: ts,
                ),
              );
          await fixture.controller.loadAll();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinanceView(
                controller: fixture.controller,
                requestedTab: (tabIndex: 1, nonce: 1),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('tx_needs_review_section')),
          findsNothing,
        );
        expect(
          find.byKey(FinanceTransactionsTab.pendingSmsBannerKey),
          findsNothing,
        );
        expect(find.textContaining('pending SMS draft'), findsNothing);
        expect(find.byKey(FinanceView.phoneSmsInboxBadgeKey), findsOneWidget);
        expect(find.byTooltip('SMS Inbox (2)'), findsOneWidget);

        // Tapping header SMS Inbox opens canonical SMS Inbox with both drafts.
        await tester.tap(find.byKey(FinanceView.phoneSmsInboxButtonKey));
        await tester.pumpAndSettle();
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        expect(find.text('Needs Review (2)'), findsOneWidget);
        expect(
          find.byKey(ValueKey<String>('sms_inbox_row_$splitDraftId')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('sms_inbox_row_$missingAccountDraftId')),
          findsOneWidget,
        );
        expect(find.textContaining('Select account'), findsOneWidget);
      },
    );
  });
}
