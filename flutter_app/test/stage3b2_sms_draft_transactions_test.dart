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

        expect(find.text('Pending · Not in balances'), findsOneWidget);
        expect(find.text('-250.00 ETB'), findsOneWidget);

        // Tap pending row Zone 1 -> opens SMS Draft Detail with collapsed Original SMS context
        final pendingRowTarget = find.textContaining('Bole Bakery').first;
        await tester.ensureVisible(pendingRowTarget);
        await tester.tap(pendingRowTarget);
        await tester.pumpAndSettle();
        expect(find.text('SMS Draft Detail'), findsOneWidget);
        expect(find.text('Transaction information'), findsOneWidget);
        expect(find.text('Original SMS context'), findsOneWidget);
        expect(
          find.textContaining('Your transaction number is TB3B2PEND.'),
          findsNothing,
        );

        await tester.scrollUntilVisible(
          find.text('Original SMS context'),
          150,
          scrollable: detailSheetScrollable(),
        );
        await tester.ensureVisible(find.text('Original SMS context'));
        await tester.tap(find.text('Original SMS context'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Your transaction number is TB3B2PEND.'),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('Back to SMS Drafts'),
          150,
          scrollable: detailSheetScrollable(),
        );
        await tester.ensureVisible(find.text('Back to SMS Drafts'));
        await tester.tap(find.text('Back to SMS Drafts'));
        await tester.pumpAndSettle();
        expect(find.text('SMS Draft Detail'), findsNothing);

        // Switch to Approved and open Draft Detail -> Open Transaction -> Back
        await tester.ensureVisible(find.text('Approved (1)'));
        await tester.tap(find.text('Approved (1)'));
        await tester.pumpAndSettle();
        final approvedRowTarget =
            find.text('Telebirr to Kaldis Coffee (TB3B2APPR)').first;
        await tester.ensureVisible(approvedRowTarget);
        await tester.tap(approvedRowTarget);
        await tester.pumpAndSettle();
        expect(find.text('SMS Draft Detail'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Open Transaction'),
          150,
          scrollable: detailSheetScrollable(),
        );
        await tester.ensureVisible(find.text('Open Transaction'));
        await tester.tap(find.text('Open Transaction'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Kaldis espresso'), findsWidgets);
        expect(find.text('Original payment & split context'), findsOneWidget);
        await tester.ensureVisible(find.byTooltip('Close'));
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('SMS Draft Detail'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Back to SMS Drafts'),
          150,
          scrollable: detailSheetScrollable(),
        );
        await tester.ensureVisible(find.text('Back to SMS Drafts'));
        await tester.tap(find.text('Back to SMS Drafts'));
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
          (d) =>
              d.id == dismissedId && d.status == SmsDraftStatus.needsReview,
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
      '3. FinanceTransactionsTab & FinanceView: Pending SMS Review (N) opens Draft Detail in SMS Drafts and Android Back returns cleanly to All Transactions without inflating ledger counts',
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

        Finder detailSheetScrollable() => find
            .descendant(
              of: find.byType(BottomSheet).last,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .last;

        // Start in All Transactions (2 opening balances + 1 Posted Dinner)
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);
        expect(find.text('3 ETB entries'), findsOneWidget);
        expect(find.text('Posted Dinner'), findsOneWidget);
        expect(find.text('Pending SMS Review (1)'), findsOneWidget);

        // Collapsed by default; expanding shows the pending SMS transaction row
        expect(find.text('-310.00 ETB'), findsNothing);
        await tester.ensureVisible(find.text('Pending SMS Review (1)'));
        await tester.tap(find.text('Pending SMS Review (1)'));
        await tester.pumpAndSettle();
        expect(find.text('-310.00 ETB'), findsOneWidget);
        expect(find.text('Pending · Not in balances'), findsOneWidget);

        // Tapping pending row navigates to SMS Drafts and opens SMS Draft Detail
        await tester.ensureVisible(find.text('-310.00 ETB'));
        await tester.tap(find.text('-310.00 ETB'));
        await tester.pumpAndSettle();
        expect(find.text('SMS Draft Detail'), findsOneWidget);
        expect(find.text('Transaction information'), findsOneWidget);

        // Close Draft Detail -> lands in embedded SMS Drafts view
        await tester.scrollUntilVisible(
          find.text('Back to SMS Drafts'),
          150,
          scrollable: detailSheetScrollable(),
        );
        await tester.ensureVisible(find.text('Back to SMS Drafts'));
        await tester.tap(find.text('Back to SMS Drafts'));
        await tester.pumpAndSettle();
        expect(find.text('SMS Draft Detail'), findsNothing);
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);

        // System Back inside FinanceView pops back to All Transactions
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);
        expect(find.text('3 ETB entries'), findsOneWidget);
        expect(find.text('Posted Dinner'), findsOneWidget);
        expect(
          find.byType(FinanceSmsDraftsSheet),
          findsNothing,
        );
      },
    );
  });
}
