import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance/sms_transaction_review_screen.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';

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

FinanceSmsDraftModel _makeDraft({
  String id = 'sms-base',
  SmsProvider provider = SmsProvider.telebirr,
  SmsSuggestedTransactionType suggestedType =
      SmsSuggestedTransactionType.expense,
  SmsDirection direction = SmsDirection.outgoing,
  int principalCents = 25000,
  int serviceFeeCents = 500,
  int? totalAmountCents = 25500,
  String? counterpartyName = 'Bole Bakery',
  String? transactionDateIso = '2026-11-12',
  bool isDateEstimated = false,
  SmsDraftStatus status = SmsDraftStatus.needsReview,
  bool isNonLedgerNotice = false,
  String? suggestedAccountId = 'acc-telebirr',
  String? suggestedCategoryId = 'cat-food',
  String? reviewedDestinationAccountId,
  String? approvedEntryId,
  List<String>? approvedEntryIds,
  String? accountHint,
  String? rawSmsText,
}) {
  final now = DateTime.utc(2026, 11, 12, 9, 0);
  return FinanceSmsDraftModel(
    id: id,
    provider: provider,
    fingerprint: 'fp-$id',
    transactionReference: 'REF-$id',
    suggestedType: suggestedType,
    direction: direction,
    principalCents: principalCents,
    serviceFeeCents: serviceFeeCents,
    vatCents: 0,
    otherChargesCents: 0,
    totalAmountCents: totalAmountCents,
    hasAmountMismatch: false,
    currencyCode: 'ETB',
    counterpartyName: counterpartyName,
    transactionDateIso: transactionDateIso,
    receivedAtUtc: now,
    isDateEstimated: isDateEstimated,
    confidence: SmsParseConfidence.high,
    status: status,
    isNonLedgerNotice: isNonLedgerNotice,
    suggestedAccountId: suggestedAccountId,
    suggestedCategoryId: suggestedCategoryId,
    reviewedDestinationAccountId: reviewedDestinationAccountId,
    approvedEntryId: approvedEntryId,
    approvedEntryIds: approvedEntryIds,
    accountHint: accountHint,
    rawSmsText: rawSmsText ??
        'You have transferred ETB 250.00 to Bole Bakery (0911000099) on 12/11/2026 09:00:00. Ref REF-$id.',
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3B.2 — SMS Drafts as First-Class Transactions (Dart & Flutter)',
      () {
    test(
      '1. Presenter: pending, incoming, transfer, notice, dismissed, sparse, approved, corrected, and missing-entry drafts',
      () {
        final accounts = [
          AccountModel(
            id: 'acc-cbe',
            name: 'CBE Main',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            currencyCode: 'ETB',
            openingBalanceCents: 2500000,
          ),
          AccountModel(
            id: 'acc-telebirr',
            name: 'Telebirr Wallet',
            type: AccountType.asset,
            subType: AccountSubType.mobileMoney,
            currencyCode: 'ETB',
            openingBalanceCents: 800000,
          ),
        ];
        final categories = [
          TransactionCategoryModel(
            id: 'cat-food',
            name: 'Food & Dining',
            type: 'expense',
            isDefault: true,
          ),
          TransactionCategoryModel(
            id: 'cat-transport',
            name: 'Transport',
            type: 'expense',
            isDefault: true,
          ),
          TransactionCategoryModel(
            id: 'cat-salary',
            name: 'Salary',
            type: 'income',
            isDefault: true,
          ),
        ];

        final outgoing = _makeDraft(id: 'sms-out');
        final incoming = _makeDraft(
          id: 'sms-in',
          provider: SmsProvider.cbe,
          suggestedType: SmsSuggestedTransactionType.income,
          direction: SmsDirection.incoming,
          principalCents: 150000,
          serviceFeeCents: 0,
          totalAmountCents: 150000,
          counterpartyName: 'Acme Payroll',
          suggestedAccountId: 'acc-cbe',
          suggestedCategoryId: 'cat-salary',
        );
        final transfer = _makeDraft(
          id: 'sms-xfer',
          provider: SmsProvider.cbe,
          suggestedType: SmsSuggestedTransactionType.transfer,
          direction: SmsDirection.outgoing,
          principalCents: 100000,
          serviceFeeCents: 150,
          totalAmountCents: 100150,
          suggestedAccountId: 'acc-cbe',
          reviewedDestinationAccountId: 'acc-telebirr',
          suggestedCategoryId: null,
        );
        final notice = _makeDraft(
          id: 'sms-notice',
          provider: SmsProvider.boa,
          status: SmsDraftStatus.unrecognized,
          isNonLedgerNotice: true,
          suggestedType: SmsSuggestedTransactionType.unknown,
          direction: SmsDirection.uncertain,
          principalCents: 0,
          serviceFeeCents: 0,
          totalAmountCents: 0,
          counterpartyName: null,
          suggestedAccountId: null,
          suggestedCategoryId: null,
        );
        final sparse = _makeDraft(
          id: 'sms-sparse',
          provider: SmsProvider.boa,
          suggestedType: SmsSuggestedTransactionType.unknown,
          direction: SmsDirection.outgoing,
          principalCents: 4200,
          serviceFeeCents: 0,
          totalAmountCents: 4200,
          counterpartyName: null,
          transactionDateIso: null,
          isDateEstimated: true,
          suggestedAccountId: null,
          suggestedCategoryId: null,
          accountHint: '1****9999',
        );

        final vms = UnifiedTransactionPresenter.presentSmsDrafts(
          drafts: [outgoing, incoming, transfer, notice, sparse],
          accounts: accounts,
          categories: categories,
        );

        expect(vms[0].lifecycleStatus, UnifiedSmsDraftLifecycleStatus.pending);
        expect(vms[0].lifecycleLabel, 'Pending · Not in balances');
        expect(vms[0].isPostedToLedger, isFalse);
        expect(vms[0].direction, UnifiedFinancialDirection.outflow);
        expect(vms[0].categoryName, 'Food & Dining');
        expect(vms[0].accountsDisplayLabel, 'Telebirr Wallet');
        expect(
          UnifiedTransactionPresenter.formatDraftSignedAmount(vms[0]),
          '-250.00 ETB',
        );

        expect(vms[1].direction, UnifiedFinancialDirection.inflow);
        expect(vms[1].typeLabel, 'Income');
        expect(
          UnifiedTransactionPresenter.formatDraftSignedAmount(vms[1]),
          '+1,500.00 ETB',
        );

        expect(vms[2].direction, UnifiedFinancialDirection.internalTransfer);
        expect(vms[2].accountsDisplayLabel, 'CBE Main → Telebirr Wallet');
        expect(
          UnifiedTransactionPresenter.formatDraftSignedAmount(vms[2]),
          '1,000.00 ETB',
        );

        expect(vms[3].lifecycleStatus, UnifiedSmsDraftLifecycleStatus.notice);
        expect(vms[3].lifecycleLabel, 'Notice · Not in balances');
        expect(
          UnifiedTransactionPresenter.formatDraftSignedAmount(vms[3]),
          'Notice',
        );

        expect(vms[4].isDateEstimated, isTrue);
        expect(vms[4].accountsDisplayLabel, '1****9999');
        expect(vms[4].typeLabel, 'Needs Classification');
        expect(
          UnifiedTransactionPresenter.formatDraftSignedAmount(vms[4]),
          '-42.00 ETB',
        );

        // Approved + corrected lineage + missing entry fallback
        final origBuilt = DoubleEntryEngine.buildDirectExpense(
          entryId: 'je-orig-1',
          paidAccountId: 'acc-telebirr',
          categoryId: 'cat-food',
          amountCents: 9000,
          date: '2026-11-12',
          description: 'Original cafe',
        );
        final origEntry = (origBuilt['entry'] as JournalEntryModel).copyWith(
          isVoided: true,
          voidReason: 'Corrected',
        );
        final replBuilt = DoubleEntryEngine.buildDirectExpense(
          entryId: 'je-repl-1',
          paidAccountId: 'acc-telebirr',
          categoryId: 'cat-transport',
          amountCents: 9500,
          date: '2026-11-12',
          description: 'Corrected taxi ride',
        );
        final replEntry = (replBuilt['entry'] as JournalEntryModel).copyWith(
          correctedFromEntryId: 'je-orig-1',
        );

        final apprCorr = _makeDraft(
          id: 'sms-appr-corr',
          status: SmsDraftStatus.approved,
          approvedEntryId: 'je-orig-1',
          approvedEntryIds: const ['je-orig-1'],
        );
        final apprMissing = _makeDraft(
          id: 'sms-appr-miss',
          status: SmsDraftStatus.approved,
          approvedEntryId: 'je-missing',
          approvedEntryIds: const ['je-missing'],
        );

        final apprVms = UnifiedTransactionPresenter.presentSmsDrafts(
          drafts: [apprCorr, apprMissing],
          accounts: accounts,
          entries: [origEntry, replEntry],
          postings: [
            ...(origBuilt['postings'] as List<PostingModel>),
            ...(replBuilt['postings'] as List<PostingModel>),
          ],
          categories: categories,
        );

        expect(apprVms[0].isPostedToLedger, isTrue);
        expect(apprVms[0].hasCorrectedLinkedEntry, isTrue);
        expect(apprVms[0].resolvedEntryId, 'je-repl-1');
        expect(apprVms[0].title, 'Corrected taxi ride');
        expect(
          UnifiedTransactionPresenter.formatDraftSignedAmount(apprVms[0]),
          '-95.00 ETB',
        );

        expect(apprVms[1].lifecycleStatus,
            UnifiedSmsDraftLifecycleStatus.approved);
        expect(apprVms[1].isPostedToLedger, isFalse);
        expect(apprVms[1].hasMissingLinkedEntry, isTrue);
        expect(apprVms[1].resolvedEntryId, isNull);
      },
    );

    testWidgets(
      '2. FinanceSmsDraftsSheet renders transaction-style rows, opens SMS Draft Detail, supports initialInspectDraftId, handles missing/approved/dismissed states, and opens canonical transaction detail',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late String pendingId;
        late String approvedId;
        late String dismissedId;

        await tester.runAsync(() async {
          const msgPending =
              'You have transferred ETB 250.00 to Bole Bakery (0911000099) on 12/11/2026 09:00:00. '
              'The service fee is ETB 5.00. Total paid is ETB 255.00. Your transaction number is TB3B2PEND.';
          const msgApprove =
              'You have transferred ETB 120.00 to Kaldis Coffee (0911000088) on 12/11/2026 10:00:00. '
              'Your transaction number is TB3B2APPR.';
          const msgDismiss =
              'You have transferred ETB 75.00 to City Taxi (0911000077) on 12/11/2026 11:00:00. '
              'Your transaction number is TB3B2IGN.';

          final imported = await fixture.controller.importSmsMessages(
            rawMessages: [msgPending, msgApprove, msgDismiss],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 11, 12, 12, 0),
          );
          final drafts = imported!.importedDrafts;
          pendingId =
              drafts.firstWhere((d) => d.rawSmsText.contains('TB3B2PEND')).id;
          approvedId =
              drafts.firstWhere((d) => d.rawSmsText.contains('TB3B2APPR')).id;
          dismissedId =
              drafts.firstWhere((d) => d.rawSmsText.contains('TB3B2IGN')).id;

          await fixture.controller.approveSmsDraft(
            draftId: approvedId,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: 'acc-telebirr',
            categoryId: 'cat-food',
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Kaldis espresso',
          );
          await fixture.controller.dismissSmsDraft(dismissedId);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinanceSmsDraftsSheet(
                controller: fixture.controller,
                presentationMode: FinanceSmsDraftsPresentationMode.embedded,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        Finder detailSheetScrollable() => find
            .descendant(
              of: find.byType(BottomSheet).last,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .last;

        expect(
          find.text('Amounts affect balances only after approval.'),
          findsOneWidget,
        );
        expect(find.text('\u2212250.00 ETB'), findsOneWidget);

        // Tap pending row -> opens unified SmsTransactionReviewScreen
        final pendingRowTarget =
            find.byKey(ValueKey<String>('sms_inbox_row_$pendingId'));
        await tester.ensureVisible(pendingRowTarget);
        await tester.tap(pendingRowTarget);
        await tester.pumpAndSettle();
        expect(find.byType(SmsTransactionReviewScreen), findsOneWidget);
        expect(find.text('Review Transaction'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('sms_review_original_sms_btn')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Your transaction number is TB3B2PEND.'),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_original_sms_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Your transaction number is TB3B2PEND.'),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(SmsTransactionReviewScreen), findsOneWidget);

        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_back_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(SmsTransactionReviewScreen), findsNothing);

        // Switch to History and open Approved draft -> Ledger transaction -> Back
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_segment_history')));
        await tester.pumpAndSettle();
        final approvedRowTarget =
            find.byKey(ValueKey<String>('sms_inbox_row_$approvedId'));
        await tester.ensureVisible(approvedRowTarget);
        await tester.tap(approvedRowTarget);
        await tester.pumpAndSettle();
        expect(find.byType(SmsTransactionReviewScreen), findsOneWidget);
        expect(find.text('Approved SMS'), findsOneWidget);
        expect(find.text('Ledger transaction'), findsOneWidget);
        final ledgerRowTarget = find.textContaining('Kaldis espresso').first;
        await tester.ensureVisible(ledgerRowTarget);
        await tester.tap(ledgerRowTarget);
        await tester.pumpAndSettle();
        expect(find.textContaining('Kaldis espresso'), findsWidgets);
        expect(find.text('Original payment & split context'), findsOneWidget);
        await tester.ensureVisible(find.byTooltip('Close'));
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Approved SMS'), findsOneWidget);
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_back_btn')));
        await tester.pumpAndSettle();

        // Dismissed draft via initialInspectDraftId restores back to Inbox
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinanceSmsDraftsSheet(
                controller: fixture.controller,
                presentationMode: FinanceSmsDraftsPresentationMode.embedded,
                initialInspectDraftId: dismissedId,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('SMS Draft Detail'), findsOneWidget);
        expect(find.text('Ignored · Not in balances'), findsWidgets);
        final detailRestoreBtn = find.descendant(
          of: find.byType(BottomSheet).last,
          matching: find.text('Restore to Inbox'),
        );
        await tester.scrollUntilVisible(
          detailRestoreBtn,
          150,
          scrollable: detailSheetScrollable(),
        );
        await tester.ensureVisible(detailRestoreBtn);
        await tester.tap(detailRestoreBtn);
        final restoreWatch = Stopwatch()..start();
        while (!fixture.controller.state.smsDrafts.any(
          (d) => d.id == dismissedId && d.status == SmsDraftStatus.needsReview,
        )) {
          if (restoreWatch.elapsed > const Duration(seconds: 10)) {
            fail('Timed out waiting for SMS draft restore to complete.');
          }
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
        }
        await tester.pumpAndSettle();
        expect(find.text('Pending · Not in balances'), findsWidgets);
        await tester.scrollUntilVisible(
          find.text('Back to SMS Drafts'),
          150,
          scrollable: detailSheetScrollable(),
        );
        await tester.ensureVisible(find.text('Back to SMS Drafts'));
        await tester.tap(find.text('Back to SMS Drafts'));
        await tester.pumpAndSettle();

        // Missing draft ID via initialInspectDraftId produces safe fallback
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinanceSmsDraftsSheet(
                controller: fixture.controller,
                presentationMode: FinanceSmsDraftsPresentationMode.embedded,
                initialInspectDraftId: 'sms-nonexistent-id',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Draft unavailable'), findsOneWidget);
        expect(
          find.text('This SMS draft is no longer available.'),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Back to SMS Drafts'));
        await tester.tap(find.text('Back to SMS Drafts'));
        await tester.pumpAndSettle();

        // Suppress unused variable warning for pendingId check
        expect(pendingId, isNotEmpty);
      },
    );

    testWidgets(
      '3. FinanceTransactionsTab & FinanceView: Needs Review (N) opens dedicated full-screen SMS Draft Review and Back returns cleanly to All Transactions without inflating ledger counts',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);

        await tester.runAsync(() async {
          await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: 'cat-food',
            amountCents: 18000,
            date: CalendarDate(year: 2026, month: 11, day: 11),
            description: 'Posted Dinner',
          );

          await fixture.controller.importSmsMessages(
            rawMessages: const [
              'You have transferred ETB 310.00 to Fresh Market (0911000055) on 12/11/2026 09:00:00. '
                  'Your transaction number is TB3B2TXTAB.',
            ],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 11, 12, 9, 0),
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(
              controller: fixture.controller,
              requestedTab: (tabIndex: 1, nonce: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Start in All Transactions (2 opening balances + 1 Posted Dinner)
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);
        expect(find.text('All (3)'), findsOneWidget);
        expect(find.text('Needs Review (1)'), findsNothing);
        expect(find.text('Not in balances yet'), findsNothing);
        expect(find.text('\u2212310.00 ETB'), findsNothing);

        // Compact conditional pending SMS banner links to canonical SMS Inbox
        expect(
          find.byKey(FinanceTransactionsTab.pendingSmsBannerKey),
          findsOneWidget,
        );
        expect(find.text('1 pending SMS draft to review'), findsOneWidget);
        expect(find.text('Review'), findsOneWidget);

        final txListScrollable = find
            .descendant(
              of: find.byType(FinanceTransactionsTab),
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;
        final postedDinnerFinder = find.text('Posted Dinner');
        await tester.scrollUntilVisible(
          postedDinnerFinder,
          150,
          scrollable: txListScrollable,
        );
        expect(postedDinnerFinder, findsOneWidget);

        // Tapping banner opens canonical SMS Inbox landed on Needs Review
        final bannerFinder =
            find.byKey(FinanceTransactionsTab.pendingSmsBannerKey);
        await tester.scrollUntilVisible(
          bannerFinder,
          -150,
          scrollable: txListScrollable,
        );
        await tester.ensureVisible(bannerFinder);
        await tester.pumpAndSettle();
        await tester.tap(bannerFinder);
        await tester.pumpAndSettle();
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        expect(find.text('Needs Review (1)'), findsOneWidget);

        // Tapping pending row inside SMS Inbox opens dedicated review experience
        final pendingAmountFinder = find.text('\u2212310.00 ETB');
        await tester.ensureVisible(pendingAmountFinder);
        await tester.pumpAndSettle();
        await tester.tap(pendingAmountFinder);
        await tester.pumpAndSettle();
        expect(find.text('Review Transaction'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('sms_review_original_sms_btn')),
          findsOneWidget,
        );

        // Back from draft review returns to SMS Inbox; pop returns to All Transactions
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_back_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);
        expect(find.text('All (3)'), findsOneWidget);
        expect(find.byType(FinanceSmsDraftsSheet), findsNothing);
        await tester.scrollUntilVisible(
          postedDinnerFinder,
          150,
          scrollable: txListScrollable,
        );
        expect(postedDinnerFinder, findsOneWidget);
      },
    );
  });
}
