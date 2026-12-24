import 'dart:async' show unawaited;
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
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

void main() {
  setUpAll(configureSqliteForHostTests);

  group(
      'Stage 2D.4 — Flutter SMS Approved Records & Split-Transaction Navigation',
      () {
    testWidgets(
      '1, 2, 6 & 7. Approved single and multi-portion split SMS drafts resolve SmsDraftsTable.approvedEntryId + device_sms_draft_review_edits_json, open exact FinanceTransactionDetailSheet sequentially, and Close returns to SMS Approved',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late String singleDraftId;
        late String splitDraftId;
        late String singleEntryId;
        late String splitPortion1Id;
        late String splitPortion2Id;

        await tester.runAsync(() async {
          const singleSms =
              'You have transferred ETB 150.00 to Bole Bakery (0911000099) on 12/11/2026 09:00:00. '
              'Your transaction number is TB2D4SINGLE.';
          const splitSms =
              'You have transferred ETB 200.00 to Tomoca Coffee (0911000001) on 12/11/2026 14:00:00. '
              'The service fee is ETB 1.00. Total paid is ETB 201.00. Your transaction number is TB2D4SPLIT.';

          final imported = await fixture.controller.importSmsMessages(
            rawMessages: [singleSms, splitSms],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 11, 12, 14, 0),
          );
          final drafts = imported!.importedDrafts;
          final singleDraft = drafts.firstWhere(
            (d) => d.rawSmsText.contains('TB2D4SINGLE'),
          );
          final splitDraft = drafts.firstWhere(
            (d) => d.rawSmsText.contains('TB2D4SPLIT'),
          );
          singleDraftId = singleDraft.id;
          splitDraftId = splitDraft.id;

          final singleEntry = await fixture.controller.approveSmsDraft(
            draftId: singleDraft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: 'acc-telebirr',
            categoryId: 'cat-food',
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Bole Bakery breakfast',
          );
          singleEntryId = singleEntry!.id;

          await fixture.controller.approveSmsDraft(
            draftId: splitDraft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: 'acc-telebirr',
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Tomoca split',
            principalCentsOverride: 20000,
            feeCentsOverride: 100,
            splitAllocations: [
              const SmsSplitAllocationModel(
                id: 'sp-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 12100,
                categoryId: 'cat-food',
                description: 'My Tomoca coffee',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'sp-2',
                type: SmsSplitAllocationType.receivable,
                amountCents: 8000,
                partyId: fixture.sara.id,
                description: 'Sara Tomoca coffee',
              ),
            ],
          );

          // Verify existing SmsDraftsTable + device_sms_draft_review_edits_json mapping
          final splitRow = await (fixture.db.select(fixture.db.smsDraftsTable)
                ..where((t) => t.id.equals(splitDraft.id)))
              .getSingle();
          final reviewSetting = await (fixture.db.select(fixture.db.appSettings)
                ..where(
                  (t) => t.key.equals(
                    DriftFinanceRepository.deviceSmsDraftReviewEditsKey,
                  ),
                ))
              .getSingle();
          final decodedReview =
              jsonDecode(reviewSetting.value) as Map<String, dynamic>;
          final draftEdits =
              decodedReview[splitDraft.id] as Map<String, dynamic>;
          final storedIds = (jsonDecode(
            draftEdits['approvedEntryIdsJson'] as String,
          ) as List<dynamic>)
              .cast<String>();

          expect(splitRow.approvedEntryId, isNotNull);
          expect(storedIds.length, 2);
          expect(storedIds.first, splitRow.approvedEntryId);

          final loadedSplit = fixture.controller.state.smsDrafts
              .firstWhere((d) => d.id == splitDraft.id);
          expect(loadedSplit.allApprovedEntryIds, equals(storedIds));
          splitPortion1Id = storedIds[0];
          splitPortion2Id = storedIds[1];

          // Confirm existing split accounting & fee assignment invariant stayed untouched
          final p1FeePosting = fixture.controller.state.postings.where(
            (p) =>
                p.entryId == splitPortion1Id &&
                p.direction == PostingDirection.debit &&
                p.amountCents == 100,
          );
          expect(p1FeePosting.length, 1);
          final p2Debt = fixture.controller.state.debts.firstWhere(
            (d) => d.originEntryId == splitPortion2Id,
          );
          expect(p2Debt.principalCents, 8000);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: Scaffold(
              body: FinanceSmsDraftsSheet(
                controller: fixture.controller,
                presentationMode: FinanceSmsDraftsPresentationMode.embedded,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to History segment (Stage 2B/2C inbox UI)
        final historyTab = find.byKey(
          const ValueKey<String>('sms_segment_history'),
        );
        await tester.ensureVisible(historyTab);
        await tester.pumpAndSettle();
        expect(find.text('History (2)'), findsOneWidget);
        await tester.tap(historyTab);
        await tester.pumpAndSettle();

        Future<void> openHistoryDraft(String draftId) async {
          final row = find.byKey(ValueKey<String>('sms_inbox_row_$draftId'));
          if (row.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              row,
              150,
              scrollable: find.byType(Scrollable).first,
            );
          }
          await tester.ensureVisible(row);
          await tester.pumpAndSettle();
          await tester.tap(row);
          await tester.pumpAndSettle();
        }

        // 1. Open single approved SMS -> inspect linked entry detail + context
        await openHistoryDraft(singleDraftId);
        expect(find.text('Ledger transaction'), findsOneWidget);
        expect(find.text('Bole Bakery breakfast'), findsWidgets);
        expect(find.textContaining(singleEntryId), findsNothing);
        expect(
          find.textContaining('device_sms_draft_review_edits_json'),
          findsNothing,
        );

        final singleEntryRow = find.byKey(
          ValueKey<String>('sms_review_approved_entry_$singleEntryId'),
        );
        await tester.ensureVisible(singleEntryRow);
        await tester.tap(singleEntryRow);
        await tester.pumpAndSettle();
        expect(find.text('Transaction information'), findsOneWidget);
        expect(find.text('Original payment & split context'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet).last,
            matching: find.text('-150.00 ETB'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Transaction information'), findsNothing);
        expect(find.text('Ledger transaction'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_back_btn')),
        );
        await tester.pumpAndSettle();

        // 2 & 6. Open split approved SMS -> open portion 1 then portion 2
        await openHistoryDraft(splitDraftId);
        expect(find.text('Created transactions (2)'), findsOneWidget);
        expect(find.text('My Tomoca coffee'), findsWidgets);
        expect(find.text('Sara Tomoca coffee'), findsWidgets);
        expect(find.textContaining(splitPortion1Id), findsNothing);
        expect(find.textContaining(splitPortion2Id), findsNothing);

        final p1Row = find.byKey(
          ValueKey<String>('sms_review_approved_entry_$splitPortion1Id'),
        );
        await tester.ensureVisible(p1Row);
        await tester.tap(p1Row);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(BottomSheet).last,
            matching: find.text('-121.00 ETB'),
          ),
          findsOneWidget,
        );
        expect(find.text('Original payment & split context'), findsOneWidget);

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Transaction information'), findsNothing);

        final p2Row = find.byKey(
          ValueKey<String>('sms_review_approved_entry_$splitPortion2Id'),
        );
        await tester.ensureVisible(p2Row);
        await tester.tap(p2Row);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(BottomSheet).last,
            matching: find.text('-80.00 ETB'),
          ),
          findsOneWidget,
        );
        expect(find.text('Original payment & split context'), findsOneWidget);
        expect(find.text('Sara Tadesse'), findsWidgets);

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Transaction information'), findsNothing);
        expect(find.text('Created transactions (2)'), findsOneWidget);
      },
    );

    testWidgets(
      '3, 4, 5 & 8. Corrected entries resolve via lineage, missing/stale and empty references produce safe fallbacks, and modalSheet mode returns cleanly',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late String corrDraftId;
        late String missingDraftId;
        late String emptyDraftId;
        late String inboxDraftId;
        late String originalSingleId;
        late String replacementSingleId;

        await tester.runAsync(() async {
          const msgA =
              'You have transferred ETB 90.00 to Cafe One (0911000011) on 12/11/2026 09:00:00. '
              'Your transaction number is TB2D4CORR.';
          const msgMissing =
              'You have transferred ETB 70.00 to Missing Vendor (0911000012) on 12/11/2026 10:00:00. '
              'Your transaction number is TB2D4MISS.';
          const msgEmptyRef =
              'You have transferred ETB 60.00 to Empty Ref Shop (0911000013) on 12/11/2026 11:00:00. '
              'Your transaction number is TB2D4EMPTY.';
          const msgInbox =
              'You have transferred ETB 45.00 to Coffee Shop (0911000014) on 12/11/2026 12:00:00. '
              'Your transaction number is TB2D4INBOX.';

          final imported = await fixture.controller.importSmsMessages(
            rawMessages: [msgA, msgMissing, msgEmptyRef, msgInbox],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 11, 12, 12, 0),
          );
          final drafts = imported!.importedDrafts;
          final draftCorr = drafts.firstWhere(
            (d) => d.rawSmsText.contains('TB2D4CORR'),
          );
          final draftMissing = drafts.firstWhere(
            (d) => d.rawSmsText.contains('TB2D4MISS'),
          );
          final draftEmpty = drafts.firstWhere(
            (d) => d.rawSmsText.contains('TB2D4EMPTY'),
          );
          final draftInbox = drafts.firstWhere(
            (d) => d.rawSmsText.contains('TB2D4INBOX'),
          );
          corrDraftId = draftCorr.id;
          missingDraftId = draftMissing.id;
          emptyDraftId = draftEmpty.id;
          inboxDraftId = draftInbox.id;

          final orig = await fixture.controller.approveSmsDraft(
            draftId: draftCorr.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: 'acc-telebirr',
            categoryId: 'cat-food',
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Original cafe expense',
          );
          originalSingleId = orig!.id;

          final replacementBuilt = DoubleEntryEngine.buildDirectExpense(
            entryId: 'je-sms-corr-replacement',
            paidAccountId: 'acc-telebirr',
            categoryId: 'cat-transport',
            amountCents: 9500,
            date: '2026-11-12',
            description: 'Corrected taxi ride',
          );
          final replacement = await fixture.controller.correctJournalEntry(
            originalEntryId: originalSingleId,
            replacementEntry: replacementBuilt['entry'] as JournalEntryModel,
            replacementPostings:
                replacementBuilt['postings'] as List<PostingModel>,
            correctionReason: 'Updated merchant & category',
          );
          replacementSingleId = replacement!.id;

          final missEntry = await fixture.controller.approveSmsDraft(
            draftId: draftMissing.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: 'acc-telebirr',
            categoryId: 'cat-food',
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Deleted expense',
          );
          await (fixture.db.delete(fixture.db.postingsTable)
                ..where((t) => t.entryId.equals(missEntry!.id)))
              .go();
          await (fixture.db.delete(fixture.db.journalEntriesTable)
                ..where((t) => t.id.equals(missEntry!.id)))
              .go();

          await fixture.controller.approveSmsDraft(
            draftId: draftEmpty.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: 'acc-telebirr',
            categoryId: 'cat-food',
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Orphaned approved draft',
          );
          await (fixture.db.update(fixture.db.smsDraftsTable)
                ..where((t) => t.id.equals(draftEmpty.id)))
              .write(
                  const SmsDraftsTableCompanion(approvedEntryId: Value(null)));

          await fixture.controller.loadAll();
        });

        // Verify domain lineage resolver directly
        final resolvedList =
            UnifiedTransactionPresenter.resolveApprovedSmsDrafts(
          drafts: fixture.controller.state.smsDrafts,
          accounts: fixture.controller.state.accounts,
          entries: fixture.controller.state.journalEntries,
          postings: fixture.controller.state.postings,
          categories: fixture.controller.state.categories,
          parties: fixture.controller.state.parties,
          debts: fixture.controller.state.debts,
          allocations: fixture.controller.state.settlementAllocations,
          commitments: fixture.controller.state.commitments,
          commitmentSettlements: fixture.controller.state.commitmentSettlements,
        );
        final corrResolved = resolvedList.values.firstWhere(
          (r) =>
              r.portions.isNotEmpty &&
              r.portions.first.originalEntryId == originalSingleId,
        );
        expect(
            corrResolved.portions.first.resolvedEntryId, replacementSingleId);
        expect(corrResolved.portions.first.wasCorrected, isTrue);

        // Render via modalSheet mode to verify modal close/back returns to SMS Approved
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: ElevatedButton(
                    onPressed: () => unawaited(
                      FinanceSmsDraftsSheet.show(
                        context,
                        controller: fixture.controller,
                      ),
                    ),
                    child: const Text('Launch SMS Drafts'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 8. Verify Stage 2B/2C Inbox & History segments inside modalSheet
        await tester.tap(find.text('Launch SMS Drafts'));
        await tester.pumpAndSettle();
        expect(find.text('Needs Review (1)'), findsOneWidget);
        expect(find.text('History (3)'), findsOneWidget);

        // Switch to History (3) inside modalSheet
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_segment_history')),
        );
        await tester.pumpAndSettle();

        Future<void> openDraftRow(String draftId) async {
          final row = find.byKey(ValueKey<String>('sms_inbox_row_$draftId'));
          if (row.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              row,
              150,
              scrollable: find.byType(Scrollable).last,
            );
          }
          await tester.ensureVisible(row);
          await tester.pumpAndSettle();
          await tester.tap(row);
          await tester.pumpAndSettle();
        }

        // 3. Corrected entry resolves via lineage and opens detail with context
        await openDraftRow(corrDraftId);
        final corrRow = find.byKey(
          ValueKey<String>('sms_review_approved_entry_$replacementSingleId'),
        );
        expect(corrRow, findsOneWidget);
        expect(find.text('Corrected taxi ride'), findsOneWidget);
        await tester.tap(corrRow);
        await tester.pumpAndSettle();
        expect(find.text('Transaction information'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet).last,
            matching: find.text('-95.00 ETB'),
          ),
          findsOneWidget,
        );
        expect(find.text('Original payment & split context'), findsOneWidget);

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Transaction information'), findsNothing);
        expect(find.text('Corrected taxi ride'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_back_btn')),
        );
        await tester.pumpAndSettle();

        // 4. Stale/missing entry renders safe non-navigable fallback
        await openDraftRow(missingDraftId);
        expect(find.text('Transaction unavailable'), findsOneWidget);
        expect(
          find.text('This ledger entry is no longer available.'),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_back_btn')),
        );
        await tester.pumpAndSettle();

        // 5. Empty approved references omit ledger section safely
        await openDraftRow(emptyDraftId);
        expect(find.text('Ledger transaction'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('sms_review_original_sms_row')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_back_btn')),
        );
        await tester.pumpAndSettle();

        // Close FinanceSmsDraftsSheet itself -> back to caller
        await tester.tap(find.byTooltip('Close SMS Inbox'));
        await tester.pumpAndSettle();
        expect(find.byType(FinanceSmsDraftsSheet), findsNothing);

        // Verify Inbox approval flow still works normally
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

        await tester.tap(find.text('Launch SMS Drafts'));
        await tester.pumpAndSettle();
        await openDraftRow(inboxDraftId);
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_approve_btn')),
        );
        await pumpUntil(
          () {
            final approvedCount = fixture.controller.state.smsDrafts
                .where((d) => d.status == SmsDraftStatus.approved)
                .length;
            return approvedCount == 4;
          },
          reason: 'Approving inbox SMS draft did not persist.',
        );
        await tester.ensureVisible(find.text('History (4)'));
        await tester.pumpAndSettle();
        expect(find.text('History (4)'), findsOneWidget);
      },
    );
  });
}
