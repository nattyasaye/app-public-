import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';
import 'package:personal_management_app/ui/screens/finance/finance_composer_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance/sms_transaction_review_screen.dart';
import 'package:personal_management_app/ui/widgets/cards/daywell_list_row.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_transaction_history.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_transaction_detail_sheet.dart';
import 'package:personal_management_app/ui/widgets/finance/sms_inbox_row.dart';

import 'support/sqlite_test_helper.dart';

const String _kCbeId = 'acc-cbe';
const String _kTelebirrId = 'acc-telebirr';

const String _kExpenseSms =
    'Dear Customer, Your account 1****5678 has been debited with ETB 120.00 to Sample Cafe '
    'on 2026-11-22 10:15:00. Current Balance is ETB 19,880.00. Ref: FT26330LPEXP1';

const String _kNoticeSms =
    'Your card ending 1234 has an authorization hold notice for review. No settled amount.';

const String _kTransferOutSms =
    'Dear Customer, You have transferred ETB 500.00 from 1****5678 to Telebirr 0900000001 '
    'on 2026-11-22 11:00:00. Service charge ETB 2.00. Current Balance is ETB 19,295.70. '
    'Ref: FT26330LPXFER1';

const String _kTransferInSms =
    'Dear Sample User, You have received ETB 500.00 from Commercial Bank of Ethiopia account 1****5678 '
    'on 22/11/2026 11:01:00. Transaction number FT26330LPXFER1. '
    'Your current telebirr balance is ETB 2,500.00.';

Future<
    ({
      AppDatabase db,
      FinanceController controller,
      TransactionCategoryModel expenseCategory,
      TransactionCategoryModel incomeCategory,
      PartyModel sara,
    })> _createFixture(WidgetTester tester) async {
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(
    repository: DriftFinanceRepository(db),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    controller.dispose();
    await tester.runAsync(
      () => db.close().timeout(const Duration(seconds: 10)),
    );
  });

  late TransactionCategoryModel expenseCategory;
  late TransactionCategoryModel incomeCategory;
  late PartyModel sara;
  await tester.runAsync(() async {
    await db.ensureInitialized();
    await controller.completeSetup([
      AccountModel(
        id: _kCbeId,
        name: 'CBE Checking 5678',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2000000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: _kTelebirrId,
        name: 'Telebirr 0001',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 200000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    expenseCategory = controller.state.categories.firstWhere(
      (c) => c.type == 'expense',
    );
    incomeCategory = controller.state.categories.firstWhere(
      (c) => c.type == 'income',
    );
    sara = (await controller.createParty(name: 'Sara Tadesse'))!;
  });

  return (
    db: db,
    controller: controller,
    expenseCategory: expenseCategory,
    incomeCategory: incomeCategory,
    sara: sara,
  );
}

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.light,
    home: MediaQuery(
      data: const MediaQueryData(size: Size(412, 915)),
      child: Scaffold(body: child),
    ),
  );
}

UnifiedTransactionViewModel _present(
  FinanceController controller,
  String entryId,
) {
  final state = controller.state;
  return UnifiedTransactionPresenter.presentEntry(
    entryId: entryId,
    accounts: state.accounts,
    entries: state.journalEntries,
    postings: state.postings,
    categories: state.categories,
    parties: state.parties,
    debts: state.debts,
    allocations: state.settlementAllocations,
    commitments: state.commitments,
    commitmentSettlements: state.commitmentSettlements,
    smsDrafts: state.smsDrafts,
  )!;
}

