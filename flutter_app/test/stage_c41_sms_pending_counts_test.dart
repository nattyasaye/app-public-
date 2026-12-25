import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/finance_contracts.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_phone_navigation.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

const String _kCbeId = 'acc-cbe';
const String _kTelebirrId = 'acc-telebirr';
const String _kFoodCatId = 'cat-food';

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Widget _wrapHost(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.light,
    home: Scaffold(
      body: FinanceThemeScope(child: child),
    ),
  );
}

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester,
) async {
  configureSqliteForHostTests();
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

  await tester.runAsync(() async {
    await db.ensureInitialized();
    await controller.completeSetup([
      AccountModel(
        id: _kCbeId,
        name: 'CBE Checking',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2500000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: _kTelebirrId,
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 800000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    await controller.recordDirectExpense(
      accountId: _kCbeId,
      categoryId: _kFoodCatId,
      amountCents: 20000,
      date: CalendarDate.today(),
      description: 'Groceries',
    );
  });

  return (db: db, controller: controller);
}

Future<void> _insertDraft(
  AppDatabase db, {
  required String id,
  required DateTime timestamp,
  String provider = 'cbe',
  String suggestedType = 'expense',
  String direction = 'outgoing',
  int principalCents = 15000,
  String status = 'needs_review',
  bool isNonLedgerNotice = false,
  String? suggestedAccountId,
  String? transactionReference,
  String? approvedEntryId,
  String rawSmsText = 'Sample SMS.',
}) {
  return db.into(db.smsDraftsTable).insert(
        SmsDraftsTableCompanion.insert(
          id: id,
          provider: provider,
          fingerprint: 'fp-$id',
          transactionReference: Value(transactionReference),
          suggestedType: Value(suggestedType),
          direction: Value(direction),
          principalCents: Value(principalCents),
          serviceFeeCents: const Value(0),
          vatCents: const Value(0),
          otherChargesCents: const Value(0),
          transactionTimestampUtc: Value(timestamp),
          receivedAtUtc: timestamp,
          status: Value(status),
          isNonLedgerNotice: Value(isNonLedgerNotice),
          suggestedAccountId: Value(suggestedAccountId),
          approvedEntryId: Value(approvedEntryId),
          rawSmsText: rawSmsText,
          createdAt: timestamp,
          updatedAt: timestamp,
        ),
      );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage C4.1 — Aligned Pending SMS Counts Across Finance', () {
    testWidgets(
      '1. Ordinary drafts match 1:1 across state, banner, SMS Inbox icon, Phone More, and canonical Inbox',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fixture = await _createFixture(tester);
        final ts = DateTime.utc(2026, 11, 20, 9, 0);
        await tester.runAsync(() async {
          await _insertDraft(
            fixture.db,
            id: 'c41-ord-1',
            timestamp: ts,
            suggestedAccountId: _kCbeId,
            rawSmsText: 'Debited ETB 150.00 at Shop One.',
          );
          await _insertDraft(
            fixture.db,
            id: 'c41-ord-2',
            timestamp: ts.add(const Duration(minutes: 4)),
            provider: 'telebirr',
            suggestedAccountId: _kTelebirrId,
            rawSmsText: 'Paid ETB 95.00 to Cafe Two.',
          );
          await fixture.controller.loadAll();
        });

        expect(fixture.controller.state.pendingSmsDraftCount, 2);

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);
        expect(find.text('2 pending SMS drafts to review'), findsOneWidget);
        expect(find.byTooltip('SMS Inbox (2)'), findsOneWidget);

        await tester
            .tap(find.byKey(FinanceTransactionsTab.pendingSmsBannerKey));
        await _settle(tester);
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        expect(find.text('Needs Review (2)'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await _settle(tester);

        await tester.pumpWidget(
          _wrapHost(
            FinancePhoneMoreScreen(
              financeState: fixture.controller.state,
              showLegacyArchive: false,
              onSelectDestination: (_) {},
              onReopenSetup: () {},
            ),
          ),
        );
        await _settle(tester);
        expect(find.text('2 awaiting review'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Matched pending transfer pair counts as 1 item everywhere while preserving both original SMS records',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fixture = await _createFixture(tester);
        final ts = DateTime.utc(2026, 11, 20, 11, 0);
        await tester.runAsync(() async {
          await _insertDraft(
            fixture.db,
            id: 'c41-pair-out',
            timestamp: ts,
            provider: 'cbe',
            suggestedType: 'transfer',
            direction: 'outgoing',
            principalCents: 25000,
            suggestedAccountId: _kCbeId,
            transactionReference: 'REF-C41-PAIR',
            rawSmsText: 'Transferred ETB 250.00 to Telebirr.',
          );
          await _insertDraft(
            fixture.db,
            id: 'c41-pair-in',
            timestamp: ts.add(const Duration(minutes: 3)),
            provider: 'telebirr',
            suggestedType: 'transfer',
            direction: 'incoming',
            principalCents: 25000,
            suggestedAccountId: _kTelebirrId,
            transactionReference: 'REF-C41-PAIR',
            rawSmsText: 'Received ETB 250.00 from CBE.',
          );
          await fixture.controller.loadAll();
        });

        final state = fixture.controller.state;
        expect(state.smsDrafts.length, 2);
        expect(state.pendingSmsDrafts.length, 2);
        expect(state.pendingSmsReviewPartition.matchedPairs.pairs.length, 1);
        expect(state.pendingSmsDraftCount, 1);

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);
        expect(find.text('1 pending SMS draft to review'), findsOneWidget);
        expect(find.byTooltip('SMS Inbox (1)'), findsOneWidget);

        await tester.tap(find.byKey(FinanceTransactionsTab.smsInboxButtonKey));
        await _settle(tester);
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        expect(find.text('Needs Review (1)'), findsOneWidget);
      },
    );

    testWidgets(
      '3. Mixed set excludes approved counterparts, notices, unrecognized, and ignored drafts while counting pending pair as 1',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fixture = await _createFixture(tester);
        final ts = DateTime.utc(2026, 11, 20, 13, 0);
        final todayIso = CalendarDate.today().toIsoString();

        await tester.runAsync(() async {
          await fixture.controller.recordTransfer(
            fromAssetAccountId: _kCbeId,
            toAssetAccountId: _kTelebirrId,
            amountCents: 50000,
            date: todayIso,
            description: 'Own Transfer',
          );
          final transferEntryId = fixture.controller.state.journalEntries
              .firstWhere((e) => e.entryType == EntryType.transfer)
              .id;

          // 1 ordinary pending draft.
          await _insertDraft(
            fixture.db,
            id: 'c41-mix-ord',
            timestamp: ts,
            suggestedAccountId: _kCbeId,
            principalCents: 11000,
            rawSmsText: 'Debited ETB 110.00 at Market.',
          );

          // 1 matched pending transfer pair (2 SMS rows -> 1 review item).
          await _insertDraft(
            fixture.db,
            id: 'c41-mix-pair-out',
            timestamp: ts.add(const Duration(minutes: 10)),
            provider: 'cbe',
            suggestedType: 'transfer',
            direction: 'outgoing',
            principalCents: 30000,
            suggestedAccountId: _kCbeId,
            transactionReference: 'REF-C41-MIX-PAIR',
            rawSmsText: 'Transferred ETB 300.00 to Telebirr.',
          );
          await _insertDraft(
            fixture.db,
            id: 'c41-mix-pair-in',
            timestamp: ts.add(const Duration(minutes: 12)),
            provider: 'telebirr',
            suggestedType: 'transfer',
            direction: 'incoming',
            principalCents: 30000,
            suggestedAccountId: _kTelebirrId,
            transactionReference: 'REF-C41-MIX-PAIR',
            rawSmsText: 'Received ETB 300.00 from CBE.',
          );

          // Approved outgoing transfer + already-linked pending incoming counterpart.
          await _insertDraft(
            fixture.db,
            id: 'c41-mix-approved',
            timestamp: ts.add(const Duration(minutes: 20)),
            provider: 'cbe',
            suggestedType: 'transfer',
            direction: 'outgoing',
            principalCents: 50000,
            status: 'approved',
            suggestedAccountId: _kCbeId,
            approvedEntryId: transferEntryId,
            transactionReference: 'REF-C41-MIX-LINKED',
            rawSmsText: 'Transferred ETB 500.00 to Telebirr.',
          );
          await _insertDraft(
            fixture.db,
            id: 'c41-mix-counterpart',
            timestamp: ts.add(const Duration(minutes: 22)),
            provider: 'telebirr',
            suggestedType: 'transfer',
            direction: 'incoming',
            principalCents: 50000,
            status: 'needs_review',
            suggestedAccountId: _kTelebirrId,
            transactionReference: 'REF-C41-MIX-LINKED',
            rawSmsText: 'Received ETB 500.00 from CBE.',
          );

          // Non-ledger notice (even with needs_review status), unrecognized notice, and ignored draft.
          await _insertDraft(
            fixture.db,
            id: 'c41-mix-notice',
            timestamp: ts.add(const Duration(minutes: 30)),
            status: 'needs_review',
            isNonLedgerNotice: true,
            suggestedAccountId: _kCbeId,
            rawSmsText: 'Card lock notice.',
          );
          await _insertDraft(
            fixture.db,
            id: 'c41-mix-unrecognized',
            timestamp: ts.add(const Duration(minutes: 31)),
            status: 'unrecognized',
            suggestedType: 'unknown',
            direction: 'uncertain',
            principalCents: 0,
            rawSmsText: 'General bank announcement.',
          );
          await _insertDraft(
            fixture.db,
            id: 'c41-mix-ignored',
            timestamp: ts.add(const Duration(minutes: 32)),
            status: 'dismissed',
            suggestedAccountId: _kCbeId,
            rawSmsText: 'Ignored alert ETB 50.00.',
          );

          await fixture.controller.loadAll();
        });

        final state = fixture.controller.state;
        expect(state.smsDrafts.length, 8);
        expect(state.pendingSmsReviewPartition.matchedPairs.pairs.length, 1);
        expect(state.pendingSmsReviewPartition.linkedDrafts.length, 1);
        expect(state.pendingSmsReviewPartition.pendingSingles.length, 1);
        expect(state.pendingSmsDraftCount, 2);

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);
        expect(find.text('2 pending SMS drafts to review'), findsOneWidget);
        expect(find.byTooltip('SMS Inbox (2)'), findsOneWidget);

        await tester
            .tap(find.byKey(FinanceTransactionsTab.pendingSmsBannerKey));
        await _settle(tester);
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        expect(find.text('Needs Review (2)'), findsOneWidget);
        expect(find.text('Notices (1)'), findsOneWidget);
      },
    );

    testWidgets(
      '4. Ignoring and restoring ordinary drafts and one leg of a matched pending pair keeps all counts aligned',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fixture = await _createFixture(tester);
        final ts = DateTime.utc(2026, 11, 20, 15, 0);
        await tester.runAsync(() async {
          await _insertDraft(
            fixture.db,
            id: 'c41-ir-out',
            timestamp: ts,
            provider: 'cbe',
            suggestedType: 'transfer',
            direction: 'outgoing',
            principalCents: 40000,
            suggestedAccountId: _kCbeId,
            transactionReference: 'REF-C41-IR',
            rawSmsText: 'Transferred ETB 400.00 to Telebirr.',
          );
          await _insertDraft(
            fixture.db,
            id: 'c41-ir-in',
            timestamp: ts.add(const Duration(minutes: 2)),
            provider: 'telebirr',
            suggestedType: 'transfer',
            direction: 'incoming',
            principalCents: 40000,
            suggestedAccountId: _kTelebirrId,
            transactionReference: 'REF-C41-IR',
            rawSmsText: 'Received ETB 400.00 from CBE.',
          );
          await fixture.controller.loadAll();
        });

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);
        expect(fixture.controller.state.pendingSmsDraftCount, 1);
        expect(find.text('1 pending SMS draft to review'), findsOneWidget);
        expect(find.byTooltip('SMS Inbox (1)'), findsOneWidget);

        // Ignoring one leg breaks the pair; the remaining active leg still counts as 1.
        await tester.runAsync(
          () => fixture.controller.dismissSmsDraft('c41-ir-in'),
        );
        await _settle(tester);
        expect(
          fixture.controller.state.pendingSmsReviewPartition.matchedPairs.pairs,
          isEmpty,
        );
        expect(fixture.controller.state.pendingSmsDraftCount, 1);
        expect(find.text('1 pending SMS draft to review'), findsOneWidget);
        expect(find.byTooltip('SMS Inbox (1)'), findsOneWidget);

        // Ignoring the remaining leg collapses banner and clears icon badge count.
        await tester.runAsync(
          () => fixture.controller.dismissSmsDraft('c41-ir-out'),
        );
        await _settle(tester);
        expect(fixture.controller.state.pendingSmsDraftCount, 0);
        expect(
          find.byKey(FinanceTransactionsTab.pendingSmsBannerKey),
          findsNothing,
        );
        expect(find.byTooltip('SMS Inbox'), findsOneWidget);

        // Restoring both re-forms the matched pair and counts as 1 again.
        await tester.runAsync(() async {
          await fixture.controller.restoreSmsDraft('c41-ir-out');
          await fixture.controller.restoreSmsDraft('c41-ir-in');
        });
        await _settle(tester);
        expect(fixture.controller.state.smsDrafts.length, 2);
        expect(
          fixture.controller.state.pendingSmsReviewPartition.matchedPairs.pairs
              .length,
          1,
        );
        expect(fixture.controller.state.pendingSmsDraftCount, 1);
        expect(find.text('1 pending SMS draft to review'), findsOneWidget);
        expect(find.byTooltip('SMS Inbox (1)'), findsOneWidget);
      },
    );
  });
}
