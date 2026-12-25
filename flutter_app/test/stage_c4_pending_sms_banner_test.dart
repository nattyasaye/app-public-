import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';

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

Widget _wrapHost(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    builder: (BuildContext context, Widget? widget) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(textScaler: TextScaler.linear(textScale)),
        child: widget!,
      );
    },
    home: Scaffold(
      body: FinanceThemeScope(child: child),
    ),
  );
}

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester, {
  bool seedLedger = true,
}) async {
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
    if (seedLedger) {
      await controller.recordDirectExpense(
        accountId: _kCbeId,
        categoryId: _kFoodCatId,
        amountCents: 45000,
        date: CalendarDate.today(),
        description: 'Weekly Groceries',
      );
    }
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
  String rawSmsText = 'Sample SMS message.',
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
          confidence: Value(
            status == 'unrecognized' ? 'unrecognized' : 'high',
          ),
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

  group('Stage C4 — Conditional SMS Pending-Drafts Banner', () {
    testWidgets(
      '1. Hidden with zero reserved vertical space when actionable count is 0; appears cleanly when count becomes 1',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        expect(
          find.byKey(FinanceTransactionsTab.pendingSmsBannerKey),
          findsNothing,
        );
        final firstRowTopWithoutBanner =
            tester.getTopLeft(find.text('Weekly Groceries')).dy;

        final ts = DateTime.utc(2026, 11, 20, 10, 0);
        await tester.runAsync(() async {
          await _insertDraft(
            fixture.db,
            id: 'c4-one',
            timestamp: ts,
            suggestedAccountId: _kCbeId,
            rawSmsText: 'Debited ETB 150.00 at Market.',
          );
          await fixture.controller.loadAll();
        });
        await _settle(tester);

        final bannerFinder =
            find.byKey(FinanceTransactionsTab.pendingSmsBannerKey);
        expect(bannerFinder, findsOneWidget);
        expect(find.text('1 pending SMS draft to review'), findsOneWidget);
        expect(find.text('Review'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('tx_needs_review_section')),
          findsNothing,
        );

        final firstRowTopWithBanner =
            tester.getTopLeft(find.text('Weekly Groceries')).dy;
        expect(firstRowTopWithBanner, greaterThan(firstRowTopWithoutBanner));
      },
    );

    testWidgets(
      '2. Uses plural copy, excludes non-actionable drafts (approved, dismissed, unrecognized, non-ledger notice, matched approved transfer counterpart)',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fixture = await _createFixture(tester);
        final ts = DateTime.utc(2026, 11, 20, 12, 0);
        final todayIso = CalendarDate.today().toIsoString();

        await tester.runAsync(() async {
          await fixture.controller.recordTransfer(
            fromAssetAccountId: _kCbeId,
            toAssetAccountId: _kTelebirrId,
            amountCents: 50000,
            date: todayIso,
            description: 'Move to Telebirr',
          );
          final transferEntryId = fixture.controller.state.journalEntries
              .firstWhere((e) => e.entryType == EntryType.transfer)
              .id;

          // Two truly actionable needsReview drafts.
          await _insertDraft(
            fixture.db,
            id: 'c4-act-1',
            timestamp: ts,
            suggestedAccountId: _kCbeId,
            rawSmsText: 'Debited ETB 120.00 at Shop A.',
          );
          await _insertDraft(
            fixture.db,
            id: 'c4-act-2',
            timestamp: ts.add(const Duration(minutes: 5)),
            provider: 'telebirr',
            suggestedAccountId: _kTelebirrId,
            rawSmsText: 'Paid ETB 90.00 to Cafe B.',
          );

          // Non-actionable statuses and notices.
          await _insertDraft(
            fixture.db,
            id: 'c4-approved',
            timestamp: ts,
            status: 'approved',
            suggestedAccountId: _kCbeId,
            approvedEntryId: transferEntryId,
            suggestedType: 'transfer',
            direction: 'outgoing',
            principalCents: 50000,
            transactionReference: 'REF-C4-XFER',
            rawSmsText: 'Transferred ETB 500.00 to Telebirr.',
          );
          await _insertDraft(
            fixture.db,
            id: 'c4-dismissed',
            timestamp: ts,
            status: 'dismissed',
            suggestedAccountId: _kCbeId,
            rawSmsText: 'Ignored expense ETB 40.00.',
          );
          await _insertDraft(
            fixture.db,
            id: 'c4-unrecognized',
            timestamp: ts,
            status: 'unrecognized',
            suggestedType: 'unknown',
            direction: 'uncertain',
            principalCents: 0,
            rawSmsText: 'Bank promotional notice.',
          );
          await _insertDraft(
            fixture.db,
            id: 'c4-non-ledger-notice',
            timestamp: ts,
            status: 'needs_review',
            isNonLedgerNotice: true,
            suggestedAccountId: _kCbeId,
            rawSmsText: 'Account statement notice.',
          );

          // Already-linked approved transfer counterpart (pending incoming leg).
          await _insertDraft(
            fixture.db,
            id: 'c4-matched-counterpart',
            timestamp: ts.add(const Duration(minutes: 2)),
            provider: 'telebirr',
            suggestedType: 'transfer',
            direction: 'incoming',
            principalCents: 50000,
            status: 'needs_review',
            suggestedAccountId: _kTelebirrId,
            transactionReference: 'REF-C4-XFER',
            rawSmsText: 'Received ETB 500.00 from CBE.',
          );

          await fixture.controller.loadAll();
        });

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Stage C4.1: pendingSmsDraftCount, banner, and SMS Inbox icon tooltip
        // all share the authoritative count (2), excluding the non-ledger notice
        // and already-linked approved transfer counterpart.
        expect(fixture.controller.state.pendingSmsDraftCount, 2);
        expect(find.text('2 pending SMS drafts to review'), findsOneWidget);
        expect(find.text('Review'), findsOneWidget);
        expect(find.byTooltip('SMS Inbox (2)'), findsOneWidget);
      },
    );

    testWidgets(
      '3. Updates immediately on ignore and restore, collapsing completely at 0',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fixture = await _createFixture(tester);
        final ts = DateTime.utc(2026, 11, 20, 14, 0);
        await tester.runAsync(() async {
          await _insertDraft(
            fixture.db,
            id: 'c4-toggle',
            timestamp: ts,
            suggestedAccountId: _kCbeId,
            rawSmsText: 'Debited ETB 80.00 at Bakery.',
          );
          await fixture.controller.loadAll();
        });

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);
        expect(find.text('1 pending SMS draft to review'), findsOneWidget);

        await tester.runAsync(
          () => fixture.controller.dismissSmsDraft('c4-toggle'),
        );
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.pendingSmsBannerKey),
          findsNothing,
        );

        await tester.runAsync(
          () => fixture.controller.restoreSmsDraft('c4-toggle'),
        );
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.pendingSmsBannerKey),
          findsOneWidget,
        );
        expect(find.text('1 pending SMS draft to review'), findsOneWidget);
      },
    );

    testWidgets(
      '4. Tap invokes onOpenSmsDrafts callback when provided, otherwise opens FinanceSmsDraftsSheet on Needs Review',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fixture = await _createFixture(tester);
        final ts = DateTime.utc(2026, 11, 20, 16, 0);
        await tester.runAsync(() async {
          await _insertDraft(
            fixture.db,
            id: 'c4-nav',
            timestamp: ts,
            suggestedAccountId: _kCbeId,
            rawSmsText: 'Debited ETB 200.00 at Bookshop.',
          );
          await fixture.controller.loadAll();
        });

        var callbackCount = 0;
        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(
              controller: fixture.controller,
              onOpenSmsDrafts: () => callbackCount += 1,
            ),
          ),
        );
        await _settle(tester);
        await tester
            .tap(find.byKey(FinanceTransactionsTab.pendingSmsBannerKey));
        await _settle(tester);
        expect(callbackCount, 1);

        // Standalone path without callback opens FinanceSmsDraftsSheet directly.
        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);
        await tester
            .tap(find.byKey(FinanceTransactionsTab.pendingSmsBannerKey));
        await _settle(tester);
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        expect(find.text('Needs Review (1)'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(find.byType(FinanceSmsDraftsSheet), findsNothing);
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);
      },
    );

    testWidgets(
      '5. Hidden in voidedOnly and legacyOnly view modes; >=48dp touch target, TalkBack button semantics, and no overflow at 320dp/393dp with 1.3x and 1.6x text scale',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final ts = DateTime.utc(2026, 11, 20, 18, 0);
        await tester.runAsync(() async {
          await _insertDraft(
            fixture.db,
            id: 'c4-a11y',
            timestamp: ts,
            suggestedAccountId: _kCbeId,
            rawSmsText: 'Debited ETB 75.00 at Pharmacy.',
          );
          await fixture.controller.loadAll();
        });

        for (final mode in [
          FinanceTransactionsViewMode.voidedOnly,
          FinanceTransactionsViewMode.legacyOnly,
        ]) {
          await tester.binding.setSurfaceSize(const Size(393, 852));
          await tester.pumpWidget(
            _wrapHost(
              FinanceTransactionsTab(
                controller: fixture.controller,
                viewMode: mode,
              ),
            ),
          );
          await _settle(tester);
          expect(
            find.byKey(FinanceTransactionsTab.pendingSmsBannerKey),
            findsNothing,
          );
        }

        final semanticsHandle = tester.ensureSemantics();
        try {
          for (final cfg in [
            (size: const Size(320, 740), scale: 1.3),
            (size: const Size(320, 740), scale: 1.6),
            (size: const Size(393, 852), scale: 1.3),
            (size: const Size(393, 852), scale: 1.6),
          ]) {
            await tester.binding.setSurfaceSize(cfg.size);
            await tester.pumpWidget(
              _wrapHost(
                FinanceTransactionsTab(controller: fixture.controller),
                textScale: cfg.scale,
              ),
            );
            await _settle(tester);
            expect(tester.takeException(), isNull);

            final bannerFinder =
                find.byKey(FinanceTransactionsTab.pendingSmsBannerKey);
            expect(bannerFinder, findsOneWidget);
            final bannerRect = tester.getRect(bannerFinder);
            expect(bannerRect.height, greaterThanOrEqualTo(48.0));

            // Does not overlap the floating Record (+) button.
            final fabFinder = find.byKey(FinanceTransactionsTab.recordFabKey);
            expect(fabFinder, findsOneWidget);
            expect(bannerRect.overlaps(tester.getRect(fabFinder)), isFalse);

            final semNode = tester.getSemantics(bannerFinder);
            final data = semNode.getSemanticsData();
            expect(data.hasFlag(SemanticsFlag.isButton), isTrue);
            expect(data.hasAction(SemanticsAction.tap), isTrue);
            expect(data.label, contains('1 pending SMS draft to review'));
            expect(data.label, contains('Review'));
          }

          await tester.binding.setSurfaceSize(null);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });
}