Future<void> _waitForDbAction(
  WidgetTester tester,
  bool Function() predicate,
) async {
  for (var i = 0; i < 80; i++) {
    await tester.pump(const Duration(milliseconds: 25));
    if (predicate() &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      break;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Finance contextual action eligibility', () {
    testWidgets(
      'allows View, Edit, Duplicate, Void on standalone everyday expense',
      (tester) async {
        final f = await _createFixture(tester);
        late JournalEntryModel entry;
        await tester.runAsync(() async {
          entry = (await f.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: f.expenseCategory.id,
            amountCents: 25000,
            date: CalendarDate(year: 2026, month: 11, day: 22),
            description: 'Morning Coffee',
          ))!;
        });

        final vm = _present(f.controller, entry.id);
        final actions = FinanceTransactionDetailSheet.buildContextActions(
          vm: vm,
          entry: entry,
        );
        expect(
          actions.map((a) => a.value).toList(),
          [
            FinanceTransactionContextAction.viewDetails,
            FinanceTransactionContextAction.edit,
            FinanceTransactionContextAction.duplicate,
            FinanceTransactionContextAction.voidEntry,
          ],
        );
        expect(
          actions
              .firstWhere(
                (a) => a.value == FinanceTransactionContextAction.voidEntry,
              )
              .isDestructive,
          isTrue,
        );
      },
    );

    testWidgets(
      'disallows Edit, Duplicate, and Void on voided entries',
      (tester) async {
        final f = await _createFixture(tester);
        late JournalEntryModel entry;
        await tester.runAsync(() async {
          entry = (await f.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: f.expenseCategory.id,
            amountCents: 10000,
            date: CalendarDate(year: 2026, month: 11, day: 22),
            description: 'Cancelled Snack',
          ))!;
          await f.controller.voidJournalEntry(entry.id, 'Duplicate test');
        });

        final reloaded = f.controller.state.journalEntries
            .firstWhere((e) => e.id == entry.id);
        final vm = _present(f.controller, entry.id);
        final actions = FinanceTransactionDetailSheet.buildContextActions(
          vm: vm,
          entry: reloaded,
        );
        expect(
          actions.map((a) => a.value).toList(),
          [FinanceTransactionContextAction.viewDetails],
        );
      },
    );

    testWidgets(
      'disallows Duplicate on linked split, debt, and SMS-derived entries',
      (tester) async {
        final f = await _createFixture(tester);
        late JournalEntryModel splitEntry;
        late JournalEntryModel smsEntry;
        await tester.runAsync(() async {
          splitEntry = (await f.controller.recordSplitExpense(
            paidAccountId: _kCbeId,
            myCategoryId: f.expenseCategory.id,
            myShareCents: 15000,
            theirShareCents: 15000,
            partyId: f.sara.id,
            date: CalendarDate(year: 2026, month: 11, day: 22),
            description: 'Shared Dinner',
          ))!;
          final batch = await f.controller.importSmsMessages(
            rawMessages: const [_kExpenseSms],
          );
          final draft = batch!.importedDrafts.single;
          smsEntry = (await f.controller.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: _kCbeId,
            categoryId: f.expenseCategory.id,
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 22),
            description: 'Sample Cafe',
          ))!;
        });

        final splitVm = _present(f.controller, splitEntry.id);
        final smsVm = _present(f.controller, smsEntry.id);

        expect(
          FinanceTransactionDetailSheet.canDuplicate(splitVm, splitEntry),
          isFalse,
        );
        expect(
          FinanceTransactionDetailSheet.canDuplicate(smsVm, smsEntry),
          isFalse,
        );
      },
    );
  });

  group('Ledger row interactions', () {
    testWidgets(
      'normal tap opens details; long-press opens action sheet; scroll does not trigger menu',
      (tester) async {
        final f = await _createFixture(tester);
        await tester.runAsync(() async {
          await f.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: f.expenseCategory.id,
            amountCents: 45000,
            date: CalendarDate(year: 2026, month: 11, day: 22),
            description: 'Groceries Run',
          );
          await f.controller.recordTransfer(
            fromAssetAccountId: _kCbeId,
            toAssetAccountId: _kTelebirrId,
            amountCents: 30000,
            date: '2026-11-22',
            description: 'Wallet Top Up',
          );
        });

        await tester.pumpWidget(
          _wrap(FinanceTransactionsTab(controller: f.controller)),
        );
        await tester.pumpAndSettle();

        final rowFinder = find.text('Groceries Run');
        expect(rowFinder, findsOneWidget);

        // Drag/scroll over the row must NOT open the contextual action sheet.
        await tester.drag(rowFinder, const Offset(0, -140));
        await tester.pumpAndSettle();
        expect(find.text('Duplicate as draft'), findsNothing);

        // Normal tap still opens the transaction detail sheet.
        await tester.tap(rowFinder);
        await tester.pumpAndSettle();
        expect(find.text('Groceries Run'), findsWidgets);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // Long-press opens compact Finance contextual action sheet.
        await tester.longPress(rowFinder);
        await tester.pumpAndSettle();
        expect(find.text('View details'), findsOneWidget);
        expect(find.text('Edit Transaction'), findsOneWidget);
        expect(find.text('Duplicate as draft'), findsOneWidget);
        expect(find.text('Void Transaction'), findsOneWidget);
      },
    );

    testWidgets(
      'Duplicate opens unapproved composer draft without posting a journal entry',
      (tester) async {
        final f = await _createFixture(tester);
        await tester.runAsync(() async {
          await f.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: f.expenseCategory.id,
            amountCents: 22000,
            date: CalendarDate(year: 2026, month: 11, day: 22),
            description: 'Bookshop Purchase',
          );
        });
        final initialCount = f.controller.state.journalEntries.length;

        await tester.pumpWidget(
          _wrap(FinanceTransactionsTab(controller: f.controller)),
        );
        await tester.pumpAndSettle();

        await tester.longPress(find.text('Bookshop Purchase'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Duplicate as draft'));
        await tester.pumpAndSettle();

        // Composer sheet is open as a new draft, NOT silently posted.
        expect(find.byType(FinanceComposerSheet), findsOneWidget);
        expect(f.controller.state.journalEntries.length, initialCount);

        final composer = tester.widget<FinanceComposerSheet>(
          find.byType(FinanceComposerSheet),
        );
        expect(composer.editingEntry, isNull);
        expect(composer.initialDescription, 'Bookshop Purchase');
      },
    );

    testWidgets(
      'Void requires confirmation and preserves audit history after voiding',
      (tester) async {
        final f = await _createFixture(tester);
        late JournalEntryModel entry;
        await tester.runAsync(() async {
          entry = (await f.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: f.expenseCategory.id,
            amountCents: 18000,
            date: CalendarDate(year: 2026, month: 11, day: 22),
            description: 'Taxi Ride',
          ))!;
        });
        final initialCount = f.controller.state.journalEntries.length;
        final cbeAccount =
            f.controller.state.accounts.firstWhere((a) => a.id == _kCbeId);

        await tester.pumpWidget(
          _wrap(
            FinanceAccountTransactionHistory(
              controller: f.controller,
              account: cbeAccount,
              showVoided: false,
              onShowVoidedChanged: (_) {},
              displayLimit: 50,
              onLoadMore: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.longPress(find.text('Taxi Ride'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Void Transaction'));
        await tester.pumpAndSettle();

        // Must show confirmation sheet before mutating ledger.
        expect(find.text('Void Ledger Entry'), findsOneWidget);
        expect(
          f.controller.state.journalEntries
              .firstWhere((e) => e.id == entry.id)
              .isVoided,
          isFalse,
        );

        await tester.tap(find.text('Void'));
        await _waitForDbAction(
          tester,
          () => f.controller.state.journalEntries
              .firstWhere((e) => e.id == entry.id)
              .isVoided,
        );

        // Entry stays in ledger history as voided (never physically deleted).
        expect(f.controller.state.journalEntries.length, initialCount);
        expect(
          f.controller.state.journalEntries
              .firstWhere((e) => e.id == entry.id)
              .isVoided,
          isTrue,
        );
      },
    );

    testWidgets(
      'exposes More actions custom semantics alternative without extra row buttons',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final f = await _createFixture(tester);
          await tester.runAsync(() async {
            await f.controller.recordDirectIncome(
              accountId: _kCbeId,
              categoryId: f.incomeCategory.id,
              amountCents: 500000,
              date: CalendarDate(year: 2026, month: 11, day: 22),
              description: 'Freelance Milestone',
            );
          });

          await tester.pumpWidget(
            _wrap(FinanceTransactionsTab(controller: f.controller)),
          );
          await tester.pumpAndSettle();

          final rowFinder = find.ancestor(
            of: find.text('Freelance Milestone'),
            matching: find.byType(DaywellListRow),
          );
          expect(rowFinder, findsOneWidget);
          final rowSemantics = tester.getSemantics(rowFinder);
          const action = CustomSemanticsAction(label: 'More actions');
          final actionId = CustomSemanticsAction.getIdentifier(action);
          final customActions =
              rowSemantics.getSemanticsData().customSemanticsActionIds;
          expect(customActions, isNotNull);
          expect(customActions, contains(actionId));

          // Invoke the semantic action directly as an assistive-tech alternative.
          rowSemantics.owner!.performAction(
            rowSemantics.id,
            SemanticsAction.customAction,
            actionId,
          );
          await tester.pumpAndSettle();

          expect(find.text('View details'), findsOneWidget);
          expect(find.text('Duplicate as draft'), findsOneWidget);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'Overview recent transaction row supports tap details and long-press actions',
      (tester) async {
        final f = await _createFixture(tester);
        await tester.runAsync(() async {
          await f.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: f.expenseCategory.id,
            amountCents: 16500,
            date: CalendarDate(year: 2026, month: 11, day: 22),
            description: 'Corner Pharmacy',
          );
        });

        await tester.pumpWidget(
          _wrap(FinanceOverviewTab(controller: f.controller)),
        );
        await tester.pumpAndSettle();

        final rowFinder = find.text('Corner Pharmacy');
        await tester.scrollUntilVisible(
          rowFinder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        await tester.tap(rowFinder);
        await tester.pumpAndSettle();
        expect(find.text('Corner Pharmacy'), findsWidgets);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        await tester.longPress(rowFinder);
        await tester.pumpAndSettle();
        expect(find.text('View details'), findsOneWidget);
        expect(find.text('Edit Transaction'), findsOneWidget);
        expect(find.text('Duplicate as draft'), findsOneWidget);
        expect(find.text('Void Transaction'), findsOneWidget);
      },
    );
  });

  group('SMS Inbox contextual actions', () {
    testWidgets(
      'gates actions strictly for pending, notice, ignored, and approved drafts',
      (tester) async {
        final f = await _createFixture(tester);
        late String pendingId;
        late String noticeId;
        late String approvedId;
        await tester.runAsync(() async {
          final batch = await f.controller.importSmsMessages(
            rawMessages: const [_kExpenseSms, _kNoticeSms],
          );
          pendingId = batch!.importedDrafts
              .firstWhere((d) => d.status == SmsDraftStatus.needsReview)
              .id;
          noticeId = batch.importedDrafts
              .firstWhere((d) => d.status == SmsDraftStatus.unrecognized)
              .id;
          final approvedBatch = await f.controller.importSmsMessages(
            rawMessages: const [
              'Dear Customer, Your account 1****5678 has been debited with ETB 90.00 to Sample Bakery '
                  'on 2026-11-22 12:15:00. Current Balance is ETB 19,790.00. Ref: FT26330LPAPP1',
            ],
          );
          final approvedDraft = approvedBatch!.importedDrafts.single;
          approvedId = approvedDraft.id;
          await f.controller.approveSmsDraft(
            draftId: approvedDraft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: _kCbeId,
            categoryId: f.expenseCategory.id,
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 22),
            description: 'Sample Bakery',
          );
        });

        await tester.pumpWidget(
          _wrap(
            FinanceSmsDraftsSheet(
              controller: f.controller,
              presentationMode: FinanceSmsDraftsPresentationMode.embedded,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Pending row offers Review draft & Ignore alert, never Duplicate or Void.
        await tester.longPress(
          find.byKey(ValueKey<String>('sms_inbox_row_$pendingId')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Review draft'), findsOneWidget);
        expect(find.text('Ignore alert'), findsOneWidget);
        expect(find.text('Duplicate as draft'), findsNothing);
        expect(find.text('Void Transaction'), findsNothing);
        await tester.tap(find.text('Ignore alert'));
        await _waitForDbAction(
          tester,
          () =>
              f.controller.state.smsDrafts
                  .firstWhere((d) => d.id == pendingId)
                  .status ==
              SmsDraftStatus.dismissed,
        );

        // Notice row offers View notice & Ignore notice.
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_segment_notices')));
        await tester.pumpAndSettle();
        await tester.longPress(
          find.byKey(ValueKey<String>('sms_inbox_row_$noticeId')),
        );
        await tester.pumpAndSettle();
        expect(find.text('View notice'), findsOneWidget);
        expect(find.text('Ignore notice'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Approved row in History offers View transaction & View original SMS only.
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_segment_history')));
        await tester.pumpAndSettle();
        final approvedFinder =
            find.byKey(ValueKey<String>('sms_inbox_row_$approvedId'));
        await tester.ensureVisible(approvedFinder);
        await tester.pumpAndSettle();
        await tester.longPress(approvedFinder);
        await tester.pumpAndSettle();
        expect(find.text('View transaction'), findsOneWidget);
        expect(find.text('View original SMS'), findsOneWidget);
        expect(find.text('Ignore alert'), findsNothing);
        expect(find.text('Restore to Inbox'), findsNothing);
        expect(find.text('Duplicate as draft'), findsNothing);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Ignored row in History offers Restore to Inbox, never Ignore.
        final ignoredFinder =
            find.byKey(ValueKey<String>('sms_inbox_row_$pendingId'));
        await tester.ensureVisible(ignoredFinder);
        await tester.pumpAndSettle();
        await tester.longPress(ignoredFinder);
        await tester.pumpAndSettle();
        expect(find.text('View message'), findsOneWidget);
        expect(find.text('Restore to Inbox'), findsOneWidget);
        expect(find.text('Ignore alert'), findsNothing);
      },
    );

    testWidgets('SmsInboxRow exposes customSemanticsActions for assistive tech',
        (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        var opened = false;

        await tester.pumpWidget(
          _wrap(
            SmsInboxRow(
              title: 'CBE Alert',
              subtitle: 'Needs category',
              amountText: '-ETB 120.00',
              onTap: () {},
              onLongPress: () => opened = true,
              customSemanticsActions: {
                const CustomSemanticsAction(label: 'More actions'): () =>
                    opened = true,
              },
            ),
          ),
        );

        final node = tester.getSemantics(find.byType(SmsInboxRow));
        final actionId = CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: 'More actions'),
        );
        expect(
          node.getSemanticsData().customSemanticsActionIds,
          contains(actionId),
        );
        node.owner!.performAction(
          node.id,
          SemanticsAction.customAction,
          actionId,
        );
        expect(opened, isTrue);
      } finally {
        semanticsHandle.dispose();
      }
    });

    testWidgets(
      'matched transfer pair exposes More actions and ignores both alerts without posting',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final f = await _createFixture(tester);
          late String outDraftId;
          late String inDraftId;
          await tester.runAsync(() async {
            await f.controller.importSmsMessages(
              rawMessages: const [_kTransferOutSms, _kTransferInSms],
              receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5),
            );
            outDraftId = f.controller.state.smsDrafts
                .firstWhere((d) => d.direction == SmsDirection.outgoing)
                .id;
            inDraftId = f.controller.state.smsDrafts
                .firstWhere((d) => d.direction == SmsDirection.incoming)
                .id;
          });
          final entriesBefore = f.controller.state.journalEntries.length;

          await tester.pumpWidget(
            _wrap(
              FinanceSmsDraftsSheet(
                controller: f.controller,
                presentationMode: FinanceSmsDraftsPresentationMode.embedded,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final pairFinder =
              find.byKey(ValueKey<String>('sms_inbox_pair_$outDraftId'));
          expect(pairFinder, findsOneWidget);

          final actionId = CustomSemanticsAction.getIdentifier(
            const CustomSemanticsAction(label: 'More actions'),
          );
          final pairActions = tester
              .getSemantics(pairFinder)
              .getSemanticsData()
              .customSemanticsActionIds;
          expect(pairActions, contains(actionId));

          await tester.longPress(pairFinder);
          await tester.pumpAndSettle();
          expect(find.text('Review transfer'), findsOneWidget);
          expect(find.text('Ignore both alerts'), findsOneWidget);
          expect(find.text('Duplicate as draft'), findsNothing);
          expect(find.text('Void Transaction'), findsNothing);

          await tester.tap(find.text('Ignore both alerts'));
          await _waitForDbAction(
            tester,
            () =>
                f.controller.state.smsDrafts
                        .firstWhere((d) => d.id == outDraftId)
                        .status ==
                    SmsDraftStatus.dismissed &&
                f.controller.state.smsDrafts
                        .firstWhere((d) => d.id == inDraftId)
                        .status ==
                    SmsDraftStatus.dismissed,
          );

          expect(f.controller.state.journalEntries.length, entriesBefore);
          expect(
            f.controller.state.smsDrafts
                .firstWhere((d) => d.id == outDraftId)
                .status,
            SmsDraftStatus.dismissed,
          );
          expect(
            f.controller.state.smsDrafts
                .firstWhere((d) => d.id == inDraftId)
                .status,
            SmsDraftStatus.dismissed,
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'linked transfer counterpart only exposes View transaction and View original SMS',
      (tester) async {
        final f = await _createFixture(tester);
        late String outDraftId;
        late String inDraftId;
        await tester.runAsync(() async {
          await f.controller.importSmsMessages(
            rawMessages: const [_kTransferOutSms, _kTransferInSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5),
          );
          outDraftId = f.controller.state.smsDrafts
              .firstWhere((d) => d.direction == SmsDirection.outgoing)
              .id;
          inDraftId = f.controller.state.smsDrafts
              .firstWhere((d) => d.direction == SmsDirection.incoming)
              .id;
        });

        // Approve the matched pair once via canonical review screen.
        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: f.controller,
              draftId: outDraftId,
              counterpartDraftId: inDraftId,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_approve_btn')),
        );
        await _waitForDbAction(
          tester,
          () =>
              f.controller.state.smsDrafts
                  .firstWhere((d) => d.id == outDraftId)
                  .status ==
              SmsDraftStatus.approved,
        );

        await tester.pumpWidget(
          _wrap(
            FinanceSmsDraftsSheet(
              controller: f.controller,
              presentationMode: FinanceSmsDraftsPresentationMode.embedded,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_segment_history')),
        );
        await tester.pumpAndSettle();

        final linkedFinder =
            find.byKey(ValueKey<String>('sms_inbox_row_$inDraftId'));
        await tester.ensureVisible(linkedFinder);
        await tester.pumpAndSettle();

        await tester.longPress(linkedFinder);
        await tester.pumpAndSettle();
        expect(find.text('View transaction'), findsOneWidget);
        expect(find.text('View original SMS'), findsOneWidget);
        expect(find.text('Ignore alert'), findsNothing);
        expect(find.text('Restore to Inbox'), findsNothing);
        expect(find.text('Duplicate as draft'), findsNothing);
        expect(find.text('Void Transaction'), findsNothing);
      },
    );
  });
}
